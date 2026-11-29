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

    // Hue in [0, 360)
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

    // Preserve human skin tones (warm peach/tan hues) and vivid colored panels
    bool isSkinHue = (hue >= 4.0 && hue <= 48.0) && (sat >= 0.12 && sat <= 0.72) && (maxC >= 0.25);
    float colorProtection = smoothstep(0.14, 0.34, sat);
    if (isSkinHue) {
        colorProtection = max(colorProtection, 0.88);
    }

    // Invert luminance cleanly for monochrome / paper regions
    float3 inverted = float3(1.0) - rgb;
    // Soften pure black inversion floor to calm OLED charcoal (#0C0E12)
    inverted = mix(float3(0.047, 0.055, 0.071), float3(0.94, 0.95, 0.97), inverted);

    // For preserved color regions, gently dim peak highlights so they sit comfortably at night
    float3 preserved = rgb * 0.88;
    float3 target = mix(inverted, preserved, colorProtection);
    float3 finalRGB = mix(rgb, target, clamp(strength, 0.0, 1.0));

    return half4(half3(finalRGB * float(color.a)), color.a);
}

/// 5-tap GPU Unsharp Mask filter to crisp up scanned manga linework.
[[ stitchable ]] half4 meineEnhanceSharpen(float2 position, SwiftUI::Layer layer, float amount) {
    half4 center = layer.sample(position);
    if (amount <= 0.001) {
        return center;
    }

    half4 n = layer.sample(position + float2(0.0, -1.0));
    half4 s = layer.sample(position + float2(0.0, 1.0));
    half4 e = layer.sample(position + float2(1.0, 0.0));
    half4 w = layer.sample(position + float2(-1.0, 0.0));

    half4 blur = (n + s + e + w + center * 2.0h) / 6.0h;
    half4 detail = center - blur;
    half4 sharpened = center + detail * half(clamp(amount, 0.0, 2.2));

    // Mild micro-contrast enhancement for crisp black ink
    half3 contrasted = clamp((sharpened.rgb - 0.5h) * half(1.0 + 0.14 * amount) + 0.5h, 0.0h, 1.0h);
    return half4(contrasted, center.a);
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

    // Gentle multi-harmonic domain warp for silky liquid silk motion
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

    // Subtle organic sheen wave
    float sheen = 0.06 * sin((warped.x + warped.y) * 5.0 - t * 1.4);
    col = clamp(col + half3(sheen), 0.02h, 0.96h);

    return half4(col, 1.0h);
}
