#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>

using namespace metal;

/// Smart Invert Shader for night manga reading:
/// Inverts near-achromatic white/gray paper backgrounds to OLED-safe dark tones
/// while detecting and preserving skin tones and saturated color artwork.
[[ stitchable ]] half4 meineSmartInvert(float2 position, half4 color, float strength) {
    if (strength <= 0.001 || color.a <= 0.001h) {
        return color;
    }

    float3 rgb = float3(color.rgb) / max(float(color.a), 0.0001);
    float maxC = max(rgb.r, max(rgb.g, rgb.b));
    float minC = min(rgb.r, min(rgb.g, rgb.b));
    float delta = maxC - minC;
    float sat = (maxC > 0.0001) ? (delta / maxC) : 0.0;

    float hue = 0.0;
    if (delta > 0.0001) {
        if (maxC == rgb.r) {
            hue = 60.0 * fmod(((rgb.g - rgb.b) / delta) + 6.0, 6.0);
        } else if (maxC == rgb.g) {
            hue = 60.0 * (((rgb.b - rgb.r) / delta) + 2.0);
        } else {
            hue = 60.0 * (((rgb.r - rgb.g) / delta) + 4.0);
        }
    }

    bool isSkinHue = (hue >= 4.0 && hue <= 48.0) && (sat >= 0.12 && sat <= 0.72) && (maxC >= 0.25);
    float colorProtection = smoothstep(0.14, 0.34, sat);
    if (isSkinHue) {
        colorProtection = max(colorProtection, 0.88);
    }

    float3 inverted = float3(1.0) - rgb;
    inverted = mix(float3(0.047, 0.055, 0.071), float3(0.94, 0.95, 0.97), inverted);

    float3 preserved = rgb * 0.88;
    float3 target = mix(inverted, preserved, colorProtection);
    float3 finalRGB = mix(rgb, target, clamp(strength, 0.0, 1.0));

    return half4(half3(finalRGB * float(color.a)), color.a);
}

/// 5-tap GPU Unsharp Mask filter with premultiplied-alpha preservation for crisp manga linework.
[[ stitchable ]] half4 meineEnhanceSharpen(float2 position, SwiftUI::Layer layer, float amount) {
    half4 center = layer.sample(position);
    if (amount <= 0.001 || center.a <= 0.001h) {
        return center;
    }

    half4 n = layer.sample(position + float2(0.0, -1.0));
    half4 s = layer.sample(position + float2(0.0, 1.0));
    half4 e = layer.sample(position + float2(1.0, 0.0));
    half4 w = layer.sample(position + float2(-1.0, 0.0));

    half4 blur = (n + s + e + w + center * 2.0h) / 6.0h;
    half3 centerStraight = center.rgb / max(center.a, 0.0001h);
    half3 blurStraight = blur.rgb / max(blur.a, 0.0001h);
    half3 detail = centerStraight - blurStraight;
    half3 sharpened = clamp(centerStraight + detail * half(clamp(amount, 0.0, 2.2)), 0.0h, 1.0h);

    half3 contrasted = clamp((sharpened - 0.5h) * half(1.0 + 0.14 * amount) + 0.5h, 0.0h, 1.0h);
    return half4(contrasted * center.a, center.a);
}

/// 120fps Fluid Mesh Gradient Shader for Audio Player dynamic lyrics backdrop.
[[ stitchable ]] half4 meineFluidMesh(
    float2 position,
    half4 currentColor,
    float2 size,
    float time,
    half4 c0,
    half4 c1,
    half4 c2,
    half4 c3
) {
    float2 safeSize = max(size, float2(1.0, 1.0));
    float2 uv = position / safeSize;

    float t = time * 0.28;
    float2 p = uv * 2.0 - 1.0;

    float w1 = sin(p.x * 2.2 + t * 1.15) * cos(p.y * 1.9 - t * 0.85);
    float w2 = cos(p.x * 1.6 - t * 0.72 + w1 * 0.9) * sin(p.y * 2.4 + t * 0.95);
    float2 warped = uv + 0.22 * float2(w1, w2);

    float mX = smoothstep(-0.15, 1.15, warped.x);
    float mY = smoothstep(-0.15, 1.15, warped.y);

    half3 topMix = mix(c0.rgb, c1.rgb, half(mX));
    half3 botMix = mix(c2.rgb, c3.rgb, half(mX));
    half3 col = mix(topMix, botMix, half(mY));

    float sheen = 0.06 * sin((warped.x + warped.y) * 5.0 - t * 1.4);
    col = clamp(col + half3(sheen), 0.02h, 0.96h);

    return half4(col, 1.0h);
}

/// Liquid Metallic Satin Silk Shader (Pearl Opal, Liquid Silver, Champagne Gold, Rose Gold).
/// Generates soft flowing drapery folds, anisotropic metallic specular highlights, and optional pearlescent iridescence.
[[ stitchable ]] half4 meineMetallicSilk(
    float2 position,
    half4 currentColor,
    float2 size,
    float time,
    half4 baseCol,
    half4 midCol,
    half4 shadowCol,
    half4 specularCol,
    float iridescence
) {
    float2 safeSize = max(size, float2(1.0, 1.0));
    float2 uv = position / safeSize;
    float aspect = safeSize.x / safeSize.y;
    float2 p = float2((uv.x - 0.5) * aspect, uv.y - 0.5) * 2.2;

    float t = time * 0.22;

    // Layered satin silk drapery wave coordinates
    float f1 = sin(p.x * 2.35 + p.y * 1.75 + t * 0.9);
    float f2 = cos(p.x * 1.65 - p.y * 2.45 - t * 0.72 + f1 * 0.85);
    float f3 = sin((p.x + p.y) * 3.4 - t * 0.55 + f2 * 0.95);
    float fold = 0.5 + 0.26 * f1 + 0.16 * f2 + 0.08 * f3;

    // Approximate surface ridge slope for satin anisotropic specular sheen
    float ridge = sin((p.x * 2.9 - p.y * 2.1) + f1 * 1.15 + f2 * 0.8 + t * 0.6);
    float spec = pow(clamp(0.5 + 0.5 * ridge, 0.0, 1.0), 3.4);
    float softGlow = pow(clamp(fold, 0.0, 1.0), 1.6);

    float3 col = mix(float3(shadowCol.rgb), float3(midCol.rgb), smoothstep(0.18, 0.72, fold));
    col = mix(col, float3(baseCol.rgb), smoothstep(0.45, 0.92, softGlow));
    col = mix(col, float3(specularCol.rgb), spec * 0.52);

    // Subtle pearlescent / opal rainbow Fresnel dispersion when iridescence > 0
    if (iridescence > 0.01) {
        float phase = (p.x * 2.1 + p.y * 1.8 + f2 * 1.4) * 2.4 + t * 0.8;
        float3 pearl = 0.5 + 0.5 * cos(phase + float3(0.0, 2.094, 4.188));
        float fresnel = smoothstep(0.25, 0.95, spec + abs(f3) * 0.35);
        col = mix(col, mix(col, pearl, 0.42), fresnel * clamp(iridescence, 0.0, 1.0) * 0.55);
    }

    return half4(half3(clamp(col, 0.03, 0.99)), 1.0h);
}

