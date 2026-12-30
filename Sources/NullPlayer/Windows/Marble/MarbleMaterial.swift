import AppKit
import SceneKit

enum MarbleStyle: String, CaseIterable {
    case glass, fullFace, catsEye, steel
    case latex, foil, hotAir

    var kind: MarbleKind {
        switch self {
        case .glass, .fullFace, .catsEye, .steel: .marble
        case .latex, .foil, .hotAir: .balloon
        }
    }

    var title: String {
        switch self {
        case .glass: "Glass"
        case .fullFace: "Full Face"
        case .catsEye: "Cat's-Eye"
        case .steel: "Steel"
        case .latex: "Latex"
        case .foil: "Foil"
        case .hotAir: "Hot Air"
        }
    }

    /// Whether the window's picture is cut to fill the marble; otherwise all of it shows, on a dim copy of itself.
    fileprivate var fillsWithPicture: Bool { self == .fullFace }

    /// Whether the picture stays turned to the viewer and only rolls, so that no seam or back ever shows.
    var facesViewer: Bool { self == .fullFace }

    /// The style's inside: sets `inner`, a premultiplied colour. `n` is the point on the unit sphere
    /// and `r` the refracted view ray, both in the marble's own space, so what they find turns with it.
    fileprivate var inside: String {
        switch self {
        // The picture on a lens-shaped core, with the desktop showing through the glass around it.
        case .glass: """
            inner = marbleCore(art, n, r, 0.86);
            inner += float4(0.55, 0.75, 0.85, 1.0) * 0.13 * (1.0 - inner.a);
            """
        // The picture over all of the side that faces the viewer (`facesViewer`), swelling a little in the middle.
        case .fullFace: """
            inner = float4(marbleArt(art, n.xy / sqrt(1.0 + max(n.z, 0.0))), 1.0);
            """
        // The picture on two crossed vanes twisted through the glass.
        case .catsEye: """
            for (int i = 0; i < 48 && inner.a < 0.97; i++) {
                float3 q = n + r * (float(i) + 0.5) / 48.0 * marbleChord(n, r);
                float turn = q.y * 1.5;
                float c = cos(turn), s = sin(turn);
                float2 v = float2(c * q.x + s * q.z, c * q.z - s * q.x);
                float reach = 0.82 * sqrt(max(0.0, 1.0 - q.y * q.y));
                float vane = smoothstep(0.075, 0.02, abs(v.y)) * step(abs(v.x), reach)
                           + smoothstep(0.075, 0.02, abs(v.x)) * step(abs(v.y), reach);
                float along = abs(v.y) < abs(v.x) ? v.x : v.y;
                float a = min(vane, 1.0) * 0.55;
                float3 colour = marbleArt(art, float2(along, q.y)) * 1.25;
                inner += float4(colour * a, a) * (1.0 - inner.a);
            }
            inner += float4(0.6, 0.85, 0.7, 1.0) * 0.16 * (1.0 - inner.a);
            """
        // The picture engraved in the metal: the reflections are most of it.
        case .steel: """
            float3 etched = marbleArt(art, float2(n.z < 0.0 ? -n.x : n.x, n.y) * 0.95);
            inner = float4(etched * 0.34, 1.0);
            // Metal reflects the room more than glass does.
            _output.color.rgb *= 1.7;
            """
        // The picture printed on coloured rubber, which lets a little of the desktop through.
        case .latex: Self.print + """
            // The dim studio alone leaves the rubber muddy: it glows a little, as a balloon with light through it does.
            _output.color.rgb = (_output.color.rgb + _surface.diffuse.rgb * (0.3 + 0.35 * max(n.z, 0.0))) * (1.0 - 0.8 * print.a);
            inner = float4(print.rgb * 0.9, 0.93);
            """
        // Printed on the metal, which shines through it. Metal reflects the room more than rubber does.
        case .foil: Self.print + """
            _output.color.rgb = (_output.color.rgb * 1.9 + _surface.diffuse.rgb * 0.12) * (1.0 - 0.65 * print.a);
            inner = float4(print.rgb * 0.85, 1.0);
            """
        // A banner on the cloth, which the sun is on.
        case .hotAir: Self.print + """
            _output.color.rgb = (_output.color.rgb + _surface.diffuse.rgb * (0.25 + 0.4 * max(n.z, 0.0))) * (1.0 - print.a);
            inner = float4(print.rgb * 0.95, 1.0);
            """
        }
    }

    /// The window's picture as `print`, on the side of a balloon that faces the viewer; clear around it.
    private static let print = """
        constexpr sampler s(filter::linear, mip_filter::linear, address::clamp_to_edge);
        float3 b = normalize(in.ball);
        float2 p = b.xy / sqrt(1.0 + max(b.z, 0.0)) * 1.15;
        float4 print = b.z < 0.0 ? float4(0.0) : art.sample(s, float2(0.5 + p.x * 0.5, 0.5 - p.y * 0.5), level(0.7));
        print *= step(max(abs(p.x), abs(p.y)), 1.0);

        """
}

/// A marble's surface: SceneKit's physically based reflections, over an inside the shader looks up
/// through the refracted view ray.
enum MarbleMaterial {
    /// The property the shader samples as `art`; its owner swaps its `contents` for a new picture.
    static func picture(_ art: CGImage) -> SCNMaterialProperty {
        let property = SCNMaterialProperty(contents: art)
        property.mipFilter = .linear
        property.maxAnisotropy = 8
        return property
    }

    static func make(_ style: MarbleStyle, art picture: SCNMaterialProperty, index: Int = 0) -> SCNMaterial {
        if style.kind == .balloon { return makeBalloon(style, art: picture, index: index) }
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        let isSteel = style == .steel
        material.diffuse.contents = isSteel ? NSColor(white: 0.95, alpha: 1) : NSColor.black
        material.metalness.contents = isSteel ? 1.0 : 0.0
        material.roughness.contents = isSteel ? 0.16 : 0.04
        material.shaderModifiers = [.fragment: shader(style)]
        // SceneKit binds the shader's `#pragma arguments` by this key.
        material.setValue(picture, forKey: "art")
        return material
    }

    static func shader(_ style: MarbleStyle) -> String {
        """
        #pragma transparent
        #pragma arguments
        texture2d<float> art;
        #pragma declaration
        // `p` runs -1...1 across the marble. A set mip level: a derivative across an inside edge draws a seam.
        static float3 marbleArt(texture2d<float> art, float2 p) {
            constexpr sampler s(filter::linear, mip_filter::linear, address::clamp_to_edge);
            return art.sample(s, float2(0.5 + p.x * 0.5, 0.5 - p.y * 0.5), level(0.7)).rgb;
        }
        // How far a ray `r` from `n` on the unit sphere runs inside it.
        static float marbleChord(float3 n, float3 r) { return max(0.0, -2.0 * dot(n, r)); }
        // The picture on a flattened ball of `size` in the middle, readable from behind too.
        static float4 marbleCore(texture2d<float> art, float3 n, float3 r, float size) {
            float3 radii = float3(size, size, size * 0.6);
            float3 o = n / radii, d = r / radii;
            float a = dot(d, d), b = dot(o, d), c = dot(o, o) - 1.0;
            float h = b * b - a * c;
            if (h <= 0.0) return float4(0.0);
            float3 q = n + r * ((-b - sqrt(h)) / a);
            float3 face = normalize(q / (radii * radii));
            float light = 0.62 + 0.5 * max(0.0, dot(face, -r));
            float edge = smoothstep(0.0, 0.05, h / a);
            float2 p = float2(q.z < 0.0 ? -q.x : q.x, q.y) / size;
            return float4(marbleArt(art, p) * light, 1.0) * edge;
        }
        #pragma body
        float3 n = normalize((scn_node.inverseModelViewTransform * float4(normalize(_surface.normal), 0.0)).xyz);
        float3 view = normalize((scn_node.inverseModelViewTransform * float4(normalize(_surface.view), 0.0)).xyz);
        float3 r = refract(-view, n, 1.0 / 1.45);
        float4 inner = float4(0.0);
        \(style.inside)
        float facing = saturate(dot(n, view));
        float rim = pow(1.0 - facing, 3.0);
        float3 reflected = _output.color.rgb;
        float shine = saturate(max(reflected.r, max(reflected.g, reflected.b)));
        // The glass darkens towards its rim, as a thick edge does.
        inner.rgb *= 1.0 - 0.55 * rim;
        float cover = saturate(inner.a + rim * 0.55 * (1.0 - inner.a));
        _output.color = float4(min(inner.rgb + reflected, 1.0), saturate(max(cover, shine)));
        """
    }

    /// The picture as the shader wants it for `style`: a square.
    static func squareArt(_ picture: CGImage, for style: MarbleStyle) -> CGImage {
        let side = 512
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return picture }
        let whole = CGRect(x: 0, y: 0, width: side, height: side)
        // Up to 30 a second for each marble: `.high` took most of the feed's queue, and looks the same on a ball.
        context.interpolationQuality = .medium
        func draw(scale: CGFloat) {
            let size = CGSize(width: CGFloat(picture.width) * scale, height: CGFloat(picture.height) * scale)
            context.draw(picture, in: CGRect(x: whole.midX - size.width / 2, y: whole.midY - size.height / 2,
                                             width: size.width, height: size.height))
        }
        let across = CGFloat(side) / CGFloat(max(picture.width, 1)), up = CGFloat(side) / CGFloat(max(picture.height, 1))
        // A print has nothing around it: the balloon's colour shows there.
        if style.kind == .balloon {
            draw(scale: min(across, up) * 0.94)
            return context.makeImage() ?? picture
        }
        context.setFillColor(CGColor(gray: 0.12, alpha: 1))
        context.fill(whole)
        draw(scale: max(across, up))
        if style.fillsWithPicture { return context.makeImage() ?? picture }
        context.setFillColor(CGColor(gray: 0, alpha: 0.45))
        context.fill(whole)
        // A little inside the square, whose corners the round marble cuts off.
        draw(scale: min(across, up) * 0.94)
        return context.makeImage() ?? picture
    }

    /// The room the marbles reflect, all the way round: a dim studio with a soft box above, two strip
    /// lights and a warm floor.
    static let studio: CGImage? = {
        let width = 1024, height = 512
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let colours = [CGColor(red: 0.16, green: 0.13, blue: 0.11, alpha: 1), CGColor(red: 0.10, green: 0.11, blue: 0.13, alpha: 1),
                       CGColor(red: 0.34, green: 0.40, blue: 0.48, alpha: 1)]
        if let gradient = CGGradient(colorsSpace: space, colors: colours as CFArray, locations: [0, 0.5, 1]) {
            context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: height), options: [])
        }
        func light(_ rect: CGRect, _ level: CGFloat) {
            context.setShadow(offset: .zero, blur: 24, color: CGColor(gray: 1, alpha: level * 0.6))
            context.setFillColor(CGColor(gray: 1, alpha: level))
            context.addPath(CGPath(roundedRect: rect, cornerWidth: 14, cornerHeight: 14, transform: nil))
            context.fillPath()
        }
        // The same lights in front (the middle) and behind (the ends), whichever way SceneKit starts.
        for middle in [0, 512, 1024] as [CGFloat] {
            light(CGRect(x: middle - 150, y: 385, width: 150, height: 70), 1)
            light(CGRect(x: middle + 130, y: 200, width: 26, height: 170), 0.55)
            light(CGRect(x: middle - 236, y: 170, width: 18, height: 120), 0.3)
        }
        return context.makeImage()
    }()

    /// The soft dark patch under a marble.
    static let contactShadow: CGImage? = {
        let side = 128
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                        colors: [CGColor(gray: 0, alpha: 0.75), CGColor(gray: 0, alpha: 0.28), CGColor(gray: 0, alpha: 0)] as CFArray,
                                        locations: [0, 0.5, 1]) else { return nil }
        let middle = CGPoint(x: side / 2, y: side / 2)
        context.drawRadialGradient(gradient, startCenter: middle, startRadius: 0, endCenter: middle,
                                   endRadius: CGFloat(side / 2), options: [])
        return context.makeImage()
    }()
}
