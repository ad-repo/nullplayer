import XCTest
@testable import NullPlayer

/// The tone controls and equalizer scripts of AIMP skins: a knob or slider moves a skin counter, and
/// the skin's script, run on the next tick, writes the equalizer (`prvEqualizer.BandValue<n>`). The
/// corpus tests take one skin per script variant; `testSweepEveryEQScript` checks all 53 skins whose
/// scripts write the equalizer (2026-12-11).
final class AIMPToneControlTests: XCTestCase {
    // MARK: - The engine, as AIMP 5.40 runs these scripts

    /// `Length` of an array is its element count: Sirius REM-228S walks its knobs by
    /// `Length(Tones)`, and read as 0 they wrote −15 dB everywhere.
    @MainActor func testLengthOfAnArrayCountsItsElements() throws {
        let element = { (i: Int) in
            "<assignstmt><dsgn><node text=\"Tones\"/><node text=\"[\"/><expr><number text=\"\(i)\"/></expr></dsgn><expr><number text=\"\(i * 5)\"/></expr></assignstmt>"
        }
        let engine = try AIMPScriptFixtures.run("""
        <program><procedure><name text="Execute"/>
          <var><ident text="Tones"/><array><dim><expr><number text="1"/></expr><expr><number text="5"/></expr></dim></array><type text="Integer"/></var>
          <compoundstmt>\((1...5).map(element).joined())
            \(AIMPScriptFixtures.assign("Given", "<dsgn><node text=\"Length\"/><expr><dsgn><node text=\"Tones\"/></dsgn></expr></dsgn>"))
          </compoundstmt></procedure></program>
        """)
        XCTAssertEqual(engine.state.script.variables["given"], "5")
    }

    /// Names are read without regard to case, as AIMP 5.40 reads them: Himera 1.1 finds its `L_low`
    /// counter as `'L_Low'`, reads it as `'position'` and writes `'bandvalue<n>'`; AIMP saved the
    /// curve those make.
    @MainActor func testObjectAndPropertyNamesIgnoreCase() throws {
        let skin = try AIMPScriptFixtures.skin(schema: """
        <providers><provider class="LogicalOperatorCounter" name="L_low"><properties>
          <property name="Module" value="31"/><property name="PositionDefault" value="15"/></properties></provider></providers>
        """)
        let engine = AIMPSkinScript.Engine(skin: skin, host: AIMPSkinHostState(player: .probe), state: AIMPSkinState())
        let get = "<dsgn><node text=\"FindObject\"/><expr><string text=\"'l_LOW'\"/></expr><node text=\"Get\"/><expr><string text=\"'position'\"/></expr></dsgn>"
        try engine.run(AIMPSkinScript.compile(AIMPTestProject.node("""
        <program><procedure><name text="Execute"/><compoundstmt>
          \(AIMPScriptFixtures.assign("Given", get))
          \(AIMPScriptFixtures.set("prvEqualizer", "Bandvalue1", "6"))
        </compoundstmt></procedure></program>
        """)))
        XCTAssertEqual(engine.state.script.variables["given"], "15", "the counter, found and read in any case")
        XCTAssertTrue(engine.actions.contains { if case .set(.equalizerBand, _) = $0 { true } else { false } }, "the band written")
    }

    /// Where a control moves one of the AIMP bands a NullPlayer band holds, a script's write to the
    /// other is dropped: -Flo-4K's script fills AIMP's in-between bands from its sliders, and averaged
    /// in, every slider sank towards its neighbours on each run.
    @MainActor func testAControlsBandKeepsItsValueOverAScriptsInBetweenBand() throws {
        let host = AIMPSkinHostState(player: .probe)
        let aimp5 = try AIMPScriptFixtures.skin().index.dialect.aimp5Equalizer
        // Two AIMP bands NullPlayer holds in one band, and one held in another.
        let bands = (0...19).compactMap { aimp in host.player.eqBand(aimp: aimp, aimp5: aimp5).map { (aimp, $0) } }
        let shared = try XCTUnwrap(bands.first { a in bands.contains { $0.0 != a.0 && $0.1 == a.1 } })
        let partner = try XCTUnwrap(bands.first { $0.0 != shared.0 && $0.1 == shared.1 })
        let other = try XCTUnwrap(bands.first { $0.1 != shared.1 })
        let skin = try AIMPScriptFixtures.skin(form: """
        <layout><items><item class="LayoutContainer" name="Main"><controls>
          <control class="SliderVertical" name="Slider"><properties><property name="Bindings">
            <link Source="prvEqualizer" SourcePin="Band\(shared.0)" TargetPin="Action"/></property></properties></control>
        </controls></item></items></layout>
        """)
        XCTAssertEqual(skin.index.controlledBands, [shared.0])
        let engine = AIMPSkinScript.Engine(skin: skin, host: host, state: AIMPSkinState())
        try engine.run(AIMPSkinScript.compile(AIMPTestProject.node("""
        <program><procedure><name text="Execute"/><compoundstmt>
          \(AIMPScriptFixtures.set("prvEqualizer", "BandValue\(partner.0)", "4"))\(AIMPScriptFixtures.set("prvEqualizer", "BandValue\(other.0)", "4"))
        </compoundstmt></procedure></program>
        """)))
        let written = engine.actions.compactMap { if case .set(.equalizerBand(let band), _) = $0 { band } else { nil } }
        XCTAssertEqual(written, [other.1], "the slider's band kept; the band no control moves written")
    }

    // MARK: - Corpus skins (skipped without the corpus)

    /// What turning `counter` to `position` writes to the equalizer, once the skin has loaded and
    /// settled: each NullPlayer band, in dB. `toggles` are counters set first (a deck's tone/EQ mode),
    /// `page` a page turned first.
    @MainActor static func bands(_ skin: AIMPSkin, turning counter: String, to position: Int, toggles: [String: Int] = [:],
                                 page: (group: String, page: Int)? = nil) -> [Int: Double] {
        var player = AIMPSkinPlayerSnapshot()
        player.eqEnabled = true
        let runtime = AIMPSkinRuntime(skin: skin, player: player)
        runtime.scripts.timing = .inline
        var written: [Int: Double] = [:]
        runtime.onAction = { if case .set(.equalizerBand(let band), let value) = $0 { written[band] = value * 24 - 12 } }
        runtime.start()
        if let page { runtime.showPage(page.group, page.page) }
        for (name, position) in toggles { runtime.setCounter(name, to: position) }
        runtime.tick(at: 1)
        written = [:]
        runtime.setCounter(counter, to: position)
        runtime.tick(at: 2)
        return written
    }

    /// One skin per tone-script variant: a quarter turn up lifts the knob's bands by 6–8 dB and no
    /// band falls, the same turn down mirrors it, and each knob peaks in its own part of the scale.
    @MainActor func testSampledToneControlsShapeTheirBands() throws {
        typealias Sample = (skin: String, counter: String, peak: ClosedRange<Int>, toggles: [String: Int], page: (group: String, page: Int)?)
        let samples: [Sample] = [
            ("IZOT.acs5", "ToneBassCounter", 0...1, [:], nil), ("IZOT.acs5", "ToneTrebleCounter", 8...9, [:], nil),
            ("Mayak-232.acs5", "ToneBassCounter", 0...1, [:], nil),
            ("PM-207C.acs5", "ToneMiddleCounter", 4...6, [:], nil),
            ("K-2.acs5", "ToneTrebleCounter", 8...9, [:], nil),
            // Sharp GF-777 starts in its EQ mode: its tone knobs act once its tone control is on.
            ("Sharp_GF-777.acs5", "ToneBassCounter", 0...1, ["ToneControlCounter": 1], nil),
            ("Comet-225.acs5", "ToneTrebleCounter", 8...9, [:], nil),
            // Comet-225's five-band sliders act on its slider panel (`Interface` pages 3–5).
            ("Comet-225.acs5", "ToneCounter3", 4...6, [:], (group: "Interface", page: 3)),
            ("Sirius-REM-228S.acs5", "ToneCounter1", 0...1, [:], nil), ("Sirius-REM-228S.acs5", "ToneCounter3", 4...6, [:], nil),
            ("Himera 1.1.acs4", "L_mid", 4...6, [:], nil), ("Himera 1.1.acs4", "L_high", 8...9, [:], nil),
            ("AIMPshield.acs4", "LEQ", 0...1, [:], nil),
        ]
        var checked = 0
        for sample in samples {
            // A sample whose skin is not installed is skipped alone; the others still run.
            let skin: AIMPSkin
            do { skin = try AIMPCorpusSkin.load(sample.skin) } catch is XCTSkip { continue }
            checked += 1
            let label = "\(sample.skin) \(sample.counter)"
            let module = try XCTUnwrap(skin.index.counterModule(sample.counter), label)
            let rest = skin.index.providers[sample.counter]?.positionDefault ?? 0
            let up = Self.bands(skin, turning: sample.counter, to: rest + module / 4, toggles: sample.toggles, page: sample.page)
            let down = Self.bands(skin, turning: sample.counter, to: rest - module / 4, toggles: sample.toggles, page: sample.page)
            let peak = try XCTUnwrap(up.max { $0.value < $1.value }, "\(label) writes the equalizer")
            XCTAssertTrue(sample.peak.contains(peak.key), "\(label) peaks in band \(peak.key)")
            XCTAssertTrue((6...8).contains(peak.value), "\(label) lifts \(peak.value) dB")
            XCTAssertTrue(up.values.allSatisfy { $0 > -0.01 }, "\(label) lowers no band: \(up)")
            for (band, value) in up { XCTAssertEqual(down[band] ?? .nan, -value, accuracy: 0.05, "\(label) down mirrors band \(band)") }
        }
        if checked == 0 { throw XCTSkip("no sample skin is installed") }
    }

    /// -Flo-4K's first slider at +6 dB stays there while its script fills the bands between sliders,
    /// however often the script runs on what it wrote.
    @MainActor func testFlo4KSlidersKeepTheirBands() throws {
        let skin = try AIMPCorpusSkin.load("-Flo-4K.acs5")
        var player = AIMPSkinPlayerSnapshot()
        player.eqEnabled = true
        let runtime = AIMPSkinRuntime(skin: skin, player: player)
        runtime.scripts.timing = .inline
        var gains = player.eqGains
        runtime.onAction = { if case .set(.equalizerBand(let band), let value) = $0 { gains[band] = value } }
        runtime.start()
        runtime.tick(at: 1)
        gains[0] = 0.75
        for pass in 1...5 {
            player.eqGains = gains
            runtime.update(player: player)
            runtime.tick(at: Double(pass + 1))
        }
        XCTAssertEqual(gains[0], 0.75, accuracy: 0.001, "the slider's band")
        XCTAssertEqual(gains[1], 0.5, accuracy: 0.001, "the next slider's, untouched")
    }

    /// Fantasy picks a band and steps it with its + key: AIMP's band 3 is NullPlayer's band 1.
    @MainActor func testFantasyStepsThePickedBand() throws {
        let skin = try AIMPCorpusSkin.load("Fantasy.acs5")
        var player = AIMPSkinPlayerSnapshot()
        player.eqEnabled = true
        let runtime = AIMPSkinRuntime(skin: skin, player: player)
        runtime.scripts.timing = .inline
        var written: [Int: Double] = [:]
        runtime.onAction = { if case .set(.equalizerBand(let band), let value) = $0 { written[band] = value * 24 - 12 } }
        runtime.start()
        runtime.tick(at: 1)
        runtime.setCounter("BandSelect_Counter", to: 3)
        runtime.tick(at: 2)
        written = [:]
        runtime.runHandler("BandLevel_Handler", sender: "Btn_BandInc")
        runtime.tick(at: 3)
        XCTAssertEqual(written.count, 1)
        XCTAssertEqual(written[1] ?? .nan, 0.5, accuracy: 0.001)
    }

    /// Every corpus skin whose scripts write the equalizer (53, found by their scripts naming
    /// `prvEqualizer`, `BandValue` or `PreampValue`; 2026-12-11): each counter turned a quarter of its
    /// range up and down (a two-position one flipped and back), on one runtime per pass with a tick
    /// after each, printing what each wrote in dB; a second pass first flips every two-position
    /// counter (a deck's tone/EQ mode). Read, not asserted. Opt-in: `AIMP_EQ_SWEEP=1`.
    @MainActor func testSweepEveryEQScript() throws {
        guard ProcessInfo.processInfo.environment["AIMP_EQ_SWEEP"] == "1" else { throw XCTSkip("AIMP_EQ_SWEEP=1") }
        let skins = ["-Flo-4K.acs5", "Astra-205-4K.acs5", "Bliss_Compact_Dark.acs5", "Comet-225.acs5", "Denon_Classic_Style.acs5",
                     "Electronica-302.acs5", "Elfa-201.acs5", "Fantasy.acs5", "IZOT.acs5", "K-2.acs5", "Kenwood_KX-4520.acs5",
                     "Mayak-203_(205).acs5", "Mayak-232.acs5", "Mayak_M-240_C-1.acs5", "Oda-102-stereo.acs5", "PM-207C.acs5",
                     "Revox B 77.acs5", "Romantik-201.acs5", "Romantik-304.acs5", "Romantik-306.acs5", "Rostov-102.acs5",
                     "Sharp_GF-777.acs5", "Sirius-REM-228S.acs5", "Sony TC-R6.acs5", "Vesna-205-1.acs5", "Vilma_M-212C.acs5",
                     "Yauza_207.acs5", "Yupiter-203.acs5",
                     "AIMPshield.acs4", "Akai GX-77 Grey.acs4", "Akai GX-F90 & Akai AM-U01 & Speakers.acs4",
                     "Akai GX-R60 & Akai AM-U11 & Speakers.acs4", "Arc_1.3.acs4", "Astra-205.acs4", "Astra_110_v2.02 .acs4", "Dark.acs4",
                     "Dual C 846 & Dual CV 1460 & Speakers.acs4", "Equinox.acs4", "Fisher Studio Standard.acs4", "G.O.A.T..acs4",
                     "Half_Life2_full_5.acs4", "Himera 1.1.acs4", "Koyna_RN.acs4", "Koyna_SM.acs4", "LX-tix 4.2.acs4",
                     "Lost_Planet v1.acs4", "Onkyo TA-2066 & Onkyo M-504 & Speakers.acs4", "Redaw.acs4", "Redly.acs4",
                     "Sony TC-RX80 & Sony TA-N77ES & Speakers.acs4", "Tascam 32.acs4", "Teac V-3RX.acs4", "Unity_2016_1.3.acs4"]
        var player = AIMPSkinPlayerSnapshot()
        player.eqEnabled = true
        func show(_ w: [Int: Double]) -> String {
            w.sorted { $0.key < $1.key }.map { "\($0.key):\(String(format: "%+.1f", $0.value * 24 - 12))" }.joined(separator: " ")
        }
        var loaded = 0
        for name in skins {
            guard let skin = try? AIMPCorpusSkin.load(name) else { print("EQSWEEP \(name) NOT LOADED"); continue }
            loaded += 1
            let counters = skin.index.providers.filter { $0.value.kind.isCounter }.keys.sorted()
            let toggles = counters.filter { skin.index.counterModule($0) == 2 }
            for flipped in [false, true] {
                let runtime = AIMPSkinRuntime(skin: skin, player: player)
                runtime.scripts.timing = .inline
                var written: [Int: Double] = [:]
                runtime.onAction = { if case .set(.equalizerBand(let band), let value) = $0 { written[band] = value } }
                runtime.start()
                if name == "Comet-225.acs5" { runtime.showPage("Interface", 3) }
                if flipped {
                    for toggle in toggles { runtime.setCounter(toggle, to: (skin.index.providers[toggle]?.positionDefault ?? 0) == 0 ? 1 : 0) }
                }
                runtime.tick(at: 1)
                var clock = 2.0
                func step(_ act: () -> Void) -> [Int: Double] {
                    written = [:]
                    act()
                    runtime.tick(at: clock)
                    clock += 1
                    return written
                }
                for counter in counters {
                    let module = skin.index.counterModule(counter) ?? 0
                    guard module > 1 else { continue }
                    let rest = skin.index.providers[counter]?.positionDefault ?? 0
                    let up = step { runtime.setCounter(counter, to: module == 2 ? 1 - rest : min(module - 1, rest + module / 4)) }
                    let down = step { runtime.setCounter(counter, to: module == 2 ? rest : max(0, rest - module / 4)) }
                    _ = step { runtime.setCounter(counter, to: rest) }
                    if !up.isEmpty || !down.isEmpty {
                        print("EQSWEEP \(name) pass=\(flipped ? 2 : 1) counter=\(counter) rest=\(rest)/\(module) UP[\(show(up))] DOWN[\(show(down))]")
                    }
                }
            }
        }
        // The sweep's output is read by hand; with the gate on, at least one of its skins must be there to read.
        XCTAssertGreaterThan(loaded, 0, "no sweep skin is installed")
    }
}
