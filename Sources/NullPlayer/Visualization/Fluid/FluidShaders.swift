/// NullPlayer-Fluid's GLSL (the `fluid-vis` skill): an acrylic pour on Stam's stable fluids.
///
/// The flow is solved in the order of Pavel Dobryakov's WebGL-Fluid-Simulation (MIT) and GPU Gems
/// ch. 38, with two changes:
/// - pours are sources of paint in the divergence, so the projection spreads them outward;
/// - the tilt pushes in proportion to paint thickness, so thick paint flows downhill.
///
/// The paint texture is RGBA16F:
/// - `rg`: the palette colour as a unit vector at angle `2π·layer / count`. Advection blends
///   neighbouring vectors and then renormalises them, so colours never mix into mud and edges stay
///   crisp.
/// - `b`: cells, with the rim at 0.5.
/// - `a`: thickness.
///
/// Every pass draws `FractalShaders.vertex`'s full-screen triangle and finds its texel from
/// `gl_FragCoord`; `u_texel` is one over the size of the target being drawn.
enum FluidShaders {
    enum Pass: CaseIterable {
        case pour, curl, vorticity, divergence, scale, jacobi, gradient, advect, advectPaint, present

        var fragment: String {
            switch self {
            case .pour: return FluidShaders.header + FluidShaders.pour
            case .curl: return FluidShaders.header + FluidShaders.curl
            case .vorticity: return FluidShaders.header + FluidShaders.vorticity
            case .divergence: return FluidShaders.header + FluidShaders.divergence
            case .scale: return FluidShaders.header + FluidShaders.scale
            case .jacobi: return FluidShaders.header + FluidShaders.jacobi
            case .gradient: return FluidShaders.header + FluidShaders.gradient
            case .advect: return FluidShaders.header + FluidShaders.advect
            case .advectPaint: return FluidShaders.header + FluidShaders.advectPaint
            case .present: return FluidShaders.header + FluidShaders.present
            }
        }
    }

    private static let header = """
    #version 330 core
    out vec4 fragColor;
    uniform vec2 u_texel;
    const float TAU = 6.28318530718;
    vec2 uvHere() { return gl_FragCoord.xy * u_texel; }
    vec2 dx() { return vec2(u_texel.x, 0.0); }
    vec2 dy() { return vec2(0.0, u_texel.y); }

    """

    /// Where a stream lands: the disc takes the pour's colour, its cell pattern and full thickness.
    /// The cells are the open sites of a jittered grid (`u_cells.x` of them), each a round blob
    /// whose `b` crosses 0.5 at its rim.
    private static let pour = """
    uniform sampler2D u_paint;
    uniform float u_aspect;
    uniform int u_count;
    uniform vec4 u_pours[4];  // xy position, z radius, w colour angle
    uniform vec2 u_cells[4];  // x share of open cells, y seed
    float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
    float cellField(vec2 q, float amount, float seed) {
        vec2 g = floor(q), f = fract(q);
        float b = 0.0;
        for (int y = -1; y <= 1; y++) {
            for (int x = -1; x <= 1; x++) {
                vec2 id = g + vec2(x, y);
                if (hash(id + seed) > amount) continue;
                vec2 c = vec2(x, y) + vec2(hash(id + seed + 1.3), hash(id + seed + 7.1));
                float r = mix(0.15, 0.45, hash(id + seed + 3.7));
                b = max(b, clamp(0.5 + (r - length(f - c)) * 5.0, 0.0, 1.0));
            }
        }
        return b;
    }
    void main() {
        vec2 uv = uvHere();
        vec4 paint = textureLod(u_paint, uv, 0.0);
        for (int i = 0; i < u_count; i++) {
            vec2 p = uv - u_pours[i].xy;
            p.x *= u_aspect;
            float r = u_pours[i].z;
            float m = 1.0 - smoothstep(r * 0.6, r, length(p));
            if (m <= 0.0) continue;
            paint.rg = mix(paint.rg, vec2(cos(u_pours[i].w), sin(u_pours[i].w)), m);
            paint.b = mix(paint.b, cellField(uv * vec2(u_aspect, 1.0) * 40.0, u_cells[i].x, u_cells[i].y), m);
            paint.a = mix(paint.a, 1.0, m);
        }
        fragColor = paint;
    }
    """

    private static let curl = """
    uniform sampler2D u_velocity;
    void main() {
        vec2 uv = uvHere();
        float L = texture(u_velocity, uv - dx()).y;
        float R = texture(u_velocity, uv + dx()).y;
        float T = texture(u_velocity, uv + dy()).x;
        float B = texture(u_velocity, uv - dy()).x;
        fragColor = vec4(0.5 * (R - L - T + B), 0.0, 0.0, 1.0);
    }
    """

    /// A little vorticity confinement for organic wobble, and the tilt: thick paint flows downhill.
    private static let vorticity = """
    uniform sampler2D u_velocity;
    uniform sampler2D u_curl;
    uniform sampler2D u_paint;
    uniform float u_curlStrength;
    uniform vec2 u_tilt;
    uniform float u_dt;
    void main() {
        vec2 uv = uvHere();
        float L = texture(u_curl, uv - dx()).x;
        float R = texture(u_curl, uv + dx()).x;
        float T = texture(u_curl, uv + dy()).x;
        float B = texture(u_curl, uv - dy()).x;
        float C = texture(u_curl, uv).x;
        vec2 force = 0.5 * vec2(abs(T) - abs(B), abs(R) - abs(L));
        force /= length(force) + 0.0001;
        force *= u_curlStrength * C;
        force.y = -force.y;
        vec2 v = texture(u_velocity, uv).xy + force * u_dt;
        v += u_tilt * texture(u_paint, uv).a * u_dt;
        fragColor = vec4(clamp(v, -1000.0, 1000.0), 0.0, 1.0);
    }
    """

    /// Walls mirror the velocity. Each pour is a source the projection must flow out of, and
    /// `u_sink` (their mean) is taken back evenly, so the closed box stays solvable.
    private static let divergence = """
    uniform sampler2D u_velocity;
    uniform float u_aspect;
    uniform int u_count;
    uniform vec4 u_sources[4];  // xy position, z radius, w rate
    uniform float u_sink;
    void main() {
        vec2 uv = uvHere();
        float L = texture(u_velocity, uv - dx()).x;
        float R = texture(u_velocity, uv + dx()).x;
        float T = texture(u_velocity, uv + dy()).y;
        float B = texture(u_velocity, uv - dy()).y;
        vec2 C = texture(u_velocity, uv).xy;
        if (uv.x - u_texel.x < 0.0) L = -C.x;
        if (uv.x + u_texel.x > 1.0) R = -C.x;
        if (uv.y + u_texel.y > 1.0) T = -C.y;
        if (uv.y - u_texel.y < 0.0) B = -C.y;
        float div = 0.5 * (R - L + T - B) + u_sink;
        for (int i = 0; i < u_count; i++) {
            vec2 p = uv - u_sources[i].xy;
            p.x *= u_aspect;
            div -= u_sources[i].w * exp(-dot(p, p) / (u_sources[i].z * u_sources[i].z));
        }
        fragColor = vec4(div, 0.0, 0.0, 1.0);
    }
    """

    /// Last frame's pressure, faded: the Jacobi solve's warm start.
    private static let scale = """
    uniform sampler2D u_source;
    uniform float u_scale;
    void main() { fragColor = u_scale * texture(u_source, uvHere()); }
    """

    private static let jacobi = """
    uniform sampler2D u_pressure;
    uniform sampler2D u_divergence;
    void main() {
        vec2 uv = uvHere();
        float L = texture(u_pressure, uv - dx()).x;
        float R = texture(u_pressure, uv + dx()).x;
        float T = texture(u_pressure, uv + dy()).x;
        float B = texture(u_pressure, uv - dy()).x;
        fragColor = vec4((L + R + T + B - texture(u_divergence, uv).x) * 0.25, 0.0, 0.0, 1.0);
    }
    """

    /// Subtracts the pressure gradient. No 0.5, as in Pavel's.
    private static let gradient = """
    uniform sampler2D u_pressure;
    uniform sampler2D u_velocity;
    void main() {
        vec2 uv = uvHere();
        float L = texture(u_pressure, uv - dx()).x;
        float R = texture(u_pressure, uv + dx()).x;
        float T = texture(u_pressure, uv + dy()).x;
        float B = texture(u_pressure, uv - dy()).x;
        fragColor = vec4(texture(u_velocity, uv).xy - vec2(R - L, T - B), 0.0, 1.0);
    }
    """

    /// Semi-Lagrangian: fetch what the flow carried here, faded by `1 / (1 + k·dt)`. For the
    /// velocity, the fade is the paint's viscosity.
    private static let advect = """
    uniform sampler2D u_velocity;
    uniform sampler2D u_source;
    uniform vec2 u_simTexel;
    uniform float u_dt;
    uniform float u_dissipation;
    void main() {
        vec2 uv = uvHere();
        vec2 from = uv - u_dt * texture(u_velocity, uv).xy * u_simTexel;
        fragColor = textureLod(u_source, from, 0.0) / (1.0 + u_dissipation * u_dt);
    }
    """

    /// The paint carried by the flow. Its colour vector is renormalised (crisp edges, no mud) and
    /// its thickness levels out slowly.
    private static let advectPaint = """
    uniform sampler2D u_velocity;
    uniform sampler2D u_source;
    uniform vec2 u_simTexel;
    uniform float u_dt;
    uniform float u_level;
    void main() {
        vec2 uv = uvHere();
        vec2 from = uv - u_dt * texture(u_velocity, uv).xy * u_simTexel;
        vec4 p = textureLod(u_source, from, 0.0);
        p.rg /= max(length(p.rg), 0.0001);
        p.a /= 1.0 + u_level * u_dt;
        fragColor = p;
    }
    """

    /// Glossy plastic.
    /// - **Colour:** the palette colour, with the edges anti-aliased. Cells show the colour two
    ///   steps on, ringed by a white lace rim.
    /// - **Height:** thickness, each colour's own slight thickness, raised rims and sunken cells.
    ///   It lights a clear coat: diffuse, a sharp specular, a broad sheen, a Fresnel studio
    ///   reflection, and one soft window glint across the canvas.
    private static let present = """
    uniform sampler2D u_paint;
    uniform vec2 u_paintTexel;
    uniform vec3 u_palette[8];
    uniform int u_paletteCount;
    uniform float u_relief;
    vec3 pal(int i) { int n = u_paletteCount; return u_palette[((i % n) + n) % n]; }
    float bandX(vec4 s) { return fract(atan(s.g, s.r) / TAU + 1.0) * float(u_paletteCount); }
    vec3 bandColour(float x, float w) {
        float i = floor(x), f = x - i;
        return mix(pal(int(i)), pal(int(i) + 1), smoothstep(0.5 - w, 0.5 + w, f));
    }
    float height(vec4 s) {
        float lum = dot(bandColour(bandX(s), 0.05), vec3(0.3, 0.59, 0.11));
        float rim = smoothstep(0.35, 0.5, s.b) - smoothstep(0.5, 0.65, s.b);
        float cell = smoothstep(0.55, 0.75, s.b);
        return s.a * 0.12 + lum * 0.05 + rim * 0.06 - cell * 0.04;
    }
    void main() {
        vec2 uv = uvHere();
        vec4 s = textureLod(u_paint, uv, 0.0);
        float x = bandX(s);
        float w = clamp(fwidth(x), 0.02, 0.25);
        vec3 col = bandColour(x, w);

        float cw = max(fwidth(s.b), 0.02);
        float edge = smoothstep(0.5 - cw, 0.5 + cw, s.b);
        float inner = smoothstep(0.58 - cw, 0.58 + cw, s.b);
        col = mix(col, pal(int(floor(x + 0.5)) + 2), inner);
        col = mix(col, vec3(0.97, 0.96, 0.93), (edge - inner) * 0.9);

        float hL = height(textureLod(u_paint, uv - vec2(u_paintTexel.x, 0.0), 0.0));
        float hR = height(textureLod(u_paint, uv + vec2(u_paintTexel.x, 0.0), 0.0));
        float hB = height(textureLod(u_paint, uv - vec2(0.0, u_paintTexel.y), 0.0));
        float hT = height(textureLod(u_paint, uv + vec2(0.0, u_paintTexel.y), 0.0));
        vec3 n = normalize(vec3((hL - hR) * u_relief, (hB - hT) * u_relief, 1.0));

        vec3 light = normalize(vec3(-0.45, 0.55, 0.7));
        vec3 halfway = normalize(light + vec3(0.0, 0.0, 1.0));
        float nh = max(dot(n, halfway), 0.0);
        col *= 0.65 + 0.35 * clamp(dot(n, light) / light.z, 0.0, 1.5);
        float fresnel = 0.04 + 0.96 * pow(1.0 - n.z, 5.0);
        vec3 studio = mix(vec3(0.08), vec3(1.0), smoothstep(-0.6, 0.6, n.y - n.x * 0.5));
        col = mix(col, studio, clamp(fresnel * 3.0, 0.0, 0.6));
        col += vec3(1.0) * (pow(nh, 140.0) * 1.1 + pow(nh, 20.0) * 0.08);
        // A softbox's window, reflected in the clear coat across the whole canvas.
        float glint = smoothstep(0.12, 0.0, abs(dot(uv - vec2(0.3, 0.75), normalize(vec2(1.0, 1.0))) + (n.x + n.y) * 0.4));
        col += vec3(0.07) * glint;
        fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
    }
    """
}
