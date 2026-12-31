import AppKit
import SceneKit

/// The balloons' looks: colour, shape, and what hangs under each. Every shape is drawn by the shader from a plain ball, which it stays to
/// the physics; `ball` hands the point on that ball on to the later stages.
extension MarbleMaterial {
    static func makeBalloon(_ style: MarbleStyle, art picture: SCNMaterialProperty, index: Int) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.diffuse.contents = colour(index)
        material.metalness.contents = style == .foil ? 1.0 : 0.0
        material.roughness.contents = style == .foil ? 0.14 : style == .hotAir ? 0.75 : 0.22
        var stages: [SCNShaderModifierEntryPoint: String] = [.geometry: varying + shape(style), .fragment: shader(style)]
        // In braces: SceneKit puts this and the fragment stage in one function, where a name used by both draws the ball magenta.
        if let surface = surface(style) { stages[.surface] = "{\n\(surface)\n}" }
        material.shaderModifiers = stages
        // SceneKit binds the shader's `#pragma arguments` by this key.
        material.setValue(picture, forKey: "art")
        return material
    }

    /// Taken in turn.
    private static func colour(_ index: Int) -> NSColor {
        let hues: [CGFloat] = [0.99, 0.58, 0.13, 0.38, 0.80, 0.06, 0.50]
        return NSColor(hue: hues[index % hues.count], saturation: 0.85, brightness: 1, alpha: 1)
    }

    private static let varying = """
        #pragma varyings
        float3 ball;
        #pragma body

        """

    /// How far a style's body reaches below the sphere, in radii: the stretch `shape` gives its bottom. Marbles have none.
    static func reachBelow(_ style: MarbleStyle) -> CGFloat {
        switch style {
        case .hotAir: 0.34
        case .latex: 0.25
        default: 0
        }
    }

    private static func shape(_ style: MarbleStyle) -> String {
        let start = """
            float3 unit = normalize(_geometry.position.xyz);
            out.ball = unit;
            float below = max(0.0, -unit.y);

            """
        switch style {
        // Two flat sheets, puffed up and gathered along their seam.
        case .foil: return start + """
            float seam = smoothstep(0.8, 1.0, length(unit.xy));
            _geometry.position.xy *= 1.0 + 0.02 * seam * sin(atan2(unit.y, unit.x) * 24.0);
            _geometry.position.z *= 0.5;
            _geometry.normal = normalize(float3(unit.xy, unit.z / 0.5));
            """
        // Drawn in to a mouth, over the burner.
        case .hotAir: return start + """
            _geometry.position.y *= 1.0 + \(reachBelow(.hotAir)) * below;
            _geometry.position.xz *= 1.0 - 0.5 * below * below;
            """
        // Drawn out below its middle.
        default: return start + """
            _geometry.position.y *= 1.0 + \(reachBelow(.latex)) * below;
            _geometry.position.xz *= 1.0 - 0.14 * below;
            """
        }
    }

    private static func surface(_ style: MarbleStyle) -> String? {
        switch style {
        // Creases running in from the seam.
        case .foil: """
            float3 b = normalize(in.ball);
            float round = atan2(b.y, b.x);
            float crease = smoothstep(0.55, 1.0, length(b.xy)) * (sin(round * 24.0) + 0.6 * sin(round * 41.0 + 1.0)) * 0.28;
            _surface.normal = normalize(_surface.normal + normalize((scn_node.modelViewTransform * float4(-sin(round), cos(round), 0.0, 0.0)).xyz) * crease);
            """
        // Sixteen panels of cloth, every other one cream, each bulging between its seams.
        case .hotAir: """
            float3 b = normalize(in.ball);
            float panel = (atan2(b.x, b.z) / (2.0 * M_PI_F) + 0.5) * 16.0 + 0.5;
            if (fract(panel * 0.5) < 0.5) _surface.diffuse.rgb = float3(0.96, 0.9, 0.76);
            float across = abs(fract(panel) - 0.5) * 2.0;
            _surface.diffuse.rgb *= 1.0 - 0.45 * smoothstep(0.75, 1.0, across);
            """
        default: nil
        }
    }

    /// What hangs under a balloon of radius 1.
    static func balloonTail(_ style: MarbleStyle, index: Int) -> SCNNode {
        let tail = SCNNode()
        switch style {
        case .hotAir: addBasket(to: tail)
        case .foil: addString(to: tail, from: -0.98, colour: colour(index).blended(withFraction: 0.35, of: .white) ?? .white)
        default:
            add(SCNCone(topRadius: 0.02, bottomRadius: 0.1, height: 0.14), solid(colour(index), roughness: 0.4), at: SCNVector3(0, -1.29, 0), to: tail)
            addString(to: tail, from: -1.34, colour: NSColor(white: 0.88, alpha: 1))
        }
        return tail
    }

    private static func addString(to tail: SCNNode, from top: CGFloat, colour: NSColor) {
        let length: CGFloat = 1.7
        let thread = SCNCylinder(radius: 0.014, height: length)
        thread.heightSegmentCount = 32
        let cotton = SCNMaterial()
        cotton.lightingModel = .constant
        cotton.diffuse.contents = colour
        // Wavier towards its loose end.
        cotton.shaderModifiers = [.geometry: """
            float down = 0.5 - _geometry.position.y / \(length);
            _geometry.position.x += 0.09 * down * sin(down * 9.0);
            """]
        add(thread, cotton, at: SCNVector3(0, top - length / 2, 0), to: tail)
    }

    private static func addBasket(to tail: SCNNode) {
        let wicker = solid(NSColor(red: 0.62, green: 0.40, blue: 0.20, alpha: 1), roughness: 0.9)
        let rim = solid(NSColor(red: 0.36, green: 0.21, blue: 0.10, alpha: 1), roughness: 0.8)
        let rope = solid(NSColor(white: 0.55, alpha: 1), roughness: 0.9)
        add(SCNCone(topRadius: 0.2, bottomRadius: 0.16, height: 0.12), rim, at: SCNVector3(0, -1.32, 0), to: tail)
        add(SCNBox(width: 0.3, height: 0.22, length: 0.3, chamferRadius: 0.03), wicker, at: SCNVector3(0, -1.85, 0), to: tail)
        add(SCNBox(width: 0.34, height: 0.05, length: 0.34, chamferRadius: 0.02), rim, at: SCNVector3(0, -1.74, 0), to: tail)
        for x in [-0.14, 0.14] {
            for z in [-0.14, 0.14] {
                add(SCNCylinder(radius: 0.01, height: 0.38), rope, at: SCNVector3(x, -1.55, z), to: tail)
            }
        }
    }

    private static func add(_ geometry: SCNGeometry, _ material: SCNMaterial, at place: SCNVector3, to tail: SCNNode) {
        geometry.materials = [material]
        let node = SCNNode(geometry: geometry)
        node.position = place
        tail.addChildNode(node)
    }

    private static func solid(_ colour: NSColor, roughness: CGFloat) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.diffuse.contents = colour
        // The studio is dim.
        material.emission.contents = colour.blended(withFraction: 0.55, of: .black)
        material.roughness.contents = roughness
        return material
    }
}
