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

static inline float meineHash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

/// 120fps GPU Matrix Digital Rain Shader (crisp procedural 5x5 glyph columns + phosphor glowing heads + subtle CRT scanlines).
[[ stitchable ]] half4 meineMatrixRain(
    float2 position,
    half4 currentColor,
    float2 size,
    float time,
    half4 headCol,
    half4 trailCol
) {
    float2 safeSize = max(size, float2(1.0, 1.0));
    float cell = 13.0;
    float2 grid = position / cell;
    float2 colId = floor(grid);
    float2 local = fract(grid);

    float colSeed = meineHash21(float2(colId.x, 19.73));
    float speed = 4.2 + colSeed * 7.8;
    float cycleLen = 20.0 + floor(meineHash21(float2(colId.x, 73.11)) * 22.0);
    float yStream = grid.y - time * speed - colSeed * 41.0;
    float streamPos = fract(-yStream / cycleLen);

    // Distance behind bright leading rain drop (0 = bright phosphor head, 1 = faded tail)
    float tail = clamp(streamPos, 0.0, 1.0);
    float headGlow = 1.0 - smoothstep(0.0, 0.08, tail);
    float trailFade = pow(max(1.0 - tail, 1e-4), 2.35) * (1.0 - smoothstep(0.05, 0.95, tail));

    // Procedural 5x5 digital cyber glyph inside each cell (mutates subtly over time)
    float2 sub = floor(local * 5.0);
    float margin = step(0.10, local.x) * step(local.x, 0.90) * step(0.08, local.y) * step(local.y, 0.92);
    float tick = floor(time * (3.0 + colSeed * 4.5) + colId.y * 0.37);
    float glyphSeed = meineHash21(float2(colId.x * 17.0 + sub.x * 3.1, colId.y * 31.0 + sub.y * 5.7 + tick * 0.13));
    float glyphOn = step(0.46, glyphSeed) * margin;

    // Subtle dark obsidian backdrop with soft column bloom + CRT scanline depth
    float scanline = 0.90 + 0.10 * sin(position.y * 1.65);
    float3 baseBg = float3(0.014, 0.024, 0.022) + float3(trailCol.rgb) * trailFade * 0.10;
    float3 glyphRGB = mix(float3(trailCol.rgb), float3(headCol.rgb), headGlow);
    float3 col = baseBg + glyphRGB * glyphOn * (trailFade * 0.92 + headGlow * 1.15);
    col += float3(headCol.rgb) * headGlow * 0.24;

    // Soft center vignette keeps foreground templates & lyrics crisp and legible
    float2 uv = position / safeSize;
    float centerDist = length((uv - 0.5) * float2(1.0, 1.2));
    float vignette = mix(0.62, 1.0, smoothstep(0.18, 0.78, centerDist));
    col *= vignette * scanline;

    return half4(half3(clamp(col, 0.01, 0.98)), 1.0h);
}

/// 120fps Hollow Gradient Aura Shader (deep obsidian hollow core framed by breathing iridescent orbital halo & edge glow).
[[ stitchable ]] half4 meineHollowGradient(
    float2 position,
    half4 currentColor,
    float2 size,
    float time,
    half4 c0,
    half4 c1,
    half4 c2
) {
    float2 safeSize = max(size, float2(1.0, 1.0));
    float2 uv = position / safeSize;
    float aspect = safeSize.x / safeSize.y;
    float2 centered = float2((uv.x - 0.5) * aspect, uv.y - 0.5);

    float t = time * 0.42;
    float angle = atan2(centered.y, centered.x);
    float radial = length(centered);

    // Organic breathing wobble around the hollow ring perimeter
    float wobble = 0.028 * sin(angle * 3.0 + t * 1.4) + 0.018 * cos(angle * 5.0 - t * 1.1);
    float ringRadius = 0.36 + 0.02 * sin(t * 0.9) + wobble;
    float ringDist = abs(radial - ringRadius);
    float hollowRing = exp(-pow(max(ringDist / 0.085, 1e-4), 1.85));

    // Outer viewport hollow edge aura (bright along edges, deeply hollow in center)
    float2 edgeUV = abs(uv - 0.5) * 2.0;
    float boxDist = length(max(edgeUV - float2(0.42, 0.52), float2(0.0)));
    float perimeterAura = smoothstep(0.08, 0.82, boxDist);

    // Smooth tri-color orbital gradient sweep
    float sweep = 0.5 + 0.5 * sin(angle + t * 0.85 + radial * 2.4);
    float sweep2 = 0.5 + 0.5 * cos(angle * 1.5 - t * 0.65);
    float3 grad = mix(float3(c0.rgb), float3(c1.rgb), sweep);
    grad = mix(grad, float3(c2.rgb), sweep2 * 0.62);

    // Crisp luminous hollow crest highlight
    float coreDark = smoothstep(0.14, 0.34, radial);
    float3 voidBg = float3(0.020, 0.024, 0.038);
    float3 col = voidBg + grad * (hollowRing * 0.78 + perimeterAura * 0.56) * (0.28 + 0.72 * coreDark);
    col += float3(1.0, 0.98, 1.0) * exp(-pow(max(ringDist / 0.018, 1e-4), 1.6)) * 0.24;

    return half4(half3(clamp(col, 0.015, 0.98)), 1.0h);
}

/// 120fps Aurora Starfield Halo Shader (drifting northern-lights silk ribbons + twinkling night micro-stars).
[[ stitchable ]] half4 meineAuroraHalo(
    float2 position,
    half4 currentColor,
    float2 size,
    float time,
    half4 c0,
    half4 c1,
    half4 c2
) {
    float2 safeSize = max(size, float2(1.0, 1.0));
    float2 uv = position / safeSize;
    float t = time * 0.26;

    float3 nightSky = mix(float3(0.024, 0.032, 0.068), float3(0.012, 0.016, 0.030), uv.y);

    // Two flowing aurora curtains (exact symmetric Gaussian bands)
    float wave1 = 0.32 + 0.14 * sin(uv.x * 3.4 + t * 1.1) + 0.06 * cos(uv.x * 7.2 - t * 0.8);
    float d1 = (uv.y - wave1) / 0.15;
    float band1 = exp(-(d1 * d1));
    float curtain1 = 0.55 + 0.45 * sin(uv.x * 11.0 + t * 1.6 + uv.y * 4.0);

    float wave2 = 0.58 + 0.12 * cos(uv.x * 2.8 - t * 0.9) + 0.05 * sin(uv.x * 6.0 + t * 1.2);
    float d2 = (uv.y - wave2) / 0.19;
    float band2 = exp(-(d2 * d2));
    float curtain2 = 0.55 + 0.45 * cos(uv.x * 8.5 - t * 1.3 - uv.y * 3.0);

    float3 col = nightSky;
    col += mix(float3(c0.rgb), float3(c1.rgb), uv.x) * band1 * curtain1 * 0.58;
    col += mix(float3(c1.rgb), float3(c2.rgb), 1.0 - uv.x) * band2 * curtain2 * 0.42;

    // Gentle twinkling micro-stars
    float2 starCell = floor(position / 26.0);
    float starRnd = meineHash21(starCell);
    if (starRnd > 0.90) {
        float2 localStar = fract(position / 26.0) - float2(0.5);
        float d = length(localStar);
        float twinkle = 0.45 + 0.55 * sin(time * (1.8 + starRnd * 3.0) + starRnd * 62.8);
        float star = (1.0 - smoothstep(0.01, 0.14, d)) * twinkle;
        col += float3(0.92, 0.96, 1.0) * star * 0.85;
    }

    return half4(half3(clamp(col, 0.012, 0.98)), 1.0h);
}

/// 120fps Nocturnal Bokeh Orbs Shader (calm, out-of-focus cinematic light bokeh softly breathing behind lyrics).
[[ stitchable ]] half4 meineBokehOrbs(
    float2 position,
    half4 currentColor,
    float2 size,
    float time,
    half4 c0,
    half4 c1,
    half4 c2
) {
    float2 safeSize = max(size, float2(1.0, 1.0));
    float2 uv = position / safeSize;
    float aspect = safeSize.x / safeSize.y;
    float2 p = float2((uv.x - 0.5) * aspect, uv.y - 0.5);

    float t = time * 0.18;
    float3 bgTop = mix(float3(0.025, 0.032, 0.056), float3(c2.rgb) * 0.16, 0.55);
    float3 bgBot = float3(0.012, 0.014, 0.024);
    float3 col = mix(bgTop, bgBot, uv.y);

    // 7 layered soft bokeh discs drifting gently at independent parallax speeds
    for (int i = 0; i < 7; ++i) {
        float fi = float(i);
        float s1 = meineHash21(float2(fi * 3.17, 11.41));
        float s2 = meineHash21(float2(fi * 7.53, 29.87));
        float s3 = meineHash21(float2(fi * 5.91, 47.13));

        float ox = sin(t * (0.55 + s1 * 0.55) + fi * 1.9) * (0.36 * aspect);
        float oy = cos(t * (0.45 + s2 * 0.50) + fi * 2.3) * 0.42;
        float2 center = float2(ox, oy);

        float radius = 0.14 + s3 * 0.18 + 0.02 * sin(t * 1.2 + fi);
        float d = length(p - center);

        // Soft bokeh disc with subtle luminous rim (strictly ascending smoothstep)
        float disc = 1.0 - smoothstep(radius * 0.20, radius, d);
        float halo = exp(-pow(max(d / max(radius * 1.35, 0.02), 1e-4), 2.0)) * 0.45;
        float rim = (1.0 - smoothstep(0.0, radius * 0.26, abs(d - radius * 0.72))) * 0.16;

        float3 orbCol = mix(float3(c0.rgb), float3(c1.rgb), s1);
        orbCol = mix(orbCol, float3(c2.rgb), s2 * 0.55);
        float breathe = 0.62 + 0.38 * sin(t * (1.1 + s2) + fi * 1.4);

        col += orbCol * (disc * 0.24 + halo * 0.28 + rim) * breathe;
    }

    // Subtle dark vignette for effortless lyric legibility
    float vig = 1.0 - smoothstep(0.35, 1.05, length((uv - 0.5) * float2(1.0, 1.15)));
    col *= (0.72 + 0.28 * vig);

    return half4(half3(clamp(col, 0.012, 0.96)), 1.0h);
}

/// 120fps Cosmic Nebula Mist Shader (ultra-calm multi-octave drifting mist clouds & gentle ambient glow).
[[ stitchable ]] half4 meineNebulaMist(
    float2 position,
    half4 currentColor,
    float2 size,
    float time,
    half4 c0,
    half4 c1,
    half4 c2
) {
    float2 safeSize = max(size, float2(1.0, 1.0));
    float2 uv = position / safeSize;
    float aspect = safeSize.x / safeSize.y;
    float2 q = float2((uv.x - 0.5) * aspect, uv.y - 0.5) * 1.85;

    float t = time * 0.14;
    float f1 = sin(q.x * 1.8 + t) * cos(q.y * 1.6 - t * 0.8);
    float2 wq = q + float2(f1 * 0.42, cos(q.x * 1.4 - q.y * 1.7 + t * 0.7) * 0.42);
    float f2 = sin(wq.x * 2.6 - wq.y * 2.1 + t * 0.65);
    float f3 = cos(wq.x * 3.8 + wq.y * 3.2 - t * 0.50 + f2 * 0.85);

    float mistA = smoothstep(-0.65, 0.85, 0.55 * f1 + 0.45 * f2);
    float mistB = smoothstep(-0.55, 0.90, 0.50 * f2 + 0.50 * f3);

    float3 deepVoid = float3(0.018, 0.022, 0.042);
    float3 col = deepVoid;
    col = mix(col, float3(c0.rgb) * 0.56, mistA * 0.72);
    col = mix(col, float3(c1.rgb) * 0.52, mistB * 0.58);
    col += float3(c2.rgb) * smoothstep(0.30, 0.98, mistA * mistB) * 0.34;

    return half4(half3(clamp(col, 0.014, 0.94)), 1.0h);
}

/// 120fps Liquid Prism Wave Shader (gentle translucent optical caustics gliding across midnight glass).
[[ stitchable ]] half4 meinePrismWave(
    float2 position,
    half4 currentColor,
    float2 size,
    float time,
    half4 c0,
    half4 c1,
    half4 c2
) {
    float2 safeSize = max(size, float2(1.0, 1.0));
    float2 uv = position / safeSize;
    float t = time * 0.24;

    float3 col = mix(float3(0.018, 0.024, 0.044), float3(0.010, 0.014, 0.026), uv.y);

    // Three intersecting silky optical ribbon waves
    for (int i = 0; i < 3; ++i) {
        float fi = float(i);
        float phase = t * (0.85 + fi * 0.22) + fi * 2.1;
        float centerY = 0.24 + fi * 0.26
            + 0.11 * sin(uv.x * (2.6 + fi * 0.8) + phase)
            + 0.045 * cos(uv.x * (5.2 - fi * 0.6) - phase * 0.75);
        float dist = abs(uv.y - centerY);
        float ribbon = exp(-pow(max(dist / (0.11 + fi * 0.02), 1e-4), 1.65));
        float crest = exp(-pow(max(dist / 0.024, 1e-4), 1.5)) * 0.22;

        float3 tint = (i == 0) ? float3(c0.rgb) : ((i == 1) ? float3(c1.rgb) : float3(c2.rgb));
        float shimmer = 0.72 + 0.28 * sin(uv.x * 6.5 - phase * 1.1);
        col += tint * ribbon * shimmer * 0.44 + mix(tint, float3(1.0), 0.45) * crest;
    }

    return half4(half3(clamp(col, 0.012, 0.96)), 1.0h);
}

/// Cyberpunk Tactical Grid + Drifting Ice-Cyan Scanline Shader (cold obsidian & razor-sharp HUD geometry).
[[ stitchable ]] half4 meineCyberGrid(
    float2 position,
    half4 currentColor,
    float2 size,
    float time,
    half4 accentCol,
    half4 iceCol
) {
    float2 safeSize = max(size, float2(1.0, 1.0));
    float2 uv = position / safeSize;
    float aspect = safeSize.x / safeSize.y;

    float3 baseTint = mix(float3(0.016, 0.028, 0.052), clamp(float3(currentColor.rgb) * 0.42, float3(0.0), float3(0.14)), 0.45);
    float3 col = mix(baseTint, baseTint * 0.58, uv.y);

    float2 cell = fract(position / 44.0);
    float lineX = 1.0 - smoothstep(0.0, 0.032, min(cell.x, 1.0 - cell.x));
    float lineY = 1.0 - smoothstep(0.0, 0.032, min(cell.y, 1.0 - cell.y));
    float grid = max(lineX, lineY);
    float edgeMask = 0.22 + 0.78 * smoothstep(0.18, 0.72, length((uv - float2(0.5, 0.45)) * float2(1.0, 1.1)));
    col += float3(accentCol.rgb) * grid * 0.085 * edgeMask;

    if (uv.y > 0.62) {
        float py = max(uv.y - 0.56, 0.02);
        float z = 0.32 / py;
        float px = (uv.x - 0.5) * aspect * z;
        float pz = z + time * 0.35;
        float2 pCell = fract(float2(px * 1.45, pz * 1.45));
        float pGrid = max(
            1.0 - smoothstep(0.0, 0.05, min(pCell.x, 1.0 - pCell.x)),
            1.0 - smoothstep(0.0, 0.05, min(pCell.y, 1.0 - pCell.y))
        );
        float horizonFade = smoothstep(0.62, 0.92, uv.y);
        col += float3(iceCol.rgb) * pGrid * horizonFade * 0.14;
    }

    float scanY = fract(time * 0.09);
    float scanDist = abs(uv.y - scanY);
    float scanBeam = exp(-scanDist * 58.0) * 0.14 + exp(-scanDist * 14.0) * 0.035;
    col += float3(accentCol.rgb) * scanBeam;

    float raster = 0.97 + 0.03 * sin(position.y * 1.6);
    col *= raster;

    float topGlow = exp(-length((uv - float2(0.14, 0.04)) * float2(1.4, 2.2)) * 2.4);
    float brGlow = exp(-length((uv - float2(0.88, 0.94)) * float2(1.5, 2.0)) * 2.6);
    col += float3(accentCol.rgb) * topGlow * 0.13 + float3(iceCol.rgb) * brGlow * 0.10;

    return half4(half3(clamp(col, 0.008, 0.96)), 1.0h);
}

/// Y3K Liquid Mercury & Holographic Chrome Shader (sculpted glossy liquid metal folds + thin-film prism caustics).
[[ stitchable ]] half4 meineY3KMercury(
    float2 position,
    half4 currentColor,
    float2 size,
    float time,
    half4 darkMetal,
    half4 chromeMid,
    half4 specHighlight
) {
    float2 safeSize = max(size, float2(1.0, 1.0));
    float2 uv = position / safeSize;
    float aspect = safeSize.x / safeSize.y;
    float2 p = float2((uv.x - 0.5) * aspect, uv.y - 0.5) * 2.15;
    float t = time * 0.24;

    float w1 = sin(p.x * 2.1 + t) * cos(p.y * 1.9 - t * 0.85);
    float w2 = cos(p.x * 3.0 - p.y * 2.4 + t * 0.72);
    float2 q = p + float2(w1, w2) * 0.34;
    float h = sin(q.x * 2.6 - t * 0.65) * cos(q.y * 2.3 + t * 0.55)
            + 0.45 * sin((q.x + q.y) * 3.8 - t * 0.9);

    float eps = 0.035;
    float hx = sin((q.x + eps) * 2.6 - t * 0.65) * cos(q.y * 2.3 + t * 0.55)
             + 0.45 * sin(((q.x + eps) + q.y) * 3.8 - t * 0.9);
    float hy = sin(q.x * 2.6 - t * 0.65) * cos((q.y + eps) * 2.3 + t * 0.55)
             + 0.45 * sin((q.x + (q.y + eps)) * 3.8 - t * 0.9);
    float3 normal = normalize(float3((h - hx) * 7.5, (h - hy) * 7.5, 1.0));

    float3 viewDir = float3(0.0, 0.0, 1.0);
    float3 lightA = normalize(float3(0.42 * cos(t * 0.5) + 0.25, -0.55, 0.78));
    float3 lightB = normalize(float3(-0.52, 0.48, 0.70));

    float diff = clamp(dot(normal, lightA) * 0.55 + dot(normal, lightB) * 0.35 + 0.32, 0.0, 1.0);
    float specA = pow(max(dot(normal, normalize(lightA + viewDir)), 0.0), 48.0);
    float specB = pow(max(dot(normal, normalize(lightB + viewDir)), 0.0), 26.0);

    float fresnel = pow(1.0 - max(dot(normal, viewDir), 0.0), 2.4);
    float phase = h * 2.6 + uv.x * 2.2 - uv.y * 1.6 + t * 0.8;
    float3 prism = 0.52 + 0.48 * cos(phase + float3(0.0, 2.094, 4.188));

    float3 base = mix(float3(darkMetal.rgb), float3(chromeMid.rgb), smoothstep(0.18, 0.88, diff));
    base += prism * fresnel * 0.24;
    base += float3(specHighlight.rgb) * (specA * 0.52 + specB * 0.22);

    float vig = 1.0 - smoothstep(0.32, 1.08, length((uv - float2(0.5, 0.48)) * float2(1.0, 1.1)));
    base *= (0.72 + 0.28 * vig);

    return half4(half3(clamp(base, 0.015, 0.96)), 1.0h);
}

/// Frutiger Aero Sunlit Aqua Caustics & Drifting Glass Bubbles Shader (2007 glossy eco-sky atmosphere).
[[ stitchable ]] half4 meineAeroCaustics(
    float2 position,
    half4 currentColor,
    float2 size,
    float time,
    half4 skyTop,
    half4 aquaMid,
    half4 emeraldGlow
) {
    float2 safeSize = max(size, float2(1.0, 1.0));
    float2 uv = position / safeSize;
    float aspect = safeSize.x / safeSize.y;
    float t = time * 0.22;

    float3 col = mix(float3(skyTop.rgb), float3(aquaMid.rgb), smoothstep(0.0, 0.72, uv.y));
    float emeraldMask = smoothstep(0.42, 1.0, uv.y) * (0.4 + 0.6 * smoothstep(0.0, 0.85, uv.x));
    col = mix(col, float3(emeraldGlow.rgb), emeraldMask * 0.34);

    float2 p = float2(uv.x * aspect, uv.y) * 3.8;
    float c1 = sin(p.x * 1.4 + t + cos(p.y * 1.3 - t * 0.8));
    float c2 = cos(p.x * 1.9 - p.y * 1.6 + t * 0.65);
    float caustic = pow(clamp(0.5 + 0.5 * (c1 * c2), 0.0, 1.0), 4.0);
    col += float3(0.85, 0.97, 1.0) * caustic * 0.16;

    float arch = smoothstep(0.58, 0.0, uv.y + 0.08 * sin(uv.x * 3.5 + t * 0.7));
    col += float3(1.0, 1.0, 1.0) * arch * 0.14;

    for (int i = 0; i < 3; i++) {
        float fi = float(i);
        float bx = fract(0.22 + fi * 0.31 + 0.04 * sin(t * 0.7 + fi * 2.1));
        float by = fract(0.82 - fi * 0.28 - t * (0.045 + fi * 0.015));
        float2 d = float2((uv.x - bx) * aspect, uv.y - by);
        float r = 0.085 + fi * 0.025;
        float dist = length(d);
        float rim = smoothstep(r * 0.72, r, dist) * (1.0 - smoothstep(r, r + 0.012, dist));
        float spec = exp(-length(d - float2(-r * 0.32, -r * 0.32)) * 28.0);
        col += float3(0.95, 1.0, 1.0) * (rim * 0.36 + spec * 0.45);
    }

    return half4(half3(clamp(col, 0.0, 1.0)), 1.0h);
}

/// Neo-Brutal Warm Archival Poster Paper + Subtle Animated Bauhaus Halftone Wave Shader.
[[ stitchable ]] half4 meineBrutalHalftone(
    float2 position,
    half4 currentColor,
    float2 size,
    float time,
    half4 paperBase,
    half4 inkDot,
    half4 accentPop
) {
    float2 safeSize = max(size, float2(1.0, 1.0));
    float2 uv = position / safeSize;

    float3 col = float3(paperBase.rgb);
    float2 gridPos = fract(position / 18.0) - 0.5;
    float wave = 0.5 + 0.5 * sin(uv.x * 4.2 + uv.y * 3.1 - time * 0.45);
    float radius = mix(0.06, 0.145, wave * smoothstep(0.15, 0.95, uv.y));
    float dotMask = 1.0 - smoothstep(radius - 0.03, radius + 0.03, length(gridPos));

    col = mix(col, float3(inkDot.rgb), dotMask * 0.065);

    float cornerBand = smoothstep(0.76, 0.78, uv.x - uv.y * 0.42);
    col = mix(col, float3(accentPop.rgb), cornerBand * 0.075);

    return half4(half3(clamp(col, 0.0, 1.0)), 1.0h);
}

/// Art Deco Deep Emerald-Obsidian + Breathing Golden Geometric Sunburst Rays Shader.
[[ stitchable ]] half4 meineDecoSunburst(
    float2 position,
    half4 currentColor,
    float2 size,
    float time,
    half4 emeraldDark,
    half4 goldWarm,
    half4 goldBright
) {
    float2 safeSize = max(size, float2(1.0, 1.0));
    float2 uv = position / safeSize;
    float aspect = safeSize.x / safeSize.y;
    float2 origin = float2(0.5, 0.16);
    float2 d = float2((uv.x - origin.x) * aspect, uv.y - origin.y);
    float dist = length(d);
    float angle = atan2(d.y, d.x);

    float3 col = mix(float3(emeraldDark.rgb) * 1.35, float3(emeraldDark.rgb) * 0.65, uv.y);

    float rays = pow(max(cos(angle * 18.0 + sin(time * 0.18) * 0.15), 0.0), 6.0);
    float rayEnvelope = exp(-dist * 1.45) * (0.65 + 0.35 * sin(time * 0.4));
    col += float3(goldWarm.rgb) * rays * rayEnvelope * 0.22;

    float ringCoord = fract(dist * 5.2 - time * 0.025);
    float ringLine = 1.0 - smoothstep(0.0, 0.032, min(ringCoord, 1.0 - ringCoord));
    col += float3(goldBright.rgb) * ringLine * exp(-dist * 1.8) * 0.11;

    float centerHalo = exp(-dist * 3.0);
    col += float3(goldWarm.rgb) * centerHalo * 0.14;

    return half4(half3(clamp(col, 0.008, 0.96)), 1.0h);
}

/// 1980s Warm Amber-Phosphor CRT Tube Shader (aperture grille, curved glass vignette & rolling sync sweep).
[[ stitchable ]] half4 meineAmberCRT(
    float2 position,
    half4 currentColor,
    float2 size,
    float time,
    half4 tubeBlack,
    half4 phosphorAmber,
    half4 phosphorHot
) {
    float2 safeSize = max(size, float2(1.0, 1.0));
    float2 uv = position / safeSize;
    float2 centered = (uv - 0.5) * 2.0;

    float3 col = float3(tubeBlack.rgb);

    float centerBloom = exp(-dot(centered, centered) * 0.85);
    col += float3(phosphorAmber.rgb) * centerBloom * 0.095;

    float scanline = 0.88 + 0.12 * sin(position.y * 2.1);
    float grille = 0.95 + 0.05 * sin(position.x * 1.5);
    col *= scanline * grille;

    float sweepY = fract(time * 0.11);
    float sweepDist = abs(uv.y - sweepY);
    float sweep = exp(-sweepDist * 42.0) * 0.11 + exp(-sweepDist * 10.0) * 0.03;
    col += float3(phosphorHot.rgb) * sweep;

    float vig = 1.0 - smoothstep(0.55, 1.35, length(centered));
    col *= (0.58 + 0.42 * vig);

    return half4(half3(clamp(col, 0.006, 0.95)), 1.0h);
}

/// Zero-clock Static Anodized Brushed Aluminum Shader for Studio Hi-Fi (horizontal micro-grain + studio bevel light).
[[ stitchable ]] half4 meineBrushedAluminum(
    float2 position,
    half4 currentColor,
    float2 size,
    half4 baseMetal,
    half4 sheenCol
) {
    float2 safeSize = max(size, float2(1.0, 1.0));
    float2 uv = position / safeSize;

    // Fine horizontal anodized brush grain (~1px vertical rows with subtle longitudinal variation)
    float rowHash = meineHash21(float2(floor(position.y * 0.95), 7.31));
    float longStreak = meineHash21(float2(floor(position.x * 0.035), floor(position.y * 0.95)));
    float brush = (rowHash * 0.65 + longStreak * 0.35 - 0.5) * 0.065;

    // Soft studio overhead reflection band across upper-left -> lower-right
    float diag = exp(-pow(max(abs((uv.x * 0.75 + uv.y * 0.55) - 0.52) / 0.34, 1e-4), 2.0));
    float3 col = mix(float3(baseMetal.rgb) * 1.12, float3(baseMetal.rgb) * 0.82, uv.y);
    col += float3(sheenCol.rgb) * (diag * 0.14 + brush);

    // Subtle machined edge vignette
    float vig = 1.0 - smoothstep(0.45, 1.15, length((uv - 0.5) * float2(1.0, 1.08)));
    col *= (0.86 + 0.14 * vig);

    return half4(half3(clamp(col, 0.01, 0.98)), 1.0h);
}

/// Zero-clock Static Swiss Archival Paper & Fine Editorial Grid Shader for Minimal Ink.
[[ stitchable ]] half4 meinePaperGrain(
    float2 position,
    half4 currentColor,
    float2 size,
    half4 paperBase,
    half4 fiberTint
) {
    float2 safeSize = max(size, float2(1.0, 1.0));
    float2 uv = position / safeSize;

    // Tactile cotton-rag fiber grain + hairline Swiss editorial registration rule every 48pt
    float grain = (meineHash21(floor(position * 0.85)) - 0.5) * 0.032;
    float2 gridCell = fract(position / 48.0);
    float ruleX = 1.0 - smoothstep(0.0, 0.024, min(gridCell.x, 1.0 - gridCell.x));
    float ruleY = 1.0 - smoothstep(0.0, 0.024, min(gridCell.y, 1.0 - gridCell.y));
    float rule = max(ruleX, ruleY);

    float3 col = float3(paperBase.rgb) + grain;
    col = mix(col, float3(fiberTint.rgb), rule * 0.038);
    // Warm top-to-bottom subtle archival press tone
    col *= (1.01 - 0.02 * uv.y);

    return half4(half3(clamp(col, 0.01, 0.99)), 1.0h);
}

static inline float meineRoundedBoxSDF(float2 p, float2 halfSize, float radius) {
    float r = clamp(radius, 0.0, min(halfSize.x, halfSize.y));
    float2 q = abs(p) - (halfSize - float2(r));
    return length(max(q, float2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

static inline float2 meineRoundedBoxNormal(float2 p, float2 halfSize, float radius) {
    float r = clamp(radius, 0.0, min(halfSize.x, halfSize.y));
    float2 inner = max(halfSize - float2(r), float2(0.001));
    float2 q = abs(p) - inner;
    float2 sgn = float2(p.x >= 0.0 ? 1.0 : -1.0, p.y >= 0.0 ? 1.0 : -1.0);
    float2 grad;
    if (q.x > 0.0 || q.y > 0.0) {
        grad = normalize(max(q, float2(0.0001))) * sgn;
    } else if (q.x > q.y) {
        grad = float2(sgn.x, 0.0);
    } else {
        grad = float2(0.0, sgn.y);
    }
    return grad;
}

/// Zero-clock Analytical SDF Optical Liquid Glass Rim Shader (inspired by liquidglass.onemorethink.dev & iOS 26).
/// Renders curved Snell bevel Fresnel specular, 3-band inner crystal thickness + TIR dark refractive crease,
/// un-squared prismatic RGB corner dispersion, curved upper meniscus, warm bottom caustic, and interactive press bloom.
[[ stitchable ]] half4 meineLiquidGlassRim(
    float2 position,
    half4 currentColor,
    float2 size,
    float cornerRadius,
    float isDark,
    float intensity,
    float pressGlow
) {
    float2 safeSize = max(size, float2(2.0, 2.0));
    float2 halfSize = safeSize * 0.5;
    float2 p = position - halfSize;
    float2 uv = position / safeSize;

    float d = meineRoundedBoxSDF(p, halfSize, cornerRadius);
    float inside = 1.0 - smoothstep(-0.75, 0.55, d);
    if (inside <= 0.001) {
        return half4(0.0h);
    }

    float2 n = meineRoundedBoxNormal(p, halfSize, cornerRadius);

    // Curved optical bevel profile (Snell refraction slope from liquidglass.onemorethink.dev)
    float bevelWidth = clamp(min(safeSize.x, safeSize.y) * 0.24, 5.5, 18.0);
    float inward = max(-d, 0.0);
    float t = clamp(inward / bevelWidth, 0.0, 1.0);
    float snellSlope = clamp((1.0 - t) / sqrt(max(0.035, t * (2.0 - t))), 0.0, 2.6) / 2.6;

    // Dual-directional optical specular (upper-left key light + lower-right exit caustic + calm flanks)
    float2 lightTopLeft = normalize(float2(-0.56, -0.83));
    float2 lightBotRight = normalize(float2(0.56, 0.83));
    float specTL = pow(max(dot(n, lightTopLeft), 0.0), 1.9);
    float specBR = pow(max(dot(n, lightBotRight), 0.0), 2.5) * 0.62;
    float grazing = 0.20 + 0.80 * max(specTL, specBR);
    float bottomBias = max(dot(n, float2(0.0, 1.0)), 0.0);

    // Crisp outer specular lip + curved Fresnel shoulder + inner subsurface ring
    float lip = 1.0 - smoothstep(0.0, 1.45, abs(d + 0.65));
    float fresnelBand = pow(snellSlope, 1.55) * (1.0 - smoothstep(0.0, 0.92, t));
    float subsurfaceRing = exp(-pow((inward - 4.2) / 2.5, 2.0)) * (0.28 + 0.72 * max(specTL, specBR));

    // Total-Internal-Reflection (TIR) dark refractive groove 2.2pt inside outer lip (creates 3-4mm crystal thickness)
    float tirCrease = exp(-pow((inward - 2.2) / 1.35, 2.0));

    // True 3-channel SDF prismatic dispersion strictly along curved corners (subtle glass optics, never neon)
    float cornerFactor = clamp(abs(n.x * n.y) * 2.2, 0.0, 1.0);
    float lipR = 1.0 - smoothstep(0.0, 1.70, abs(d + 1.15));
    float lipB = 1.0 - smoothstep(0.0, 1.70, abs(d + 0.25));
    float dispPhase = clamp((n.x - n.y) * 1.45, -1.0, 1.0);
    float3 prismTint = float3(
        1.0 + 0.16 * dispPhase * cornerFactor + 0.10 * (lipR - lip) * cornerFactor,
        1.0 + 0.03 * cornerFactor,
        1.0 - 0.16 * dispPhase * cornerFactor + 0.10 * (lipB - lip) * cornerFactor
    );

    float k = clamp(intensity, 0.0, 1.5);
    float darkMode = clamp(isDark, 0.0, 1.0);

    // Curved upper meniscus catchlight, warm bottom caustic, and interactive press lens bloom
    float meniscus = exp(-max(uv.y, 0.0) * 6.4) * (1.0 - smoothstep(0.04, 0.58, abs(uv.x - 0.5))) * mix(0.28, 0.14, darkMode);
    float bottomCaustic = exp(-max(1.0 - uv.y, 0.0) * 9.5) * (1.0 - smoothstep(0.08, 0.54, abs(uv.x - 0.5))) * mix(0.14, 0.09, darkMode);
    float radialCenter = length((uv - 0.5) * float2(1.0, 1.32));
    float bloom = clamp(pressGlow, 0.0, 1.0) * (1.0 - smoothstep(0.0, 0.85, radialCenter)) * mix(0.28, 0.22, darkMode);

    // Bright specular optical alpha (un-squared!)
    float rimA = (
        lip * mix(0.92, 0.66, darkMode) * grazing +
        fresnelBand * mix(0.28, 0.22, darkMode) * (0.28 + 0.72 * grazing) +
        subsurfaceRing * mix(0.14, 0.11, darkMode)
    ) * k;
    float brightA = clamp(rimA + meniscus + bottomCaustic + bloom, 0.0, 0.94);

    // Straight bright optical color (subtle warm caustic at bottom, prismatic corner whisper)
    float3 causticWarmth = mix(float3(1.0), float3(1.0, 0.97, 0.91), clamp(bottomCaustic * 4.5, 0.0, 0.55));
    float3 brightStraightRGB = clamp(prismTint * causticWarmth, 0.0, 1.0);

    // Dark refractive depth alpha (TIR crease + subtle bottom structural bevel in light mode)
    float tirA = tirCrease * mix(0.16, 0.26, darkMode) * (0.35 + 0.65 * bottomBias) * k;
    float outerBotShade = (1.0 - darkMode) * lip * bottomBias * 0.14 * k;
    float darkA = clamp(tirA + outerBotShade, 0.0, 0.36);
    float3 darkStraightRGB = mix(float3(0.08, 0.14, 0.24), float3(0.01, 0.03, 0.08), darkMode);

    // Porter-Duff bright-over-dark in premultiplied alpha space (each layer premultiplied ONCE!)
    float3 pmBright = brightStraightRGB * brightA;
    float3 pmDark = darkStraightRGB * darkA;
    float3 pmOut = (pmBright + pmDark * (1.0 - brightA)) * inside;
    float outAlpha = clamp((brightA + darkA * (1.0 - brightA)) * inside, 0.0, 0.96);

    return half4(half3(clamp(pmOut, 0.0, outAlpha)), half(outAlpha));
}

/// True Optical Liquid Glass Refraction Lens Shader (`layerEffect`, bounded hero/preview cards only).
/// Implements Snell curved bezel displacement + 1.03x convex dome magnification + 5-tap micro-frost
/// + unpremultiplied RGB IOR chromatic dispersion + 1.25x vibrancy lift + fused Fresnel rim & TIR crease.
[[ stitchable ]] half4 meineLiquidGlassLens(
    float2 position,
    SwiftUI::Layer layer,
    float2 size,
    float cornerRadius,
    float bendStrength,
    float chromaSplit,
    float isDark
) {
    float2 safeSize = max(size, float2(2.0, 2.0));
    float2 halfSize = safeSize * 0.5;
    float2 p = position - halfSize;
    float2 uv = position / safeSize;

    float d = meineRoundedBoxSDF(p, halfSize, cornerRadius);
    if (d > 0.6) {
        return layer.sample(position);
    }

    float inside = 1.0 - smoothstep(-0.75, 0.6, d);
    float2 n = meineRoundedBoxNormal(p, halfSize, cornerRadius);
    float bevelWidth = clamp(min(safeSize.x, safeSize.y) * 0.30, 10.0, 28.0);
    float inward = max(-d, 0.0);
    float t = clamp(inward / bevelWidth, 0.0, 1.0);

    // True Snell optical refraction slope + subtle 1.03x convex center magnification
    float snellSlope = clamp((1.0 - t) / sqrt(max(0.04, t * (2.0 - t))), 0.0, 2.4) / 2.4;
    float2 edgeRefract = -n * snellSlope * clamp(bendStrength, 0.0, 16.0);
    float2 centerDome = -p * 0.028 * smoothstep(0.0, 0.85, t);
    float2 refractOffset = edgeRefract + centerDome;
    float split = clamp(chromaSplit, 0.0, 0.35);

    // Sample RGB at slightly staggered optical IOR offsets + 4-tap micro-frost for crystal clarity
    float2 posR = position + refractOffset * (1.0 + split);
    float2 posG = position + refractOffset;
    float2 posB = position + refractOffset * (1.0 - split);

    half4 sR = layer.sample(posR);
    half4 sG = layer.sample(posG);
    half4 sB = layer.sample(posB);

    // Lightweight 4-tap micro-frost (1.5pt radius) preserves razor-sharp refracted shapes without milky fog
    half4 f1 = layer.sample(posG + float2(1.5, 1.5));
    half4 f2 = layer.sample(posG + float2(-1.5, 1.5));
    half4 f3 = layer.sample(posG + float2(1.5, -1.5));
    half4 f4 = layer.sample(posG + float2(-1.5, -1.5));
    half4 frostSample = (f1 + f2 + f3 + f4) * 0.25h;

    // Unpremultiply each channel cleanly so semi-transparent pixels never corrupt RGB
    float aR = max(float(sR.a), 0.001);
    float aG = max(float(sG.a), 0.001);
    float aB = max(float(sB.a), 0.001);
    float aF = max(float(frostSample.a), 0.001);

    float3 sharpStraight = float3(float(sR.r) / aR, float(sG.g) / aG, float(sB.b) / aB);
    float3 frostStraight = float3(frostSample.rgb) / aF;
    float3 refractedStraight = mix(sharpStraight, frostStraight, 0.30);

    // 1.24x optical vibrancy/saturation lift matching Apple iOS 26 & liquidglass.onemorethink.dev
    float luma = dot(refractedStraight, float3(0.2126, 0.7152, 0.0722));
    refractedStraight = clamp(mix(float3(luma), refractedStraight, 1.24), 0.0, 1.0);

    // Fused 3-band inner depth + TIR crease + Fresnel specular rim
    float2 lightTL = normalize(float2(-0.56, -0.83));
    float2 lightBR = normalize(float2(0.56, 0.83));
    float specTL = pow(max(dot(n, lightTL), 0.0), 1.9);
    float specBR = pow(max(dot(n, lightBR), 0.0), 2.5) * 0.62;
    float grazing = 0.22 + 0.78 * max(specTL, specBR);

    float lip = 1.0 - smoothstep(0.0, 1.65, abs(d + 0.7));
    float tirCrease = exp(-pow((inward - 2.3) / 1.4, 2.0));
    float darkMode = clamp(isDark, 0.0, 1.0);

    // Subtle crystal tint glaze & top meniscus
    float meniscus = exp(-max(uv.y, 0.0) * 5.8) * (1.0 - smoothstep(0.05, 0.60, abs(uv.x - 0.5))) * mix(0.22, 0.12, darkMode);
    float shine = lip * mix(0.84, 0.58, darkMode) * grazing + pow(snellSlope, 1.65) * mix(0.26, 0.18, darkMode) * grazing + meniscus;

    // Apply TIR depth groove first, then add bright Fresnel specular
    float3 bodyRGB = refractedStraight * (1.0 - tirCrease * mix(0.14, 0.22, darkMode));
    bodyRGB = mix(bodyRGB, mix(float3(1.0), float3(0.92, 0.96, 1.0), darkMode), clamp(mix(0.10, 0.07, darkMode), 0.0, 0.22));
    bodyRGB = clamp(bodyRGB + float3(shine), 0.0, 1.0);

    half4 orig = layer.sample(position);
    float outAlpha = mix(float(orig.a), max(float(sG.a), 0.92), inside);
    float3 origStraight = float3(orig.rgb) / max(float(orig.a), 0.001);
    float3 finalStraight = mix(origStraight, bodyRGB, inside);
    return half4(half3(clamp(finalStraight * outAlpha, 0.0, outAlpha)), half(outAlpha));
}

/// Zero-clock Static Optical Liquid Glass Caustic Light-Field Canvas (`colorEffect`).
/// Generates a serene sculpted pearl-glacier caustic field (Light) or deep sapphire-obsidian caustic wells (Dark)
/// so floating Liquid Glass chrome & crystal cards visibly refract luminous depth at 0% idle CPU.
[[ stitchable ]] half4 meineLiquidGlassCanvas(
    float2 position,
    half4 currentColor,
    float2 size,
    float isDark
) {
    float2 safeSize = max(size, float2(2.0, 2.0));
    float2 uv = position / safeSize;
    float aspect = safeSize.x / safeSize.y;
    float2 p = float2((uv.x - 0.5) * aspect, uv.y - 0.5);

    // Smooth sculpted caustic ribbons (no harsh noise, zero animation clock)
    float waveA = sin(p.x * 2.8 + p.y * 2.1 + 0.65) * 0.5 + 0.5;
    float waveB = cos(p.x * 2.1 - p.y * 3.1 - 0.45) * 0.5 + 0.5;
    float causticRibbon = smoothstep(0.18, 0.92, waveA * 0.58 + waveB * 0.42);

    // Three organic luminous focal pools positioned for balanced top bar, feed, and bottom tab bar refraction
    float dPoolTL = length(uv - float2(0.14, 0.08));
    float dPoolMR = length(uv - float2(0.88, 0.42));
    float dPoolBL = length(uv - float2(0.22, 0.88));
    float poolTL = exp(-dPoolTL * dPoolTL * 3.6);
    float poolMR = exp(-dPoolMR * dPoolMR * 3.4);
    float poolBL = exp(-dPoolBL * dPoolBL * 3.2);

    float darkMode = clamp(isDark, 0.0, 1.0);

    // Light mode: crisp pearl-alabaster base with glacier sky, periwinkle mist & warm opal pearl highlights
    float3 lightBase = mix(float3(0.915, 0.945, 0.985), float3(0.955, 0.962, 0.988), uv.y);
    float3 lightCol = lightBase;
    lightCol = mix(lightCol, float3(0.735, 0.885, 0.992), poolTL * 0.46); // Glacier Sky top-left
    lightCol = mix(lightCol, float3(0.845, 0.815, 0.992), poolMR * 0.36); // Periwinkle mid-right
    lightCol = mix(lightCol, float3(0.968, 0.880, 0.948), poolBL * 0.28); // Opal Rose bottom-left
    lightCol += float3(0.032, 0.040, 0.052) * causticRibbon;              // Subtle pearlescent caustic crest

    // Dark mode: rich obsidian-sapphire base with volumetric cobalt, glacier aqua & midnight indigo wells
    float3 darkBase = mix(float3(0.032, 0.052, 0.098), float3(0.022, 0.034, 0.068), uv.y);
    float3 darkCol = darkBase;
    darkCol += float3(0.068, 0.175, 0.380) * poolTL * 0.62;               // Cobalt Sapphire top-left
    darkCol += float3(0.030, 0.220, 0.310) * poolMR * 0.46;               // Glacier Aqua mid-right
    darkCol += float3(0.140, 0.095, 0.340) * poolBL * 0.52;               // Midnight Indigo bottom-left
    darkCol += float3(0.020, 0.034, 0.056) * causticRibbon;               // Deep caustic shimmer

    float3 outRGB = clamp(mix(lightCol, darkCol, darkMode), 0.0, 1.0);
    return half4(half3(outRGB), 1.0h);
}

static constant float2 kVizRingInner[8] = {
    float2( 1.0000,  0.0000), float2( 0.7071,  0.7071),
    float2( 0.0000,  1.0000), float2(-0.7071,  0.7071),
    float2(-1.0000,  0.0000), float2(-0.7071, -0.7071),
    float2( 0.0000, -1.0000), float2( 0.7071, -0.7071)
};

static constant float2 kVizRingOuter[8] = {
    float2( 0.9239,  0.3827), float2( 0.3827,  0.9239),
    float2(-0.3827,  0.9239), float2(-0.9239,  0.3827),
    float2(-0.9239, -0.3827), float2(-0.3827, -0.9239),
    float2( 0.3827, -0.9239), float2( 0.9239, -0.3827)
};

static inline float meineTriDither(float2 p) {
    float r1 = meineHash21(p);
    float r2 = meineHash21(p + float2(17.13, 31.71));
    return (r1 + r2 - 1.0) * (0.48 / 255.0);
}

/// 60/120fps Apple GPU Volumetric Atmosphere Backdrop Shader for Meine Music Visualizers.
/// Renders deep preset-calibrated OLED light worlds (cosmic portal, reflective abyss, twilight plum,
/// submerged liquid caustics, warm smoked studio, dark CRT) with zero 8-bit banding.
[[ stitchable ]] half4 meineVisualizerAtmosphere(
    float2 position,
    half4 currentColor,
    float2 size,
    float time,
    float bassEnergy,
    float midEnergy,
    float styleIndex,
    half4 bgTop,
    half4 bgMid,
    half4 bgBot,
    half4 glowA,
    half4 glowB
) {
    float2 safeSize = max(size, float2(2.0, 2.0));
    float2 uv = position / safeSize;
    float aspect = safeSize.x / safeSize.y;
    float2 centered = float2((uv.x - 0.5) * aspect, uv.y - 0.5);
    float distCenter = length(centered);

    float bass = clamp(bassEnergy, 0.0, 1.4);
    float mid = clamp(midEnergy, 0.0, 1.4);
    float t = time * 0.25;

    // Deep 3-stop vertical OLED gradient foundation
    float3 topC = float3(bgTop.rgb);
    float3 midC = float3(bgMid.rgb);
    float3 botC = float3(bgBot.rgb);
    float3 col = (uv.y < 0.55)
        ? mix(topC, midC, smoothstep(0.0, 0.55, uv.y))
        : mix(midC, botC, smoothstep(0.55, 1.0, uv.y));

    float3 gA = float3(glowA.rgb);
    float3 gB = float3(glowB.rgb);

    int mode = int(round(styleIndex));

    if (mode == 0) {
        // Cosmic Portal / Tunnel / Lissajous / BlackHole: breathing central depth halo + gentle orbital mist
        float halo = exp(-distCenter * distCenter * (3.1 - bass * 0.7));
        float swirl = 0.5 + 0.5 * sin(atan2(centered.y, centered.x) * 2.0 + t * 1.1 - distCenter * 3.0);
        col += mix(gA, gB, swirl) * halo * (0.20 + bass * 0.16);
        float outerMist = exp(-pow(max(abs(distCenter - 0.42), 0.001) / 0.26, 2.0));
        col += gB * outerMist * (0.045 + mid * 0.04);
    } else if (mode == 1) {
        // Abyssal Reflective Floor & Prism Horizon: atmospheric light band hovering right behind the bars
        float hBand = exp(-pow(max(abs(uv.y - 0.58), 0.001) / (0.19 + bass * 0.05), 2.0));
        float xSpread = exp(-pow(max(abs(uv.x - 0.5), 0.001) / 0.48, 2.0));
        col += mix(gA, gB, uv.x) * hBand * xSpread * (0.22 + bass * 0.16);
        float floorBounce = smoothstep(0.56, 0.88, uv.y) * (1.0 - smoothstep(0.84, 1.0, uv.y));
        col += mix(gA, gB, 1.0 - uv.x) * floorBounce * (0.07 + mid * 0.06);
    } else if (mode == 2) {
        // Twilight Night Sky & Water Horizon (Skyline / Aurora / Dunes / Rain)
        float skyGlow = exp(-pow(max(abs(uv.y - 0.56), 0.001) / 0.24, 2.0));
        col += mix(gB, gA, 0.5 + 0.5 * sin(uv.x * 3.14159)) * skyGlow * (0.18 + bass * 0.12);
        if (uv.y > 0.60) {
            float rip = 0.5 + 0.5 * sin(uv.y * 58.0 - t * 6.5 + sin(uv.x * 12.0) * 1.4);
            float waterMask = smoothstep(0.60, 0.66, uv.y) * (1.0 - smoothstep(0.86, 1.0, uv.y));
            col += gA * rip * waterMask * (0.055 + mid * 0.045);
        }
    } else if (mode == 3) {
        // Submerged Sapphire Ocean + Animated GPU Caustics (Liquid EQ / Harmonic Silk / DNA)
        float2 q = float2(uv.x * aspect, uv.y) * 3.4;
        float c1 = sin(q.x * 1.45 + t * 1.35 + cos(q.y * 1.35 - t * 0.95));
        float c2 = cos(q.x * 2.05 - q.y * 1.75 + t * 0.85);
        float caustic = pow(clamp(0.5 + 0.5 * (c1 * c2), 0.0, 1.0), 3.2);
        float depthMask = smoothstep(0.38, 0.72, uv.y);
        col += mix(gA, gB, uv.x) * depthMask * (0.16 + bass * 0.10);
        col += mix(gA, float3(0.85, 0.96, 1.0), 0.45) * caustic * depthMask * (0.11 + mid * 0.09);
    } else if (mode == 4) {
        // Warm Smoked Studio Backlight (Floating Capsules / Vinyl / Classic VU)
        float studioPool = exp(-pow(max(length((uv - float2(0.5, 0.50)) * float2(1.1, 1.45)), 0.001) / (0.48 + bass * 0.08), 2.0));
        col += mix(gA, gB, smoothstep(0.15, 0.85, uv.x)) * studioPool * (0.18 + bass * 0.12);
    } else {
        // Studio CRT / Tactical Phosphor Vignette (Oscilloscope / Radar / Matrix LED)
        float crtGlow = exp(-distCenter * distCenter * 2.4);
        col += gA * crtGlow * (0.11 + mid * 0.08);
        float scan = 0.96 + 0.04 * sin(position.y * 1.85);
        col *= scan;
    }

    // Subtle photographic edge vignette keeping OLED borders velvety deep
    float vig = 1.0 - smoothstep(0.42, 1.18, length((uv - 0.5) * float2(1.0, 1.12)));
    col *= (0.68 + 0.32 * vig);
    col += meineTriDither(position);

    return half4(half3(clamp(col, 0.004, 0.98)), 1.0h);
}

/// 60/120fps GPU Optical Finish Shader for Meine Music Visualizers (`layerEffect`).
/// Combines dual-ring saturated HDR bloom, whisper-fine anamorphic prism edge dispersion,
/// ACES Filmic incandescent highlight roll-off, interactive touch resonance wave, and OLED blue-noise dithering.
[[ stitchable ]] half4 meineVisualizerOpticalFinish(
    float2 position,
    SwiftUI::Layer layer,
    float2 size,
    float bloomStrength,
    float chromaSplit,
    float beatEnergy,
    float2 touchPos,
    float touchStrength,
    half4 touchTint
) {
    float2 safeSize = max(size, float2(2.0, 2.0));
    half4 centerSample = layer.sample(position);
    float3 baseRGB = float3(centerSample.rgb);

    // 1. Dual-ring 16-tap GPU Optical Bloom (inner crisp neon halo + outer velvety photographic scatter)
    float bloomAmt = clamp(bloomStrength, 0.0, 1.6);
    float3 innerSum = float3(0.0);
    float3 outerSum = float3(0.0);

    if (bloomAmt > 0.01) {
        float rIn = 5.4 + beatEnergy * 1.8;
        float rOut = 15.5 + beatEnergy * 3.8;
        for (int i = 0; i < 8; ++i) {
            float3 sIn = float3(layer.sample(position + kVizRingInner[i] * rIn).rgb);
            float lIn = dot(sIn, float3(0.2126, 0.7152, 0.0722));
            float kIn = smoothstep(0.16, 0.88, lIn);
            innerSum += sIn * kIn;

            float3 sOut = float3(layer.sample(position + kVizRingOuter[i] * rOut).rgb);
            float lOut = dot(sOut, float3(0.2126, 0.7152, 0.0722));
            float kOut = smoothstep(0.22, 0.94, lOut);
            outerSum += sOut * kOut;
        }
        innerSum *= 0.125;
        outerSum *= 0.125;

        // Boost chromatic richness of the bloom scatter so glowing halos stay jewel-deep (never muddy gray)
        float inLum = dot(innerSum, float3(0.2126, 0.7152, 0.0722));
        innerSum = mix(float3(inLum), innerSum, 1.24);
        float outLum = dot(outerSum, float3(0.2126, 0.7152, 0.0722));
        outerSum = mix(float3(outLum), outerSum, 1.28);
    }

    // 2. Micro anamorphic optical prism dispersion strictly on bright crests (Meine signature glass polish)
    float3 sharpRGB = baseRGB;
    float baseLum = dot(baseRGB, float3(0.2126, 0.7152, 0.0722));
    if (chromaSplit > 0.01 && baseLum > 0.28) {
        float2 fromCenter = (position - safeSize * 0.5) / max(min(safeSize.x, safeSize.y), 1.0);
        float2 dir = normalize(fromCenter + float2(0.0001, 0.0001));
        float shift = (0.85 + beatEnergy * 0.85) * clamp(chromaSplit, 0.0, 2.0);
        float rShift = float(layer.sample(position + dir * shift).r);
        float bShift = float(layer.sample(position - dir * shift).b);
        float mask = smoothstep(0.28, 0.85, baseLum) * 0.34;
        sharpRGB.r = mix(sharpRGB.r, max(sharpRGB.r, rShift), mask);
        sharpRGB.b = mix(sharpRGB.b, max(sharpRGB.b, bShift), mask);
    }

    // 3. Combine sharp core + dual-ring HDR light accumulation
    float3 hdr = sharpRGB
        + innerSum * (0.48 * bloomAmt)
        + outerSum * (0.42 * bloomAmt);

    // 4. Interactive Touch Resonance Shockwave (Meine Signature)
    float tStr = clamp(touchStrength, 0.0, 1.0);
    if (tStr > 0.005) {
        float dTouch = length(position - touchPos);
        float waveR = (1.0 - tStr) * 165.0 + 18.0;
        float ring = exp(-pow(max(abs(dTouch - waveR), 0.001) / 14.0, 2.0));
        float coreAura = exp(-pow(dTouch / 58.0, 2.0));
        float3 tCol = float3(touchTint.rgb);
        hdr += tCol * (ring * 0.55 + coreAura * 0.24) * tStr;
        hdr += float3(1.0, 0.98, 1.0) * exp(-pow(max(abs(dTouch - waveR), 0.001) / 3.2, 2.0)) * 0.45 * tStr;
    }

    // 5. Incandescent Filmic Highlight Roll-Off (bright overlapping neon naturally becomes pearl-white!)
    float maxCh = max(hdr.r, max(hdr.g, hdr.b));
    if (maxCh > 0.82) {
        float excess = maxCh - 0.82;
        float whiteLift = clamp(excess * 0.46, 0.0, 0.72);
        hdr = mix(hdr, float3(maxCh), whiteLift);
    }
    // Smooth photographic shoulder preserving deep OLED blacks & rich mid-saturation
    float3 mapped = hdr / (1.0 + max(hdr - 0.55, float3(0.0)) * 0.42);
    mapped += meineTriDither(position);

    return half4(half3(clamp(mapped, 0.0, 1.0)), centerSample.a);
}



