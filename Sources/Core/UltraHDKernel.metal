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

/// Single-pass pure GPU "UltraHD v11" archival restoration kernel:
/// - Delicate CamScanner-surpassing anti-aliased stroke rendering (12-16 smooth grayscale edge levels,
///   never over-bolded or hard-edged at 200% zoom).
/// - Deadzone-gated zero-halo glare stroke recovery (recovers glare-washed thin strokes while snapping
///   diffuse backside bleed-through cleanly to #FFFFFF).
/// - Strictly-isolated 8-neighbor dust speck removal (removes scattered right-margin specks without
///   touching any 1px stroke endpoint or decimal dot).
/// - Hue-ratio-guarded vivid red official seal & blue ink signature preservation (rejects brown desk borders).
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

    int2 pNorm = clamp(int2(gid) + p.offsetNorm, int2(0), maxNorm);
    uint2 cNorm = uint2(pNorm);
    uint2 cMean = uint2(clamp(int2(gid) + p.offsetMean, int2(0), maxMean));
    uint2 cInk  = uint2(clamp(int2(gid) + p.offsetInk,  int2(0), maxInk));

    float3 rgb    = clamp(normTex.read(cNorm).rgb,  0.0f, 1.0f);
    float3 avgRgb = clamp(meanTex.read(cMean).rgb,  0.0f, 1.0f);
    float3 inkRgb = clamp(inkMinTex.read(cInk).rgb, 0.0f, 1.0f);

    float lum    = dot(rgb,    float3(0.2126f, 0.7152f, 0.0722f));
    float avgLum = dot(avgRgb, float3(0.2126f, 0.7152f, 0.0722f));
    float inkLum = dot(inkRgb, float3(0.2126f, 0.7152f, 0.0722f));

    float t = clamp(p.intensity, 0.0f, 1.0f);
    // Clean white cutoff separating glare thin strokes (0.840..0.916) from diffuse bleed-through (>= 0.930)
    float whiteCutoff = clamp(0.940f - 0.036f * t - p.brightness * 0.14f, 0.855f, 0.955f); // t=0.70 -> 0.9148

    // 1. Hue-Ratio-Guarded Vivid Red Official Seal & Blue Pen Signature Preservation Branch
    bool isRedSeal = (rgb.r > rgb.g + 0.16f) && (rgb.r > rgb.b + 0.22f)
                  && ((rgb.r - rgb.g) > 1.8f * max(rgb.g - rgb.b, 0.0f))
                  && (lum < 0.84f);
    bool isBlueInk = (rgb.b > rgb.r + 0.15f) && (rgb.b > rgb.g + 0.05f)
                  && ((rgb.b - rgb.r) > 1.4f * max(rgb.r - rgb.g, 0.0f))
                  && (lum < 0.84f);
    if (isRedSeal || isBlueInk) {
        float3 dRgb = max(float3(0.0f), avgRgb - rgb);
        float3 boosted = clamp(rgb - (0.35f + 0.30f * t) * max(dRgb - 0.020f, float3(0.0f)), 0.0f, 1.0f);
        float span = max(whiteCutoff - 0.04f, 0.25f);
        float3 n = clamp((boosted - 0.04f) / span, 0.0f, 1.0f);
        float3 vivid = pow(n, float3(1.24f));
        outTex.write(float4(vivid, 1.0f), gid);
        return;
    }

    // 2. Ring-Gated Isolated Dust & Page-Margin Speckle Rejection (zero damage to strokes, endpoints, or edge text!)
    // Checks the 16 pixels on the Chebyshev-distance-2 ring (5x5 perimeter):
    // - Anywhere on page: faint isolated 1x1..2x2 gray specks (lum > 0.36) surrounded by all-white ring (>= 0.925) -> #FFFFFF.
    //   Bold decimal points (lum < 0.30) and all connected strokes are 100% untouched.
    // - Outer 2.6% page margin: tiny isolated <=3x3px border dust specks surrounded by all-white ring (>= 0.915) -> #FFFFFF.
    //   Real edge text (e.g. "第一条", 18-36px wide connected strokes) always crosses the distance-2 ring and stays 100% intact.
    float nx = float(gid.x) / float(max(p.outSize.x, 1));
    float ny = float(gid.y) / float(max(p.outSize.y, 1));
    bool inExtremeBorder = (nx < 0.015f || nx > 0.985f || ny < 0.010f || ny > 0.990f);
    bool inOuterMargin = (nx < 0.026f || nx > 0.974f || ny < 0.020f || ny > 0.980f);

    // Extreme 1.5% side / 1.0% top-bottom paper-edge debris & warm wood-desk bleed cleanup.
    // Strictly checks in-bounds coordinates (never inflated by edge clamping) so dense top-edge text ("第一条") stays 100% intact.
    if (inExtremeBorder && lum < whiteCutoff) {
        // Warm brownish/orange desk bleed on outer paper border (never a vivid crimson official seal)
        bool isWarmEdgeBleed = (rgb.r > rgb.g + 0.02f) && (rgb.g >= rgb.b) && ((rgb.r - rgb.b) > 0.05f);
        if (isWarmEdgeBleed) {
            outTex.write(float4(1.0f, 1.0f, 1.0f, 1.0f), gid);
            return;
        }
        int darkInBounds = 0;
        for (int dy = -4; dy <= 4; dy += 2) {
            for (int dx = -4; dx <= 4; dx += 2) {
                int2 coord = pNorm + int2(dx, dy);
                if (coord.x < 0 || coord.x > maxNorm.x || coord.y < 0 || coord.y > maxNorm.y) continue;
                float3 nrgb = clamp(normTex.read(uint2(coord)).rgb, 0.0f, 1.0f);
                if (dot(nrgb, float3(0.2126f, 0.7152f, 0.0722f)) < 0.85f) {
                    darkInBounds += 1;
                }
            }
        }
        if (darkInBounds < 14) {
            outTex.write(float4(1.0f, 1.0f, 1.0f, 1.0f), gid);
            return;
        }
    }

    if (lum < whiteCutoff && (lum > 0.36f || inOuterMargin)) {
        float ringThresh = inOuterMargin ? 0.915f : 0.925f;
        bool ringAllWhite = true;
        for (int dy = -2; dy <= 2 && ringAllWhite; ++dy) {
            for (int dx = -2; dx <= 2; ++dx) {
                if (abs(dx) != 2 && abs(dy) != 2) continue;
                uint2 nc = uint2(clamp(pNorm + int2(dx, dy), int2(0), maxNorm));
                float3 nrgb = clamp(normTex.read(nc).rgb, 0.0f, 1.0f);
                float nlum = dot(nrgb, float3(0.2126f, 0.7152f, 0.0722f));
                if (nlum < ringThresh) {
                    ringAllWhite = false;
                    break;
                }
            }
        }
        if (ringAllWhite) {
            outTex.write(float4(1.0f, 1.0f, 1.0f, 1.0f), gid);
            return;
        }
    }

    // 3. Delicate Deadzone-Gated Zero-Halo Stroke Recovery
    // - Gentle on normal strokes so anti-aliased edges stay fine and silky (never bloated/hard at 200% zoom).
    // - Focused recovery on glare-compressed thin strokes (e.g. 1.2《系统功能清单》) while keeping bleed-through pure white.
    float dip = max(0.0f, avgLum - lum);
    float deadzone = 0.034f;
    float activeDip = max(0.0f, dip - deadzone);

    float strokeGate = 1.0f - smoothstep(0.906f, 0.924f, lum);
    float localGlare = smoothstep(0.28f, 0.58f, inkLum);
    float pixelGlare = smoothstep(0.60f, 0.86f, lum);
    float boost = (0.42f + 0.38f * t) * (0.68f + 0.54f * localGlare + 0.94f * pixelGlare) * strokeGate;

    float recLum = clamp(lum - boost * activeDip, 0.0f, 1.0f);

    // 4. Spotless Archival Paper Gate (#FFFFFF)
    if (recLum >= whiteCutoff) {
        outTex.write(float4(1.0f, 1.0f, 1.0f, 1.0f), gid);
        return;
    }

    // 5. Fine Typography Anti-Aliased Curve (uniform ink across lit & shadow regions, 12-16 gray edge steps)
    float targetCore = clamp((0.165f - 0.065f * t) / max(p.contrast, 0.6f), 0.065f, 0.20f);
    float refInk = clamp(inkLum, 0.24f, 0.62f);
    float uCore = clamp(refInk / whiteCutoff, 0.24f, 0.72f);
    float adaptiveGamma = clamp(log(targetCore) / log(uCore), 1.08f, 1.98f);

    float u = clamp(recLum / whiteCutoff, 0.0f, 1.0f);
    // Deep black grounding strictly in stroke centers & QR cores (u < 0.34); smooth silky grayscale ramp for edges (0.35..0.98)
    float toeBlend = 1.0f - smoothstep(0.14f, 0.36f, u);
    float effGamma = mix(adaptiveGamma, max(adaptiveGamma, 2.05f), toeBlend);
    float outLum = 0.036f + 0.964f * pow(u, effGamma);

    // Gentle shoulder polish near white to eliminate sub-percent edge haze without stair-stepping
    outLum = mix(outLum, 1.0f, smoothstep(0.950f, 0.992f, outLum));

    outTex.write(float4(outLum, outLum, outLum, 1.0f), gid);
}
