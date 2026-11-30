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

static inline float meineSilkHeight(float2 q, float t) {
    float w1 = sin(q.x * 1.95 - q.y * 1.35 + t * 0.85);
    float w2 = cos(q.x * 1.30 + q.y * 2.15 - t * 0.65 + w1 * 0.95);
    float2 warped = q + float2(w1 * 0.34, w2 * 0.34);
    float ridge1 = sin(warped.x * 2.65 - warped.y * 1.85 + t * 0.50);
    float ridge2 = cos(warped.x * 1.55 + warped.y * 2.75 - t * 0.42 + ridge1 * 0.78);
    float ripple = sin((warped.x * 3.80 - warped.y * 2.90) + ridge2 * 1.10 - t * 0.35);
    return 0.48 * ridge1 + 0.34 * ridge2 + 0.18 * ripple;
}

/// Liquid Metallic Satin Silk Shader (Pearl Opal, Liquid Silver, Champagne Gold, Rose Gold).
/// Uses domain-warped heightfield silk drapery + analytical surface normals + dual-lobe metallic Blinn-Phong specular
/// + thin-film opal rainbow refraction + fine crystalline silver mica shimmer.
[[ stitchable ]] half4 meineMetallicSilk(
    float2 position,
    half4 currentColor,
    float2 size,
    float time,
    half4 baseCol,
    half4 midCol,
    half4 shadowCol,
    half4 specularCol,
    float iridescence,
    float shimmer
) {
    float2 safeSize = max(size, float2(1.0, 1.0));
    float2 uv = position / safeSize;
    float aspect = safeSize.x / safeSize.y;
    float2 p = float2((uv.x - 0.5) * aspect, uv.y - 0.5) * 2.15;

    float t = time * 0.20;

    float eps = 0.014;
    float hC = meineSilkHeight(p, t);
    float hX = meineSilkHeight(p + float2(eps, 0.0), t);
    float hY = meineSilkHeight(p + float2(0.0, eps), t);

    // Analytical normal from silk fold gradient
    float3 normal = normalize(float3((hC - hX) * 26.0, (hC - hY) * 26.0, 1.0));
    float3 viewDir = float3(0.0, 0.0, 1.0);
    float3 light1 = normalize(float3(0.48, -0.58, 0.66));
    float3 light2 = normalize(float3(-0.62, 0.44, 0.65));

    float ndl1 = clamp(dot(normal, light1), 0.0, 1.0);
    float ndv = clamp(dot(normal, viewDir), 0.0, 1.0);

    // Dual-lobe anisotropic metallic specular (broad satin glow + sharp glossy crest highlight)
    float3 half1 = normalize(light1 + viewDir);
    float3 half2 = normalize(light2 + viewDir);
    float specBroad = pow(clamp(dot(normal, half1), 1e-4, 1.0), 5.0);
    float specSharp = pow(clamp(dot(normal, half1), 1e-4, 1.0), 26.0);
    float specRim = pow(clamp(dot(normal, half2), 1e-4, 1.0), 10.0);
    float fresnel = pow(max(1.0 - ndv, 1e-4), 2.2);

    // Rich satin tone mapping from deep fold valley -> luminous silk midtone -> specular crest
    float foldVal = clamp(0.5 + 0.42 * hC + 0.24 * ndl1, 0.0, 1.0);
    float3 col = mix(float3(shadowCol.rgb), float3(midCol.rgb), smoothstep(0.08, 0.62, foldVal));
    col = mix(col, float3(baseCol.rgb), smoothstep(0.42, 0.88, foldVal * 0.75 + specBroad * 0.45));

    // Secondary cool/warm grazing sheen for true silk depth (Rose Gold & Champagne Gold)
    col = mix(col, float3(specularCol.rgb), clamp(specBroad * 0.34 + specSharp * 0.72 + specRim * 0.20, 0.0, 0.88));

    // Physical thin-film pearlescent rainbow caustics (Pearl Opal & Rose Opal)
    if (iridescence > 0.01) {
        float filmPhase = (1.0 - ndv) * 6.8 + hC * 3.1 + (p.x - p.y) * 1.15 + t * 0.55;
        float3 prism = 0.56 + 0.44 * cos(filmPhase + float3(0.0, 2.094, 4.188));
        float causticMask = smoothstep(0.18, 0.92, fresnel * 0.85 + specBroad * 0.55 + specRim * 0.45);
        col = mix(col, mix(col, prism, 0.56), causticMask * clamp(iridescence, 0.0, 1.0) * 0.68);
    }

    // Subtle crystalline metallic mica micro-shimmer along bright crests (Liquid Silver)
    if (shimmer > 0.01) {
        float2 cell = floor(position * 0.42);
        float hash = fract(sin(dot(cell, float2(127.1, 311.7))) * 43758.5453);
        float twinkle = 0.5 + 0.5 * sin(hash * 62.8318 + time * 1.65 + (p.x + p.y) * 4.0);
        float glint = smoothstep(0.955, 0.998, hash) * twinkle * (0.28 + 0.72 * (specBroad + specSharp));
        col += float3(specularCol.rgb) * glint * clamp(shimmer, 0.0, 1.0) * 0.78;
    }

    return half4(half3(clamp(col, 0.03, 0.99)), 1.0h);
}


