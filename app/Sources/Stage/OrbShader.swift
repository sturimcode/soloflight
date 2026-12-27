/// The orb, drawn for every pixel by the graphics chip. It is compiled when the app starts, because Xcode's Metal tools
/// are an extra download that people who build this shouldn't need.
///
/// A glass pebble with a drop of light inside. The color only comes in while the microphone is on. The drop is also the
/// pointer: it leaves the pebble, lands on what it presses and comes back.
enum OrbShader {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Orb {
        float2 size;      // of the canvas, in pixels
        float2 drop;      // where the drop is, in orb radii from the middle
        float radius;     // of the orb, in pixels
        float time;
        float turn;       // how far the colors have turned
        float level;      // how loud the voice is, 0 to 1
        float awake;      // 0 no color, 0.4 waiting, 1 hearing someone
        float home;       // 1 when the drop is inside, 0 while it is out
        float4 light, warm, rich, deep, gray;
    };

    struct Corner { float4 position [[position]]; float2 uv; };

    vertex Corner orbCorner(uint i [[vertex_id]]) {
        float2 p = float2((i << 1) & 2, i & 2);
        return { float4(p * 2 - 1, 0, 1), float2(p.x, 1 - p.y) };
    }

    static float2 around(float a) { return float2(cos(a), sin(a)); }
    static float blob(float2 p, float2 at, float tight) { float2 d = p - at; return exp(-dot(d, d) * tight); }

    // A drop with its tip up: a round body, straight sides and a small round tip.
    static float drop(float2 p, float body, float tip, float height) {
        p = float2(abs(p.x), -p.y);
        float b = (body - tip) / height, a = sqrt(1 - b * b), k = dot(p, float2(-b, a));
        if (k < 0) return length(p) - body;
        if (k > a * height) return length(p - float2(0, height)) - tip;
        return dot(p, float2(a, b)) - body;
    }

    // A river pebble that slowly turns. The voice moves it.
    static float outline(float a, constant Orb & o) {
        float t = o.time, calm = 0.026 + 0.012 * o.awake, loud = 0.070 * o.level;
        return 1 + calm * (sin(a * 3 + t * 0.55) + 0.7 * sin(a * 2 - t * 0.38 + 1.1))
                 + loud * (sin(a * 3 - t * 2.3 + 0.6) * 0.62 + sin(a * 2 + t * 1.7) * 0.5 + sin(a * 4 + t * 2.9 + 2.0) * 0.24);
    }

    // Soft fields of color drifting through each other.
    static float3 paint(float2 q, constant Orb & o) {
        float r = o.turn;
        float reach = 0.10 * o.level;
        float light = 1.15 * blob(q, (0.52 + reach) * around(r + 3.9), 1.9);
        float warm = 1.10 * blob(q, 0.44 * around(-r * 0.8 + 0.7), 1.7);
        float rich = 1.00 * blob(q, 0.60 * around(r * 0.7 + 1.9), 2.0);
        float deep = 0.80 * blob(q, (0.78 - reach) * around(-r * 0.5 + 5.6), 2.1);
        float sum = light + warm + rich + deep + 0.02;
        return (o.light.rgb * light + o.warm.rgb * warm + o.rich.rgb * rich + o.deep.rgb * deep) / sum;
    }

    fragment float4 orbColor(Corner in [[stage_in]], constant Orb & o [[buffer(0)]]) {
        float2 p = (in.uv - 0.5) * o.size / o.radius + 1e-4;  // Exactly in the middle there is no angle.
        float edge = outline(atan2(p.y, p.x), o);
        float2 flat = p / edge;
        float d = length(flat), pixel = 1.0 / o.radius;
        float inside = 1 - smoothstep(1 - pixel, 1 + pixel, d);
        float z = sqrt(saturate(1 - d * d));

        // Glass bends the color behind it, a little differently for red and blue.
        float2 lens = flat * (0.70 + 0.30 * (1 - z));
        float3 full = float3(paint(lens * 1.05, o).r, paint(lens, o).g, paint(lens * 0.95, o).b);
        float gray = dot(full, float3(0.30, 0.55, 0.15));
        float3 off = o.gray.rgb * mix(0.86, 1.10, smoothstep(0.25, 0.95, gray));
        // Waiting is a pale version of the same colors, and hearing someone fills them in.
        float3 pale = mix(off, full, 0.52) * 1.05;
        float3 c = mix(mix(off, pale, smoothstep(0.0, 0.4, o.awake)), full, smoothstep(0.4, 0.95, o.awake));
        c *= 1 + 0.08 * o.level;

        // Volume: light gathers low, the rim is a little deeper, the top is a little paler.
        c = mix(c, c * c * 0.92 + 0.02, 0.55 * smoothstep(0.55, 1.0, d) * saturate(0.55 - flat.y * 0.55));
        c = mix(c, float3(1), 0.30 * pow(1 - z, 1.6) * saturate(0.35 + flat.y * 0.75));
        c = mix(c, float3(1), 0.26 * blob(flat * float2(0.85, 1.35), float2(-0.20, -0.74), 5.0));

        // The drop, with its light on the glass around it and its shade beneath.
        float2 f = (p - o.drop) / max(o.home, 0.001) - float2(0, 0.140);
        f.x += (0.018 + 0.060 * o.level) * sin(o.time * 3.1 + f.y * 4.0) * saturate(-f.y * 2.2);
        float shape = drop(f, 0.222 + 0.02 * o.level, 0.046, 0.385 + 0.16 * o.level) * max(o.home, 0.001);
        float here = smoothstep(0.0, 0.25, o.home);
        c = mix(c, c * 0.80, 0.6 * here * exp(-max(0.0, drop(f - float2(0, 0.07), 0.225, 0.05, 0.38)) * 8.0));
        c = mix(c, float3(1), here * (0.08 + 0.30 * smoothstep(0.3, 1.0, o.awake) + 0.10 * o.level) * exp(-max(0.0, shape) * 6.0));
        float3 pearl = mix(float3(1), mix(o.light.rgb, float3(1), 0.42), smoothstep(-0.25, 0.24, f.y));
        c = mix(c, mix(float3(0.97), pearl, smoothstep(0.0, 0.5, o.awake)), here * (0.80 + 0.20 * smoothstep(0.0, 0.4, o.awake)) * (1 - smoothstep(-pixel, pixel, shape)));

        // One thin line of light where the glass ends.
        float line = smoothstep(1 - 3.4 * pixel, 1 - 1.4 * pixel, d);
        float lit = pow(saturate(0.5 - 0.5 * dot(normalize(flat + 1e-5), normalize(float2(0.55, 0.85)))), 1.3);
        c = mix(c, float3(1), line * (0.20 + 0.62 * lit + 0.25 * pow(1 - lit, 6.0)));

        // A soft shadow that carries the color.
        float2 s = p - float2(0, 0.17);
        float far = max(0.0, length(s) - 0.62);
        float shade = exp(-far * far * 5.2);
        float3 tint = mix(float3(0.10), mix(o.rich.rgb, o.deep.rgb, 0.4) * 0.72, smoothstep(0.0, 0.5, o.awake));
        float strong = (0.26 + 0.24 * o.awake + 0.18 * o.level) * shade * (1 - smoothstep(0.80, 1.0, length((in.uv - 0.5) * 2)));
        return mix(float4(tint * strong, strong), float4(c, 1), inside);
    }
    """
}
