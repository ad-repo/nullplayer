import Foundation

/// A skin shader (Skia runtime-effect SkSL, `half4 main(float2 p)`) translated to a Metal compute
/// kernel over the node (`plexamp-skin-guide/reference/format.md` § *Decoded*). `p` is the pixel's
/// centre in the node's points, y down; the result is premultiplied.
struct PlexampTranslatedShader {
    struct Uniform {
        var name: String
        var type: String
        /// Elements, for an array uniform.
        var count: Int?
        var offset: Int
    }

    var source: String
    var uniforms: [Uniform]
    /// `uniform shader` names, in texture order (texture 1 onwards; 0 is the output).
    var textures: [String]
    var bufferSize: Int

    /// The uniforms a skin sets: all but the ones the translation adds, which are named with a leading underscore
    /// (a texture's mapping, size and array flag, and `_scale`), so a skin's own `pic_arr` beside a texture `pic` is its own.
    var skinUniforms: [Uniform] {
        uniforms.filter { !$0.name.hasPrefix("_") }
    }
}

struct PlexampShaderError: Error, Equatable, CustomStringConvertible {
    var message: String
    var description: String { message }

    /// A live runtime's shader still compiling in the background (`PlexampShaderRuntime.compile`).
    static let pending = PlexampShaderError(message: "compiling")
}

enum PlexampShaderTranslator {
    /// Translates `source`, the skin's `library` first, into Metal.
    static func translate(_ source: String, library: String? = nil) throws -> PlexampTranslatedShader {
        var items: [PlexampTopLevel] = []
        if let library, !library.isEmpty { items += try PlexampParser.program(library) }
        items += try PlexampParser.program(source)
        var emitter = Emitter()
        return try emitter.emit(items)
    }

    /// Metal's size and alignment for a uniform's type in the constant address space.
    static func layout(_ type: String) -> (size: Int, align: Int) {
        switch normalize(type) {
        case "float", "int", "bool": return (4, 4)
        case "float2", "int2": return (8, 8)
        case "float3", "int3", "float4", "int4": return (16, 16)
        case "float2x2": return (16, 8)
        case "float3x3": return (48, 16)
        case "float4x4": return (64, 16)
        default: return (4, 4)
        }
    }

    static func normalize(_ type: String) -> String {
        type.hasPrefix("half") ? "float" + type.dropFirst(4) : type
    }

    private struct Emitter {
        var out = ""
        var uniforms: [PlexampTranslatedShader.Uniform] = []
        var textures: [String] = []
        var uniformNames: Set<String> = []
        var functionNames: Set<String> = []
        var offset = 0
        /// SkSL's non-constant globals, which Metal can't hold at program scope: one struct per thread.
        var mutableGlobals: Set<String> = []
        /// Locals and parameters in scope, which shadow a uniform of the same name.
        var locals: [Set<String>] = []

        mutating func emit(_ items: [PlexampTopLevel]) throws -> PlexampTranslatedShader {
            for item in items {
                guard case .declaration(let d) = item, d.qualifiers.contains("uniform") else { continue }
                for v in d.variables {
                    if d.type == "shader" {
                        textures.append(v.name)
                        continue
                    }
                    let count = try v.arraySize.map { try constant($0) }
                    let (size, align) = PlexampShaderTranslator.layout(d.type)
                    let stride = count == nil ? size : max(size, align)
                    offset = (offset + align - 1) / align * align
                    uniforms.append(.init(name: v.name, type: PlexampShaderTranslator.normalize(d.type), count: count, offset: offset))
                    uniformNames.insert(v.name)
                    offset += stride * (count ?? 1)
                }
            }
            // Per texture: its transform from the node's points (scale xy, offset zw) and size in pixels.
            for t in textures {
                for (suffix, type) in [("_xf", "float4"), ("_size", "float2"), ("_arr", "float")] {
                    let (size, align) = PlexampShaderTranslator.layout(type)
                    offset = (offset + align - 1) / align * align
                    uniforms.append(.init(name: "_" + t + suffix, type: type, count: nil, offset: offset))
                    offset += size
                }
            }
            for builtin in [("_scale", "float")] {
                let (size, align) = PlexampShaderTranslator.layout(builtin.1)
                offset = (offset + align - 1) / align * align
                uniforms.append(.init(name: builtin.0, type: builtin.1, count: nil, offset: offset))
                offset += size
            }
            let bufferSize = max(16, (offset + 15) / 16 * 16)

            out += """
            #include <metal_stdlib>
            using namespace metal;
            struct _U {\n
            """
            for u in uniforms.sorted(by: { $0.offset < $1.offset }) {
                out += "  \(u.type) \(Self.safe(u.name))\(u.count.map { "[\($0)]" } ?? "");\n"
            }
            out += "};\n"
            out += Self.helpers
            out += "struct _G {\n"
            var globalInits: [String] = []
            for item in items {
                guard case .declaration(let d) = item, !d.qualifiers.contains("uniform"), !d.qualifiers.contains("const") else { continue }
                for v in d.variables {
                    mutableGlobals.insert(v.name)
                    out += "  \(Self.type(d.type)) \(Self.safe(v.name))\(try v.arraySize.map { "[\(try expression($0))]" } ?? "");\n"
                    if let e = v.initial { globalInits.append("_g.\(Self.safe(v.name)) = \(try expression(e));") }
                }
            }
            out += "  int _unused;\n};\n"
            let textureParams = textures.map { "texture2d<float> \(Self.safe($0))" }
            let textureArgs = textures.map { Self.safe($0) }
            out += "#define _CTX constant _U& _u, thread _G& _g, sampler _smp" + textureParams.map { ", " + $0 }.joined() + "\n"
            out += "#define _ARGS _u, _g, _smp" + textureArgs.map { ", " + $0 }.joined() + "\n"
            for t in textures {
                let s = Self.safe(t)
                out += "inline float4 _eval_\(s)(_CTX, float2 p) { if (_u._\(t)_arr != 0.0) return \(s).read(uint2(clamp(p, float2(0.0), float2(\(s).get_width() - 1, \(s).get_height() - 1)))); float2 uv = (p * _u._\(t)_xf.xy + _u._\(t)_xf.zw) / max(_u._\(t)_size, float2(1.0)); return \(s).sample(_smp, uv); }\n"
            }
            var hasMain = false
            for item in items {
                switch item {
                case .declaration(let d) where d.qualifiers.contains("const"):
                    for v in d.variables {
                        out += "constant \(Self.type(d.type)) \(Self.safe(v.name))"
                        if let size = v.arraySize { out += "[\(try expression(size))]" }
                        if let e = v.initial { out += " = \(try expression(e))" }
                        out += ";\n"
                    }
                case .function(let f):
                    guard !f.body.isEmpty else { continue }
                    if f.name == "main" { hasMain = true }
                    functionNames.insert(f.name)
                    locals = [Set(f.parameters.map(\.name))]
                    let name = f.name == "main" ? "_skmain" : Self.safe(f.name)
                    let params = f.parameters.map { p -> String in
                        let t = Self.type(p.type)
                        let ref = p.qualifier == "out" || p.qualifier == "inout" ? "thread \(t)&" : t
                        return "\(ref) \(Self.safe(p.name))\(p.arraySize == nil ? "" : "[\((try? expression(p.arraySize!)) ?? "1")]")"
                    }
                    out += "\(Self.type(f.returnType)) \(name)(_CTX\(params.map { ", " + $0 }.joined())) {\n"
                    for s in f.body { out += try statement(s, indent: "  ") }
                    out += "}\n"
                default:
                    break
                }
            }
            guard hasMain else { throw PlexampShaderError(message: "the shader has no main") }
            out += """
            kernel void plexamp_kernel(texture2d<float, access::write> _out [[texture(0)]],
                                       constant _U& _u [[buffer(0)]], sampler _smp [[sampler(0)]]
            """
            for (i, t) in textureParams.enumerated() { out += ",\n    \(t) [[texture(\(i + 1))]]" }
            out += """
            ,
                uint2 _gid [[thread_position_in_grid]]) {
              if (_gid.x >= _out.get_width() || _gid.y >= _out.get_height()) return;
              float2 p = (float2(_gid) + 0.5) / _u._scale;
              _G _g = {};
            \(globalInits.map { "  " + $0 }.joined(separator: "\n"))
              float4 c = float4(_skmain(_ARGS, p));
              _out.write(clamp(c, 0.0, 1.0), _gid);
            }\n
            """
            return PlexampTranslatedShader(source: out, uniforms: uniforms, textures: textures, bufferSize: bufferSize)
        }

        private func constant(_ e: PlexampExpr) throws -> Int {
            if case .number(let v, _, _) = e, (1...4_096).contains(v) { return Int(v) }
            throw PlexampShaderError(message: "an array uniform's size is a number, 1 to 4096")
        }

        // MARK: - Statements

        private mutating func statement(_ s: PlexampStatement, indent: String) throws -> String {
            guard PlexampLimits.stackHasRoom() else { throw PlexampShaderError(message: "nested too deeply") }
            switch s {
            case .block(let list):
                locals.append([])
                defer { locals.removeLast() }
                var r = indent + "{\n"
                for x in list { r += try statement(x, indent: indent + "  ") }
                return r + indent + "}\n"
            case .declaration(let d):
                var r = ""
                for v in d.variables {
                    locals[locals.count - 1].insert(v.name)
                    let q = d.qualifiers.contains("const") ? "const " : ""
                    r += indent + q + Self.type(d.type) + " " + Self.safe(v.name)
                    if let size = v.arraySize { r += "[\(try expression(size))]" }
                    if let e = v.initial { r += " = " + (try expression(e)) }
                    r += ";\n"
                }
                return r
            case .expression(let e):
                return indent + (try expression(e)) + ";\n"
            case .branch(let c, let a, let b):
                var r = indent + "if (\(try expression(c)))\n" + (try statement(a, indent: indent + "  "))
                if let b { r += indent + "else\n" + (try statement(b, indent: indent + "  ")) }
                return r
            case .loop(let i, let c, let st, let body, _):
                locals.append([])
                defer { locals.removeLast() }
                var head = ""
                if let i {
                    head = try statement(i, indent: "").trimmingCharacters(in: .whitespacesAndNewlines)
                    if head.hasSuffix(";") { head.removeLast() }
                }
                let cond = try c.map { try expression($0) } ?? ""
                let step = try st.map { try expression($0) } ?? ""
                return indent + "for (\(head); \(cond); \(step))\n" + (try statement(body, indent: indent + "  "))
            case .breakLoop: return indent + "break;\n"
            case .continueLoop: return indent + "continue;\n"
            case .result(let e): return indent + "return" + (try e.map { " " + (try expression($0)) } ?? "") + ";\n"
            }
        }

        // MARK: - Expressions

        private func isLocal(_ name: String) -> Bool { locals.contains { $0.contains(name) } }

        private mutating func expression(_ e: PlexampExpr) throws -> String {
            guard PlexampLimits.stackHasRoom() else { throw PlexampShaderError(message: "nested too deeply") }
            switch e {
            case .number(_, let isInt, let text):
                return isInt ? text : (text.contains(".") || text.lowercased().contains("e") ? text : text + ".0")
            case .bool(let b): return b ? "true" : "false"
            case .color(let c):
                let v = PlexampColor.channels(c)
                return "float4(\(v.x), \(v.y), \(v.z), \(v.w))"
            case .string:
                throw PlexampShaderError(message: "a shader can't hold words")
            case .name(let n, _):
                if !isLocal(n), uniformNames.contains(n) { return "_u." + Self.safe(n) }
                if !isLocal(n), mutableGlobals.contains(n) { return "_g." + Self.safe(n) }
                return Self.safe(n)
            case .member(let base, let field, _):
                return "(\(try expression(base))).\(field)"
            case .index(let base, let i, _):
                return "\(try expression(base))[\(try expression(i))]"
            case .call(let callee, let args, _):
                let a = try args.map { try expression($0) }
                if case .member(.name(let texture, _), "eval", _) = callee, textures.contains(texture) {
                    return "_eval_\(Self.safe(texture))(_ARGS, \(a.first ?? "float2(0.0)"))"
                }
                guard case .name(let name, _) = callee else { throw PlexampShaderError(message: "this can't be called in a shader") }
                if functionNames.contains(name) { return "\(Self.safe(name))(_ARGS\(a.map { ", " + $0 }.joined()))" }
                switch name {
                case "mod": return "_mod(\(a.joined(separator: ", ")))"
                case "atan": return a.count == 2 ? "atan2(\(a[0]), \(a[1]))" : "atan(\(a[0]))"
                case "inversesqrt": return "rsqrt(\(a.joined(separator: ", ")))"
                case "lessThan", "lessThanEqual", "greaterThan", "greaterThanEqual", "equal", "notEqual":
                    let op = ["lessThan": "<", "lessThanEqual": "<=", "greaterThan": ">", "greaterThanEqual": ">=",
                              "equal": "==", "notEqual": "!="][name]!
                    return "(\(a[0]) \(op) \(a.count > 1 ? a[1] : a[0]))"
                case "min", "max" where a.count > 2:
                    return a.dropFirst().reduce(a[0]) { "\(name)(\($0), \($1))" }
                default: return "\(Self.type(name))(\(a.joined(separator: ", ")))"
                }
            case .unary(let op, let a, _): return "(\(op)\(try expression(a)))"
            case .binary(let op, let a, let b, _): return "(\(try expression(a)) \(op) \(try expression(b)))"
            case .ternary(let c, let a, let b): return "(\(try expression(c)) ? \(try expression(a)) : \(try expression(b)))"
            case .assign(let op, let a, let b, _): return "\(try expression(a)) \(op) \(try expression(b))"
            case .step(let op, let a, let prefix, _): return prefix ? "\(op)\(try expression(a))" : "\(try expression(a))\(op)"
            }
        }

        static func type(_ t: String) -> String { PlexampShaderTranslator.normalize(t) }

        private static let reserved: Set<String> = [
            "kernel", "vertex", "fragment", "device", "constant", "thread", "threadgroup", "sampler", "texture", "access",
            "metal", "uint", "uint2", "uint3", "uint4", "short", "ushort", "char", "uchar", "long", "ulong", "size_t",
            "auto", "class", "template", "typename", "namespace", "using", "new", "delete", "this", "public", "private",
            "protected", "virtual", "operator", "union", "enum", "struct", "static", "extern", "register", "volatile",
            "default", "case", "switch", "goto", "signed", "unsigned", "double", "sizeof", "typedef", "friend", "explicit",
            "mutable", "export", "inline", "complex", "imaginary", "ray", "visible", "stitchable", "object", "mesh",
            // Types in `metal::`, which `using namespace metal` brings in and a variable of the name then clashes with.
            "level", "bias", "gradient2d", "gradient3d", "gradientcube", "min_lod_clamp", "filter", "coord", "address",
            "mip_filter", "mag_filter", "min_filter", "compare_func", "array", "vec", "matrix", "packed_float2",
            "packed_float3", "packed_float4", "atomic", "depth2d", "aligned", "reference",
        ]

        static func safe(_ name: String) -> String { reserved.contains(name) ? "sk_" + name : name }

        static let helpers = """
        inline float _mod(float x, float y) { return x - y * floor(x / y); }
        inline float2 _mod(float2 x, float y) { return x - y * floor(x / y); }
        inline float3 _mod(float3 x, float y) { return x - y * floor(x / y); }
        inline float4 _mod(float4 x, float y) { return x - y * floor(x / y); }
        inline float2 _mod(float2 x, float2 y) { return x - y * floor(x / y); }
        inline float3 _mod(float3 x, float3 y) { return x - y * floor(x / y); }
        inline float4 _mod(float4 x, float4 y) { return x - y * floor(x / y); }

        """
    }
}
