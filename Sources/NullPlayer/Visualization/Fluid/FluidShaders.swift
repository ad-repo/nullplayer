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
/// Every pass draws `GLProgram.fullScreenVertex`'s full-screen triangle and finds its texel from
/// `gl_FragCoord`; `u_texel` is one over the size of the target being drawn.
enum FluidShaders {
    /// The raw value indexes `FluidEngine`'s program table, in this order.
    enum Pass: Int, CaseIterable {
        case pour, curl, vorticity, divergence, scale, jacobi, gradient, advect, advectPaint, plastic, mercury, aluminumMask, aluminum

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
            case .plastic: return FluidShaders.header + FluidShaders.surface + FluidShaders.plastic
            case .mercury: return FluidShaders.header + FluidShaders.surface + FluidShaders.mercury
            case .aluminumMask: return FluidShaders.header + FluidShaders.aluminumMask
            case .aluminum: return FluidShaders.header + FluidShaders.aluminum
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
    /// What both finishes share: the paint's colour (bands, cells and lace rims) and its height.
    private static let surface = """
    uniform sampler2D u_paint;
    uniform vec2 u_paintTexel;
    uniform vec3 u_palette[8];
    uniform int u_paletteCount;
    uniform float u_relief;
    uniform float u_bandRelief;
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
        return s.a * 0.12 + lum * 0.05 * u_bandRelief + rim * 0.06 - cell * 0.04;
    }
    /// The paint's colour here: its band, anti-aliased, with a cell's inside and its lace rim.
    vec3 paintColour(vec4 s, vec3 rimColour) {
        float x = bandX(s);
        vec3 col = bandColour(x, clamp(fwidth(x), 0.02, 0.25));
        float cw = max(fwidth(s.b), 0.02);
        float edge = smoothstep(0.5 - cw, 0.5 + cw, s.b);
        float inner = smoothstep(0.58 - cw, 0.58 + cw, s.b);
        col = mix(col, pal(int(floor(x + 0.5)) + 2), inner);
        return mix(col, rimColour, (edge - inner) * 0.9);
    }
    /// The surface normal, from the height `u_paintTexel` away on each side.
    vec3 surfaceNormal(vec2 uv) {
        float hL = height(textureLod(u_paint, uv - vec2(u_paintTexel.x, 0.0), 0.0));
        float hR = height(textureLod(u_paint, uv + vec2(u_paintTexel.x, 0.0), 0.0));
        float hB = height(textureLod(u_paint, uv - vec2(0.0, u_paintTexel.y), 0.0));
        float hT = height(textureLod(u_paint, uv + vec2(0.0, u_paintTexel.y), 0.0));
        return normalize(vec3((hL - hR) * u_relief, (hB - hT) * u_relief, 1.0));
    }

    """

    /// Glossy plastic: paint under a clear coat, lit by one light, with a studio reflection.
    private static let plastic = """
    void main() {
        vec2 uv = uvHere();
        vec3 col = paintColour(textureLod(u_paint, uv, 0.0), vec3(0.97, 0.96, 0.93));
        vec3 n = surfaceNormal(uv);

        vec3 light = normalize(vec3(-0.45, 0.55, 0.7));
        vec3 halfway = normalize(light + vec3(0.0, 0.0, 1.0));
        float nh = max(dot(n, halfway), 0.0);
        col *= 0.65 + 0.35 * clamp(dot(n, light) / light.z, 0.0, 1.5);
        float fresnel = 0.04 + 0.96 * pow(1.0 - n.z, 5.0);
        vec3 studio = mix(vec3(0.08), vec3(1.0), smoothstep(-0.6, 0.6, n.y - n.x * 0.5));
        col = mix(col, studio, clamp(fresnel * 3.0, 0.0, 0.6));
        col += vec3(1.0) * (pow(nh, 140.0) * 1.1 + pow(nh, 20.0) * 0.08);
        // A softbox's window, reflected in the clear coat across the whole canvas.
        float glint = 1.0 - smoothstep(0.0, 0.12, abs(dot(uv - vec2(0.3, 0.75), normalize(vec2(1.0, 1.0))) + (n.x + n.y) * 0.4));
        col += vec3(0.07) * glint;
        fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
    }
    """

    /// Mercury: the whole canvas is one pool of liquid silver whose relief is the paint; the palette
    /// plays no part. It reflects a procedural studio: dark floor, grey wall, bright ceiling, a
    /// window with mullions and a strip light. The reflected room shifts across the canvas, as it
    /// would for a camera close above a real pool, so flat mercury still shows a gradient. Both
    /// lights sit just outside the flat pool's view, so only the paint's slopes catch them.
    private static let mercury = """
    vec3 studio(vec2 d) {
        vec3 col = mix(vec3(0.02), vec3(0.42, 0.43, 0.45), smoothstep(-0.9, 0.2, d.y));
        col = mix(col, vec3(0.96, 0.97, 1.0), smoothstep(0.3, 1.0, d.y));
        vec2 w = d - vec2(-0.48, 0.3);
        float window = 1.0 - smoothstep(0.0, 0.03, max(abs(w.x) - 0.12, abs(w.y) - 0.22));
        float mullions = 1.0 - smoothstep(0.004, 0.012, min(abs(w.x), abs(w.y)));
        float strip = 1.0 - smoothstep(0.0, 0.03, max(abs(d.x - 0.5) - 0.04, abs(d.y + 0.05) - 0.5));
        return col + vec3(1.6) * window * (1.0 - mullions) + vec3(1.0) * strip;
    }
    void main() {
        vec2 uv = uvHere();
        vec3 n = surfaceNormal(uv);
        // Reflect the view (straight down at the pool) off the surface. The flat pool spans the
        // room from floor to ceiling, top to bottom: a mirror's contrast.
        vec2 d = 2.0 * n.z * n.xy + (uv - 0.5) * vec2(0.5, 1.3);
        // Mercury reflects about 78% head-on, more at grazing angles.
        vec3 f0 = vec3(0.78, 0.78, 0.79);
        vec3 f = f0 + (1.0 - f0) * pow(1.0 - max(n.z, 0.0), 5.0);
        vec3 col = studio(d) * f;
        vec3 halfway = normalize(normalize(vec3(-0.45, 0.55, 0.7)) + vec3(0.0, 0.0, 1.0));
        col += pow(max(dot(n, halfway), 0.0), 600.0) * 1.5;
        fragColor = vec4(col / (1.0 + col * 0.25) * 1.15, 1.0);
    }
    """

    /// Where the aluminum is, 0…1, into a mipmapped texture: the aluminum pass reads it sharp for the
    /// beads' outline and blurred (higher mip levels) for their rounded edges and soft shadows.
    ///
    /// Thick paint is metal. As its thickness levels away it breaks up into droplets (a thinning
    /// film of liquid metal dewets), which shrink and vanish: `droplets` peaks at jittered points, and
    /// the rising threshold leaves round islands around them. Cells are holes in it.
    private static let aluminumMask = """
    uniform sampler2D u_paint;
    uniform float u_aspect;
    float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
    float droplets(vec2 q) {
        vec2 g = floor(q), f = fract(q);
        float d = 1.0;
        for (int y = -1; y <= 1; y++) {
            for (int x = -1; x <= 1; x++) {
                vec2 id = g + vec2(x, y);
                vec2 c = vec2(x, y) + 0.2 + 0.6 * vec2(hash(id), hash(id + 5.3));
                d = min(d, length(f - c));
            }
        }
        return clamp(1.0 - d / 0.7, 0.0, 1.0);
    }
    void main() {
        vec2 uv = uvHere();
        vec4 s = textureLod(u_paint, uv, 0.0);
        float v = droplets(uv * vec2(u_aspect, 1.0) * 30.0) + 0.05 - (0.35 - s.a) / 0.25;
        v -= smoothstep(0.5, 0.6, s.b) * 2.0;
        fragColor = vec4(smoothstep(0.0, 0.08, v), 0.0, 0.0, 1.0);
    }
    """

    /// Aluminum: beads of liquid metal on a pale stone table; the palette plays no part.
    /// - **Shape.** Surface tension: flat tops and rounded edges, from the blurred mask.
    /// - **Look.** A near-perfect mirror (reflectance 0.78, Schlick Fresnel) of a studio. The flat
    ///   tops see a lit ceiling with a softbox, so they read silver; their slopes see the dark walls
    ///   and a window, then the bright table: silver top, dark ring, light rim. A dark ceiling made
    ///   the beads read as black ink.
    ///   A soft shadow falls down-right of each bead. The reflected ceiling shifts across the
    ///   canvas, as for a camera close above, so neighbouring beads show different parts of it.
    private static let aluminum = """
    uniform sampler2D u_mask;
    uniform vec2 u_paintTexel;
    uniform float u_relief;
    const vec3 TABLE = vec3(0.80, 0.79, 0.77);
    float mask(vec2 uv, float lod) { return textureLod(u_mask, uv, lod).r; }
    /// The mask at mip `lod`, B-spline filtered in four bilinear taps. Plain bilinear's slope jumps
    /// at every texel, and normals taken from it show as facets.
    float smoothMask(vec2 uv, int lod) {
        vec2 size = vec2(textureSize(u_mask, lod));
        vec2 p = uv * size - 0.5, f = fract(p);
        p -= f;
        vec4 nx = vec4(1.0, 2.0, 3.0, 4.0) - f.x, ny = vec4(1.0, 2.0, 3.0, 4.0) - f.y;
        nx = nx * nx * nx; ny = ny * ny * ny;
        vec4 wx = vec4(nx.x, nx.y - 4.0 * nx.x, nx.z - 4.0 * nx.y + 6.0 * nx.x, 0.0);
        wx.w = 6.0 - wx.x - wx.y - wx.z;
        vec4 wy = vec4(ny.x, ny.y - 4.0 * ny.x, ny.z - 4.0 * ny.y + 6.0 * ny.x, 0.0);
        wy.w = 6.0 - wy.x - wy.y - wy.z;
        vec4 c = p.xxyy + vec2(-0.5, 1.5).xyxy;
        vec4 sum = vec4(wx.xz + wx.yw, wy.xz + wy.yw);
        vec4 o = (c + vec4(wx.yw, wy.yw) / sum) / size.xxyy;
        float l = float(lod);
        float sx = sum.x / (sum.x + sum.y), sy = sum.z / (sum.z + sum.w);
        return mix(mix(mask(o.yw, l), mask(o.xw, l), sx), mix(mask(o.yz, l), mask(o.xz, l), sx), sy);
    }
    /// A dome: the mask blurred about a bead's width (the same share of the canvas at any size),
    /// steepened at the edge. So each bead shows a small, bent studio. A sharper edge term added to
    /// it made a flat skirt round each dome: a fried egg.
    float height(vec2 uv, int scale) { return sqrt(clamp(smoothMask(uv, 4 + scale), 0.0, 1.0)) * 1.4; }
    vec3 studio(vec3 r, vec2 uv) {
        if (r.z < 0.0) return TABLE;
        // The ceiling plane, dim with a glowing softbox; the walls and a window near the horizon.
        vec2 c = r.xy / max(r.z, 0.15) + (uv - 0.5) * vec2(1.2, 1.6);
        vec2 b = c - vec2(-0.25, 0.35);
        float edge = max(abs(b.x) - 0.22, abs(b.y) - 0.14);
        vec3 ceiling = mix(vec3(0.42, 0.43, 0.45), vec3(0.75), exp(-max(edge, 0.0) * 3.0))
                     + vec3(1.0) * (1.0 - smoothstep(0.0, 0.03, edge));
        float azimuth = atan(r.y, r.x);
        float window = (1.0 - smoothstep(0.25, 0.35, abs(azimuth - 2.4))) * smoothstep(0.05, 0.12, r.z) * (1.0 - smoothstep(0.4, 0.55, r.z));
        vec3 walls = mix(vec3(0.3, 0.31, 0.32), vec3(0.08, 0.085, 0.09), smoothstep(0.0, 0.4, r.z)) + vec3(1.4) * window;
        return mix(walls, ceiling, smoothstep(0.35, 0.7, r.z));
    }
    void main() {
        vec2 uv = uvHere();
        vec2 t = u_paintTexel;
        vec2 size = vec2(textureSize(u_mask, 0));
        int scale = int(round(log2(max(min(size.x, size.y) / 360.0, 1.0))));
        // The outline from a smoothed mask, as surface tension rounds it, matching the shape.
        float m = smoothMask(uv, 1 + scale);
        float w = max(fwidth(m), 1e-4);
        float metal = smoothstep(0.5 - w, 0.5 + w, m);
        // Where the bead curls under to meet the table, it reflects its own shadow: a dark line.
        float contact = 1.0 - smoothstep(0.0, 2.0 * w, abs(m - 0.52));

        // The table, darkened under each bead's soft shadow and where it meets the bead.
        float shadow = smoothMask(uv + vec2(-1.0, 1.0) * t * 1.5, 2);
        vec3 table = TABLE * (0.88 + 0.12 * uv.y) * (1.0 - 0.3 * shadow) * (1.0 - 0.3 * mask(uv, 0.5));

        float hL = height(uv - vec2(t.x, 0.0), scale), hR = height(uv + vec2(t.x, 0.0), scale);
        float hB = height(uv - vec2(0.0, t.y), scale), hT = height(uv + vec2(0.0, t.y), scale);
        vec3 n = normalize(vec3((hL - hR) * u_relief, (hB - hT) * u_relief, 1.0));
        vec3 r = vec3(2.0 * n.z * n.xy, 2.0 * n.z * n.z - 1.0);
        vec3 f0 = vec3(0.78, 0.78, 0.79);
        vec3 f = f0 + (1.0 - f0) * pow(1.0 - max(n.z, 0.0), 5.0);
        vec3 silver = studio(r, uv) * f;
        vec3 halfway = normalize(normalize(vec3(-0.5, 0.6, 0.65)) + vec3(0.0, 0.0, 1.0));
        silver += pow(max(dot(n, halfway), 0.0), 900.0) * 3.0;

        vec3 col = mix(table, silver * (1.0 - 0.35 * contact), metal);
        fragColor = vec4(col / (1.0 + col * 0.2) * 1.12, 1.0);
    }
    """
}
