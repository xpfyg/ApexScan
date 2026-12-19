#include <metal_stdlib>
using namespace metal;

struct UltraHDV10Params {
    int2 offsetNorm;
    int2 offsetMean;
    int2 offsetInk;
    int2 outSize;
    float intensity;
    float brightness;
    float contrast;
    float pad;
};

/// Single-pass pure GPU "智能高清 UltraHD v10" restoration kernel.
/// - Deadzone-gated zero-halo dark-only stroke recovery (recovers glare-compressed thin strokes
///   while rejecting diffuse backside bleed-through cleanly to #FFFFFF).
/// - Local ink-density equalization (matches stroke weight across sunlit glare vs hard shadows).
/// - Vivid red official seal & blue signature preservation; neutralizes warm/cool shadow tints.
/// - Zero perimeter black-text wiping, zero 1px stroke-endpoint deletion.
kernel void ultraHDV10Kernel(
    texture2d<float, access::read>  normTex    [[texture(0)]],
    texture2d<float, access::read>  meanTex    [[texture(1)]],
    texture2d<float, access::read>  inkMinTex  [[texture(2)]],
    texture2d<float, access::write> outTex     [[texture(3)]],
    constant UltraHDV10Params &p               [[buffer(0)]],
    uint2 gid                                  [[thread_position_in_grid]]
) {
    if (int(gid.x) >= p.outSize.x || int(gid.y) >= p.outSize.y) {
        return;
    }

    int2 maxNorm = int2(int(normTex.get_width()) - 1,   int(normTex.get_height()) - 1);
    int2 maxMean = int2(int(meanTex.get_width()) - 1,   int(meanTex.get_height()) - 1);
    int2 maxInk  = int2(int(inkMinTex.get_width()) - 1, int(inkMinTex.get_height()) - 1);

    uint2 cNorm = uint2(clamp(int2(gid) + p.offsetNorm, int2(0), maxNorm));
    uint2 cMean = uint2(clamp(int2(gid) + p.offsetMean, int2(0), maxMean));
    uint2 cInk  = uint2(clamp(int2(gid) + p.offsetInk,  int2(0), maxInk));

    float3 rgb     = clamp(normTex.read(cNorm).rgb,   0.0f, 1.0f);
    float3 avgRgb  = clamp(meanTex.read(cMean).rgb,   0.0f, 1.0f);
    float3 inkRgb  = clamp(inkMinTex.read(cInk).rgb,  0.0f, 1.0f);

    float lum      = dot(rgb,    float3(0.2126f, 0.7152f, 0.0722f));
    float avgLum   = dot(avgRgb, float3(0.2126f, 0.7152f, 0.0722f));
    float inkLum   = dot(inkRgb, float3(0.2126f, 0.7152f, 0.0722f));

    float maxC = max(rgb.r, max(rgb.g, rgb.b));
    float minC = min(rgb.r, min(rgb.g, rgb.b));
    float chroma = maxC - minC;

    float t = clamp(p.intensity, 0.0f, 1.0f);
    // Calibrated cleanly between glare thin strokes (0.840..0.918) and diffuse bleed-through (>= 0.930)
    float whiteCutoff = clamp(0.944f - 0.034f * t - p.brightness * 0.14f, 0.855f, 0.960f); // t=0.70 -> 0.9202

    // 1. Vivid Red Official Seal & Blue Signature Branch (excludes brown/tan desk edges via hue-ratio guard!)
    bool isRedSeal = (rgb.r > rgb.g + 0.16f) && (rgb.r > rgb.b + 0.22f)
                  && ((rgb.r - rgb.g) > 1.8f * max(rgb.g - rgb.b, 0.0f))
                  && (lum < 0.82f);
    bool isBlueInk = (rgb.b > rgb.r + 0.16f) && (rgb.b > rgb.g + 0.06f) && (lum < 0.82f);
    if (isRedSeal || isBlueInk) {
        float3 dRgb = max(float3(0.0f), avgRgb - rgb);
        float3 boosted = clamp(rgb - (0.45f + 0.35f * t) * max(dRgb - 0.018f, float3(0.0f)), 0.0f, 1.0f);
        float span = max(whiteCutoff - 0.04f, 0.25f);
        float3 n = clamp((boosted - 0.04f) / span, 0.0f, 1.0f);
        float3 vivid = pow(n, float3(1.30f));
        outTex.write(float4(vivid, 1.0f), gid);
        return;
    }

    // 2. Deadzone-Gated Zero-Halo Stroke Recovery
    // - Flat paper & diffuse bleed-through (dip <= deadzone, or lum >= 0.926): zero darkening -> #FFFFFF
    // - Real strokes & glare-washed thin cross-bars (lum 0.65..0.915, sharp dip > 0.030): crisp dark recovery!
    float dip = max(0.0f, avgLum - lum);
    float deadzone = 0.030f;
    float activeDip = max(0.0f, dip - deadzone);

    // Prevent bright bleed-through (>= 0.924) from being pulled below whiteCutoff
    float strokeGate = 1.0f - smoothstep(0.912f, 0.928f, lum);
    // Glare-compressed strokes receive balanced dark-side contrast recovery;
    // shadowed blocks (low inkLum) receive gentler boost so stroke weight stays uniform across entire page.
    float localGlare = smoothstep(0.24f, 0.56f, inkLum);
    float pixelGlare = smoothstep(0.56f, 0.84f, lum);
    float boost = (0.64f + 0.56f * t) * (0.76f + 0.48f * localGlare + 0.72f * pixelGlare) * strokeGate;

    float recLum = clamp(lum - boost * activeDip, 0.0f, 1.0f);

    // 3. Archival Paper Gate (pure white #FFFFFF, zero warm/cool tint, zero ghost bleed-through)
    if (recLum >= whiteCutoff) {
        outTex.write(float4(1.0f, 1.0f, 1.0f, 1.0f), gid);
        return;
    }

    // 4. Local Ink-Weight Equalization & Smooth Anti-Aliased Archival Curve
    float targetCore = clamp((0.145f - 0.070f * t) / max(p.contrast, 0.6f), 0.050f, 0.18f);
    float refInk = clamp(inkLum, 0.22f, 0.64f);
    float uCore = clamp(refInk / whiteCutoff, 0.22f, 0.72f);
    float adaptiveGamma = clamp(log(targetCore) / log(uCore), 1.15f, 2.40f);

    float u = clamp(recLum / whiteCutoff, 0.0f, 1.0f);
    // Keep solid black ink / QR cores jet black (< 0.10) while keeping 1..1.5px stroke edges silky grayscale
    float toeBlend = 1.0f - smoothstep(0.16f, 0.40f, u);
    float effGamma = mix(adaptiveGamma, max(adaptiveGamma, 2.15f), toeBlend);
    float outLum = 0.032f + 0.968f * pow(u, effGamma);

    // Clean shoulder polish near white to eliminate faint sub-percent haze without stair-stepping strokes
    outLum = mix(outLum, 1.0f, smoothstep(0.955f, 0.994f, outLum));

    outTex.write(float4(outLum, outLum, outLum, 1.0f), gid);
}
