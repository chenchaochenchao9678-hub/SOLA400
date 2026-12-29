#include <metal_stdlib>
using namespace metal;

struct FilmUniforms {
    float exposure;
    float temp;
    float tint;
    float highlight;
    float skin;
    float halation;
    float grain;
    float contrast;
    int32_t stock;
    int32_t hasLumiLut;
    int32_t hasCustomLut;
    float customLutIntensity;
    int32_t compareOriginal;
    int32_t negativeMode;
    int32_t customLutStack;
    int32_t hasHsl;
    int32_t faceCount;
    int32_t isLivePreview;
    float2 resolution;
    float2 blurDir;
};

struct HSLUniforms {
    float4 bands[8]; // .x = hue (-1..1), .y = sat (-1..1), .z = lum (-1..1), .w = unused
};

struct FaceUniforms {
    float4 rects[4]; // (cx, cy, rx, ry) in top-left normalized UV
};

struct BlitUniforms {
    float2 uvScale;
    float2 uvOffset;
    int32_t rotate90;
    int32_t mirrorX;
};

static inline float3 srgbToLinear(float3 c) {
    return pow(max(c, float3(0.0)), float3(2.2));
}

static inline float3 linearToSrgb(float3 c) {
    return pow(clamp(c, 0.0, 1.0), float3(1.0 / 2.2));
}

static inline float3 rgb2hsv(float3 c) {
    float4 K = float4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
    float4 p = mix(float4(c.bg, K.wz), float4(c.gb, K.xy), step(c.b, c.g));
    float4 q = mix(float4(p.xyw, c.r), float4(c.r, p.yzx), step(p.x, c.r));
    float d = q.x - min(q.w, q.y);
    float e = 1.0e-10;
    return float3(abs(q.z + (q.w - q.y) / (6.0 * d + e)), d / (q.x + e), q.x);
}

static inline float3 hsv2rgb(float3 c) {
    float4 K = float4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
    float3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
    return c.z * mix(K.xxx, clamp(p - K.xxx, 0.0, 1.0), c.y);
}

static inline float hash12(float2 p) {
    float3 p3 = fract(float3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

static inline float3 filmGrain(float2 uv, float2 res, float luma, float amount) {
    if (amount <= 0.001) return float3(0.0);
    // Pure organic monochrome silver grain (no ugly RGB color speckles), gently scaled for lower-res imports
    float minDim = min(res.x, res.y);
    float resScale = clamp(minDim / 1200.0, 0.45, 1.0);
    float2 px = floor(uv * min(res, float2(2600.0)));
    float n1 = hash12(px + 1.37) + hash12(px + 19.73) + hash12(px + 61.19) - 1.5;
    float lumNoise = n1 * 0.58;
    float env = smoothstep(0.04, 0.20, luma) * (1.0 - 0.35 * smoothstep(0.80, 1.00, luma));
    float amp = amount * 0.036 * resScale * (0.25 + 0.75 * env);
    return float3(lumNoise * amp);
}

static inline float3 analogPrintCurve(float3 lin, float highlightRoll, float contrastAmt) {
    float3 srgb = pow(clamp(lin, 0.0, 1.5), float3(1.0 / 2.2));
    float shadowCrush = mix(1.08, 1.32, clamp(contrastAmt * 0.5 + 0.5, 0.0, 1.0));
    float3 toe = pow(clamp(srgb, 0.0, 1.0), float3(shadowCrush));
    float3 midLift = pow(clamp(srgb, 0.0, 1.0), float3(0.88));
    float3 shaped = mix(toe, midLift, smoothstep(0.08, 0.42, srgb));

    float shK = mix(0.15, 0.85, highlightRoll);
    float3 highMask = smoothstep(float3(0.62), float3(1.18), shaped);
    float3 shoulder = 0.62 + (shaped - 0.62) / (1.0 + shK * max(float3(0.0), shaped - 0.62));
    return mix(shaped, shoulder, highMask);
}

static inline float hueWeight(float h, float center, float width) {
    float d = min(abs(h - center), 1.0 - abs(h - center));
    return exp(-pow(d / width, 2.0));
}

static inline float3 analogDyeCouplers(float3 col, int32_t stock) {
    float3 hsv = rgb2hsv(clamp(col, 0.0, 1.0));
    float h = hsv.x, s = hsv.y, v = hsv.z;

    if (stock == 0) {
        float wRed    = hueWeight(h, 0.00, 0.06);
        float wOrange = hueWeight(h, 0.085, 0.065);
        float wYellow = hueWeight(h, 0.165, 0.065);
        float wGreen  = hueWeight(h, 0.30, 0.10);
        float wBlue   = hueWeight(h, 0.62, 0.11);
        h = fract(h + wRed * 0.014 + wOrange * 0.012 - wGreen * 0.026 - wBlue * 0.018);
        s = clamp(s * (1.0 + wOrange * 0.22 + wYellow * 0.12 - wGreen * 0.14 - wBlue * 0.24), 0.0, 1.0);
        v = clamp(v * (1.0 + wOrange * s * 0.08 + wYellow * s * 0.05 - wGreen * s * 0.12 * (1.0 - smoothstep(0.35, 0.72, v))), 0.0, 1.0);
    } else if (stock == 1) {
        float wYellow = hueWeight(h, 0.15, 0.08);
        float wGreen  = hueWeight(h, 0.32, 0.11);
        float wBlue   = hueWeight(h, 0.62, 0.11);
        h = fract(h - wYellow * 0.020 - wGreen * 0.036 - wBlue * 0.025);
        s = clamp(s * (1.0 + wYellow * 0.24 - wGreen * 0.18 - wBlue * 0.22), 0.0, 1.0);
        v = clamp(v * (1.0 + wYellow * s * 0.04 - wGreen * s * 0.12), 0.0, 1.0);
    } else if (stock == 2) {
        float wBlue   = hueWeight(h, 0.62, 0.12);
        float wOrange = hueWeight(h, 0.08, 0.08);
        h = fract(h - wBlue * 0.055 - wOrange * 0.008);
        s = clamp(s * (1.0 + wOrange * 0.25 + wBlue * 0.10), 0.0, 1.0);
    } else if (stock == 3) {
        float wGreen  = hueWeight(h, 0.32, 0.11);
        float wYellow = hueWeight(h, 0.15, 0.07);
        h = fract(h + wGreen * 0.042 + wYellow * 0.015);
        s = clamp(s * (1.0 - wYellow * 0.14 - wGreen * 0.10), 0.0, 1.0);
    }
    return hsv2rgb(float3(h, s, v));
}

static inline float3 subtractiveDensity(float3 c, float density) {
    float luma = dot(c, float3(0.2126, 0.7152, 0.0722));
    float maxC = max(c.r, max(c.g, c.b));
    float minC = min(c.r, min(c.g, c.b));
    float sat = (maxC - minC) / (maxC + 1e-4);
    float3 saturated = mix(float3(luma), c, 1.0 + density * 0.22);
    return saturated * (1.0 - sat * density * 0.045);
}

// Pass 1: Bright-pass extraction for physical anti-halation emulsion scatter
kernel void brightPassKernel(
    texture2d<float, access::sample> inTex [[texture(0)]],
    texture2d<float, access::write> outTex [[texture(1)]],
    constant FilmUniforms &u [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= outTex.get_width() || gid.y >= outTex.get_height()) return;
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 uv = (float2(gid) + 0.5) / float2(outTex.get_width(), outTex.get_height());

    float3 lin = srgbToLinear(inTex.sample(s, uv).rgb) * exp2(u.exposure);
    float luma = dot(lin, float3(0.2126, 0.7152, 0.0722));
    float thresh = (u.stock == 2) ? 0.50 : 0.88;
    float excess = smoothstep(thresh, thresh + 0.55, luma);

    float3 scatterColor = (u.stock == 4)
        ? float3(1.0, 1.0, 1.0)
        : (u.stock == 2)
            ? float3(1.0, 0.22, 0.04)
            : float3(1.0, 0.40, 0.09);

    float3 hal = clamp(lin * excess * scatterColor, 0.0, 1.0);
    outTex.write(float4(hal, 1.0), gid);
}

// Pass 2 & 3: Separable 13-tap wide optical Gaussian blur
kernel void blurKernel(
    texture2d<float, access::sample> inTex [[texture(0)]],
    texture2d<float, access::write> outTex [[texture(1)]],
    constant FilmUniforms &u [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= outTex.get_width() || gid.y >= outTex.get_height()) return;
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 uv = (float2(gid) + 0.5) / float2(outTex.get_width(), outTex.get_height());

    const float w0 = 0.160, w1 = 0.145, w2 = 0.115, w3 = 0.080, w4 = 0.048, w5 = 0.024, w6 = 0.008;
    float2 d = u.blurDir;
    float3 sum = inTex.sample(s, uv).rgb * w0;
    sum += (inTex.sample(s, uv + d * 1.0).rgb  + inTex.sample(s, uv - d * 1.0).rgb)  * w1;
    sum += (inTex.sample(s, uv + d * 2.3).rgb  + inTex.sample(s, uv - d * 2.3).rgb)  * w2;
    sum += (inTex.sample(s, uv + d * 4.0).rgb  + inTex.sample(s, uv - d * 4.0).rgb)  * w3;
    sum += (inTex.sample(s, uv + d * 6.0).rgb  + inTex.sample(s, uv - d * 6.0).rgb)  * w4;
    sum += (inTex.sample(s, uv + d * 8.5).rgb  + inTex.sample(s, uv - d * 8.5).rgb)  * w5;
    sum += (inTex.sample(s, uv + d * 11.5).rgb + inTex.sample(s, uv - d * 11.5).rgb) * w6;

    float norm = w0 + 2.0 * (w1 + w2 + w3 + w4 + w5 + w6);
    outTex.write(float4(sum / norm, 1.0), gid);
}

static inline float3 applyHSL(float3 col, constant HSLUniforms &hsl) {
    float3 hsv = rgb2hsv(clamp(col, 0.0, 1.0));
    float h = hsv.x;
    float s = hsv.y;
    float v = hsv.z;

    // Protect neutral greys/whites/blacks from color tinting
    float satMask = smoothstep(0.05, 0.18, s);
    if (satMask <= 0.001) return col;

    const float centers[8] = { 0.000, 0.083, 0.167, 0.333, 0.500, 0.639, 0.778, 0.900 };
    const float widths[8]  = { 0.068, 0.058, 0.072, 0.105, 0.095, 0.095, 0.088, 0.078 };

    float dH = 0.0;
    float dS = 0.0;
    float dL = 0.0;
    float wTotal = 0.0;
    for (int i = 0; i < 8; i++) {
        float w = hueWeight(h, centers[i], widths[i]);
        dH += hsl.bands[i].x * w;
        dS += hsl.bands[i].y * w;
        dL += hsl.bands[i].z * w;
        wTotal += w;
    }
    if (wTotal > 1.0) {
        dH /= wTotal;
        dS /= wTotal;
        dL /= wTotal;
    }

    float newH = fract(h + dH * 0.125 * satMask);
    float newS = clamp(s * (1.0 + dS * 0.85 * satMask), 0.0, 1.0);
    float newV = clamp(v * (1.0 + dL * 0.45 * satMask), 0.0, 1.0);
    return hsv2rgb(float3(newH, newS, newV));
}

// Pass 4: Main Negative -> Print Darkroom Emulsion Kernel (v1.2: 16-bit LUT + Crisp Acutance + Chroma Clean + Vision Face Polish + 8-band HSL)
kernel void filmDevelopKernel(
    texture2d<float, access::sample> inTex [[texture(0)]],
    texture2d<float, access::sample> halTex [[texture(1)]],
    texture3d<float, access::sample> lumiLut [[texture(2)]],
    texture3d<float, access::sample> customLut [[texture(3)]],
    texture2d<float, access::write> outTex [[texture(4)]],
    constant FilmUniforms &u [[buffer(0)]],
    constant HSLUniforms &hsl [[buffer(1)]],
    constant FaceUniforms &faces [[buffer(2)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= outTex.get_width() || gid.y >= outTex.get_height()) return;
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 uv = (float2(gid) + 0.5) / u.resolution;
    float3 srcSrgb = inTex.sample(s, uv).rgb;

    if (u.compareOriginal == 1) {
        outTex.write(float4(srcSrgb, 1.0), gid);
        return;
    }

    // Authentic C-41 amber-orange inverted film negative mode (for developing animation!)
    if (u.negativeMode == 1) {
        float3 inv = 1.0 - clamp(srcSrgb, 0.0, 1.0);
        // Classic C-41 orange base mask tint
        float3 orangeMask = float3(0.92, 0.48, 0.24);
        float3 neg = pow(inv, float3(0.92)) * orangeMask + float3(0.08, 0.03, 0.01);
        outTex.write(float4(clamp(neg, 0.0, 1.0), 1.0), gid);
        return;
    }

    // Compute Apple Vision detected face soft ellipse mask (ONLY affects actual faces, zero impact on clothes/wood/scenes!)
    float faceMask = 0.0;
    for (int f = 0; f < 4; f++) {
        if (f >= u.faceCount) break;
        float4 r = faces.rects[f];
        float2 d = (uv - r.xy) / max(r.zw, float2(0.01));
        float dist = length(d);
        float m = 1.0 - smoothstep(0.62, 1.15, dist);
        faceMask = max(faceMask, m);
    }
    float srcSkinGate = smoothstep(0.05, 0.14, srcSrgb.r - srcSrgb.b) * smoothstep(0.24, 0.44, srcSrgb.r);
    float faceSkinMask = faceMask * srcSkinGate;

    // For 60fps live viewfinder: fast single-tap path (zero lag while dragging dials/HSL!).
    // For still capture & darkroom export: full 8-tap edge-preserving bilateral chroma clean + crisp acutance + Vision face polish.
    float3 cleanSrc = srcSrgb;
    float lumaDetail = 0.0;
    float acutanceMask = 0.0;
    float srcY = dot(srcSrgb, float3(0.299, 0.587, 0.114));

    if (u.isLivePreview == 0) {
        float2 texel = 1.0 / max(u.resolution, float2(1.0));
        float3 nbL = inTex.sample(s, uv + float2(-texel.x, 0.0)).rgb;
        float3 nbR = inTex.sample(s, uv + float2( texel.x, 0.0)).rgb;
        float3 nbU = inTex.sample(s, uv + float2(0.0, -texel.y)).rgb;
        float3 nbD = inTex.sample(s, uv + float2(0.0,  texel.y)).rgb;
        float3 nbUL = inTex.sample(s, uv + float2(-texel.x, -texel.y)).rgb;
        float3 nbUR = inTex.sample(s, uv + float2( texel.x, -texel.y)).rgb;
        float3 nbDL = inTex.sample(s, uv + float2(-texel.x,  texel.y)).rgb;
        float3 nbDR = inTex.sample(s, uv + float2( texel.x,  texel.y)).rgb;

        float3 bAccum = srcSrgb;
        float bW = 1.0;
        float3 nbs[8] = { nbL, nbR, nbU, nbD, nbUL, nbUR, nbDL, nbDR };
        for (int i = 0; i < 8; i++) {
            float3 diff = nbs[i] - srcSrgb;
            float w = exp(-dot(diff, diff) * 120.0);
            bAccum += nbs[i] * w;
            bW += w;
        }
        float3 bSmooth = bAccum / bW;
        float smY  = dot(bSmooth, float3(0.299, 0.587, 0.114));
        // Recombine 100% sharp original luminance Y with clean smoothed chroma (zero blur!)
        cleanSrc = clamp(bSmooth + float3(srcY - smY), 0.0, 1.0);

        // Thresholded luminance detail for film acutance (computed before LUT from crisp original luminance)
        float blurY = (dot(nbL, float3(0.299, 0.587, 0.114))
                     + dot(nbR, float3(0.299, 0.587, 0.114))
                     + dot(nbU, float3(0.299, 0.587, 0.114))
                     + dot(nbD, float3(0.299, 0.587, 0.114))
                     + 2.0 * srcY) / 6.0;
        lumaDetail = srcY - blurY;
        acutanceMask = smoothstep(0.008, 0.028, abs(lumaDetail)) * (1.0 - faceSkinMask) * (1.0 - smoothstep(0.62, 0.88, srcY));

        // Inside Apple Vision detected face skin ONLY: gentle edge-preserving pore/blotch smoothing BEFORE LUT
        if (faceSkinMask > 0.01) {
            float3 fAccum = bAccum;
            float fW = bW;
            const float2 farOffs[4] = { float2(2.0, 0.0), float2(-2.0, 0.0), float2(0.0, 2.0), float2(0.0, -2.0) };
            for (int i = 0; i < 4; i++) {
                float3 fn = inTex.sample(s, uv + farOffs[i] * texel).rgb;
                float3 diff = fn - srcSrgb;
                float w = exp(-dot(diff, diff) * 95.0);
                fAccum += fn * w;
                fW += w;
            }
            float3 faceSm = fAccum / fW;
            cleanSrc = mix(cleanSrc, faceSm, faceSkinMask * 0.62);
        }

        // Extra deep shadow deblocking only when pushing strong +EV (> 0.45 EV)
        float pushAmt = clamp((u.exposure - 0.45) / 2.0, 0.0, 1.0);
        float darkMask = (1.0 - smoothstep(0.03, 0.11, srcY)) * pushAmt;
        if (darkMask > 0.005) {
            cleanSrc = mix(cleanSrc, mix(float3(smY), bSmooth, 0.62), darkMask * 0.85);
        }
    }

    // STAGE 1: Negative exposure + shadow-anchored push + white balance (NO MTF blur!)
    float3 lin = srgbToLinear(cleanSrc);
    if (u.exposure > 0.4) {
        float linLum = dot(lin, float3(0.2126, 0.7152, 0.0722));
        float shadowProtect = smoothstep(0.0003, 0.0038, linLum);
        lin *= exp2(mix(u.exposure * 0.72, u.exposure, shadowProtect));
    } else {
        lin *= exp2(u.exposure);
    }

    float3 wb = float3(
        1.0 + u.temp * 0.24 + u.tint * 0.08,
        1.0 - u.tint * 0.14,
        1.0 - u.temp * 0.24 + u.tint * 0.08
    );
    lin = max(lin * wb, float3(0.0));

    // Re-inject physical optical halation before shoulder compression
    float3 hal = halTex.sample(s, uv).rgb;
    float halGain = (u.stock == 2) ? 1.12 : 0.42;
    lin += hal * u.halation * halGain;

    // STAGE 2: Emulsion -> Print (or Independent Pure Custom .cube LUT mode!)
    float3 col;
    bool pureCustomLutMode = (u.hasCustomLut == 1 && u.customLutStack == 0);
    if (pureCustomLutMode) {
        float3 over = max(float3(0.0), lin - float3(0.85));
        float3 linSoft = mix(lin, float3(0.85) + float3(0.15) * (float3(1.0) - exp(-over / 0.35)), step(float3(0.85), lin));
        float3 baseCol = linearToSrgb(linSoft);

        float hlDelta = (u.highlight - 0.50) * 2.0;
        if (abs(hlDelta) > 0.01) {
            float lum = dot(baseCol, float3(0.2126, 0.7152, 0.0722));
            baseCol = clamp(baseCol - float3(hlDelta * 0.09 * smoothstep(0.50, 0.95, lum)), 0.0, 1.0);
        }
        if (abs(u.contrast) > 0.01) {
            baseCol = clamp((baseCol - 0.48) * (1.0 + u.contrast * 0.45) + 0.48, 0.0, 1.0);
        }

        float dim = max(2.0, float(customLut.get_width()));
        float3 cUv = clamp(baseCol, 0.0, 1.0) * ((dim - 1.0) / dim) + (0.5 / dim);
        float3 lutCol = customLut.sample(s, cUv).rgb;
        col = mix(baseCol, lutCol, clamp(u.customLutIntensity, 0.0, 1.0));
    } else if (u.stock == 0 && u.hasLumiLut == 1) {
        float3 over = max(float3(0.0), lin - float3(0.85));
        float3 linSoft = mix(lin, float3(0.85) + float3(0.15) * (float3(1.0) - exp(-over / 0.35)), step(float3(0.85), lin));
        float3 preLut = linearToSrgb(linSoft);

        // Exact half-texel inset for 33^3 trilinear 3D LUT lookup
        float3 lutUv = clamp(preLut, 0.0, 1.0) * (32.0 / 33.0) + (0.5 / 33.0);
        col = lumiLut.sample(s, lutUv).rgb;

        float hlDelta = (u.highlight - 0.50) * 2.0;
        if (abs(hlDelta) > 0.01) {
            float lum = dot(col, float3(0.2126, 0.7152, 0.0722));
            col = clamp(col - float3(hlDelta * 0.09 * smoothstep(0.50, 0.95, lum)), 0.0, 1.0);
        }
        if (abs(u.contrast) > 0.01) {
            col = clamp((col - 0.48) * (1.0 + u.contrast * 0.45) + 0.48, 0.0, 1.0);
        }
    } else {
        if (u.stock == 1) {
            float3x3 m = float3x3(
                float3(1.080,  0.036, -0.052),
                float3(-0.012, 1.005,  0.022),
                float3(0.004,  0.008,  0.905)
            );
            lin = max(m * lin, float3(0.0));
        } else if (u.stock == 2) {
            float3x3 m = float3x3(
                float3(0.960, -0.012,  0.018),
                float3(0.012,  1.018,  0.028),
                float3(0.034,  0.038,  1.090)
            );
            lin = max(m * lin, float3(0.0));
        } else if (u.stock == 3) {
            float3x3 m = float3x3(
                float3(0.980,  0.012,  0.012),
                float3(0.018,  1.040,  0.035),
                float3(0.010,  0.018,  1.015)
            );
            lin = max(m * lin, float3(0.0));
        }
        col = analogPrintCurve(lin, u.highlight, u.contrast);
        if (u.stock != 4) col = analogDyeCouplers(col, u.stock);

        float luma = dot(col, float3(0.2126, 0.7152, 0.0722));
        float shadowMask = 1.0 - smoothstep(0.0, 0.36, luma);
        float highMask = smoothstep(0.55, 1.0, luma);

        if (u.stock == 1) {
            col = subtractiveDensity(col, 0.50) + highMask * float3(0.032, 0.022, -0.016);
        } else if (u.stock == 2) {
            col = subtractiveDensity(col, 0.45) + shadowMask * float3(-0.010, 0.022, 0.040) + highMask * float3(0.022, 0.014, -0.006);
        } else if (u.stock == 3) {
            col = subtractiveDensity(col, 0.25) + shadowMask * float3(0.010, 0.028, 0.026) + highMask * float3(0.010, 0.016, 0.010);
        } else if (u.stock == 4) {
            float bw = dot(col, float3(0.32, 0.56, 0.12));
            col = float3(bw) + highMask * float3(0.010, 0.008, 0.0);
        }
    }

    // STAGE 3: Selective skin-tone de-yellowing & rosy clarity
    if (u.stock != 4 && abs(u.skin) > 0.005) {
        float3 hsv = rgb2hsv(clamp(col, 0.0, 1.0));
        float hueDist = min(abs(hsv.x - 0.070), 1.0 - abs(hsv.x - 0.070));
        float skinMask = (1.0 - smoothstep(0.032, 0.095, hueDist))
                       * smoothstep(0.14, 0.28, hsv.y)
                       * (1.0 - smoothstep(0.76, 0.90, hsv.y))
                       * smoothstep(0.20, 0.40, hsv.z);
        float3 skinAdj = float3(
            col.r * (1.0 + u.skin * 0.085),
            col.g * (1.0 - u.skin * 0.140),
            col.b * (1.0 + u.skin * 0.160) + max(0.0, u.skin) * 0.024
        );
        col = mix(col, clamp(skinAdj, 0.0, 1.0), skinMask);
    }

    // Optional user-imported custom .cube 3D LUT in Stacked mode (supports any grid size: 17 / 33 / 65)
    if (u.hasCustomLut == 1 && u.customLutStack == 1 && u.customLutIntensity > 0.001) {
        float dim = max(2.0, float(customLut.get_width()));
        float3 cUv = clamp(col, 0.0, 1.0) * ((dim - 1.0) / dim) + (0.5 / dim);
        float3 lutCol = customLut.sample(s, cUv).rgb;
        col = mix(col, lutCol, clamp(u.customLutIntensity, 0.0, 1.0));
    }

    // STAGE 4: Professional 8-Channel Selective HSL Adjustment
    if (u.hasHsl == 1) {
        col = applyHSL(col, hsl);
    }

    // STAGE 4.5: Vision-guided clean luminous portrait shadow lift (ONLY on detected faces, zero impact on clothes/scenes!)
    if (faceSkinMask > 0.01 && u.stock != 4 && !pureCustomLutMode) {
        float fluma = dot(col, float3(0.299, 0.587, 0.114));
        float shadowLift = 1.0 - smoothstep(0.30, 0.78, fluma);
        col = clamp(col + float3(0.050, 0.034, 0.026) * shadowLift * faceSkinMask * 0.75, 0.0, 1.0);
    }

    // STAGE 4.6: Crisp thresholded luminance film acutance (restores fabric/zipper/eye crispness without sharpening skin pores)
    col = clamp(col + float3(lumaDetail * acutanceMask * 0.30), 0.0, 1.0);

    // Subtle organic optical vignette
    float2 centered = uv - 0.5;
    float vigAmt = (pureCustomLutMode || (u.stock == 0 && u.hasLumiLut == 1)) ? 0.06 : 0.18;
    col *= (1.0 - dot(centered, centered) * vigAmt);

    // Paper envelope for analytic non-LUT stocks
    col = clamp(col, 0.0, 1.0);
    if (!pureCustomLutMode) {
        if (u.stock == 1) {
            col = float3(0.048, 0.050, 0.042) + col * (float3(0.960, 0.920, 0.855) - float3(0.048, 0.050, 0.042));
        } else if (u.stock == 2) {
            col = float3(0.030, 0.054, 0.068) + col * (float3(0.965, 0.945, 0.940) - float3(0.030, 0.054, 0.068));
        } else if (u.stock == 3) {
            col = float3(0.054, 0.070, 0.066) + col * (float3(0.950, 0.955, 0.942) - float3(0.054, 0.070, 0.066));
        } else if (u.stock == 4) {
            col = float3(0.046, 0.048, 0.046) + col * (float3(0.930, 0.924, 0.910) - float3(0.046, 0.048, 0.046));
        }
    }

    // Final native-resolution razor-fine Gaussian silver grain
    float finalLuma = dot(col, float3(0.2126, 0.7152, 0.0722));
    float3 g = filmGrain(uv, u.resolution, finalLuma, u.grain);
    if (u.stock == 4) g = float3(dot(g, float3(0.3333)));
    col = clamp(col + g, 0.0, 1.0);

    outTex.write(float4(col, 1.0), gid);
}

// Fullscreen aspect-fill blit for live 60fps MTKView viewfinder
struct BlitOut {
    float4 pos [[position]];
    float2 uv;
};

vertex BlitOut blitVertex(uint vid [[vertex_id]]) {
    const float2 pos[4] = { float2(-1, -1), float2(1, -1), float2(-1, 1), float2(1, 1) };
    const float2 uv[4]  = { float2(0, 1),   float2(1, 1),  float2(0, 0),  float2(1, 0) };
    BlitOut o;
    o.pos = float4(pos[vid], 0.0, 1.0);
    o.uv = uv[vid];
    return o;
}

fragment float4 blitFragment(
    BlitOut in [[stage_in]],
    texture2d<float, access::sample> tex [[texture(0)]],
    constant BlitUniforms &b [[buffer(0)]]
) {
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 uv = in.uv * b.uvScale + b.uvOffset;
    if (b.mirrorX == 1) uv.x = 1.0 - uv.x;
    return tex.sample(s, uv);
}
