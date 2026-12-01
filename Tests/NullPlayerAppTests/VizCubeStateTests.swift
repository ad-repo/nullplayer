import XCTest
@testable import NullPlayer

/// The Viz Cube's saved engines (`VizCubeState`): the defaults stand in for any saved list that is not
/// six known engines.
final class VizCubeStateTests: XCTestCase {
    func testVizCubeEnginesFallBackToTheDefaults() {
        let key = "vizCubeEngines", saved = UserDefaults.standard.object(forKey: key)
        defer { UserDefaults.standard.set(saved, forKey: key) }
        UserDefaults.standard.removeObject(forKey: key)
        XCTAssertEqual(VizCubeState.engines, VizCubeState.defaultEngines)
        XCTAssertFalse(VizCubeState.defaultEngines.contains(.geiss))
        let picked: [VisualizationType] = [.geiss, .smear, .avs, .avs, .corona, .projectM]
        VizCubeState.engines = picked
        XCTAssertEqual(VizCubeState.engines, picked)
        UserDefaults.standard.set(["AVS", "Goom"], forKey: key)
        XCTAssertEqual(VizCubeState.engines, VizCubeState.defaultEngines)
        UserDefaults.standard.set(["AVS", "Goom", "Corona", "Tripex", "Smear", "Nope"], forKey: key)
        XCTAssertEqual(VizCubeState.engines, VizCubeState.defaultEngines)
    }
}
