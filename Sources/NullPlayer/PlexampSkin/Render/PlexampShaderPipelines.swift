import Metal

/// Every runtime's compiled pipelines, by device, library and source, and the compositor's own warp pipeline.
/// A skin warmed as it loads (`warm`) is ready for the window's runtime. Locked, as warming and a live
/// runtime's background compiles run off the main thread.
final class PlexampShaderPipelines: @unchecked Sendable {
    /// One request's answer: the pipeline, not yet (a background compile is on its way), or why it can't be built.
    enum Lookup {
        case ready(PlexampShaderRuntime.Compiled)
        case pending
        case failed(String)
    }

    private enum State {
        case compiling
        case ready(PlexampShaderRuntime.Compiled)
        case failed(String)
    }

    static let shared = PlexampShaderPipelines()
    private let lock = NSLock()
    private var states: [String: State] = [:]
    private var builtins: [String: MTLComputePipelineState] = [:]
    private var shapes: [String: MTLRenderPipelineState] = [:]
    /// How a shape's mesh is painted (`PlexampShapeMesh.Paint`): the fragment function's name.
    enum ShapeFragment: String, CaseIterable {
        case plane = "plexamp_shape_fragment", halo = "plexamp_halo_fragment", sheet = "plexamp_sheet_fragment", panel = "plexamp_panel_fragment", spill = "plexamp_spill_fragment", colour = "plexamp_colour_fragment"
    }

    /// The pipeline for a shader's source. `background` (a live runtime): a shader not yet built is built on a
    /// background queue and `pending` until then. Otherwise it is built now, and a shader still compiling aside
    /// is built here too, so a headless render never comes back empty.
    func lookup(source: String, library: String?, device: MTLDevice, background: Bool) -> Lookup {
        let key = "\(device.registryID)/" + (library ?? "") + "\u{1}" + source
        let claimed = lock.withLock { () -> Bool in
            guard states[key] == nil, background else { return false }
            states[key] = .compiling
            return true
        }
        if claimed {
            DispatchQueue.global(qos: .userInitiated).async { _ = self.build(key, source: source, library: library, device: device) }
            return .pending
        }
        switch lock.withLock({ states[key] }) {
        case .ready(let c)?: return .ready(c)
        case .failed(let message)?: return .failed(message)
        case .compiling? where background: return .pending
        case .compiling?, nil: return build(key, source: source, library: library, device: device)
        }
    }

    /// Every shader a skin declares and the warp pipeline, built on the caller's thread (a skin loading in the
    /// background), so the window finds them ready. Returns why each one that can't be built can't, for the log.
    func warm(_ skin: PlexampSkin, device: MTLDevice) -> [String] {
        let library = skin.json["library"] as? String
        _ = warpPipeline(device)
        return skin.package.shaders.sorted { $0.key < $1.key }.compactMap { name, source in
            guard case .failed(let why) = lookup(source: source, library: library, device: device, background: false) else { return nil }
            return "shader '\(name)' doesn't compile: \(why)"
        }
    }

    /// What a shape's meshes are drawn with (`PlexampShapeRenderer`): a plane's premultiplied picture over what is there.
    func shapePipeline(_ device: MTLDevice, samples: Int, _ fragment: ShapeFragment) -> MTLRenderPipelineState? {
        let key = "\(device.registryID)/" + fragment.rawValue
        if let made = lock.withLock({ shapes[key] }) { return made }
        let source = """
        #include <metal_stdlib>
        using namespace metal;
        struct Vertex { float4 place; float2 flat; float2 light; };
        struct Corner { float4 position [[position]]; float2 flat; float2 at; float across; float light; };
        // `sizes`: the window's, then the player's, in points.
        vertex Corner plexamp_shape_vertex(const device Vertex *vertices [[buffer(0)]], constant float4 &sizes [[buffer(1)]], uint i [[vertex_id]]) {
            float4 p = vertices[i].place;
            Corner out;
            out.position = float4(p.x * 2 / sizes.x - p.w, p.w - p.y * 2 / sizes.y, 0, p.w);
            out.flat = vertices[i].flat / sizes.zw;
            out.at = vertices[i].flat;
            out.across = vertices[i].flat.y;
            out.light = vertices[i].light.x;
            return out;
        }
        fragment float4 plexamp_shape_fragment(Corner in [[stage_in]], texture2d<float> plane [[texture(0)]]) {
            constexpr sampler s(filter::linear, address::clamp_to_edge);
            return plane.sample(s, in.flat);
        }
        // `value`: how far the blur goes past the plane, in planes, and 1 for a shadow.
        fragment float4 plexamp_halo_fragment(Corner in [[stage_in]], texture2d<float> backdrop [[texture(0)]],
                                              texture2d<float> blur [[texture(1)]], constant float4 &value [[buffer(0)]]) {
            constexpr sampler s(filter::linear, address::clamp_to_edge);
            float2 margin = value.xy;
            float near = blur.sample(s, (in.flat + margin) / (1 + 2 * margin)).a;
            if (value.z > 0) return float4(0, 0, 0, 0.4 * near);
            // Thin strokes leave little in the blur, so it rises fast, but from nothing: a hard edge makes a plate of it.
            // Under 0.03 there is none, as a faint shading over the whole player would get a veil, and any alpha takes clicks.
            float a = 0.8 * (1 - exp(-4 * near)) * smoothstep(0.03, 0.25, near);
            return float4(backdrop.sample(s, in.flat).rgb * a, a);
        }
        // `value`: the player's size and its corners' radius, in points. The backdrop's own colours light the rim.
        fragment float4 plexamp_sheet_fragment(Corner in [[stage_in]], texture2d<float> plane [[texture(0)]], constant float4 &value [[buffer(0)]]) {
            constexpr sampler s(filter::linear, address::clamp_to_edge);
            float2 half_size = value.xy / 2, q = abs(in.flat - 0.5) * value.xy - (half_size - value.z);
            float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - value.z;
            float a = smoothstep(0.8, -0.8, d);
            float3 c = plane.sample(s, in.flat).rgb;
            float rim = smoothstep(-15.0, -1.0, d) * (1 - 0.6 * in.flat.y);
            // Lit on a dark skin; on a light one, where more light is a white border, shaded.
            float bright = dot(c, float3(0.3, 0.6, 0.1));
            c = saturate(c + in.light + rim * ((0.13 + 0.5 * c) * (1 - bright) - 0.14 * bright));
            return float4(c * a, a);
        }
        // `value`: the panel's middle and half its size, in points; no size, no edge.
        fragment float4 plexamp_panel_fragment(Corner in [[stage_in]], texture2d<float> plane [[texture(0)]], constant float4 &value [[buffer(0)]],
                                               constant float &radius [[buffer(1)]]) {
            constexpr sampler s(filter::linear, address::clamp_to_edge);
            float3 c = plane.sample(s, in.flat).rgb;
            c = saturate(c * (1 + min(in.light, 0.0)) + max(in.light, 0.0) * (0.25 + 0.75 * c));
            if (value.z <= 0) return float4(c, 1);
            float2 q = abs(in.at - value.xy) - (value.zw - radius);
            float a = smoothstep(0.5, -0.5, length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius);
            return float4(c * a, a);
        }
        // `value`: the player's size and how far its backdrop goes past it, in points.
        fragment float4 plexamp_spill_fragment(Corner in [[stage_in]], texture2d<float> plane [[texture(0)]], constant float4 &value [[buffer(0)]]) {
            constexpr sampler s(filter::linear, address::clamp_to_edge);
            // It starts to go a little inside the player's edge, or that shows as a line.
            float inner = value.z * 0.35;
            float d = length(max(abs(in.at - value.xy / 2) - (value.xy / 2 - inner), 0.0)) / (value.z + inner);
            float a = 1 - smoothstep(0.0, 1.0, d);
            return float4(plane.sample(s, (in.at + value.z) / (value.xy + 2 * value.z)).rgb * a, a);
        }
        // `value`: a colour, and 1 for a glow.
        fragment float4 plexamp_colour_fragment(Corner in [[stage_in]], constant float4 &value [[buffer(0)]]) {
            float near = 1 - min(abs(in.across), 1.0), a = value.w > 0 ? 0.55 * near * near : 1;
            return float4(value.rgb * a, a);
        }
        """
        guard let library = try? device.makeLibrary(source: source, options: nil) else { return nil }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: "plexamp_shape_vertex")
        d.fragmentFunction = library.makeFunction(name: fragment.rawValue)
        d.rasterSampleCount = samples
        guard let color = d.colorAttachments[0] else { return nil }
        color.pixelFormat = .bgra8Unorm
        color.isBlendingEnabled = true
        (color.sourceRGBBlendFactor, color.sourceAlphaBlendFactor) = (.one, .one)
        (color.destinationRGBBlendFactor, color.destinationAlphaBlendFactor) = (.oneMinusSourceAlpha, .oneMinusSourceAlpha)
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: d) else { return nil }
        lock.withLock { shapes[key] = pipeline }
        return pipeline
    }

    /// The compositor's warp kernel: `out` samples `flat` through a 3x3 map from output pixels to its pixels.
    func warpPipeline(_ device: MTLDevice) -> MTLComputePipelineState? {
        let source = """
        #include <metal_stdlib>
        using namespace metal;
        kernel void plexamp_warp(texture2d<float, access::write> out [[texture(0)]], texture2d<float> flat [[texture(1)]],
                                 sampler s [[sampler(0)]], constant float3x3 &map [[buffer(0)]], uint2 gid [[thread_position_in_grid]]) {
            if (gid.x >= out.get_width() || gid.y >= out.get_height()) return;
            float3 q = map * float3(float2(gid) + 0.5, 1.0);
            if (q.z <= 0.0) { out.write(float4(0.0), gid); return; }
            out.write(flat.sample(s, q.xy / q.z / float2(flat.get_width(), flat.get_height())), gid);
        }
        """
        return builtin("\(device.registryID)/plexamp_warp") {
            guard let lib = try? device.makeLibrary(source: source, options: nil), let fn = lib.makeFunction(name: "plexamp_warp") else { return nil }
            return try? device.makeComputePipelineState(function: fn)
        }
    }

    /// Translates and compiles a shader, and records the result under its key.
    private func build(_ key: String, source: String, library: String?, device: MTLDevice) -> Lookup {
        do {
            let shader = try PlexampShaderTranslator.translate(source, library: library)
            let lib = try device.makeLibrary(source: shader.source, options: nil)
            guard let fn = lib.makeFunction(name: "plexamp_kernel") else { throw PlexampShaderError(message: "no kernel") }
            let c = PlexampShaderRuntime.Compiled(shader: shader, pipeline: try device.makeComputePipelineState(function: fn))
            lock.withLock { states[key] = .ready(c) }
            return .ready(c)
        } catch {
            let message = "\(error)"
            lock.withLock { states[key] = .failed(message) }
            return .failed(message)
        }
    }

    private func builtin(_ key: String, make: () -> MTLComputePipelineState?) -> MTLComputePipelineState? {
        if let hit = lock.withLock({ builtins[key] }) { return hit }
        guard let made = make() else { return nil }
        lock.withLock { builtins[key] = made }
        return made
    }
}
