import Foundation
import IOKit
import IOKit.hid
import simd

/// Which way is down on a MacBook's screen, from the accelerometer and lid angle sensor in Apple silicon notebooks.
///
/// macOS has no public API for it (Core Motion serves headphones only), so this reads the HID device the
/// accelerometer appears as (vendor page 0xFF00, usage 3), which needs no special right. It sends nothing until its
/// driver is told to report; that is undone in `stop`. A Mac without one, or a macOS that stops allowing
/// this, gives nil or no readings, and the marbles keep the ordinary gravity.
final class MarbleTilt {
    private static let accelerometer = (page: 0xFF00, usage: 3), lidSensor = (page: 0x20, usage: 0x8A)
    private static let driverKeys = ["SensorPropertyReportingState": 1, "SensorPropertyPowerState": 1, "ReportInterval": 16_000]

    private let manager: IOHIDManager
    private let device: IOHIDDevice
    private let report = UnsafeMutablePointer<UInt8>.allocate(capacity: 256)
    private var restored: [(driver: io_registry_entry_t, values: [String: Int])] = []
    private var smoothed: SIMD3<Double>?
    /// How far the desk leans sideways, up to three degrees: no desk is level, and marbles that react to a slight
    /// tilt would all roll to one end of it. So the way the Mac sits as they drop is flat.
    private var level: Double?
    private var sent = SIMD3<Double>(0, -1, 0)
    private var onChange: ((SIMD3<Double>) -> Void)?

    /// The lid's angle in degrees, asked for a few times a second; what most people sit at without a sensor.
    private let lidDevice: (manager: IOHIDManager, device: IOHIDDevice)?
    private var lid = 120.0
    private var readings = 0

    static let isAvailable = find(accelerometer) != nil

    private static func find(_ sensor: (page: Int, usage: Int)) -> (manager: IOHIDManager, device: IOHIDDevice)? {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(manager, [kIOHIDPrimaryUsagePageKey: sensor.page, kIOHIDPrimaryUsageKey: sensor.usage,
                                                kIOHIDTransportKey: "SPU"] as CFDictionary)
        return (IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>)?.first.map { (manager, $0) }
    }

    init?() {
        guard let (manager, device) = Self.find(Self.accelerometer),
              IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else { return nil }
        self.manager = manager
        self.device = device
        lidDevice = Self.find(Self.lidSensor).flatMap {
            IOHIDDeviceOpen($0.device, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess ? $0 : nil
        }
    }

    private func readLid() {
        guard let device = lidDevice?.device else { return }
        var bytes = [UInt8](repeating: 0, count: 8), length = bytes.count
        guard IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, 1, &bytes, &length) == kIOReturnSuccess, length >= 3 else { return }
        lid = Double(UInt16(bytes[1]) | UInt16(bytes[2]) << 8)
    }

    deinit {
        stop()
        report.deallocate()
    }

    /// Calls `onChange` on the main thread with gravity as the screen has it (`MarbleGeometry.screenGravity`), each
    /// time it has moved enough to matter.
    func start(onChange: @escaping (SIMD3<Double>) -> Void) {
        self.onChange = onChange
        // The report: three little-endian 32-bit axes at bytes 6, 10 and 14, in 1/65536 g.
        IOHIDDeviceRegisterInputReportCallback(device, report, 256, { context, _, _, _, _, bytes, length in
            guard let context, length >= 18 else { return }
            func axis(_ offset: Int) -> Double {
                let raw = (0..<4).reduce(UInt32(0)) { $0 | UInt32(bytes[offset + $1]) << (8 * UInt32($1)) }
                return Double(Int32(bitPattern: raw)) / 65536
            }
            Unmanaged<MarbleTilt>.fromOpaque(context).takeUnretainedValue().read([axis(6), axis(10), axis(14)])
        }, Unmanaged.passUnretained(self).toOpaque())
        IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)

        var drivers: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleSPUHIDDriver"), &drivers) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(drivers) }
        while case let driver = IOIteratorNext(drivers), driver != 0 {
            func value(_ key: String) -> Any? { IORegistryEntryCreateCFProperty(driver, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
            guard value("dispatchAccel") != nil else { IOObjectRelease(driver); continue }
            restored.append((driver, Dictionary(uniqueKeysWithValues: Self.driverKeys.keys.map { ($0, value($0) as? Int ?? 0) })))
            for (key, on) in Self.driverKeys { IORegistryEntrySetCFProperty(driver, key as CFString, on as CFNumber) }
        }
    }

    /// Undoes `start`; a second call, or one from `deinit` after it, does nothing.
    func stop() {
        guard onChange != nil else { return }
        onChange = nil
        IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDDeviceRegisterInputReportCallback(device, report, 256, { _, _, _, _, _, _, _ in }, nil)
        for (driver, values) in restored {
            for (key, value) in values { IORegistryEntrySetCFProperty(driver, key as CFString, value as CFNumber) }
            IOObjectRelease(driver)
        }
        restored = []
        IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
        if let lidDevice { IOHIDDeviceClose(lidDevice.device, IOOptionBits(kIOHIDOptionsTypeNone)) }
    }

    private func read(_ reading: SIMD3<Double>) {
        // Six times a second, for a lid being moved: it is a synchronous call, of 0.7 ms.
        if readings % 10 == 0 { readLid() }
        readings += 1
        #if DEBUG
        if smoothed == nil { NSLog("Marble: motion sensor reads %.3f across, %.3f forward, %.3f up, lid %.0f", reading.x, reading.y, reading.z, lid) }
        #endif
        var now = smoothed.map { $0 + (reading - $0) / 8 } ?? reading
        smoothed = now
        guard readings > 20 else { return }
        let offset = level ?? min(max(now.x, -0.05), 0.05)
        level = offset
        now.x -= offset
        let gravity = MarbleGeometry.screenGravity(now, lid: lid)
        // Over half a degree; a Mac lying still reads up to 0.4 off.
        guard simd_length(gravity - sent) > 0.01 else { return }
        sent = gravity
        onChange?(gravity)
    }
}
