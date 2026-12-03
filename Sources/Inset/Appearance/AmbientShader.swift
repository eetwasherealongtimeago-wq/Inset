/// Metal source for the ambient background. Compiled at runtime (so the app
/// builds with only the Command Line Tools). It mirrors `AmbientRasterizer`
/// in InsetCore line by line; keep the two in sync.
enum AmbientShader {
    /// Float offsets into the uniform buffer.
    enum U {
        static let resolution = 0, time = 2, blobCount = 3, base = 4, tint = 8
        static let glassOpacity = 12, matte = 13, blurSpan = 14, frost = 15, saturation = 16, brightness = 17
        static let vibrancy = 18, lighting = 19, grain = 20, reflection = 21, alpha = 22, gradientLighting = 23
        static let avg = 24, overallOpacity = 28, softness = 29, blend = 30, curve = 31
        static let irregularity = 32, deformation = 33, shape = 34, intensity = 35
        static let stopCount = 36, fadeStart = 37, fadeEnd = 38, enabled = 39
        static let stops = 40
        static let blobs = 56
        static let blobStride = 12
        static let liquid = 152, liquidSmoothness = 153, transparentBase = 154
        static let count = 155
    }

    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct VOut { float4 position [[position]]; };

    vertex VOut ambient_vertex(uint vid [[vertex_id]]) {
        float2 p = float2(float((vid << 1) & 2), float(vid & 2));
        VOut o;
        o.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
        return o;
    }

    static float curveApply(float t, int c) {
        if (c == 1) return t * t * (3.0 - 2.0 * t);
        if (c == 2) return t * t;
        if (c == 3) return 1.0 - (1.0 - t) * (1.0 - t);
        return t;
    }

    static float profileEval(constant float *u, float rho) {
        int n = int(u[36]);
        if (n <= 0) return 0.0;
        rho = max(rho, 0.0);
        float fadeStart = u[37];
        float fadeEnd = u[38];
        if (rho >= 1.0 || rho >= fadeEnd) return 0.0;
        int curve = int(u[31]);
        float p0 = u[40];
        float o0 = u[41];
        float pl = u[40 + (n - 1) * 2];
        float ol = u[41 + (n - 1) * 2];
        float value = ol;
        if (rho <= p0) {
            value = o0;
        } else if (rho >= pl) {
            value = ol;
        } else {
            for (int i = 1; i < 8; i++) {
                if (i >= n) break;
                float pb = u[40 + i * 2];
                if (rho <= pb) {
                    float pa = u[40 + (i - 1) * 2];
                    float oa = u[41 + (i - 1) * 2];
                    float ob = u[41 + i * 2];
                    float span = max(pb - pa, 1e-6);
                    float t = curveApply((rho - pa) / span, curve);
                    value = oa + (ob - oa) * t;
                    break;
                }
            }
        }
        float start = min(fadeStart, fadeEnd - 1e-3);
        if (rho > start) {
            float t = (rho - start) / max(fadeEnd - start, 1e-6);
            float s = t * t * (3.0 - 2.0 * t);
            value *= 1.0 - s;
        }
        return value;
    }

    static float shapeFactor(float theta, float time, float seed, float irregularity,
                             float deformationSpeed, int shape, float intensity) {
        float d = time * deformationSpeed * 0.22;
        float irr = irregularity * (0.6 + 0.4 * intensity);
        if (shape == 1) irr *= 0.18;
        float wobble = 0.40 * sin(theta + seed * 1.3 + d * 0.41)
                     + 0.35 * sin(2.0 * theta + seed + d * 0.7)
                     + 0.18 * sin(3.0 * theta + seed * 1.9 - d * 0.53)
                     + 0.07 * sin(5.0 * theta + seed * 0.7 + d * 0.31);
        float f = 1.0 + irr * 0.3 * wobble;
        if (shape == 2) {
            float axis = seed + d * 0.15;
            f *= 1.0 + 0.32 * cos(2.0 * (theta - axis));
        }
        return max(f, 0.2);
    }

    static float3 blendOne(float3 d, float3 s, float a, int mode) {
        if (mode == 1) return 1.0 - (1.0 - d) * (1.0 - s * a);
        if (mode == 2) return d + s * a * 0.8;
        if (mode == 3) return d * (1.0 - a + s * a);
        return d + (s - d) * a;
    }

    static float hash2(uint x, uint y) {
        uint h = x * 374761393u + y * 668265263u;
        h = (h ^ (h >> 13)) * 1274126177u;
        h ^= h >> 16;
        return float(h & 0xFFFFu) / 65535.0;
    }

    fragment float4 ambient_fragment(VOut in [[stage_in]], constant float *u [[buffer(0)]]) {
        float w = u[0];
        float h = u[1];
        float time = u[2];
        int count = int(u[3]);
        float fx = in.position.x / w;
        float fy = in.position.y / h;
        float scale = max(w, h);
        float3 col = float3(u[4], u[5], u[6]);
        float3 pc = float3(0.0);
        float pa = 0.0;

        if (u[39] > 0.5) {
            float span = u[14];
            float vib = u[18];
            float rhos[8];
            float nearest = 1e9;
            for (int i = 0; i < 8; i++) { rhos[i] = 1e9; }
            for (int i = 0; i < 8; i++) {
                if (i >= count) break;
                int b = 56 + i * 12;
                float bx = u[b];
                float by = u[b + 1];
                float radius = u[b + 2];
                float seed = u[b + 3];
                float3 bc = float3(u[b + 4], u[b + 5], u[b + 6]);
                float bopacity = u[b + 7];
                float birr = u[b + 8];
                float dx = (fx - bx) * w / scale;
                float dy = (fy - by) * h / scale;
                float dist = sqrt(dx * dx + dy * dy);
                float theta = atan2(dy, dx);
                float sf = shapeFactor(theta, time, seed, u[32] * birr, u[33], int(u[34]), u[35]);
                float rho = dist / (radius * sf);
                rhos[i] = rho;
                nearest = min(nearest, rho);
                if (rho - 2.0 * span >= 1.0) continue;
                float o = profileEval(u, rho - 2.0 * span)
                        + 4.0 * profileEval(u, rho - span)
                        + 6.0 * profileEval(u, rho)
                        + 4.0 * profileEval(u, rho + span)
                        + profileEval(u, rho + 2.0 * span);
                o /= 16.0;
                float gamma = 1.25 - u[29] * 0.6;
                o = pow(max(o, 0.0), gamma);
                float a = clamp(o * bopacity * u[28] * u[19], 0.0, 1.0);
                float l = dot(bc, float3(0.2126, 0.7152, 0.0722));
                float3 c = l + (bc - l) * (1.0 + vib * 0.6);
                col = blendOne(col, c, a, int(u[30]));
                pc = c * a + pc * (1.0 - a);
                pa = a + pa * (1.0 - a);
            }
            if (u[152] > 0.5 && count > 1) {
                // Liquid bridges between nearby blobs (smooth union, outside their bright regions).
                float kk = max(u[153], 1e-4);
                float esum = 0.0, op = 0.0, own = 0.0, tsum = 0.0;
                float3 csum = float3(0.0);
                for (int i = 0; i < 8; i++) {
                    if (i >= count) break;
                    int b = 56 + i * 12;
                    float d = min(rhos[i], nearest + 40.0 * kk) - nearest;
                    float e = exp(-d / kk);
                    esum += e;
                    csum += e * float3(u[b + 4], u[b + 5], u[b + 6]);
                    op += e * u[b + 7];
                    own += e * profileEval(u, rhos[i]);
                    tsum += exp(-min(d, 3.0) / 0.08);
                }
                float rho = nearest - kk * log(esum);
                float strongest = own / esum;
                float softNearest = nearest - 0.08 * log(tsum);
                float fs = u[37] * 0.85;
                float gt = clamp((softNearest - fs) / max(1.0 - fs, 1e-3), 0.0, 1.0);
                float gate = gt * gt * (3.0 - 2.0 * gt);
                if (gate > 0.0 && rho - 2.0 * span < 1.0) {
                    float o = profileEval(u, rho - 2.0 * span)
                            + 4.0 * profileEval(u, rho - span)
                            + 6.0 * profileEval(u, rho)
                            + 4.0 * profileEval(u, rho + span)
                            + profileEval(u, rho + 2.0 * span);
                    float extra = max(o / 16.0 - strongest, 0.0) * gate;
                    float a = clamp(pow(extra, 1.25 - u[29] * 0.6) * (op / esum) * u[28] * u[19], 0.0, 1.0);
                    float3 bc = csum / esum;
                    float l = dot(bc, float3(0.2126, 0.7152, 0.0722));
                    float3 c = l + (bc - l) * (1.0 + vib * 0.6);
                    col = blendOne(col, c, a, int(u[30]));
                pc = c * a + pc * (1.0 - a);
                pa = a + pa * (1.0 - a);
                }
            }
            float lx = fx - 0.12;
            float ly = fy + 0.05;
            float light = max(0.0, 1.0 - sqrt(lx * lx + ly * ly) * 1.15) * u[23] * 0.16;
            col += light;
        }

        // Layer mode: just the blobs, premultiplied, for stacking over photos.
        if (u[154] > 0.5) { return float4(clamp(pc, 0.0, 1.0), clamp(pa, 0.0, 1.0)); }
        float3 avg = float3(u[24], u[25], u[26]);
        bool isDark = u[27] > 0.5;
        float3 frostColor = isDark ? float3(0.62, 0.68, 0.78) : float3(1.0, 1.0, 1.0);
        col += (avg - col) * (u[13] * 0.55);
        col += (frostColor - col) * (u[15] * 0.2);
        float gt = u[12] * u[11];
        col += (float3(u[8], u[9], u[10]) - col) * gt;
        float l2 = dot(col, float3(0.2126, 0.7152, 0.0722));
        col = l2 + (col - l2) * u[16];
        col *= u[17];
        float dd = fx * 0.6 - fy + 0.15;
        col += exp(-dd * dd * 18.0) * u[21] * 0.05;
        // Grain is anchored to the panel's point grid so it doesn't crawl.
        float n = (hash2(uint(in.position.x), uint(in.position.y)) - 0.5) * u[20] * 0.05;
        col += n;
        float alpha = u[22];
        col = clamp(col, 0.0, 1.0);
        return float4(col * alpha, alpha);
    }
    """
}
