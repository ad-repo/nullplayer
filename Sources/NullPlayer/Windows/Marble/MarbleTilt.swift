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
    private static let accelerometer = (page: 0xFF00, usage: 3), gyroscope = (page: 0xFF00, usage: 9), lidSensor = (page: 0x20, usage: 0x8A)
    private static let driverKeys = ["SensorPropertyReportingState": 1, "SensorPropertyPowerState": 1, "ReportInterval": 16_000]
    /// `ReportInterval`, in seconds.
    private static let interval = 0.016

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
    private var isStopped = false
    private var onWind: ((SIMD3<Double>) -> Void)?
    private var breeze = Breeze(), blowing = SIMD3<Double>.zero
    /// The gyroscope, on only for `onWind`, and its last reading: degrees a second about the base's axes.
    private var gyro: (manager: IOHIDManager, device: IOHIDDevice)?
    private let gyroReport = UnsafeMutablePointer<UInt8>.allocate(capacity: 256)
    private var turning = SIMD3<Double>.zero
    /// How far the screen leaned back at the first gravity sent, as that gravity's z: how the user sits is upright to the balloons.
    private(set) var seat = 0.0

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
        gyroReport.deallocate()
    }

    /// Calls `onChange` on the main thread with gravity as the screen has it (`MarbleGeometry.screenGravity`), each
    /// time it has moved enough to matter, and `onWind` with the wind the Mac makes by moving (`Breeze`), while there is any.
    func start(onChange: @escaping (SIMD3<Double>) -> Void, onWind: ((SIMD3<Double>) -> Void)? = nil) {
        self.onChange = onChange
        self.onWind = onWind
        IOHIDDeviceRegisterInputReportCallback(device, report, 256, { context, _, _, _, _, bytes, length in
            guard let context, let reading = MarbleTilt.axes(bytes, length) else { return }
            Unmanaged<MarbleTilt>.fromOpaque(context).takeUnretainedValue().read(reading)
        }, Unmanaged.passUnretained(self).toOpaque())
        IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        if onWind != nil, let gyro = Self.find(Self.gyroscope),
           IOHIDDeviceOpen(gyro.device, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess {
            self.gyro = gyro
            IOHIDDeviceRegisterInputReportCallback(gyro.device, gyroReport, 256, { context, _, _, _, _, bytes, length in
                guard let context, let reading = MarbleTilt.axes(bytes, length) else { return }
                Unmanaged<MarbleTilt>.fromOpaque(context).takeUnretainedValue().turning = reading
            }, Unmanaged.passUnretained(self).toOpaque())
            IOHIDDeviceScheduleWithRunLoop(gyro.device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        }

        var drivers: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleSPUHIDDriver"), &drivers) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(drivers) }
        while case let driver = IOIteratorNext(drivers), driver != 0 {
            func value(_ key: String) -> Any? { IORegistryEntryCreateCFProperty(driver, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
            guard value("dispatchAccel") != nil || (gyro != nil && value("dispatchGyro") != nil) else { IOObjectRelease(driver); continue }
            restored.append((driver, Dictionary(uniqueKeysWithValues: Self.driverKeys.keys.map { ($0, value($0) as? Int ?? 0) })))
            for (key, on) in Self.driverKeys { IORegistryEntrySetCFProperty(driver, key as CFString, on as CFNumber) }
        }
    }

    /// A report of either sensor: three little-endian 32-bit axes at bytes 6, 10 and 14, in 1/65536 g or degree a second.
    private static func axes(_ bytes: UnsafeMutablePointer<UInt8>, _ length: CFIndex) -> SIMD3<Double>? {
        guard length >= 18 else { return nil }
        func axis(_ offset: Int) -> Double {
            let raw = (0..<4).reduce(UInt32(0)) { $0 | UInt32(bytes[offset + $1]) << (8 * UInt32($1)) }
            return Double(Int32(bitPattern: raw)) / 65536
        }
        return [axis(6), axis(10), axis(14)]
    }

    /// Undoes `start`, and closes the devices `init?` opened even if it never ran; a second call, or one from `deinit` after it, does nothing.
    func stop() {
        guard !isStopped else { return }
        isStopped = true
        onChange = nil
        onWind = nil
        IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDDeviceRegisterInputReportCallback(device, report, 256, { _, _, _, _, _, _, _ in }, nil)
        if let gyro {
            IOHIDDeviceUnscheduleFromRunLoop(gyro.device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            IOHIDDeviceRegisterInputReportCallback(gyro.device, gyroReport, 256, { _, _, _, _, _, _, _ in }, nil)
        }
        for (driver, values) in restored {
            for (key, value) in values { IORegistryEntrySetCFProperty(driver, key as CFString, value as CFNumber) }
            IOObjectRelease(driver)
        }
        restored = []
        IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
        if let gyro { IOHIDDeviceClose(gyro.device, IOOptionBits(kIOHIDOptionsTypeNone)) }
        gyro = nil
        if let lidDevice { IOHIDDeviceClose(lidDevice.device, IOOptionBits(kIOHIDOptionsTypeNone)) }
    }

    #if DEBUG
    private static let isTraced = ProcessInfo.processInfo.environment["BREEZE_TRACE"] != nil
    #endif

    private func blow(_ reading: SIMD3<Double>) {
        guard let onWind else { return }
        let wind = MarbleGeometry.screenGravity(breeze.add(reading, turning: turning, elapsed: Self.interval), lid: lid)
        #if DEBUG
        if Self.isTraced {
            NSLog("Breeze: g %.4f %.4f %.4f deg/s %.2f %.2f %.2f wind %.2f %.2f %.2f", reading.x, reading.y, reading.z,
                  turning.x, turning.y, turning.z, wind.x, wind.y, wind.z)
        }
        #endif
        guard wind != blowing else { return }
        blowing = wind
        onWind(wind)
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
        blow(reading)
        let isFirst = level == nil
        let offset = level ?? min(max(now.x, -0.05), 0.05)
        level = offset
        now.x -= offset
        let gravity = MarbleGeometry.screenGravity(now, lid: lid)
        if isFirst { seat = gravity.z }
        // Over half a degree; a Mac lying still reads up to 0.4 off.
        guard simd_length(gravity - sent) > 0.01 else { return }
        sent = gravity
        onChange?(gravity)
    }
}
