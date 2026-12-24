#include <metal_stdlib>
using namespace metal;

// ============================================================================
// Meine Cinema-Grade Multi-Pass Apple Metal GPU Music Visualizer Shaders
// 24 Bespoke Per-Pixel Analytic HDR Shaders + Dual-Kawase Bloom + ACES Filmic
// Zero crude vector strokes, zero 8-tap ghosting, zero 8-bit OLED banding.
// ============================================================================

struct VisualizerUniforms {
    float4 viewportAndTime;     // xy = resolution px, z = phase/time, w = aspect (w/h)
    float4 audioEnergy;         // x = bass, y = mid, z = treble, w = overall
    float4 fxParams;            // x = beatFlash, y = bloomStrength, z = presetIndex (0..23), w = isPlaying
    float4 touchAndVU;          // xy = touchUV (0..1), z = touchStrength, w = vuLeft
    float4 extraState;          // x = vuRight, y = vuLeftPeak, z = vuRightPeak, w = dpiScale
    float4 stop0;
    float4 stop1;
    float4 stop2;
    float4 stop3;
    float4 stop4;
    float4 highlight;
    float4 bgTop;
    float4 bgMid;
    float4 bgBot;
    float4 glowA;
    float4 glowB;
};

struct VizVertexOut {
    float4 position [[position]];
    float2 uv;
};

vertex VizVertexOut visualizerFullscreenVertex(uint vid [[vertex_id]]) {
    VizVertexOut out;
    float2 uv = float2((vid == 1) ? 2.0f : 0.0f, (vid == 2) ? 2.0f : 0.0f);
    out.uv = uv;
    out.position = float4(uv.x * 2.0f - 1.0f, 1.0f - uv.y * 2.0f, 0.0f, 1.0f);
    return out;
}

// MARK: - Math, Noise, Palette & Audio Sampling Primitives

constexpr sampler kVizLinearSampler(coord::normalized, address::clamp_to_edge, filter::linear);

static constant float kPi  = 3.14159265359f;
static constant float kTau = 6.28318530718f;

static inline float vizHash11(float p) {
    p = fract(p * 0.1031f);
    p *= p + 33.33f;
    p *= p + p;
    return fract(p);
}

static inline float vizHash21(float2 p) {
    float3 p3 = fract(float3(p.xyx) * 0.1031f);
    p3 += dot(p3, p3.yzx + 33.33f);
    return fract((p3.x + p3.y) * p3.z);
}

static inline float2 vizHash22(float2 p) {
    float3 p3 = fract(float3(p.xyx) * float3(0.1031f, 0.1030f, 0.0973f));
    p3 += dot(p3, p3.yzx + 33.33f);
    return fract((p3.xx + p3.yz) * p3.zy);
}

static inline float vizValueNoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 u = f * f * (3.0f - 2.0f * f);
    float a = vizHash21(i);
    float b = vizHash21(i + float2(1.0f, 0.0f));
    float c = vizHash21(i + float2(0.0f, 1.0f));
    float d = vizHash21(i + float2(1.0f, 1.0f));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

static inline float vizFBM(float2 p) {
    float v = 0.0f;
    float amp = 0.5f;
    float2x2 rot = float2x2(0.8f, 0.6f, -0.6f, 0.8f);
    for (int i = 0; i < 4; ++i) {
        v += amp * vizValueNoise(p);
        p = rot * p * 2.03f + float2(13.7f, 7.3f);
        amp *= 0.5f;
    }
    return v;
}

static inline float2 vizRot(float2 p, float a) {
    float c = cos(a);
    float s = sin(a);
    return float2(p.x * c - p.y * s, p.x * s + p.y * c);
}

static inline float vizWrap(float x, float m) {
    return x - m * floor(x / m);
}

static inline float vizSdSegment(float2 p, float2 a, float2 b) {
    float2 pa = p - a;
    float2 ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6f), 0.0f, 1.0f);
    return length(pa - ba * h);
}

static inline float vizSdRoundBox(float2 p, float2 b, float r) {
    float2 q = abs(p) - b + r;
    return length(max(q, 0.0f)) + min(max(q.x, q.y), 0.0f) - r;
}

static inline float vizSdEquilateralTriangle(float2 p, float r) {
    const float k = 1.73205080757f;
    p.x = abs(p.x) - r;
    p.y = p.y + r / k;
    if (p.x + k * p.y > 0.0f) {
        p = float2(p.x - k * p.y, -k * p.x - p.y) * 0.5f;
    }
    p.x -= clamp(p.x, -2.0f * r, 0.0f);
    return -length(p) * sign(p.y);
}

static inline float3 vizPalette5(constant VisualizerUniforms &u, float t) {
    float x = clamp(t, 0.0f, 1.0f) * 4.0f;
    if (x < 1.0f) return mix(u.stop0.rgb, u.stop1.rgb, x);
    if (x < 2.0f) return mix(u.stop1.rgb, u.stop2.rgb, x - 1.0f);
    if (x < 3.0f) return mix(u.stop2.rgb, u.stop3.rgb, x - 2.0f);
    return mix(u.stop3.rgb, u.stop4.rgb, x - 3.0f);
}

static inline float3 vizBackdrop(constant VisualizerUniforms &u, float2 uv) {
    return (uv.y < 0.55f)
        ? mix(u.bgTop.rgb, u.bgMid.rgb, smoothstep(0.0f, 0.55f, uv.y))
        : mix(u.bgMid.rgb, u.bgBot.rgb, smoothstep(0.55f, 1.0f, uv.y));
}

static inline float sampleFFT(texture1d<float> audioTex, float x) {
    return clamp(audioTex.sample(kVizLinearSampler, clamp(x, 0.005f, 0.995f)).r, 0.0f, 1.5f);
}

static inline float samplePeak(texture1d<float> audioTex, float x) {
    return clamp(audioTex.sample(kVizLinearSampler, clamp(x, 0.005f, 0.995f)).g, 0.0f, 1.5f);
}

static inline float sampleWaveL(texture1d<float> audioTex, float x) {
    return clamp(audioTex.sample(kVizLinearSampler, clamp(x, 0.005f, 0.995f)).b, -1.2f, 1.2f);
}

static inline float sampleWaveR(texture1d<float> audioTex, float x) {
    return clamp(audioTex.sample(kVizLinearSampler, clamp(x, 0.005f, 0.995f)).a, -1.2f, 1.2f);
}

// Logical iOS point size in uv.y units (1/844 on iPhone portrait — physically invariant across 2x/3x Retina & thermal scaling!)
static inline float vizPtY(constant VisualizerUniforms &u) {
    return clamp(u.extraState.w, 1.0f, 4.0f) / max(u.viewportAndTime.y, 1.0f);
}

// Logical iOS point size in min-edge normalized `pn` units (1/390 on iPhone portrait — invariant across portrait/landscape/Retina!)
static inline float vizPtN(constant VisualizerUniforms &u) {
    return clamp(u.extraState.w, 1.0f, 4.0f) / max(min(u.viewportAndTime.x, u.viewportAndTime.y), 1.0f);
}

// Physical incandescent filament glow: razor-crisp anti-aliased jewel-saturated core + tight optical inner halo (zero muddy fog!)
static inline float3 vizNeonFilament(float d, float coreW, float haloW, float3 tint, float3 hi, float intensity) {
    float core = smoothstep(coreW * 1.45f, coreW * 0.18f, d);
    float innerGlow = exp(-d / max(haloW * 0.28f, 1e-4f));
    float outerGlow = exp(-d / max(haloW * 1.15f, 1e-4f));
    float3 c = tint * (innerGlow * 0.64f + outerGlow * 0.10f) + mix(tint, hi, 0.48f) * core * 1.24f;
    return c * intensity;
}

// Starfield helper (twinkling sharp pinpoint OLED stars)
static inline float vizStarLayer(float2 uv, float scale, float time, float density) {
    float2 g = uv * scale;
    float2 id = floor(g);
    float2 f = fract(g) - 0.5f;
    float2 rnd = vizHash22(id);
    if (rnd.x < density) return 0.0f;
    float2 off = (rnd - 0.5f) * 0.72f;
    float d = length(f - off);
    float tw = 0.55f + 0.45f * sin(time * (1.8f + rnd.y * 3.5f) + rnd.x * 40.0f);
    float sz = mix(0.015f, 0.044f, fract(rnd.x * 19.7f));
    return smoothstep(sz, 0.0f, d) * tw;
}

// ============================================================================
// PRESET 00: ĐƯỜNG HẦM ÂM THANH (Audio Tunnel — 3D Volumetric Prism Portal!)
// 22 deep perspective heptagonal neon rings + glowing vertex star-nodes + volumetric shafts
// ============================================================================
static inline float3 viz00_audioTunnel(float2 uv, float2 pn, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float mid = u.audioEnergy.y;
    float treble = u.audioEnergy.z;
    float beat = u.fxParams.x;
    float pt = vizPtN(u);

    // Subtle organic camera sway & beat-zoom breathing for genuine 3D tunnel depth
    float2 camShift = float2(sin(t * 0.62f), cos(t * 0.48f)) * (0.022f + mid * 0.018f);
    float2 qn = (pn + camShift) * (1.0f - beat * 0.045f);
    float3 col = vizBackdrop(u, uv);
    float r = length(qn);
    float ang = atan2(qn.y, qn.x);

    // Volumetric light shafts radiating from deep portal core
    float shaftRays = 0.55f + 0.45f * sin(ang * 7.0f - t * 0.9f + r * 3.5f);
    float shaftBeam = exp(-r * (4.6f - bass * 1.4f)) * pow(shaftRays, 2.2f);
    col += mix(u.glowA.rgb, u.glowB.rgb, 0.5f + 0.5f * sin(ang + t * 0.4f)) * shaftBeam * (0.36f + bass * 0.42f + beat * 0.25f);

    // Luminous pearl-white singularity core in dead center
    float portalCore = exp(-r * r * (92.0f - bass * 26.0f));
    float portalHalo = exp(-r * (7.2f - bass * 1.8f));
    col += mix(u.glowA.rgb, u.stop2.rgb, 0.45f) * portalHalo * (0.58f + bass * 0.45f + beat * 0.28f);
    col += mix(u.highlight.rgb, float3(1.0f), 0.85f) * portalCore * (1.55f + beat * 0.65f);

    // Starlight micro-warp particles streaking outward along tunnel walls
    float streakAng = fract((ang + kPi) / kTau * 28.0f) - 0.5f;
    float streakD = abs(streakAng) * r * kTau / 28.0f;
    float streakZ = fract(log(max(r, 0.02f)) * 1.6f - t * (0.85f + bass * 0.45f));
    float streakMask = smoothstep(pt * 0.9f, 0.0f, streakD) * smoothstep(0.0f, 0.15f, streakZ) * smoothstep(0.55f, 0.18f, streakZ) * smoothstep(0.08f, 0.26f, r);
    col += mix(u.stop3.rgb, float3(1.0f), 0.65f) * streakMask * (0.35f + treble * 0.65f);

    // 7-sided perspective heptagonal tunnel rings receding smoothly in 3D depth
    const int kSides = 7;
    const float segAng = kTau / float(kSides);
    const int kRings = 22;
    float scroll = fract(t * (0.48f + bass * 0.24f + beat * 0.08f));
    float twistBase = t * 0.24f;
    float twistAmp = 0.88f + sin(t * 0.55f) * 0.34f + mid * 0.18f;

    // Perspective depth corner struts with atmospheric depth fog
    float approxDepth = pow(clamp((r - 0.07f) / 1.15f, 0.0f, 1.0f), 1.0f / 2.25f);
    float strutRot = twistBase + (1.0f - approxDepth) * twistAmp;
    float strutSector = abs(vizWrap(ang - strutRot - segAng * 0.5f, segAng) - segAng * 0.5f);
    float dStrut = strutSector * r;
    float strutFade = smoothstep(0.08f, 0.20f, r) * (1.0f - smoothstep(0.95f, 1.38f, r));
    float3 strutCol = vizPalette5(u, clamp(1.0f - approxDepth * 0.92f, 0.0f, 1.0f));
    col += strutCol * exp(-dStrut / (pt * 0.95f)) * (0.34f + bass * 0.26f) * strutFade;

    for (int i = 0; i < kRings; ++i) {
        float fracDepth = (float(i) + scroll) / float(kRings);
        float persp = pow(fracDepth, 2.25f);
        float bin = sampleFFT(audioTex, clamp(1.0f - fracDepth * 0.88f, 0.02f, 0.96f));
        float rad = mix(0.075f, 1.24f, persp) * (1.0f + bin * 0.22f + beat * 0.085f * persp);
        float rot = twistBase + (1.0f - fracDepth) * twistAmp;

        // Exact analytic regular heptagon boundary SDF in polar-folded sector
        float localAng = ang - rot;
        float sector = vizWrap(localAng, segAng) - segAng * 0.5f;
        float2 q = float2(cos(sector), abs(sin(sector))) * r;
        float apothem = rad * cos(segAng * 0.5f);
        float halfEdge = rad * sin(segAng * 0.5f);
        float dPoly = abs(q.x - apothem);
        if (q.y > halfEdge) {
            dPoly = length(q - float2(apothem, halfEdge));
        }

        // Crisp jewel node glints at every heptagon vertex corner
        float dVertex = length(q - float2(apothem, halfEdge));
        float fadeIn = smoothstep(0.02f, 0.16f, fracDepth);
        float fadeOut = 1.0f - smoothstep(0.90f, 1.01f, fracDepth);
        float depthFog = mix(0.28f, 1.0f, persp);
        float depthWeight = fadeIn * fadeOut * depthFog;
        float lineW = mix(pt * 0.55f, pt * 1.45f, persp);
        float haloW = mix(pt * 2.0f, pt * 6.0f, persp);
        float3 ringTint = vizPalette5(u, clamp(1.0f - fracDepth * 0.95f + mid * 0.10f, 0.0f, 1.0f));
        float energyBoost = (0.62f + bin * 0.95f + beat * 0.35f) * depthWeight;
        col += vizNeonFilament(dPoly, lineW, haloW, ringTint, u.highlight.rgb, energyBoost);
        col += mix(ringTint, float3(1.0f), 0.75f) * exp(-dVertex / (pt * mix(1.2f, 2.8f, persp))) * (0.45f + bin * 0.85f) * depthWeight;
    }

    return col;
}

// ============================================================================
// PRESET 01: THANH LĂNG TRỤ (Prism Bars — 3D Sculpted Crystal Towers + Mirror Stage!)
// 38 beveled crystal glass prism bars + floating peak jewels + wet reflective perspective floor
// ============================================================================
static inline float3 viz01_prismBars(float2 uv, float2 pn, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float mid = u.audioEnergy.y;
    float beat = u.fxParams.x;
    float ptY = vizPtY(u);
    float aspect = u.viewportAndTime.w;

    float3 col = vizBackdrop(u, uv);
    float horizonY = 0.655f;

    // Volumetric atmospheric stage light behind spectrum horizon
    float backPool = exp(-pow((uv.y - (horizonY - 0.10f)) / 0.15f, 2.0f)) * exp(-pow((uv.x - 0.5f) / 0.52f, 2.0f));
    col += mix(u.glowA.rgb, u.glowB.rgb, uv.x) * backPool * (0.14f + bass * 0.18f + beat * 0.12f);

    // Subtle starry zenith depth in upper dark OLED space
    if (uv.y < horizonY - 0.08f) {
        col += u.highlight.rgb * vizStarLayer(uv * float2(aspect, 1.0f), 16.0f, t, 0.90f) * (1.0f - smoothstep(0.10f, horizonY - 0.08f, uv.y)) * 0.35f;
    }

    // 3D Perspective glossy synthwave floor grid below horizon with beat light wave!
    if (uv.y > horizonY) {
        float dy = max(uv.y - horizonY, 0.002f);
        float depthZ = 0.138f / dy;
        float worldX = (uv.x - 0.5f) * depthZ * 2.15f;
        float worldZ = depthZ + t * (0.45f + bass * 0.25f);

        float dWorldX = max(depthZ * 2.15f * 2.25f * (ptY * aspect), 0.015f);
        float dWorldZ = max((0.138f / (dy * dy)) * 1.45f * ptY * 0.55f, 0.015f);
        float gx = abs(fract(worldX * 2.25f + 0.5f) - 0.5f) / dWorldX;
        float gz = abs(fract(worldZ * 1.45f) - 0.5f) / dWorldZ;
        float lineX = 1.0f - smoothstep(0.32f, 1.02f, gx);
        float lineZ = 1.0f - smoothstep(0.32f, 1.02f, gz);
        float grid = max(lineX, lineZ);
        float gridPulse = 1.0f + 0.65f * exp(-abs(fract(worldZ * 0.28f - t * 0.65f) - 0.5f) * 14.0f) * (bass + beat);
        float gridFade = smoothstep(0.0f, 0.016f, dy) * exp(-dy * 3.8f);
        float3 gridTint = vizPalette5(u, clamp(uv.x * 0.92f + 0.04f, 0.0f, 1.0f));
        col += gridTint * grid * gridFade * (0.48f + mid * 0.32f) * gridPulse;
    }

    // 38 crisp 3D beveled crystal prism towers across [0.045..0.955]
    const float barSpanL = 0.045f;
    const float barSpanR = 0.955f;
    const float numBars = 38.0f;
    float normX = (uv.x - barSpanL) / (barSpanR - barSpanL);
    if (normX >= -0.02f && normX <= 1.02f) {
        float cellF = clamp(normX * numBars, 0.0f, numBars - 0.001f);
        float barIdx = floor(cellF);
        float barU = (barIdx + 0.5f) / numBars;
        float cellX = fract(cellF) - 0.5f;
        float barW = 0.27f;

        float spec = sampleFFT(audioTex, barU * 0.88f);
        float pk = max(samplePeak(audioTex, barU * 0.88f), spec);
        float maxH = 0.295f;
        float barH = max(0.010f, spec * maxH * (1.0f + beat * 0.14f));
        float peakH = max(barH + 0.010f, pk * maxH * (1.0f + beat * 0.10f) + 0.011f);
        float3 barTint = vizPalette5(u, barU);

        float cellWidthWorld = (barSpanR - barSpanL) / numBars;
        float localX = cellX * cellWidthWorld * aspect;
        float halfW = barW * cellWidthWorld * aspect;

        // Upper 3D faceted crystal prism bar with specular edge bevels & refractive core
        if (uv.y <= horizonY + 0.012f) {
            float yAbove = horizonY - uv.y;
            float2 q = float2(localX, yAbove - barH * 0.5f - 0.002f);
            float dBar = vizSdRoundBox(q, float2(halfW, barH * 0.5f), halfW * 0.65f);

            float fillMask = smoothstep(ptY * 0.50f, -ptY * 0.25f, dBar);
            if (fillMask > 0.001f) {
                float nx = clamp(localX / max(halfW, 1e-4f), -1.0f, 1.0f);
                float heightGrad = smoothstep(0.0f, max(barH, 0.015f), yAbove);
                // 3D prism facet shading: bright left key-light bevel + luminous internal core + dark right bevel
                float leftFacet = smoothstep(-0.25f, -0.92f, nx) * 0.45f;
                float rightShadow = smoothstep(0.25f, 0.95f, nx) * 0.36f;
                float innerCore = exp(-pow(nx / 0.34f, 2.0f)) * (0.45f + spec * 0.45f);
                // Crisp horizontal micro-LED crystal stratification
                float segGrid = 0.88f + 0.12f * sin(yAbove / max(ptY * 3.0f, 1e-4f) * kTau);
                float3 bodyCol = mix(barTint * 0.44f, mix(barTint, u.highlight.rgb, 0.58f), heightGrad * 0.62f + innerCore * 0.48f);
                bodyCol = bodyCol * (1.0f - rightShadow) + u.highlight.rgb * leftFacet;
                col += bodyCol * fillMask * segGrid * (1.05f + spec * 0.55f);
            }

            // Crisp razor outline bevel + focused aura
            float edgeRim = exp(-abs(dBar) / (ptY * 0.75f)) * 0.38f;
            float aura = exp(-max(dBar, 0.0f) / (ptY * 4.5f));
            col += mix(barTint, u.highlight.rgb, 0.4f) * edgeRim + barTint * aura * (0.16f + spec * 0.24f);

            // Floating diamond-bright peak cap jewel
            float2 qCap = float2(localX, yAbove - peakH);
            float dCap = vizSdRoundBox(qCap, float2(halfW * 1.12f, ptY * 1.05f), ptY * 0.9f);
            float capMask = smoothstep(ptY * 0.45f, -ptY * 0.2f, dCap);
            float capGlow = exp(-max(dCap, 0.0f) / (ptY * 3.4f));
            col += mix(barTint, float3(1.0f), 0.84f) * capMask * (1.35f + beat * 0.35f) + barTint * capGlow * 0.36f;
        }

        // Glossy mirror floor reflection with perspective depth fade
        if (uv.y > horizonY) {
            float yBelow = uv.y - horizonY;
            float reflH = barH * 0.68f;
            float rippleX = sin(yBelow * 165.0f - t * 3.2f) * ptY * 0.35f;
            float2 qRefl = float2(localX + rippleX, yBelow - reflH * 0.5f - 0.002f);
            float dRefl = vizSdRoundBox(qRefl, float2(halfW * 0.98f, reflH * 0.5f), halfW * 0.65f);
            float reflMask = smoothstep(ptY * 0.75f, -ptY * 0.2f, dRefl);
            float vFade = exp(-yBelow * 9.5f) * 0.46f;
            col += mix(barTint, u.highlight.rgb, 0.18f) * reflMask * vFade * (0.85f + spec * 0.45f);
        }
    }

    // Razor-sharp incandescent horizon specular beam
    float dHoriz = abs(uv.y - horizonY);
    float horizMask = smoothstep(0.02f, 0.08f, uv.x) * (1.0f - smoothstep(0.92f, 0.98f, uv.x));
    float3 hTint = mix(u.stop0.rgb, u.stop4.rgb, uv.x);
    col += vizNeonFilament(dHoriz, ptY * 0.62f, ptY * 3.4f, hTint, u.highlight.rgb, (1.08f + beat * 0.38f) * horizMask);

    return col;
}

// ============================================================================
// PRESET 02: CHÂN TRỜI GƯƠNG (Mirror Horizon — 52 Crystal Needles + Ember Surge!)
// High-detail symmetrical sculpted spectrum + inner harmonic silk crest + segmented water mirror
// ============================================================================
static inline float3 viz02_mirrorHorizon(float2 uv, float2 pn, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float mid = u.audioEnergy.y;
    float beat = u.fxParams.x;
    float ptY = vizPtY(u);
    float aspect = u.viewportAndTime.w;

    float3 col = vizBackdrop(u, uv);
    float horizonY = 0.50f;

    // Deep volumetric warm horizon pool breathing with bass drops
    float centerGlow = exp(-pow((uv.x - 0.5f) / (0.34f + bass * 0.10f), 2.0f)) * exp(-pow((uv.y - horizonY) / 0.16f, 2.0f));
    col += mix(u.glowA.rgb, u.stop1.rgb, 0.45f) * centerGlow * (0.18f + bass * 0.22f + beat * 0.18f);

    // 52 ultra-fine symmetrical crystal needles across [0.04..0.96]
    const float spanL = 0.040f;
    const float spanR = 0.960f;
    const float numBars = 52.0f;
    float normX = (uv.x - spanL) / (spanR - spanL);
    if (normX >= 0.0f && normX <= 1.0f) {
        float cellF = clamp(normX * numBars, 0.0f, numBars - 0.001f);
        float barIdx = floor(cellF);
        float barU = (barIdx + 0.5f) / numBars;
        float symDist = abs(barU - 0.5f) * 2.0f;
        float cellX = fract(cellF) - 0.5f;

        float spec = sampleFFT(audioTex, symDist * 0.80f);
        float pk = max(samplePeak(audioTex, symDist * 0.80f), spec);
        float env = pow(max(1.0f - symDist * 0.86f, 0.08f), 0.72f);
        float barH = max(0.008f, spec * env * (0.275f + beat * 0.055f));
        float peakH = max(barH + 0.008f, pk * env * 0.285f + 0.009f);
        float3 barTint = vizPalette5(u, clamp(symDist * 1.04f, 0.0f, 1.0f));

        float cellW = (spanR - spanL) / numBars;
        float localX = cellX * cellW * aspect;
        float halfW = 0.25f * cellW * aspect;

        // Upper luminous white-capped crystal needle
        if (uv.y <= horizonY + 0.01f) {
            float yUp = horizonY - uv.y;
            float2 q = float2(localX, yUp - barH * 0.5f - 0.0035f);
            float dBar = vizSdRoundBox(q, float2(halfW, barH * 0.5f), halfW * 0.95f);
            float fillMask = smoothstep(ptY * 0.48f, -ptY * 0.25f, dBar);
            float tipHot = smoothstep(barH * 0.45f, barH, yUp);
            float centerCore = exp(-pow(localX / max(halfW * 0.55f, 1e-4f), 2.0f));
            float3 body = mix(barTint * 0.78f, u.highlight.rgb, 0.08f + tipHot * 0.62f + centerCore * 0.24f);
            col += body * fillMask * (1.06f + spec * 0.48f);
            col += barTint * exp(-max(dBar, 0.0f) / (ptY * 3.8f)) * (0.14f + spec * 0.22f);

            // Delicate pinpoint floating spark crown above each needle
            float dCrown = length(float2(localX, yUp - peakH));
            col += mix(barTint, float3(1.0f), 0.82f) * exp(-dCrown / (ptY * 1.45f)) * (0.82f + beat * 0.35f);
        }

        // Authentic discrete horizontally-segmented mirror reflection below horizon with wave shimmer
        if (uv.y > horizonY) {
            float yDn = uv.y - horizonY;
            float reflH = barH * 0.84f;
            float rip = sin(yDn * 185.0f - t * 3.8f + barIdx * 0.4f) * ptY * 0.45f;
            float2 qR = float2(localX + rip, yDn - reflH * 0.5f - 0.0045f);
            float dR = vizSdRoundBox(qR, float2(halfW * 0.96f, reflH * 0.5f), halfW * 0.75f);
            float maskR = smoothstep(ptY * 0.65f, -ptY * 0.20f, dR);
            float dashCell = fract(yDn / max(ptY * 3.2f, 1e-4f));
            float dashMask = smoothstep(0.10f, 0.22f, dashCell) * (1.0f - smoothstep(0.76f, 0.88f, dashCell));
            float fadeR = exp(-yDn * 9.2f) * 0.54f * (0.20f + 0.80f * dashMask);
            col += barTint * maskR * fadeR * (0.92f + spec * 0.45f);
        }
    }

    // Razor-sharp horizon hairline + anamorphic center star lens flare
    float dH = abs(uv.y - horizonY);
    float edgeFade = 1.0f - smoothstep(0.42f, 0.50f, abs(uv.x - 0.5f));
    float3 hCol = vizPalette5(u, abs(uv.x - 0.5f) * 2.0f);
    col += vizNeonFilament(dH, ptY * 0.55f, ptY * 2.8f, hCol, u.highlight.rgb, (1.05f + beat * 0.35f) * edgeFade);
    float centerFlare = exp(-length((uv - float2(0.5f, horizonY)) * float2(4.2f, 34.0f)));
    float centerCross = exp(-length((uv - float2(0.5f, horizonY)) * float2(26.0f, 8.5f)));
    col += float3(1.0f, 0.96f, 0.90f) * (centerFlare * (0.95f + beat * 0.65f) + centerCross * (0.35f + mid * 0.30f));

    // 28 rising glowing embers surging faster with music energy
    for (int i = 0; i < 28; ++i) {
        float fi = float(i);
        float rx = 0.08f + vizHash11(fi * 17.3f + 1.7f) * 0.84f;
        float speed = 0.045f + vizHash11(fi * 7.9f) * 0.065f;
        float ry = fract(vizHash11(fi * 31.1f + 3.1f) - t * speed * (1.0f + bass * 0.55f));
        float py = mix(horizonY - 0.30f, horizonY + 0.04f, ry);
        float dm = length(float2((uv.x - rx) * aspect, uv.y - py));
        float mote = exp(-dm * dm / (ptY * ptY * (3.5f + beat * 3.0f)));
        float3 mCol = vizPalette5(u, abs(rx - 0.5f) * 2.0f);
        col += mix(mCol, u.highlight.rgb, 0.55f) * mote * (0.38f + bass * 0.45f) * sin(ry * kPi);
    }

    return col;
}

// ============================================================================
// PRESET 03: ĐƯỜNG CHÂN TRỜI NEON (Neon Skyline — 3D Layered Cyberpunk Metropolis!)
// 3 parallax city tiers + audio sky-beams + frosted moon + holographic windows + water mirror
// ============================================================================
static inline float3 viz03_neonSkyline(float2 uv, float2 pn, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float mid = u.audioEnergy.y;
    float beat = u.fxParams.x;
    float ptY = vizPtY(u);
    float aspect = u.viewportAndTime.w;
    float minDim = min(aspect, 1.0f);

    float3 col = vizBackdrop(u, uv);
    float waterY = 0.648f;

    // Crisp twinkling night starfield + atmospheric horizon haze in upper sky
    if (uv.y < waterY) {
        float stars = vizStarLayer(uv * float2(aspect, 1.0f), 14.0f, t, 0.84f)
                    + vizStarLayer(uv * float2(aspect, 1.0f) + 3.7f, 28.0f, t * 0.8f, 0.90f) * 0.65f;
        col += mix(u.highlight.rgb, u.stop3.rgb, 0.25f) * stars * (1.0f - smoothstep(0.12f, waterY, uv.y));

        // Sweeping volumetric concert sky-beams rising behind skyline synced to bass & beat!
        for (int b = 0; b < 4; ++b) {
            float fb = float(b);
            float baseX = 0.16f + fb * 0.225f;
            float sway = sin(t * (0.55f + fb * 0.18f) + fb * 1.7f) * 0.38f;
            float2 dp = float2((uv.x - baseX) * aspect, waterY - uv.y);
            float beamAngle = atan2(dp.x, max(dp.y, 0.001f));
            float beamW = 0.065f + bass * 0.035f;
            float beam = exp(-pow((beamAngle - sway) / beamW, 2.0f)) * exp(-dp.y * 2.2f);
            float bEnergy = sampleFFT(audioTex, 0.08f + fb * 0.20f);
            float3 bCol = vizPalette5(u, fb / 3.5f);
            col += bCol * beam * (0.10f + bEnergy * 0.28f + beat * 0.18f);
        }
    }

    // Translucent frosted Synthwave Moon with atmospheric rim glow behind towers
    float2 moonCenter = float2(0.50f, waterY - 0.085f);
    float moonR = (0.205f + bass * 0.016f + beat * 0.008f) * minDim;
    float2 mp = float2((uv.x - moonCenter.x) * aspect, uv.y - moonCenter.y);
    float dMoon = length(mp) - moonR;
    if (uv.y < waterY) {
        float moonMask = smoothstep(ptY * 0.8f, -ptY * 0.8f, dMoon);
        float moonGrad = smoothstep(moonR, -moonR, mp.y);
        float craterTex = 0.92f + 0.08f * vizFBM(mp * 12.0f + 3.1f);
        float3 moonCol = mix(u.stop1.rgb * 0.42f, u.highlight.rgb, moonGrad * 0.92f) * craterTex;
        col += moonCol * moonMask * 0.64f;
        col += mix(u.stop0.rgb, u.stop3.rgb, 0.35f) * exp(-max(dMoon, 0.0f) / (0.065f * minDim)) * (0.20f + bass * 0.16f);
    } else {
        float2 mrp = float2((uv.x - moonCenter.x) * aspect, (waterY - (uv.y - waterY)) - moonCenter.y);
        float dMoonRefl = length(mrp) - moonR * 1.02f;
        float stripe = smoothstep(0.15f, 0.55f, sin((uv.y - waterY) * 270.0f - t * 3.8f));
        float moonReflMask = smoothstep(ptY * 1.0f, -ptY * 0.6f, dMoonRefl) * stripe * exp(-(uv.y - waterY) * 7.6f);
        col += mix(u.stop0.rgb, u.stop1.rgb, 0.30f) * moonReflMask * 0.68f;
    }

    // Distant atmospheric mid-ground skyscrapers (parallax tier 2)
    if (uv.y < waterY) {
        float bgIdx = floor(uv.x * 18.0f);
        float bgBin = sampleFFT(audioTex, (bgIdx + 0.5f) / 18.0f);
        float bgH = 0.090f + vizHash11(bgIdx * 11.7f + 2.3f) * 0.155f + bgBin * 0.055f;
        if (waterY - uv.y < bgH) {
            float roofRim = smoothstep(ptY * 2.2f, 0.0f, abs((waterY - uv.y) - bgH));
            col = mix(col, mix(u.bgMid.rgb, u.stop2.rgb, 0.25f), 0.78f);
            col += u.stop2.rgb * roofRim * (0.35f + bgBin * 0.45f);
        }
    }

    // 13 architectural foreground skyscrapers (rich detail + punchy music lift!)
    const float kTowers = 13.0f;
    float yLocal = (uv.y < waterY) ? (waterY - uv.y) : (uv.y - waterY);
    bool isRefl = (uv.y >= waterY);

    float tx = uv.x * kTowers;
    float tIdx = floor(tx);
    float fX = fract(tx) - 0.5f;
    float tU = (tIdx + 0.5f) / kTowers;
    float bin = sampleFFT(audioTex, abs(tU - 0.5f) * 1.55f + 0.04f);
    float baseH = 0.072f + vizHash11(tIdx * 23.17f + 5.1f) * 0.125f;
    float towerH = baseH + bin * (0.145f + 0.045f * vizHash11(tIdx * 9.3f)) + beat * 0.020f;
    float halfW = (0.38f + vizHash11(tIdx * 4.7f) * 0.06f) * (1.0f / kTowers) * aspect;
    float lx = fX * (1.0f / kTowers) * aspect;

    float reflWarp = isRefl ? (sin(yLocal * 160.0f - t * 4.4f) * ptY * 1.05f) : 0.0f;
    float2 qBox = float2(lx + reflWarp, yLocal - towerH * 0.5f);
    float dBox = vizSdRoundBox(qBox, float2(halfW, towerH * 0.5f), ptY * 0.35f);

    if (!isRefl) {
        float inside = smoothstep(ptY * 0.45f, -ptY * 0.25f, dBox);
        float sideShade = smoothstep(-halfW, halfW, lx);
        float3 glassShade = mix(u.bgBot.rgb * 0.72f, u.bgMid.rgb * 1.15f + u.stop1.rgb * 0.08f, sideShade * 0.65f + clamp(yLocal / max(towerH, 0.01f), 0.0f, 1.0f) * 0.35f);
        col = mix(col, glassShade, inside * 0.97f);

        // Crisp multi-column skyscraper windows + vertical cyan/magenta accent strips
        if (dBox < -ptY * 2.0f) {
            float2 wGrid = float2((lx + halfW) / max(halfW * 2.0f, 0.005f) * 4.0f, yLocal * 88.0f);
            float2 wID = floor(wGrid);
            float2 wF = fract(wGrid);
            float wRnd = vizHash21(wID + float2(tIdx * 13.0f, 7.0f));
            float winOn = step(0.58f, wRnd);
            float winBox = step(0.26f, wF.x) * step(wF.x, 0.74f) * step(0.26f, wF.y) * step(wF.y, 0.74f);
            float3 winCol = (fract(wRnd * 19.3f) > 0.42f) ? u.stop3.rgb : u.stop0.rgb;
            float flicker = 0.72f + 0.28f * sin(t * 2.6f + wRnd * 30.0f + bin * 3.0f);
            col += winCol * winOn * winBox * flicker * (0.95f + mid * 0.45f + bin * 0.40f);
        }

        // Razor-crisp neon architectural edge border + glowing rooftop crown
        float dEdge = abs(dBox);
        float3 neonEdge = mix(u.stop0.rgb, u.stop3.rgb, clamp(yLocal / max(towerH, 0.01f), 0.0f, 1.0f));
        col += vizNeonFilament(dEdge, ptY * 0.65f, ptY * 3.2f, neonEdge, u.highlight.rgb, 1.08f + bin * 0.48f);

        if (vizHash11(tIdx * 41.3f) > 0.42f) {
            float mastH = 0.018f + vizHash11(tIdx * 12.1f) * 0.018f;
            float dMast = vizSdSegment(float2(lx, yLocal), float2(0.0f, towerH), float2(0.0f, towerH + mastH));
            col += vizNeonFilament(dMast, ptY * 0.45f, ptY * 1.9f, u.stop0.rgb, u.highlight.rgb, 0.95f);
            float dBeacon = length(float2(lx, yLocal - (towerH + mastH)));
            col += vizNeonFilament(dBeacon, ptY * 1.10f, ptY * 3.4f, u.stop0.rgb, float3(1.0f), 1.25f + bass * 0.55f + beat * 0.35f);
        }
    } else {
        float dEdgeR = abs(dBox);
        float reflFade = exp(-yLocal * 5.6f);
        float3 reflCol = mix(u.stop0.rgb, u.stop3.rgb, clamp(yLocal * 3.0f, 0.0f, 1.0f));
        col += reflCol * exp(-dEdgeR / (ptY * 1.15f)) * reflFade * (0.55f + bin * 0.35f);

        float lineDist = abs(fract(yLocal * 48.0f - t * 0.35f) - 0.5f);
        float waterLine = smoothstep(0.065f, 0.0f, lineDist) * reflFade;
        col += mix(u.stop3.rgb, u.stop1.rgb, clamp(yLocal * 3.2f, 0.0f, 1.0f)) * waterLine * (0.24f + mid * 0.16f);
    }

    float dWater = abs(uv.y - waterY);
    col += vizNeonFilament(dWater, ptY * 0.72f, ptY * 3.6f, u.stop3.rgb, u.highlight.rgb, 1.24f + bass * 0.42f + beat * 0.25f);

    return col;
}

// ============================================================================
// PRESET 04: EQ CHẤT LỎNG (Liquid EQ — 5-Layer Iridescent Glass Ocean!)
// Glossy refractive waves + vivid bass surge + crest pearls + 3D hollow glass bubbles
// ============================================================================
static inline float vizLiquidWaveHeight(float x, float layerIdx, float t, float bass, float beat, texture1d<float> audioTex) {
    float bell = exp(-pow((x - 0.5f) / 0.38f, 2.0f));
    float spec = sampleFFT(audioTex, clamp(abs(x - 0.5f) * 1.65f + layerIdx * 0.055f, 0.02f, 0.96f));
    float w1 = sin(x * 18.0f + t * (1.85f + layerIdx * 0.34f) + layerIdx * 1.7f) * 0.022f;
    float w2 = sin(x * 36.0f - t * (2.6f + layerIdx * 0.24f) + layerIdx * 3.1f) * 0.011f;
    float w3 = cos(x * 58.0f + t * 3.3f - layerIdx * 2.2f) * 0.005f;
    float baseLine = 0.688f - layerIdx * 0.022f;
    float lift = (0.036f + spec * (0.215f - layerIdx * 0.018f) + bass * 0.042f + beat * 0.024f) * (0.26f + 0.74f * bell);
    return baseLine - lift + (w1 + w2 + w3) * (0.55f + spec * 0.90f);
}

static inline float3 viz04_liquidEQ(float2 uv, float2 pn, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float mid = u.audioEnergy.y;
    float beat = u.fxParams.x;
    float ptY = vizPtY(u);
    float aspect = u.viewportAndTime.w;

    float3 col = vizBackdrop(u, uv);

    // 5 crisp overlapping translucent liquid spectral curves
    float frontWaveY = 1.0f;
    for (int li = 4; li >= 0; --li) {
        float fl = float(li);
        float yC = vizLiquidWaveHeight(uv.x, fl, t, bass, beat, audioTex);
        float eps = 0.0022f;
        float yR = vizLiquidWaveHeight(uv.x + eps, fl, t, bass, beat, audioTex);
        float slope = (yR - yC) / eps;
        float distPerp = abs(uv.y - yC) / sqrt(1.0f + slope * slope);

        if (li == 0) frontWaveY = yC;

        float3 layerCol = vizPalette5(u, (4.0f - fl) / 4.2f);

        if (uv.y > yC) {
            float depth = clamp((uv.y - yC) / 0.36f, 0.0f, 1.0f);
            float meniscus = exp(-max(uv.y - yC, 0.0f) / 0.024f);
            float fillAlpha = (li == 0) ? 0.56f : (0.12f + (4.0f - fl) * 0.042f);
            float3 bodyTint = mix(layerCol * 0.68f, u.bgBot.rgb * 1.35f + u.stop1.rgb * 0.24f, depth) + layerCol * meniscus * 0.28f;
            col = mix(col, bodyTint, fillAlpha * (1.0f - depth * 0.28f));
        }

        float coreW = (li == 0) ? (ptY * 0.95f) : (ptY * 0.58f);
        float haloW = (li == 0) ? (ptY * 4.4f) : (ptY * 2.4f);
        float crestIntensity = (li == 0) ? (1.38f + bass * 0.45f + beat * 0.25f) : (0.74f + (4.0f - fl) * 0.14f);
        col += vizNeonFilament(distPerp, coreW, haloW, layerCol, u.highlight.rgb, crestIntensity);

        if (li <= 1) {
            float yL = vizLiquidWaveHeight(uv.x - eps, fl, t, bass, beat, audioTex);
            float curv = max(0.0f, (yL + yR - 2.0f * yC) * 440.0f);
            float peakSpark = smoothstep(0.45f, 1.65f, curv) * exp(-distPerp / (ptY * 2.0f));
            col += float3(1.0f, 0.99f, 1.0f) * peakSpark * (1.28f + beat * 0.35f);
        }
    }

    if (uv.y > frontWaveY) {
        float subMask = smoothstep(frontWaveY, frontWaveY + 0.045f, uv.y);
        float2 q = float2(uv.x * aspect, uv.y) * 5.4f;
        float c1 = sin(q.x * 1.4f + t * 1.35f + cos(q.y * 1.5f - t * 0.90f));
        float c2 = cos(q.x * 2.1f - q.y * 1.7f + t * 0.85f);
        float caustic = pow(clamp(0.5f + 0.5f * c1 * c2, 0.0f, 1.0f), 4.0f);
        col += mix(u.stop3.rgb, u.highlight.rgb, 0.45f) * caustic * subMask * (0.18f + mid * 0.18f + bass * 0.12f);

        for (int b = 0; b < 26; ++b) {
            float fb = float(b);
            float bx = 0.05f + vizHash11(fb * 19.7f + 0.4f) * 0.90f;
            float rise = fract(vizHash11(fb * 37.3f + 2.1f) - t * (0.048f + vizHash11(fb * 11.3f) * 0.045f));
            float by = mix(frontWaveY + 0.02f, 0.96f, rise);
            float bRad = mix(ptY * 2.2f, ptY * 5.8f, vizHash11(fb * 53.1f));
            float2 bp = float2((uv.x - bx) * aspect, uv.y - by);
            float bd = length(bp);
            float rim = exp(-abs(bd - bRad) / (ptY * 0.50f)) * 0.68f;
            float specDot = exp(-length(bp - float2(-bRad * 0.35f, -bRad * 0.35f)) / (ptY * 0.58f)) * 0.98f;
            float bAlpha = smoothstep(frontWaveY, frontWaveY + 0.05f, by) * (1.0f - smoothstep(0.92f, 1.0f, by));
            col += mix(u.stop3.rgb, float3(1.0f), 0.72f) * (rim + specDot) * bAlpha;
        }
    }

    return col;
}

// ============================================================================
// PRESET 05: VIÊN NANG NỔI (Floating Capsules — 32 Sculpted 3D Studio Glass Pills!)
// Cylindrical 3D specular shading + vivid audio elongation + dual silk harmonic threads
// ============================================================================
static inline float3 viz05_floatingCapsules(float2 uv, float2 pn, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float mid = u.audioEnergy.y;
    float beat = u.fxParams.x;
    float ptY = vizPtY(u);
    float aspect = u.viewportAndTime.w;

    float3 col = vizBackdrop(u, uv);

    // Warm volumetric gallery spotlight behind capsule wave
    float studioPool = exp(-pow(length((uv - float2(0.5f, 0.49f)) * float2(1.20f, 2.05f)) / 0.44f, 2.0f));
    col += mix(u.glowA.rgb, u.glowB.rgb, smoothstep(0.16f, 0.84f, uv.x)) * studioPool * (0.14f + bass * 0.16f + beat * 0.12f);

    // 32 sculpted 3D pill capsules across [0.055..0.945]
    const float spanL = 0.055f;
    const float spanR = 0.945f;
    const float numCaps = 32.0f;
    float normX = (uv.x - spanL) / (spanR - spanL);

    float waveAmp = 0.032f + mid * 0.022f + bass * 0.012f;
    float spineY = 0.492f + sin(normX * kTau * 0.85f - t * 1.65f) * waveAmp;

    if (normX >= -0.02f && normX <= 1.02f) {
        float cellF = clamp(normX * numCaps, 0.0f, numCaps - 0.001f);
        float cIdx = floor(cellF);
        float cU = (cIdx + 0.5f) / numCaps;
        float cellX = fract(cellF) - 0.5f;

        float spec = sampleFFT(audioTex, cU * 0.85f);
        float cCenterY = 0.492f + sin(cU * kTau * 0.85f - t * 1.65f) * waveAmp;
        float bell = 0.34f + 0.66f * exp(-pow((cU - 0.45f) / 0.42f, 2.0f));
        float halfH = max(0.009f, 0.011f + spec * (0.135f + beat * 0.025f) * (0.58f + 0.42f * bell));

        float cellW = (spanR - spanL) / numCaps;
        float localX = cellX * cellW * aspect;
        float halfW = 0.27f * cellW * aspect;

        float2 q = float2(localX, uv.y - cCenterY);
        float dCap = vizSdRoundBox(q, float2(halfW, halfH), halfW * 0.98f);
        float3 capTint = vizPalette5(u, cU);

        // 3D cylindrical glass pill shading with sharp specular key-light + Fresnel rim
        float mask = smoothstep(ptY * 0.52f, -ptY * 0.25f, dCap);
        if (mask > 0.001f) {
            float nx = clamp(localX / max(halfW, 1e-4f), -1.0f, 1.0f);
            float ny = clamp((uv.y - cCenterY) / max(halfH, 1e-4f), -1.0f, 1.0f);
            float nz = sqrt(max(0.0f, 1.0f - nx * nx));
            float topLight = smoothstep(0.90f, -0.95f, ny);
            float cylSpec = pow(max(0.0f, dot(normalize(float3(nx, ny * 0.22f, nz)), normalize(float3(-0.38f, -0.32f, 0.86f)))), 10.0f);
            float rimFresnel = pow(1.0f - nz, 2.0f);
            float3 shade = mix(capTint * 0.58f, mix(capTint, u.highlight.rgb, 0.46f), topLight * 0.82f);
            shade += u.highlight.rgb * (cylSpec * 0.58f + rimFresnel * 0.28f);
            col += shade * mask * (1.02f + spec * 0.42f);
        }

        float aura = exp(-max(dCap, 0.0f) / (ptY * 4.4f));
        col += capTint * aura * (0.16f + spec * 0.24f);
    }

    // Dual razor-crisp iridescent silk wave threads weaving across capsules
    if (normX >= 0.0f && normX <= 1.0f) {
        float slope = cos(normX * kTau * 0.85f - t * 1.65f) * kTau * 0.85f * waveAmp / (spanR - spanL);
        float dSilk = abs(uv.y - spineY) / sqrt(1.0f + slope * slope);
        float3 silkCol = vizPalette5(u, normX);
        col += vizNeonFilament(dSilk, ptY * 0.52f, ptY * 2.8f, silkCol, float3(1.0f, 0.99f, 0.92f), 1.15f + beat * 0.25f);

        float spine2Y = 0.492f + cos(normX * kTau * 1.25f + t * 1.15f) * (waveAmp * 0.58f);
        float dSilk2 = abs(uv.y - spine2Y);
        col += vizNeonFilament(dSilk2, ptY * 0.34f, ptY * 1.8f, vizPalette5(u, 1.0f - normX), u.highlight.rgb, 0.55f + mid * 0.30f);
    }

    // Mirrored obsidian stage reflection bar below
    float floorY = 0.788f;
    float2 qFloor = float2((uv.x - 0.5f) * aspect, (uv.y - floorY) * 16.0f);
    float dFloor = vizSdRoundBox(qFloor, float2(0.45f * aspect, 0.052f), 0.046f);
    float floorMask = smoothstep(0.035f, -0.015f, dFloor);
    float3 floorCol = vizPalette5(u, clamp(normX, 0.0f, 1.0f));
    float floorMod = 0.35f + 0.65f * sampleFFT(audioTex, clamp(normX, 0.02f, 0.98f));
    col += floorCol * floorMask * floorMod * (0.28f + bass * 0.16f);

    return col;
}

// ============================================================================
// PRESET 06: NHẬT THỰC HÀO QUANG (Solar Halo — Compact Total Eclipse Corona!)
// Compact min-edge fitted obsidian moon + fiery FBM corona + diamond-ring flare
// ============================================================================
static inline float3 viz06_solarHalo(float2 uv, float2 pn, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float beat = u.fxParams.x;
    float pt = vizPtN(u);

    float3 col = vizBackdrop(u, uv);
    float r = length(pn);
    float ang = atan2(pn.y, pn.x);
    float angU = fract(ang / kTau + 0.5f);

    // Subtle crisp starfield outside corona
    col += u.highlight.rgb * vizStarLayer(pn + 1.5f, 9.0f, t, 0.87f) * smoothstep(0.28f, 0.55f, r) * 0.52f;

    // Compact obsidian moon (38% portrait width) leaving massive velvet OLED margins!
    float moonR = 0.190f + bass * 0.010f;
    float spec = sampleFFT(audioTex, abs(angU * 2.0f - 1.0f) * 0.85f);

    if (r > moonR * 0.94f) {
        float radial = max(0.0f, r - moonR);
        float2 polarP = float2(ang * 3.0f, r * 6.5f - t * 0.58f);
        float n1 = vizFBM(polarP + float2(t * 0.14f, 0.0f));
        float n2 = vizFBM(polarP * 2.1f - float2(t * 0.25f, t * 0.40f));
        float rays = 0.55f + 0.45f * sin(ang * 14.0f + n1 * 4.0f - t * 0.65f);
        float coronaReach = 0.105f + spec * 0.115f + bass * 0.045f + n1 * 0.065f;
        float corona = exp(-radial / max(coronaReach, 0.018f)) * (0.55f + 0.45f * rays) * (0.65f + 0.55f * n2);
        float3 coronaCol = vizPalette5(u, clamp(radial * 4.2f + n1 * 0.22f, 0.0f, 1.0f));
        col += coronaCol * corona * (1.12f + bass * 0.48f);

        // Delicate radial solar plasma filaments
        float filamentAngle = fract(ang / kTau * 64.0f) - 0.5f;
        float filDist = abs(filamentAngle) * r * kTau / 64.0f;
        float filLen = 0.028f + spec * 0.095f;
        float filMask = smoothstep(filLen, 0.0f, radial) * exp(-filDist / (pt * 0.85f));
        col += mix(u.stop1.rgb, u.highlight.rgb, 0.5f) * filMask * (0.48f + spec * 0.62f);
    }

    // Razor-bright incandescent Fresnel eclipse rim
    float dRim = abs(r - moonR);
    float3 rimTint = mix(u.stop0.rgb, u.stop2.rgb, 0.35f + 0.35f * sin(ang * 2.0f + t));
    col += vizNeonFilament(dRim, pt * 0.72f, pt * 3.6f, rimTint, float3(1.0f, 0.98f, 0.90f), 1.28f + beat * 0.42f);

    // Pinpoint Baily's bead diamond-ring flare orbiting top-right edge
    float beadAng = -0.68f + sin(t * 0.32f) * 0.28f;
    float2 beadPos = float2(cos(beadAng), sin(beadAng)) * moonR;
    float dBead = length(pn - beadPos);
    float beadCore = exp(-dBead * dBead / (0.00038f + bass * 0.00025f));
    float anamorphicStreak = exp(-abs(pn.y - beadPos.y) / (pt * 1.4f)) * exp(-abs(pn.x - beadPos.x) * 8.5f);
    col += float3(1.0f, 0.95f, 0.85f) * (beadCore * (1.40f + beat * 0.65f) + anamorphicStreak * (0.42f + bass * 0.35f));

    // Pitch-black obsidian occulting moon disc
    float moonMask = smoothstep(moonR + pt * 0.7f, moonR - pt * 0.7f, r);
    col = mix(col, u.bgTop.rgb * 0.40f, moonMask * 0.98f);

    return col;
}

// ============================================================================
// PRESET 07: DAO ĐỘNG KÝ CRT (Laser Oscilloscope — Precision Phosphor Beam!)
// Crisp studio graticule + restrained centered dual electron phosphor beams
// ============================================================================
static inline float3 viz07_laserOscilloscope(float2 uv, float2 pn, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float mid = u.audioEnergy.y;
    float ptY = vizPtY(u);

    float2 c = uv - 0.5f;
    float r2 = dot(c, c);
    float2 crtUV = c * (1.0f + r2 * 0.11f) + 0.5f;
    float3 col = vizBackdrop(u, crtUV);

    // Subtle precision studio oscilloscope graticule confined gracefully to center band
    float2 gridPos = (crtUV - 0.5f) * float2(10.0f, 18.0f);
    float2 gLine = abs(fract(gridPos + 0.5f) - 0.5f);
    float gridMask = max(smoothstep(0.018f, 0.0f, gLine.x), smoothstep(0.018f, 0.0f, gLine.y));
    float centerCross = max(smoothstep(ptY * 0.6f, 0.0f, abs(crtUV.x - 0.5f)), smoothstep(ptY * 0.6f, 0.0f, abs(crtUV.y - 0.5f)));
    float tickX = smoothstep(ptY * 2.5f, 0.0f, abs(crtUV.y - 0.5f)) * smoothstep(0.035f, 0.0f, abs(fract(gridPos.x * 5.0f + 0.5f) - 0.5f));
    float tickY = smoothstep(ptY * 2.5f, 0.0f, abs(crtUV.x - 0.5f)) * smoothstep(0.035f, 0.0f, abs(fract(gridPos.y * 5.0f + 0.5f) - 0.5f));
    float graticuleFade = smoothstep(0.42f, 0.18f, abs(crtUV.y - 0.5f));
    col += u.stop0.rgb * (gridMask * 0.048f + centerCross * 0.11f + max(tickX, tickY) * 0.13f) * graticuleFade;

    float xN = clamp(crtUV.x, 0.005f, 0.995f);
    float eps = 0.004f;
    float amp = 0.105f + bass * 0.028f; // compact restrained amplitude!

    // Channel A (Primary razor-crisp emerald-cyan phosphor beam)
    float wL0 = sampleWaveL(audioTex, xN) * amp;
    float wL1 = sampleWaveL(audioTex, xN + eps) * amp;
    float slopeL = (wL1 - wL0) / eps;
    float dL = abs((crtUV.y - 0.50f) - wL0) / sqrt(1.0f + slopeL * slopeL);
    float velBrightL = 1.0f / (0.68f + abs(slopeL) * 0.24f);
    float3 beamColL = mix(u.stop0.rgb, u.stop1.rgb, xN);
    col += vizNeonFilament(dL, ptY * 0.68f, ptY * 3.6f, beamColL, u.highlight.rgb, (1.12f + mid * 0.28f) * velBrightL);

    // Channel B (Delicate secondary cyan-violet persistence trace)
    float wR0 = sampleWaveR(audioTex, xN) * amp * 0.68f;
    float wR1 = sampleWaveR(audioTex, xN + eps) * amp * 0.68f;
    float slopeR = (wR1 - wR0) / eps;
    float dR = abs((crtUV.y - 0.50f) - wR0) / sqrt(1.0f + slopeR * slopeR);
    float3 beamColR = mix(u.stop2.rgb, u.stop3.rgb, xN);
    col += vizNeonFilament(dR, ptY * 0.48f, ptY * 2.5f, beamColR, u.highlight.rgb, 0.55f);

    col *= 0.95f + 0.05f * sin(crtUV.y * u.viewportAndTime.y * 0.90f + t * 1.8f);
    float crtMask = smoothstep(0.0f, 0.018f, crtUV.x) * smoothstep(1.0f, 0.982f, crtUV.x)
                  * smoothstep(0.0f, 0.018f, crtUV.y) * smoothstep(1.0f, 0.982f, crtUV.y);
    col *= crtMask;

    return col;
}

// ============================================================================
// PRESET 08: ĐỒ THỊ LISSAJOUS (Lissajous Curve — Fileso IMG_5561 Elevated!)
// Compact 54%-width centered stereo plasma knot + gossamer echo + pinpoint crossing flares
// ============================================================================
static inline float2 vizLissajousPt(float s, float t, float bass, float mid, float treble, texture1d<float> audioTex) {
    float a = s * kTau;
    float wL = sampleWaveL(audioTex, s) * (0.036f + bass * 0.026f);
    float wR = sampleWaveR(audioTex, s) * (0.036f + mid * 0.026f);
    // Compact radius 0.225 in pn -> total span ~54% of portrait screen width (exact Fileso IMG_5561!)
    float r = 0.225f + bass * 0.024f;
    float x = sin(3.0f * a + t * 0.68f) * r * 0.88f
            + sin(5.0f * a - t * 0.42f) * (0.036f + treble * 0.022f)
            + wL * cos(a * 2.0f);
    float y = sin(4.0f * a + t * 0.55f + 0.95f) * r * 0.96f
            + cos(2.0f * a + t * 0.80f) * (0.040f + mid * 0.022f)
            + wR * sin(a * 2.0f);
    return float2(x, y);
}

static inline float3 viz08_lissajousCurve(float2 uv, float2 pn, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float mid = u.audioEnergy.y;
    float treble = u.audioEnergy.z;
    float beat = u.fxParams.x;
    float pt = vizPtN(u);

    float3 col = vizBackdrop(u, uv);

    // Subtle deep plum central aura strictly behind the knot (huge velvety dark OLED margins!)
    float aura = exp(-dot(pn, pn) * 14.0f);
    col += mix(u.glowA.rgb, u.glowB.rgb, 0.5f + 0.5f * sin(t * 0.4f)) * aura * (0.085f + bass * 0.07f);

    if (length(pn) < 0.44f) {
        const int kSegs = 96;
        float2 prevMain = vizLissajousPt(0.0f, t, bass, mid, treble, audioTex);
        float2 prevGhost = vizLissajousPt(0.0f, t - 0.18f, bass * 0.88f, mid * 0.88f, treble * 0.88f, audioTex) * 1.05f;

        float minDMain = 1e5f;
        float bestSMain = 0.0f;
        int bestIMain = -100;
        float secondDMain = 1e5f;

        float minDGhost = 1e5f;
        float bestSGhost = 0.0f;

        for (int i = 1; i <= kSegs; ++i) {
            float s = float(i) / float(kSegs);
            float2 curMain = vizLissajousPt(s, t, bass, mid, treble, audioTex);
            float2 curGhost = vizLissajousPt(s, t - 0.18f, bass * 0.88f, mid * 0.88f, treble * 0.88f, audioTex) * 1.05f;

            float dM = vizSdSegment(pn, prevMain, curMain);
            float dG = vizSdSegment(pn, prevGhost, curGhost);

            if (dM < minDMain) {
                int ringDist = min(abs(i - bestIMain), kSegs - abs(i - bestIMain));
                if (ringDist >= 5) {
                    secondDMain = min(secondDMain, minDMain);
                }
                minDMain = dM;
                bestSMain = s;
                bestIMain = i;
            } else {
                int ringDist = min(abs(i - bestIMain), kSegs - abs(i - bestIMain));
                if (ringDist >= 5 && dM < secondDMain) {
                    secondDMain = dM;
                }
            }
            if (dG < minDGhost) {
                minDGhost = dG;
                bestSGhost = s;
            }

            prevMain = curMain;
            prevGhost = curGhost;
        }

        // Continuous silky-smooth razor neon ribbon (ZERO segment joint dots!)
        float3 mainTint = vizPalette5(u, fract(bestSMain * 1.5f + t * 0.055f));
        col += vizNeonFilament(minDMain, pt * 0.88f, pt * 4.4f, mainTint, u.highlight.rgb, 1.18f + bass * 0.25f);

        // Gossamer rose-violet harmonic echo ribbon
        float3 ghostTint = mix(vizPalette5(u, fract(bestSGhost * 1.5f + t * 0.055f + 0.35f)), u.stop3.rgb, 0.45f);
        col += vizNeonFilament(minDGhost, pt * 0.50f, pt * 2.4f, ghostTint, u.highlight.rgb, 0.52f);

        // True non-adjacent curve intersections ignite into smooth pinpoint star flares!
        float crossDist = length(float2(minDMain, secondDMain));
        float crossFlare = exp(-crossDist / (pt * 5.2f)) * exp(-crossDist * crossDist / (pt * pt * 18.0f));
        col += float3(1.0f, 0.96f, 1.0f) * crossFlare * (1.25f + beat * 0.50f);

        // 2 crisp glowing energy pearls gliding smoothly along the knot
        for (int b = 0; b < 2; ++b) {
            float bs = fract(t * (0.14f + float(b) * 0.04f) + float(b) * 0.50f);
            float2 bp = vizLissajousPt(bs, t, bass, mid, treble, audioTex);
            float bd = length(pn - bp);
            float3 bCol = vizPalette5(u, float(b) * 0.55f);
            col += bCol * exp(-bd / (pt * 13.0f)) * 0.48f + float3(1.0f) * exp(-bd * bd / (pt * pt * 4.2f)) * (1.35f + beat * 0.45f);
        }
    }

    return col;
}

// ============================================================================
// PRESET 09: XOẮN DNA (DNA Helix — Compact 3D Translucent Double Helix!)
// Min-edge fitted 3D helical strands + FFT base-pair rungs + glossy phosphate pearls
// ============================================================================
static inline float3 viz09_dnaHelix(float2 uv, float2 pn, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float pt = vizPtN(u);

    float3 col = vizBackdrop(u, uv);
    float2 q = vizRot(pn, 0.26f);

    // Subtle delicate ambient spine glow
    col += mix(u.glowA.rgb, u.glowB.rgb, uv.y) * exp(-abs(q.x) * 8.0f) * (0.075f + bass * 0.055f);

    const int kPairs = 16;
    float2 prevA = float2(0.0f);
    float2 prevB = float2(0.0f);
    float prevZA = 0.0f;
    float prevZB = 0.0f;

    for (int i = 0; i < kPairs; ++i) {
        float fi = float(i) / float(kPairs - 1);
        float yPos = mix(-0.46f, 0.46f, fi);
        float bin = sampleFFT(audioTex, fi * 0.85f);
        float twist = fi * kTau * 1.75f - t * 1.20f;
        float helixR = 0.145f + bin * 0.036f + bass * 0.012f;

        float xA = cos(twist) * helixR;
        float zA = sin(twist);
        float xB = -xA;
        float zB = -zA;

        float scaleA = 1.0f / (1.0f - zA * 0.20f);
        float scaleB = 1.0f / (1.0f - zB * 0.20f);
        float2 ptA = float2(xA * scaleA, yPos);
        float2 ptB = float2(xB * scaleB, yPos);

        float dRung = vizSdSegment(q, ptA, ptB);
        float rungU = clamp((q.x - ptA.x) / ((ptB.x - ptA.x) + sign(ptB.x - ptA.x + 1e-5f) * 1e-4f), 0.0f, 1.0f);
        float3 rungCol = mix(u.stop0.rgb, u.stop3.rgb, rungU);
        float rungDepth = 0.55f + 0.45f * max(zA, zB);
        col += vizNeonFilament(dRung, pt * 0.55f, pt * 2.4f, rungCol, u.highlight.rgb, (0.42f + bin * 0.48f) * rungDepth);

        if (i > 0) {
            float depthA = smoothstep(-1.2f, 1.0f, (zA + prevZA) * 0.5f);
            float depthB = smoothstep(-1.2f, 1.0f, (zB + prevZB) * 0.5f);
            float dSegA = vizSdSegment(q, prevA, ptA);
            float dSegB = vizSdSegment(q, prevB, ptB);
            col += vizNeonFilament(dSegA, pt * mix(0.55f, 1.25f, depthA), pt * mix(2.2f, 4.5f, depthA), u.stop0.rgb, u.highlight.rgb, 0.42f + 0.68f * depthA);
            col += vizNeonFilament(dSegB, pt * mix(0.55f, 1.25f, depthB), pt * mix(2.2f, 4.5f, depthB), u.stop3.rgb, u.highlight.rgb, 0.42f + 0.68f * depthB);
        }

        float rA = mix(0.011f, 0.021f, smoothstep(-1.0f, 1.0f, zA)) * (1.0f + bin * 0.22f);
        float rB = mix(0.011f, 0.021f, smoothstep(-1.0f, 1.0f, zB)) * (1.0f + bin * 0.22f);
        float2 dPA = q - ptA;
        float2 dPB = q - ptB;
        float lA = length(dPA);
        float lB = length(dPB);
        if (lA < rA * 2.4f) {
            float mA = smoothstep(rA + pt * 0.5f, rA - pt * 0.5f, lA);
            float specA = exp(-length(dPA - float2(-rA * 0.3f, -rA * 0.3f)) / max(rA * 0.35f, 1e-4f));
            col += (u.stop0.rgb * (0.75f + 0.38f * zA) + float3(1.0f) * specA * 0.82f) * mA;
            col += u.stop0.rgb * exp(-max(lA - rA, 0.0f) / (pt * 3.5f)) * 0.28f;
        }
        if (lB < rB * 2.4f) {
            float mB = smoothstep(rB + pt * 0.5f, rB - pt * 0.5f, lB);
            float specB = exp(-length(dPB - float2(-rB * 0.3f, -rB * 0.3f)) / max(rB * 0.35f, 1e-4f));
            col += (u.stop3.rgb * (0.75f + 0.38f * zB) + float3(1.0f) * specB * 0.82f) * mB;
            col += u.stop3.rgb * exp(-max(lB - rB, 0.0f) / (pt * 3.5f)) * 0.28f;
        }

        prevA = ptA; prevB = ptB; prevZA = zA; prevZB = zB;
    }

    return col;
}

// ============================================================================
// PRESET 10: CỰC QUANG BẮC CỰC (Aurora Ribbon — Gossamer Arctic Curtains!)
// Delicate vertical FBM light curtains + alpine fjord ridge + glassy mirror reflection
// ============================================================================
static inline float3 vizAuroraCurtains(float2 uv, float t, float bass, float mid, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float3 accum = float3(0.0f);
    for (int layer = 0; layer < 4; ++layer) {
        float fl = float(layer);
        float speed = (0.13f + fl * 0.05f) * (1.0f + mid * 0.18f);
        float x = uv.x * (2.6f + fl * 0.75f) + t * speed * ((layer % 2 == 0) ? 1.0f : -0.8f);
        float spec = sampleFFT(audioTex, clamp(uv.x * 0.85f + fl * 0.04f, 0.02f, 0.96f));
        float waveY = 0.38f + fl * 0.052f
                    + sin(x * 1.45f + fl * 2.1f) * 0.045f
                    + cos(x * 2.8f - t * 0.40f) * 0.022f
                    - spec * 0.068f;

        float rays = vizFBM(float2(x * 4.2f + sin(uv.y * 2.0f + t * 0.3f) * 0.35f, fl * 5.3f + t * 0.12f));
        float fineStreaks = 0.50f + 0.50f * sin(x * 28.0f + rays * 8.0f);

        float dy = waveY - uv.y;
        float bottomEdge = smoothstep(-0.020f, 0.012f, dy);
        float upFade = exp(-max(dy, 0.0f) / (0.125f + spec * 0.095f + bass * 0.035f));
        float curtain = bottomEdge * upFade * pow(clamp(rays * 1.32f, 0.0f, 1.0f), 1.75f) * fineStreaks;

        float altT = clamp(max(dy, 0.0f) * 3.8f + fl * 0.14f, 0.0f, 1.0f);
        float3 curCol = vizPalette5(u, altT);
        accum += curCol * curtain * (0.62f + spec * 0.52f);
    }
    return accum;
}

static inline float3 viz10_auroraRibbon(float2 uv, float2 pn, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float mid = u.audioEnergy.y;
    float aspect = u.viewportAndTime.w;
    float horizonY = 0.68f;

    float3 col = vizBackdrop(u, uv);

    float mX = uv.x * 5.2f;
    float mountain = horizonY - (0.040f + 0.048f * abs(sin(mX * 1.15f + 0.7f))
                               + 0.024f * vizValueNoise(float2(mX * 2.8f, 1.3f))
                               + 0.014f * sin(mX * 3.7f - 1.1f));

    if (uv.y < horizonY) {
        float stars = vizStarLayer(uv * float2(aspect, 1.0f), 16.0f, t, 0.84f)
                    + vizStarLayer(uv * float2(aspect, 1.0f) + 5.1f, 30.0f, t * 0.7f, 0.91f) * 0.55f;
        col += u.highlight.rgb * stars * (1.0f - smoothstep(0.42f, horizonY, uv.y));
        col += vizAuroraCurtains(uv, t, bass, mid, u, audioTex);

        if (uv.y > mountain) {
            float rim = exp(-(uv.y - mountain) * 160.0f);
            col = mix(u.bgBot.rgb * 0.52f, u.stop0.rgb * 0.35f, rim * 0.42f);
        }
    } else {
        float yRefl = horizonY - (uv.y - horizonY) * 1.18f;
        float ripple = sin((uv.y - horizonY) * 145.0f - t * 2.6f + vizValueNoise(float2(uv.x * 16.0f, uv.y * 40.0f)) * 3.8f) * 0.012f;
        float2 reflUV = float2(clamp(uv.x + ripple, 0.0f, 1.0f), clamp(yRefl, 0.0f, horizonY));
        float3 aurRefl = vizAuroraCurtains(reflUV, t, bass, mid, u, audioTex);
        float fade = exp(-(uv.y - horizonY) * 4.4f);
        col += aurRefl * fade * 0.52f;
        col += u.stop1.rgb * exp(-abs(uv.y - horizonY) * 200.0f) * 0.30f;
    }

    return col;
}

// ============================================================================
// PRESET 11: MƯA RƠI MẶT NƯỚC (Pulse Rings — Delicate Moonlit Rain Ripples!)
// Crisp capillary water ripples + gossamer falling rain streaks
// ============================================================================
static inline float3 viz11_pulseRings(float2 uv, float2 pn, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float mid = u.audioEnergy.y;
    float ptY = vizPtY(u);
    float aspect = u.viewportAndTime.w;
    float minDim = min(aspect, 1.0f);

    float3 col = vizBackdrop(u, uv);
    float waterHorizon = 0.45f;

    float mist = exp(-pow((uv.y - waterHorizon) / 0.11f, 2.0f));
    col += mix(u.glowA.rgb, u.glowB.rgb, 0.5f) * mist * (0.12f + bass * 0.08f);

    if (uv.y > waterHorizon - 0.03f) {
        float waterMask = smoothstep(waterHorizon - 0.015f, waterHorizon + 0.055f, uv.y);
        for (int i = 0; i < 10; ++i) {
            float fi = float(i);
            float cycleLen = 2.1f + vizHash11(fi * 13.7f) * 1.4f;
            float phase = fract((t * (0.85f + bass * 0.14f) + vizHash11(fi * 29.3f) * 5.0f) / cycleLen);
            float seed = floor((t * (0.85f + bass * 0.14f) + vizHash11(fi * 29.3f) * 5.0f) / cycleLen);
            float rx = 0.15f + vizHash11(fi * 17.1f + seed * 3.7f) * 0.70f;
            float ry = mix(waterHorizon + 0.06f, 0.86f, vizHash11(fi * 43.9f + seed * 7.1f));
            float depthScale = mix(0.45f, 1.08f, (ry - waterHorizon) / (0.88f - waterHorizon));

            float bin = sampleFFT(audioTex, fract(fi * 0.13f));
            float maxR = (0.165f + bin * 0.075f) * minDim * depthScale;
            float curR = phase * maxR;
            float2 dp = float2((uv.x - rx) * aspect, (uv.y - ry) * 3.15f);
            float dist = length(dp);

            float fade = (1.0f - phase) * smoothstep(0.0f, 0.08f, phase);
            float3 rCol = vizPalette5(u, fract(fi * 0.19f + phase * 0.25f));
            float d0 = abs(dist - curR);
            float d1 = abs(dist - max(0.0f, curR - 0.022f * minDim * depthScale));
            float d2 = abs(dist - max(0.0f, curR - 0.042f * minDim * depthScale));
            float rWave = exp(-d0 / (ptY * 1.45f)) * 1.10f
                        + exp(-d1 / (ptY * 1.85f)) * 0.52f * smoothstep(0.12f, 0.35f, phase)
                        + exp(-d2 / (ptY * 2.25f)) * 0.24f * smoothstep(0.24f, 0.50f, phase);

            float specBoost = 0.72f + 0.48f * abs(dp.y / max(dist, 1e-4f));
            col += mix(rCol, u.highlight.rgb, 0.45f * exp(-d0 / (ptY * 0.8f))) * rWave * fade * specBoost * waterMask * (0.76f + bin * 0.40f);

            if (phase < 0.13f) {
                float sp = sin(phase / 0.13f * kPi);
                float dSplash = length(float2((uv.x - rx) * aspect, (uv.y - (ry - sp * 0.014f * depthScale))));
                col += float3(1.0f) * exp(-dSplash / (ptY * 1.4f)) * sp * 1.15f * waterMask;
            }
        }
    }

    // Crisp gossamer falling rain streaks
    for (int r = 0; r < 18; ++r) {
        float fr = float(r);
        float speed = 1.55f + vizHash11(fr * 11.3f) * 1.10f;
        float dropP = fract(t * speed * 0.55f + vizHash11(fr * 27.9f));
        float startX = 0.08f + vizHash11(fr * 7.3f + floor(t * speed * 0.55f + vizHash11(fr * 27.9f)) * 1.9f) * 0.88f;
        float yHead = mix(-0.06f, 0.84f, dropP);
        float len = 0.028f + mid * 0.012f;
        float2 head = float2(startX * aspect, yHead);
        float2 tail = head + float2(len * 0.16f, -len);
        float dRain = vizSdSegment(float2(uv.x * aspect, uv.y), tail, head);
        float rainAlpha = smoothstep(0.0f, 0.15f, dropP) * (1.0f - smoothstep(0.82f, 1.0f, dropP));
        col += mix(u.stop0.rgb, u.highlight.rgb, 0.65f) * exp(-dRain / (ptY * 0.55f)) * 0.40f * rainAlpha;
    }

    return col;
}

// ============================================================================
// PRESET 12: TINH VÂN HẠT SÁNG (Nebula Particles — Compact Deep-Space Nebula!)
// Min-edge fitted domain-warped jewel nebula + pinpoint 4-point diffraction stars
// ============================================================================
static inline float3 viz12_nebulaParticles(float2 uv, float2 pn, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float mid = u.audioEnergy.y;
    float beat = u.fxParams.x;

    float3 col = vizBackdrop(u, uv);
    float r = length(pn);

    float2 q = vizRot(pn, t * 0.055f) * 2.2f;
    float2 warp = float2(
        vizFBM(q + float2(t * 0.075f, -t * 0.055f)),
        vizFBM(q + float2(-t * 0.065f + 4.1f, t * 0.085f + 2.3f))
    );
    float neb1 = vizFBM(q + warp * 1.55f);
    float neb2 = vizFBM(q * 1.85f - warp * 1.30f + float2(3.1f, 1.7f));
    float radialEnv = exp(-r * r * 5.2f);
    float spec = sampleFFT(audioTex, clamp(r * 1.45f, 0.02f, 0.96f));

    float3 cloudA = vizPalette5(u, clamp(neb1 * 0.9f + 0.1f, 0.0f, 1.0f));
    float3 cloudB = vizPalette5(u, clamp(neb2 * 0.85f + 0.25f, 0.0f, 1.0f));
    col += cloudA * pow(max(neb1, 0.001f), 2.4f) * radialEnv * (0.85f + bass * 0.50f);
    col += cloudB * pow(max(neb2, 0.001f), 3.0f) * radialEnv * (0.65f + mid * 0.45f + spec * 0.35f);

    float core = exp(-r * r * (34.0f - bass * 8.0f));
    col += mix(u.glowA.rgb, u.highlight.rgb, 0.65f) * core * (0.78f + beat * 0.42f);

    for (int layer = 0; layer < 3; ++layer) {
        float fl = float(layer);
        float z = fract(t * (0.13f + fl * 0.038f) + fl * 0.333f);
        float scale = mix(11.0f, 2.2f, z);
        float fade = smoothstep(0.0f, 0.22f, z) * (1.0f - smoothstep(0.80f, 1.0f, z));
        float2 sp = pn * scale + float2(fl * 7.3f, fl * 11.9f);
        float2 id = floor(sp);
        float2 f = fract(sp) - 0.5f;
        float2 rnd = vizHash22(id + fl * 19.0f);
        if (rnd.x > 0.66f) {
            float2 off = (rnd - 0.5f) * 0.65f;
            float2 dVec = f - off;
            float d = length(dVec);
            float sz = mix(0.022f, 0.062f, fract(rnd.y * 13.7f)) * (1.0f + bass * 0.25f);
            float star = exp(-d / sz) + exp(-abs(dVec.x) / (sz * 0.14f)) * exp(-abs(dVec.y) / (sz * 2.0f)) * 0.48f
                                     + exp(-abs(dVec.y) / (sz * 0.14f)) * exp(-abs(dVec.x) / (sz * 2.0f)) * 0.48f;
            float3 sCol = mix(vizPalette5(u, fract(rnd.y * 7.1f)), float3(1.0f), 0.58f);
            col += sCol * star * fade * 0.78f;
        }
    }

    return col;
}

// ============================================================================
// PRESET 13: DÀN RACK HI-FI LED (Matrix LED — Compact Studio Rack Analyzer!)
// Precision 16×20 beveled micro-LED matrix framed cleanly inside center chassis
// ============================================================================
static inline float3 viz13_matrixLED(float2 uv, float2 pn, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float bass = u.audioEnergy.x;
    float ptY = vizPtY(u);

    float brush = vizValueNoise(float2(uv.x * 12.0f, uv.y * 420.0f)) * 0.015f;
    float3 col = vizBackdrop(u, uv) + brush;

    // Sleek compact centered glass display window (34% screen height!)
    float2 winMin = float2(0.085f, 0.330f);
    float2 winMax = float2(0.915f, 0.670f);
    float2 winCenter = (winMin + winMax) * 0.5f;
    float2 winHalf = (winMax - winMin) * 0.5f;
    float dWin = vizSdRoundBox((uv - winCenter) * float2(u.viewportAndTime.w, 1.0f),
                               float2(winHalf.x * u.viewportAndTime.w, winHalf.y), 0.018f);

    float bezel = exp(-abs(dWin) / (ptY * 0.95f));
    col += float3(0.30f, 0.34f, 0.40f) * bezel * 0.48f;

    if (dWin < 0.0f) {
        col = float3(0.015f, 0.018f, 0.026f);
        float2 gUV = (uv - winMin) / (winMax - winMin);
        const float cols = 16.0f;
        const float rows = 20.0f;
        float2 cellCoord = float2(gUV.x * cols, (1.0f - gUV.y) * rows);
        float2 id = floor(cellCoord);
        float2 f = fract(cellCoord) - 0.5f;

        float colU = (id.x + 0.5f) / cols;
        float rowU = (id.y + 0.5f) / rows;
        float spec = sampleFFT(audioTex, colU * 0.88f);
        float pk = max(samplePeak(audioTex, colU * 0.88f), spec);

        float litLevel = spec * rows * 0.94f;
        float peakRow = floor(clamp(pk * rows * 0.94f, 0.0f, rows - 1.0f));
        bool isLit = (id.y < litLevel);
        bool isPeak = (abs(id.y - peakRow) < 0.5f) && (pk > 0.04f);

        float dCell = vizSdRoundBox(f, float2(0.34f, 0.28f), 0.09f);
        float cellMask = smoothstep(0.055f, -0.035f, dCell);

        float3 ledCol = vizPalette5(u, clamp(rowU * 1.05f, 0.0f, 1.0f));
        float lensDome = 0.74f + 0.44f * exp(-dot(f + float2(0.0f, 0.08f), f + float2(0.0f, 0.08f)) * 12.0f);

        if (isLit) {
            float topSoft = clamp(litLevel - id.y, 0.28f, 1.0f);
            col += ledCol * lensDome * cellMask * (1.08f + bass * 0.16f) * topSoft;
            col += ledCol * exp(-max(dCell, 0.0f) * 10.5f) * 0.18f * topSoft;
        } else if (isPeak) {
            col += mix(ledCol, float3(1.0f), 0.48f) * lensDome * cellMask * 1.28f;
            col += ledCol * exp(-max(dCell, 0.0f) * 9.0f) * 0.24f;
        } else {
            col += float3(0.040f, 0.048f, 0.060f) * cellMask;
        }

        float glassSheen = smoothstep(0.55f, 0.0f, gUV.x * 0.6f + gUV.y) * 0.038f;
        col += float3(0.7f, 0.85f, 1.0f) * glassSheen;
    }

    return col;
}

// ============================================================================
// PRESET 14: ĐĨA THAN TURNTABLE (Vinyl Spectrum — Perfectly Fitted Audiophile Deck!)
// Compact min-edge platter (52% width) + outer 64-bar radial spectrum + full unclipped S-tonearm
// ============================================================================
static inline float3 viz14_vinylSpectrum(float2 uv, float2 pn, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float isPlaying = u.fxParams.w;
    float pt = vizPtN(u);

    float3 col = vizBackdrop(u, uv);
    // Compact min-edge turntable geometry: platter + spectrum + tonearm sit cleanly inside [-0.42..+0.42] (ZERO clipping!)
    float2 center = float2(-0.045f, 0.01f);
    float2 q = pn - center;
    float r = length(q);
    float ang = atan2(q.y, q.x);
    float spin = t * (isPlaying > 0.5f ? 1.55f : 0.15f);

    float discR = 0.255f;
    float labelR = 0.092f;

    // Outer delicate 64-bar optical spectrum halo orbiting the vinyl platter (max r = 0.365)
    float angU = fract((ang + kPi) / kTau);
    float spec = sampleFFT(audioTex, abs(angU * 2.0f - 1.0f) * 0.85f);
    if (r > discR + 0.010f) {
        float barLen = 0.010f + spec * 0.092f;
        float radialD = r - (discR + 0.015f);
        float sector = fract(angU * 64.0f) - 0.5f;
        float barMask = smoothstep(0.28f, 0.14f, abs(sector))
                      * smoothstep(-pt * 0.7f, pt * 0.7f, radialD)
                      * smoothstep(barLen + pt * 0.7f, barLen - pt * 0.7f, radialD);
        float3 sCol = vizPalette5(u, abs(angU * 2.0f - 1.0f));
        col += mix(sCol, u.highlight.rgb, 0.35f * (radialD / max(barLen, 0.01f))) * barMask * (1.02f + spec * 0.42f);
        col += sCol * exp(-abs(radialD - barLen * 0.5f) * 36.0f) * smoothstep(0.42f, 0.0f, abs(sector)) * 0.12f * (0.4f + spec);
    }

    // Platter drop shadow + champagne brushed rim ring
    float shadow = exp(-max(r - discR, 0.0f) * 26.0f) * 0.45f;
    col *= (1.0f - shadow);
    col += mix(u.stop0.rgb, float3(0.85f, 0.78f, 0.65f), 0.5f) * exp(-abs(r - discR) / (pt * 0.95f)) * 0.72f;

    // Realistic vinyl surface with micro-grooves & anisotropic twin-lobe specular reflection
    if (r < discR) {
        float discMask = smoothstep(discR, discR - pt * 0.7f, r);
        float grooves = 0.5f + 0.5f * sin(r * 680.0f + sin(ang * 2.0f + spin) * 0.55f);
        float fineGroove = 0.5f + 0.5f * sin(r * 1650.0f);
        float sheenAng = sin(2.0f * (ang - 0.65f));
        float anisoSpec = pow(max(0.0f, sheenAng), 5.0f) * 0.36f + pow(max(0.0f, -sheenAng), 10.0f) * 0.14f;
        float trackBands = 0.82f + 0.18f * smoothstep(0.02f, 0.0f, abs(fract(r * 24.0f) - 0.5f));
        float3 vinylCol = float3(0.030f, 0.028f, 0.034f) * (0.78f + 0.22f * grooves)
                        + mix(u.stop0.rgb, float3(0.95f, 0.92f, 0.88f), 0.65f) * anisoSpec * (0.55f + 0.45f * fineGroove) * trackBands;
        col = mix(col, vinylCol, discMask);

        if (r < labelR) {
            float lMask = smoothstep(labelR, labelR - pt * 0.6f, r);
            float lAng = ang - spin;
            float3 lCol = mix(u.stop0.rgb, u.stop2.rgb, 0.5f + 0.5f * sin(lAng + r * 14.0f));
            float lRing = smoothstep(pt * 0.8f, 0.0f, abs(r - labelR * 0.62f));
            lCol = lCol * (0.76f + 0.24f * sin(lAng * 2.0f)) + u.highlight.rgb * lRing * 0.52f;
            col = mix(col, lCol, lMask);
        }
        float spindle = smoothstep(0.013f, 0.009f, r);
        col = mix(col, float3(0.88f, 0.86f, 0.82f) * (0.6f + 0.4f * (q.x - q.y) * 45.0f), spindle);
    }

    // Complete sleek audiophile S-tonearm sitting cleanly inside right margin (x <= 0.38!)
    float2 pivot = center + float2(discR * 1.24f, -discR * 0.82f);
    float2 elbow = center + float2(discR * 1.12f,  0.04f);
    float2 stylus = center + float2(discR * 0.70f, discR * 0.36f + sin(t * 2.0f) * 0.002f);
    float dArm = min(vizSdSegment(pn, pivot, elbow), vizSdSegment(pn, elbow, stylus));
    float armBody = smoothstep(pt * 2.1f, pt * 0.8f, dArm);
    float armHighlight = smoothstep(pt * 0.8f, 0.0f, dArm);
    col = mix(col, float3(0.55f, 0.54f, 0.52f) + float3(0.45f) * armHighlight, armBody);
    float dPivot = length(pn - pivot);
    col = mix(col, float3(0.40f, 0.38f, 0.36f), smoothstep(0.036f, 0.031f, dPivot));
    col += u.stop0.rgb * exp(-abs(dPivot - 0.031f) / (pt * 0.75f)) * 0.58f;
    float dStylus = length(pn - stylus);
    col += vizNeonFilament(dStylus, pt * 1.1f, pt * 3.8f, u.stop0.rgb, float3(1.0f), 1.10f + bass * 0.35f);

    return col;
}

// ============================================================================
// PRESET 15: ĐÊM SA MẠC SAHARA (Dune Waves — Starlit Desert & Rim-Lit Dunes!)
// Compact crescent moon + delicate wind ribbon + crisp moonlight-rimmed Sahara dunes
// ============================================================================
static inline float3 viz15_duneWaves(float2 uv, float2 pn, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float mid = u.audioEnergy.y;
    float ptY = vizPtY(u);
    float aspect = u.viewportAndTime.w;
    float minDim = min(aspect, 1.0f);

    float3 col = vizBackdrop(u, uv);

    float dusk = exp(-pow((uv.y - 0.58f) / 0.19f, 2.0f));
    col += mix(u.stop2.rgb, u.stop1.rgb, 0.5f) * dusk * (0.18f + bass * 0.10f);

    float stars = vizStarLayer(uv * float2(aspect, 1.0f), 15.0f, t, 0.84f)
                + vizStarLayer(uv * float2(aspect, 1.0f) + 2.9f, 28.0f, t * 0.8f, 0.90f) * 0.55f;
    col += u.highlight.rgb * stars * (1.0f - smoothstep(0.18f, 0.56f, uv.y));

    // Compact minDim-fitted Crescent Moon
    float2 moonC = float2(0.73f, 0.27f);
    float2 mp = float2((uv.x - moonC.x) * aspect, uv.y - moonC.y);
    float dOuter = length(mp) - 0.105f * minDim;
    float dCut = length(mp - float2(-0.040f, -0.018f) * minDim) - 0.092f * minDim;
    float dCrescent = max(dOuter, -dCut);
    float crescentMask = smoothstep(ptY * 0.65f, -ptY * 0.5f, dCrescent);
    col += mix(u.stop0.rgb, float3(1.0f, 0.98f, 0.90f), 0.72f) * crescentMask * 1.38f;
    col += u.stop1.rgb * exp(-length(mp) / (0.14f * minDim)) * (0.28f + bass * 0.12f);

    // Delicate golden wind-sand harmonic thread above dunes
    float wY = 0.50f + sin(uv.x * 7.5f - t * 0.90f) * 0.024f + sampleWaveL(audioTex, uv.x) * 0.022f;
    float dWind = abs(uv.y - wY);
    col += vizNeonFilament(dWind, ptY * 0.48f, ptY * 2.8f, u.stop0.rgb, u.highlight.rgb, 0.62f + mid * 0.28f);

    for (int d = 0; d < 4; ++d) {
        float fd = float(d);
        float baseY = 0.57f + fd * 0.078f;
        float freq = 2.6f + fd * 0.95f;
        float phase = t * (0.14f + fd * 0.045f) * ((d % 2 == 0) ? 1.0f : -0.7f);
        float spec = sampleFFT(audioTex, clamp(uv.x * 0.75f + fd * 0.06f, 0.02f, 0.96f));
        float ridge = baseY
                    - sin(uv.x * freq + phase + fd * 1.7f) * (0.036f - fd * 0.004f)
                    - cos(uv.x * freq * 1.85f - phase * 0.6f) * 0.014f
                    - spec * (0.032f - fd * 0.004f);

        float distRidge = uv.y - ridge;
        float3 duneFill = mix(u.stop3.rgb * (0.38f - fd * 0.06f), u.bgBot.rgb * 0.85f, clamp(distRidge * 4.8f, 0.0f, 1.0f));
        float fillMask = smoothstep(-ptY * 0.6f, ptY * 0.6f, distRidge);
        col = mix(col, duneFill, fillMask * 0.96f);

        float3 rimCol = vizPalette5(u, fd / 3.5f);
        col += vizNeonFilament(abs(distRidge), ptY * 0.58f, ptY * (3.2f - fd * 0.4f), rimCol, u.highlight.rgb, (0.90f - fd * 0.14f) + spec * 0.35f);
    }

    return col;
}

// ============================================================================
// PRESET 16: LĂNG KÍNH CẦU VỒNG (Crystal Shards — Compact Optical Glass Prism!)
// Min-edge fitted optical prism + coherent white laser + crisp 7-band Newton rainbow fan
// ============================================================================
static inline float3 viz16_crystalShards(float2 uv, float2 pn, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float beat = u.fxParams.x;
    float pt = vizPtN(u);

    float3 col = vizBackdrop(u, uv);
    float2 prismC = float2(-0.04f, 0.01f);
    float prismR = 0.195f + bass * 0.008f;

    // 1. Crisp coherent white incident laser entering left face
    float2 beamStart = float2(-0.56f, 0.09f);
    float2 beamHit = prismC + float2(-prismR * 0.46f, 0.015f);
    float dInBeam = vizSdSegment(pn, beamStart, beamHit);
    col += vizNeonFilament(dInBeam, pt * 0.95f, pt * 4.5f, float3(0.88f, 0.95f, 1.0f), float3(1.0f), 1.28f + bass * 0.25f);

    // 2. Crisp 7-band Newton spectral dispersion rainbow fan exiting right face
    float2 exitCenter = prismC + float2(prismR * 0.44f, 0.018f);
    if (pn.x > exitCenter.x - 0.05f) {
        float2 dE = pn - exitCenter;
        float distOut = max(dE.x, 0.0f);
        float fanAng = atan2(dE.y, max(dE.x, 0.001f));
        float fanMin = -0.32f - bass * 0.03f;
        float fanMax =  0.40f + bass * 0.03f;
        float fanT = (fanAng - fanMin) / max(fanMax - fanMin, 0.01f);
        if (fanT >= -0.06f && fanT <= 1.06f) {
            float cT = clamp(fanT, 0.0f, 1.0f);
            float spec = sampleFFT(audioTex, cT * 0.88f);
            float3 rainbow = 0.55f + 0.45f * cos(kTau * (cT * 0.82f + float3(0.0f, 0.33f, 0.67f)));
            float beamEdge = smoothstep(-0.05f, 0.04f, fanT) * (1.0f - smoothstep(0.96f, 1.05f, fanT));
            float ripple = 0.72f + 0.28f * sin(cT * 7.0f * kTau + sin(t * 2.4f + distOut * 10.0f) * 0.55f);
            float distFade = exp(-distOut * 1.15f) * smoothstep(-0.02f, 0.04f, dE.x);
            col += rainbow * beamEdge * ripple * distFade * (0.68f + spec * 0.82f + beat * 0.22f);
        }
    }

    // 3. Internal refracted caustic wedge inside optical prism
    float2 tp = pn - prismC;
    float dTri = vizSdEquilateralTriangle(float2(tp.x, -tp.y), prismR);
    if (dTri < 0.0f) {
        float dInternal = vizSdSegment(pn, beamHit, exitCenter);
        float spread = clamp((pn.x - beamHit.x) / max(exitCenter.x - beamHit.x, 0.01f), 0.0f, 1.0f);
        float innerBeam = exp(-dInternal / (0.014f + spread * 0.045f));
        float3 glassTint = mix(float3(0.09f, 0.15f, 0.24f), float3(0.22f, 0.30f, 0.44f), smoothstep(0.18f, -0.18f, tp.y));
        float3 caust = mix(float3(1.0f), vizPalette5(u, clamp((tp.y + 0.10f) * 5.0f, 0.0f, 1.0f)), spread * 0.75f);
        col = mix(col, glassTint, 0.62f) + caust * innerBeam * (0.88f + bass * 0.35f);
        float facet = smoothstep(0.010f, 0.0f, abs(tp.x - tp.y * 0.35f)) * 0.15f;
        col += float3(0.85f, 0.96f, 1.0f) * facet;
    }

    // 4. Razor-crisp optical crystal prism Fresnel outline
    float dEdge = abs(dTri);
    col += vizNeonFilament(dEdge, pt * 0.72f, pt * 3.4f, float3(0.75f, 0.92f, 1.0f), float3(1.0f), 1.22f + beat * 0.30f);

    // Subtle tiny orbiting micro-crystal glints cleanly inside [-0.44..+0.44]
    for (int i = 0; i < 8; ++i) {
        float fi = float(i);
        float a = fi * 0.785f + t * 0.22f * ((i % 2 == 0) ? 1.0f : -1.0f);
        float rr = 0.26f + vizHash11(fi * 17.3f) * 0.15f;
        float2 sp = prismC + float2(cos(a) * rr, sin(a) * rr * 1.12f);
        float ds = length(pn - sp);
        float3 sc = vizPalette5(u, fi / 8.0f);
        col += mix(sc, float3(1.0f), 0.5f) * exp(-ds / (pt * 2.0f)) * (0.42f + 0.42f * sin(t * 2.8f + fi * 4.0f));
    }

    return col;
}

// ============================================================================
// PRESET 17: PHÁO HOA BẦU TRỜI ĐÊM (Bass Fireworks — 10-Shell 3D Night Bay!)
// Layered foreground & distant chrysanthemum bursts + willow glitter + shimmering bay mirror
// ============================================================================
static inline float3 vizFireworkSky(float2 uv, float t, float bass, float beat, float aspect, float minDim, float ptY, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float3 accum = float3(0.0f);
    for (int s = 0; s < 10; ++s) {
        float fs = float(s);
        float depthLayer = (s < 5) ? 1.0f : 0.62f; // Foreground large shells + distant background depth shells!
        float period = 1.95f + vizHash11(fs * 11.7f) * 1.15f;
        float rawT = t * (0.94f + bass * 0.22f) + fs * 0.39f;
        float cycle = floor(rawT / period);
        float phase = fract(rawT / period);

        float bx = 0.14f + vizHash11(fs * 19.3f + cycle * 7.1f) * 0.72f;
        float by = mix(0.16f, 0.46f, vizHash11(fs * 31.1f + cycle * 13.3f));
        float3 shellCol = vizPalette5(u, fract(vizHash11(fs * 5.7f + cycle * 11.9f)));
        float bin = sampleFFT(audioTex, fract(fs * 0.13f + 0.04f));

        if (phase < 0.22f) {
            float uAsc = phase / 0.22f;
            float ease = 1.0f - pow(1.0f - uAsc, 2.2f);
            float ry = mix(0.74f, by, ease);
            float2 head = float2(bx * aspect, ry);
            float2 tail = float2(bx * aspect, min(0.74f, ry + 0.052f * depthLayer));
            float dRocket = vizSdSegment(float2(uv.x * aspect, uv.y), head, tail);
            accum += vizNeonFilament(dRocket, ptY * 0.58f * depthLayer, ptY * 2.8f, float3(1.0f, 0.86f, 0.52f), float3(1.0f), (1.15f * depthLayer) * (1.0f - uAsc * 0.25f));
        } else {
            float bt = (phase - 0.22f) / 0.78f;
            float fade = pow(max(1.0f - bt, 0.0f), 1.55f) * depthLayer;
            float2 center = float2(bx * aspect, by);
            float2 qp = float2(uv.x * aspect, uv.y) - center;

            if (bt < 0.22f) {
                float fl = 1.0f - bt / 0.22f;
                accum += mix(shellCol, float3(1.0f, 0.96f, 0.85f), 0.72f) * exp(-length(qp) / ((0.060f + bt * 0.22f) * minDim * depthLayer)) * fl * (1.42f + beat * 0.45f) * depthLayer;
            }

            if (length(qp) < 0.48f * minDim * depthLayer) {
                const int kSparks = 36;
                float burstR = (0.205f + bin * 0.115f + beat * 0.035f) * minDim * depthLayer * (1.0f - exp(-bt * 4.5f));
                float grav = bt * bt * 0.095f * depthLayer;
                for (int k = 0; k < kSparks; ++k) {
                    float fk = float(k);
                    float ang = (fk / float(kSparks)) * kTau + vizHash11(fk * 13.1f + fs) * 0.16f;
                    float ringTier = (k % 3 == 0) ? 0.62f : 1.0f; // Dual-ring chrysanthemum depth!
                    float spd = (0.72f + vizHash11(fk * 29.7f + cycle) * 0.36f) * ringTier;
                    float2 dir = float2(cos(ang), sin(ang));
                    float2 sparkPos = dir * (burstR * spd) + float2(0.0f, grav);
                    float2 trailPos = dir * (burstR * spd * 0.66f) + float2(0.0f, grav * 0.60f);
                    float dTrail = vizSdSegment(qp, trailPos, sparkPos);
                    float dHead = length(qp - sparkPos);
                    float twinkle = 0.62f + 0.38f * sin(t * 26.0f + fk * 9.0f);
                    float3 spCol = mix(shellCol, u.highlight.rgb, 0.32f + 0.50f * (1.0f - bt));
                    accum += spCol * (exp(-dTrail / (ptY * 0.72f)) * 0.34f + exp(-dHead / (ptY * 1.45f)) * 1.28f) * fade * twinkle;
                }
            }
        }
    }
    return accum;
}

static inline float3 viz17_bassFireworks(float2 uv, float2 pn, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float beat = u.fxParams.x;
    float ptY = vizPtY(u);
    float aspect = u.viewportAndTime.w;
    float minDim = min(aspect, 1.0f);
    float bayY = 0.745f;

    float3 col = vizBackdrop(u, uv);
    if (uv.y < bayY) {
        col += u.highlight.rgb * vizStarLayer(uv * float2(aspect, 1.0f), 18.0f, t, 0.86f) * 0.58f;
        col += vizFireworkSky(uv, t, bass, beat, aspect, minDim, ptY, u, audioTex);
        float hIdx = floor(uv.x * 34.0f);
        float hRoof = bayY - (0.012f + vizHash11(hIdx * 17.3f) * 0.036f);
        if (uv.y > hRoof) {
            col = u.bgBot.rgb * 0.72f;
            float wLit = step(0.82f, vizHash21(floor(float2(uv.x * 130.0f, uv.y * 220.0f))));
            col += float3(1.0f, 0.86f, 0.58f) * wLit * 0.42f;
        }
    } else {
        float dy = uv.y - bayY;
        float ripple = sin(dy * 195.0f - t * 4.2f) * 0.011f;
        float2 reflUV = float2(clamp(uv.x + ripple, 0.0f, 1.0f), clamp(bayY - dy * 1.85f, 0.05f, bayY));
        col += vizFireworkSky(reflUV, t, bass, beat, aspect, minDim, ptY * 1.3f, u, audioTex) * exp(-dy * 6.8f) * 0.54f;
        col += u.stop3.rgb * exp(-dy * 145.0f) * 0.32f;
    }

    return col;
}

// ============================================================================
// PRESET 18: RADAR TÀU NGẦM (Sonar Radar — Compact Tactical Phosphor Dial!)
// Min-edge fitted 68%-width circular radar + razor range rings + exponential phosphor sweep
// ============================================================================
static inline float3 viz18_sonarRadar(float2 uv, float2 pn, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float pt = vizPtN(u);

    float3 col = vizBackdrop(u, uv);
    float r = length(pn);
    float ang = atan2(pn.y, pn.x);
    float radarR = 0.340f; // 68% of portrait width -> generous OLED margins!

    if (r < radarR) {
        col += u.stop0.rgb * 0.040f * (1.0f - r / radarR);

        for (int k = 1; k <= 4; ++k) {
            float rr = radarR * (float(k) / 4.0f);
            float dRing = abs(r - rr);
            col += u.stop0.rgb * exp(-dRing / (pt * 0.55f)) * (k == 4 ? 0.62f : 0.22f);
        }
        float crossH = exp(-abs(pn.y) / (pt * 0.50f)) * 0.16f;
        float crossV = exp(-abs(pn.x) / (pt * 0.50f)) * 0.16f;
        float diag1 = exp(-abs(pn.x - pn.y) * 0.7071f / (pt * 0.50f)) * 0.08f;
        float diag2 = exp(-abs(pn.x + pn.y) * 0.7071f / (pt * 0.50f)) * 0.08f;
        col += u.stop0.rgb * (crossH + crossV + diag1 + diag2);

        if (r > radarR * 0.92f) {
            float tick = smoothstep(0.07f, 0.0f, abs(fract(ang / kTau * 36.0f + 0.5f) - 0.5f));
            col += u.stop0.rgb * tick * 0.32f;
        }

        float sweepAng = vizWrap(t * 1.40f, kTau) - kPi;
        float delta = vizWrap(sweepAng - ang, kTau);
        float sweepCone = exp(-delta * 2.85f) * smoothstep(radarR, radarR - 0.01f, r);
        float leadingEdge = exp(-delta * 52.0f);
        col += u.stop0.rgb * sweepCone * (0.44f + bass * 0.22f);
        col += mix(u.stop0.rgb, u.highlight.rgb, 0.78f) * leadingEdge * 1.18f;

        float angU = fract((ang + kPi) / kTau);
        float spec = sampleFFT(audioTex, angU * 0.85f);
        float echoR = radarR * (0.28f + spec * 0.52f);
        float dEcho = abs(r - echoR);
        col += vizNeonFilament(dEcho, pt * 0.52f, pt * 2.6f, u.stop1.rgb, u.highlight.rgb, (0.36f + sweepCone * 0.88f) * (0.5f + spec));

        for (int b = 0; b < 8; ++b) {
            float fb = float(b);
            float bAng = vizHash11(fb * 23.7f + 1.1f) * kTau - kPi;
            float bRad = radarR * (0.24f + vizHash11(fb * 41.3f + 2.9f) * 0.64f);
            float bDelta = vizWrap(sweepAng - bAng, kTau);
            float bPersistence = exp(-bDelta * 1.55f);
            float bEnergy = sampleFFT(audioTex, fb / 9.0f);
            float2 bp = float2(cos(bAng), sin(bAng)) * bRad;
            float dBlip = length(pn - bp);
            col += mix(u.stop0.rgb, float3(1.0f), 0.55f * bPersistence) * exp(-dBlip / (pt * (1.8f + bEnergy * 2.2f))) * bPersistence * (0.82f + bEnergy * 0.75f);
        }
    }

    col += vizNeonFilament(abs(r - radarR), pt * 0.78f, pt * 3.4f, u.stop0.rgb, u.highlight.rgb, 0.90f);
    col += float3(1.0f) * exp(-r / (pt * 2.0f)) * 1.10f;

    return col;
}

// ============================================================================
// PRESET 19: CỘT ĐỐI XỨNG CYBER (Cyber Columns — Compact Holographic Wings!)
// Sleek 28-blade centered mirrored holographic wings + razor vertical reactor spine
// ============================================================================
static inline float3 viz19_cyberColumns(float2 uv, float2 pn, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float beat = u.fxParams.x;
    float ptY = vizPtY(u);
    float aspect = u.viewportAndTime.w;
    float pX = (uv.x - 0.5f) * aspect;

    float3 col = vizBackdrop(u, uv);

    float2 g = abs(fract(uv * float2(18.0f, 34.0f)) - 0.5f);
    float grid = max(smoothstep(0.018f, 0.0f, g.x), smoothstep(0.018f, 0.0f, g.y));
    col += u.stop1.rgb * grid * 0.024f;

    // Compact centered wing span [0.27..0.73] (46% height!)
    const float spanT = 0.27f;
    const float spanB = 0.73f;
    const float numBlades = 28.0f;
    float normY = (uv.y - spanT) / (spanB - spanT);
    if (normY >= -0.02f && normY <= 1.02f) {
        float cellF = clamp(normY * numBlades, 0.0f, numBlades - 0.001f);
        float bIdx = floor(cellF);
        float bU = (bIdx + 0.5f) / numBlades;
        float symY = abs(bU - 0.5f) * 2.0f;
        float cellY = fract(cellF) - 0.5f;

        float spec = sampleFFT(audioTex, symY * 0.85f);
        float pk = max(samplePeak(audioTex, symY * 0.85f), spec);
        float wingEnv = 0.30f + 0.70f * cos(symY * kPi * 0.46f);
        float bladeLen = max(0.014f, (0.024f + spec * 0.28f) * wingEnv) * aspect;
        float tipPos = max(bladeLen + 0.010f * aspect, (0.032f + pk * 0.28f) * wingEnv * aspect + 0.010f * aspect);

        float cellH = (spanB - spanT) / numBlades;
        float localY = cellY * cellH;
        float halfH = 0.25f * cellH;
        float absX = abs(pX);
        float gapX = 0.012f * aspect;

        float3 bladeTint = vizPalette5(u, clamp(symY * 0.9f + (absX / max(aspect, 0.1f)) * 1.4f, 0.0f, 1.0f));
        float2 q = float2(absX - (gapX + bladeLen * 0.5f), localY);
        float dBlade = vizSdRoundBox(q, float2(bladeLen * 0.5f, halfH), halfH * 0.88f);
        float mask = smoothstep(ptY * 0.55f, -ptY * 0.25f, dBlade);
        float gradX = clamp((absX - gapX) / max(bladeLen, 0.008f), 0.0f, 1.0f);
        col += mix(bladeTint, u.highlight.rgb, 0.20f + gradX * 0.58f) * mask * (1.02f + spec * 0.40f);
        col += bladeTint * exp(-max(dBlade, 0.0f) / (ptY * 3.4f)) * (0.14f + spec * 0.14f);

        float2 qTip = float2(absX - (gapX + tipPos), localY);
        float dTip = vizSdRoundBox(qTip, float2(ptY * 1.25f, halfH * 0.95f), ptY * 0.7f);
        col += mix(bladeTint, float3(1.0f), 0.72f) * smoothstep(ptY * 0.5f, -ptY * 0.2f, dTip) * 1.22f;
    }

    float spineMask = smoothstep(spanT - 0.03f, spanT + 0.02f, uv.y) * (1.0f - smoothstep(spanB - 0.02f, spanB + 0.03f, uv.y));
    float3 spineCol = vizPalette5(u, clamp(normY, 0.0f, 1.0f));
    col += vizNeonFilament(abs(pX), ptY * 0.65f, ptY * 3.8f, spineCol, u.highlight.rgb, (1.12f + bass * 0.35f + beat * 0.25f) * spineMask);
    float pulseY = mix(spanT, spanB, 0.5f + 0.5f * sin(t * 2.1f));
    col += float3(1.0f) * exp(-length(float2(pX, uv.y - pulseY)) / 0.020f) * (0.68f + beat * 0.42f);

    return col;
}

// ============================================================================
// PRESET 20: DẢI LỤA HARMONIC (Harmonic Silk — Gossamer Iridescent Ribbons!)
// Compact centered thin-film silk waves with razor pearlescent bright edges
// ============================================================================
static inline float vizSilkCurve(float x, float idx, float t, float bass, float mid, texture1d<float> audioTex) {
    float env = sin(clamp(x, 0.0f, 1.0f) * kPi);
    float spec = sampleFFT(audioTex, clamp(x * 0.80f + idx * 0.03f, 0.02f, 0.96f));
    float w = sampleWaveL(audioTex, x) * (0.030f + bass * 0.024f);
    float f1 = sin(x * (4.2f + idx * 0.48f) - t * (1.20f + idx * 0.13f) + idx * 0.85f) * (0.052f + spec * 0.044f);
    float f2 = cos(x * (8.5f + idx * 0.72f) + t * (1.65f - idx * 0.11f) + idx * 1.9f) * (0.020f + mid * 0.018f);
    return 0.50f + (f1 + f2 + w) * (0.30f + 0.70f * env);
}

static inline float3 viz20_harmonicSilk(float2 uv, float2 pn, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float mid = u.audioEnergy.y;
    float ptY = vizPtY(u);

    float3 col = vizBackdrop(u, uv);

    float silkAura = exp(-pow((uv.y - 0.50f) / 0.16f, 2.0f));
    col += mix(u.glowA.rgb, u.glowB.rgb, uv.x) * silkAura * (0.10f + bass * 0.08f);

    float eps = 0.0028f;
    for (int i = 0; i < 6; ++i) {
        float fi = float(i);
        float yTop = vizSilkCurve(uv.x, fi, t, bass, mid, audioTex);
        float yTopR = vizSilkCurve(uv.x + eps, fi, t, bass, mid, audioTex);
        float yBot = vizSilkCurve(uv.x, fi + 0.38f, t - 0.18f, bass * 0.9f, mid * 0.9f, audioTex);
        float slope = (yTopR - yTop) / eps;
        float distEdge = abs(uv.y - yTop) / sqrt(1.0f + slope * slope);

        float yLo = min(yTop, yBot);
        float yHi = max(yTop, yBot);
        float fabric = smoothstep(yLo - ptY * 0.8f, yLo + ptY * 1.2f, uv.y)
                     * (1.0f - smoothstep(yHi - ptY * 1.2f, yHi + ptY * 0.8f, uv.y));
        float3 irid = vizPalette5(u, fract(fi / 6.0f + uv.x * 0.35f + sin(t * 0.3f) * 0.1f));
        col += irid * fabric * (0.11f + 0.05f * (1.0f - abs(uv.y - (yLo + yHi) * 0.5f) / max(yHi - yLo, 0.008f)));

        col += vizNeonFilament(distEdge, ptY * 0.48f, ptY * 2.6f, irid, u.highlight.rgb, 0.64f + bass * 0.22f);
    }

    return col;
}

// ============================================================================
// PRESET 21: HỐ ĐEN VŨ TRỤ (Black Hole — Perfectly Fitted Gargantua Lensing!)
// Min-edge fitted event horizon + razor photon sphere + relativistic Doppler accretion disk
// ============================================================================
static inline float3 viz21_blackHole(float2 uv, float2 pn, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float mid = u.audioEnergy.y;
    float beat = u.fxParams.x;
    float pt = vizPtN(u);

    float3 col = vizBackdrop(u, uv);
    float2 q = vizRot(pn, -0.14f);
    float r = length(q);
    float ang = atan2(q.y, q.x);
    float ehR = 0.128f + bass * 0.006f; // compact event horizon, outer disk reaches ~0.42 in pn (84% width, ZERO clipping!)

    float deflect = (ehR * ehR * 1.45f) / max(r * r, ehR * ehR * 0.7f);
    float2 lensedUV = q * (1.0f - min(deflect, 0.55f));
    col += u.highlight.rgb * vizStarLayer(lensedUV + 2.3f, 10.0f, t, 0.86f) * smoothstep(ehR * 1.25f, ehR * 2.4f, r) * 0.60f;

    // 1. Gravitationally lensed upper & lower Einstein light arches
    float archBand = exp(-pow((r - ehR * 1.24f) / (0.036f + bass * 0.010f), 2.0f));
    float archNoise = vizFBM(float2(ang * 4.0f - t * 1.35f, r * 18.0f));
    float dopplerArch = 0.68f + 0.52f * smoothstep(0.24f, -0.24f, q.x);
    float3 archCol = vizPalette5(u, clamp((r - ehR) * 4.2f + archNoise * 0.30f, 0.0f, 1.0f));
    col += archCol * archBand * (0.52f + 0.58f * archNoise) * dopplerArch * (0.98f + bass * 0.38f);

    // 2. Pitch-black gravitational event horizon shadow
    float shadowMask = smoothstep(ehR + pt * 0.9f, ehR - pt * 0.9f, r);
    col *= (1.0f - shadowMask * 0.99f);

    // 3. Razor-bright incandescent Photon Sphere ring
    float dPhoton = abs(r - ehR * 1.032f);
    col += vizNeonFilament(dPhoton, pt * 0.62f, pt * 3.0f, u.stop1.rgb, float3(1.0f, 0.97f, 0.88f), 1.32f + beat * 0.42f);

    // 4. Swirling turbulent equatorial accretion disk cleanly bounded inside 0.44 in pn!
    float2 diskP = float2(q.x, q.y * 5.8f);
    float dR = length(diskP);
    if (dR > ehR * 0.94f && dR < 0.44f) {
        float frontPass = smoothstep(-0.042f, 0.012f, q.y) + (1.0f - shadowMask);
        frontPass = min(frontPass, 1.0f);
        float dAng = atan2(diskP.y, diskP.x);
        float swirl = vizFBM(float2(dR * 18.0f, dAng * 2.5f - t * 2.0f + 3.6f / max(dR, 0.08f)));
        float fineRings = 0.62f + 0.38f * sin(dR * 125.0f - t * 3.4f + swirl * 4.0f);
        float spec = sampleFFT(audioTex, clamp((dR - ehR) * 2.6f, 0.02f, 0.96f));
        float diskEnv = smoothstep(ehR * 0.96f, ehR * 1.32f, dR) * exp(-(dR - ehR) * 7.8f)
                      * exp(-pow(q.y / (0.020f + spec * 0.011f), 2.0f));
        float doppler = 0.60f + 0.72f * smoothstep(0.30f, -0.30f, q.x);
        float3 diskCol = vizPalette5(u, clamp((dR - ehR) * 3.4f, 0.0f, 1.0f));
        float3 hotDisk = mix(diskCol, float3(1.0f, 0.97f, 0.88f), smoothstep(0.55f, 1.0f, swirl * fineRings) * 0.65f);
        col += hotDisk * diskEnv * fineRings * (0.55f + 0.62f * swirl) * doppler * frontPass * (1.35f + bass * 0.50f + mid * 0.28f);
    }

    return col;
}

// ============================================================================
// PRESET 22: QUỸ ĐẠO HÀNH TINH (Orbit Rings — Compact 3D Celestial Orrery!)
// Min-edge fitted 5 tilted planetary ellipses (78% width) + shaded 3D planets & Saturn ring
// ============================================================================
static inline float3 viz22_orbitRings(float2 uv, float2 pn, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float beat = u.fxParams.x;
    float pt = vizPtN(u);

    float3 col = vizBackdrop(u, uv);
    col += u.highlight.rgb * vizStarLayer(pn + 4.1f, 9.5f, t, 0.86f) * 0.58f;

    float rC = length(pn);
    float starR = 0.046f + bass * 0.008f;
    col += u.stop0.rgb * exp(-rC * 9.5f) * (0.48f + bass * 0.28f);
    float starMask = smoothstep(starR + pt * 0.8f, starR - pt * 0.8f, rC);
    col += mix(u.stop0.rgb, float3(1.0f, 0.98f, 0.90f), 0.78f) * starMask * (1.38f + beat * 0.35f);

    for (int i = 0; i < 5; ++i) {
        float fi = float(i);
        float tilt = -0.32f + fi * 0.16f + sin(t * 0.18f + fi) * 0.05f;
        float2 q = vizRot(pn, tilt);
        float rx = 0.115f + fi * 0.068f; // outer orbit rx = 0.387 in pn -> 77% width, zero clipping!
        float ry = rx * (0.36f + 0.06f * sin(fi * 2.1f));
        float bin = sampleFFT(audioTex, fi / 5.5f + 0.05f);

        float2 ep = q / float2(rx, ry);
        float eLen = length(ep);
        float dOrbit = abs(eLen - 1.0f) * min(rx, ry);
        float3 oCol = vizPalette5(u, fi / 4.2f);
        col += vizNeonFilament(dOrbit, pt * 0.48f, pt * 2.2f, oCol, u.highlight.rgb, 0.44f + bin * 0.34f);

        float pAng = t * (0.85f / (1.0f + fi * 0.35f)) + fi * 1.45f;
        float2 plLocal = float2(cos(pAng) * rx, sin(pAng) * ry);
        float2 plWorld = vizRot(plLocal, -tilt);
        float zDepth = sin(pAng);
        float plR = (0.015f + 0.005f * fmod(fi * 1.7f, 2.0f)) * (1.0f + zDepth * 0.18f) * (1.0f + bin * 0.18f);

        for (int tr = 1; tr <= 4; ++tr) {
            float ta = pAng - float(tr) * 0.09f;
            float2 tpW = vizRot(float2(cos(ta) * rx, sin(ta) * ry), -tilt);
            float dt = length(pn - tpW);
            col += oCol * exp(-dt / (plR * 1.05f)) * (0.30f / float(tr));
        }

        float2 dP = pn - plWorld;
        float lP = length(dP);
        if (lP < plR * 2.4f) {
            float mP = smoothstep(plR + pt * 0.5f, plR - pt * 0.5f, lP);
            if (mP > 0.001f) {
                float2 nXY = dP / max(plR, 1e-4f);
                float nZ = sqrt(max(0.0f, 1.0f - dot(nXY, nXY)));
                float3 N = normalize(float3(nXY, nZ));
                float3 L = normalize(float3(-plWorld, 0.35f));
                float diff = max(0.08f, dot(N, L));
                float rim = pow(1.0f - nZ, 2.4f);
                float3 plCol = oCol * (0.28f + 1.02f * diff) + mix(oCol, float3(1.0f), 0.7f) * rim * 0.60f;
                col = mix(col, plCol, mP);
            }
            col += oCol * exp(-max(lP - plR, 0.0f) / (pt * 3.2f)) * (0.26f + bin * 0.25f);
        }

        if (i == 3) {
            float2 rp = vizRot(dP, 0.38f);
            float rRing = length(float2(rp.x, rp.y * 3.4f));
            float satRing = smoothstep(plR * 1.35f, plR * 1.55f, rRing) * (1.0f - smoothstep(plR * 2.1f, plR * 2.3f, rRing));
            col += mix(oCol, u.highlight.rgb, 0.45f) * satRing * 0.62f;
        }
    }

    return col;
}

// ============================================================================
// PRESET 23: ĐỒNG HỒ VU CỔ ĐIỂN (Classic VU — Compact Vintage Studio Meters!)
// Min-edge fitted dual backlit amber tungsten VU dials + crisp dB arc + parallax needles
// ============================================================================
static inline float3 vizDrawSingleVU(
    float2 localP, float2 boxHalf, float vuLevel, float peakLevel,
    float pt, constant VisualizerUniforms &u
) {
    float3 res = float3(0.0f);
    float dFrame = vizSdRoundBox(localP, boxHalf, 0.032f);

    float bezelMask = smoothstep(pt * 2.2f, 0.0f, abs(dFrame));
    res += float3(0.52f, 0.42f, 0.26f) * bezelMask * 0.65f;

    if (dFrame < 0.0f) {
        float2 dialUV = (localP + boxHalf) / max(boxHalf * 2.0f, float2(0.01f));
        float lampL = exp(-length((dialUV - float2(0.24f, 0.08f)) * float2(1.4f, 1.8f)) * 2.6f);
        float lampR = exp(-length((dialUV - float2(0.76f, 0.08f)) * float2(1.4f, 1.8f)) * 2.6f);
        float vig = 1.0f - smoothstep(0.35f, 0.92f, length(dialUV - float2(0.5f, 0.55f)));
        float3 parchment = mix(float3(0.26f, 0.19f, 0.08f), float3(0.92f, 0.75f, 0.42f), clamp(0.45f + (lampL + lampR) * 0.50f, 0.0f, 1.0f));
        parchment *= (0.72f + 0.28f * vig);
        res = parchment;

        float2 pivot = float2(0.0f, boxHalf.y * 1.18f);
        float2 q = localP - pivot;
        float r = length(q);
        float ang = atan2(q.x, -q.y);
        float arcR = boxHalf.y * 1.62f;

        if (abs(ang) < 0.70f) {
            bool isRedZone = (ang > 0.22f);
            float3 ink = isRedZone ? float3(0.82f, 0.12f, 0.14f) : float3(0.10f, 0.08f, 0.06f);
            float dArc = abs(r - arcR);
            float arcW = isRedZone ? (pt * 1.4f) : (pt * 0.75f);
            float arcMask = smoothstep(arcW + pt * 0.5f, arcW * 0.25f, dArc);
            res = mix(res, ink, arcMask * 0.92f);

            float tickSpace = 0.068f;
            float tickDist = abs(fract(ang / tickSpace + 0.5f) - 0.5f) * tickSpace * arcR;
            bool isMajor = (abs(fract(ang / (tickSpace * 2.0f) + 0.5f) - 0.5f) < 0.18f);
            float tickLen = isMajor ? 0.028f : 0.015f;
            float inTickR = step(arcR - tickLen * 0.25f, r) * step(r, arcR + tickLen);
            float tickMask = smoothstep(pt * 0.8f, pt * 0.2f, tickDist) * inTickR;
            res = mix(res, ink, tickMask * 0.88f);
        }

        float2 ledPos = float2(boxHalf.x * 0.74f, -boxHalf.y * 0.62f);
        float dLed = length(localP - ledPos);
        float ledOn = smoothstep(0.68f, 0.86f, peakLevel);
        float3 ledC = mix(float3(0.22f, 0.06f, 0.06f), float3(1.55f, 0.18f, 0.22f), ledOn);
        res = mix(res, ledC, smoothstep(0.016f, 0.012f, dLed));
        res += float3(1.0f, 0.15f, 0.20f) * exp(-dLed / 0.030f) * ledOn * 0.45f;

        float needleAng = mix(-0.66f, 0.66f, clamp(vuLevel, 0.0f, 1.0f));
        float2 nDir = float2(sin(needleAng), -cos(needleAng));
        float2 nBase = pivot + nDir * (boxHalf.y * 0.22f);
        float2 nTip = pivot + nDir * (arcR + 0.030f);

        float dShadow = vizSdSegment(localP - float2(pt * 2.0f, pt * 2.2f), nBase, nTip);
        res *= (1.0f - smoothstep(pt * 2.2f, 0.0f, dShadow) * 0.28f);

        float dNeedle = vizSdSegment(localP, nBase, nTip);
        float needleMask = smoothstep(pt * 1.15f, pt * 0.30f, dNeedle);
        float3 nCol = mix(float3(0.08f, 0.07f, 0.06f), float3(0.88f, 0.18f, 0.16f), smoothstep(arcR * 0.82f, arcR, r));
        res = mix(res, nCol, needleMask);

        float glassArc = smoothstep(0.32f, 0.0f, dialUV.y + dialUV.x * 0.18f) * 0.12f;
        res += float3(1.0f, 0.96f, 0.88f) * glassArc;
        res *= smoothstep(0.0f, -0.022f, dFrame) * 0.35f + 0.65f;
    }
    return res;
}

static inline float3 viz23_classicVU(float2 uv, float2 pn, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float pt = vizPtN(u);
    float vuL = clamp(u.touchAndVU.w, 0.0f, 1.0f);
    float vuR = clamp(u.extraState.x, 0.0f, 1.0f);
    float pkL = clamp(u.extraState.y, 0.0f, 1.0f);
    float pkR = clamp(u.extraState.z, 0.0f, 1.0f);

    float grain = vizValueNoise(float2(uv.x * 8.0f, uv.y * 360.0f)) * 0.015f;
    float3 col = vizBackdrop(u, uv) + grain;

    // Compact stacked twin VU meters (76% portrait width, 42% portrait height -> huge luxury dark console margins!)
    float2 boxHalf = float2(0.38f, 0.185f);
    float2 topCenter = float2(0.0f, -0.22f);
    float2 botCenter = float2(0.0f,  0.22f);

    float3 vuTop = vizDrawSingleVU(pn - topCenter, boxHalf, vuL, pkL, pt, u);
    float3 vuBot = vizDrawSingleVU(pn - botCenter, boxHalf, vuR, pkR, pt, u);

    float dTop = vizSdRoundBox(pn - topCenter, boxHalf, 0.032f);
    float dBot = vizSdRoundBox(pn - botCenter, boxHalf, 0.032f);
    if (dTop < pt * 3.0f) col = mix(col, vuTop, smoothstep(pt * 3.0f, 0.0f, dTop));
    if (dBot < pt * 3.0f) col = mix(col, vuBot, smoothstep(pt * 3.0f, 0.0f, dBot));

    col += u.glowA.rgb * exp(-max(min(dTop, dBot), 0.0f) * 14.0f) * 0.10f;

    return col;
}

// ============================================================================
// PRESET 24: 3D LAYERED PAPER CUT LIGHTBOX DIORAMA (Tactile Cut-Paper Craft)
// Stacked 300gsm textured paper silhouettes with crisp backlit bevel rims,
// physical cast drop shadows, ambient occlusion, warm lightbox sun medallion,
// scalloped floating clouds, and audio-reactive harmonic ridges.
// ============================================================================
static inline float paperCutRidgeHeight(
    float x,
    int layerIdx,
    float t,
    float bass,
    float mid,
    float treble,
    texture1d<float> audioTex
) {
    float fl = float(layerIdx);
    // Depth-ordered base horizon from distant sky-ridge (top) down to foreground frame (bottom)
    float baseY = 0.44f + fl * 0.088f;

    // Sample smooth FFT across symmetric arch so peaks stay musical & centered
    float symX = abs(x - 0.5f) * 1.92f;
    float bandOffset = clamp(0.62f - fl * 0.11f, 0.03f, 0.72f);
    float specA = sampleFFT(audioTex, clamp(bandOffset + symX * 0.34f, 0.02f, 0.94f));
    float specB = sampleFFT(audioTex, clamp(bandOffset + symX * 0.18f + 0.08f, 0.02f, 0.94f));
    float spec = (specA * 0.65f + specB * 0.35f);

    // Sculpted layered papercraft terrain: smooth organic hills + undulating music wave
    float drift = t * (0.045f + fl * 0.016f) * (layerIdx % 2 == 0 ? 1.0f : -1.0f);
    float freq1 = 2.6f + fl * 0.72f;
    float freq2 = 5.4f + fl * 1.15f;
    float ridge = sin(x * kTau * 0.85f * (1.0f + fl * 0.14f) + fl * 1.73f + drift) * 0.036f
                + cos(x * kTau * 1.65f - fl * 2.11f + drift * 0.6f) * 0.019f
                + (vizValueNoise(float2(x * freq1 + fl * 3.7f, fl * 2.1f + t * 0.08f)) - 0.5f) * 0.045f;

    // Audio-reactive elevation: far layers shimmer on treble/mids, front layers swell on bass
    float energyMix = (layerIdx <= 1) ? (treble * 0.55f + mid * 0.45f)
                    : ((layerIdx <= 3) ? (mid * 0.65f + bass * 0.35f) : (bass * 0.78f + mid * 0.22f));
    float bellEnv = 0.42f + 0.58f * exp(-pow((x - 0.5f) * 2.35f, 2.0f));
    float audioLift = (spec * 0.068f + energyMix * 0.028f) * bellEnv * (0.78f + fl * 0.09f);

    // Gentle side framing swoop on frontmost layers for classic shadowbox theater depth
    float sideFrame = (layerIdx >= 4) ? (pow(abs(x - 0.5f) * 2.0f, 2.4f) * (0.055f + (fl - 4.0f) * 0.035f)) : 0.0f;

    return baseY - ridge - audioLift - sideFrame;
}

static inline float paperCutCloudSDF(float2 uv, float2 center, float2 rad, float t, float seed) {
    float2 q = uv - center;
    float d = length(q / rad) - 1.0f;
    // Scalloped hand-cut cloud lobes
    float d1 = length((q - float2(-rad.x * 0.56f, rad.y * 0.18f)) / (rad * float2(0.58f, 0.74f))) - 1.0f;
    float d2 = length((q - float2( rad.x * 0.54f, rad.y * 0.14f)) / (rad * float2(0.62f, 0.72f))) - 1.0f;
    float d3 = length((q - float2( rad.x * 0.12f, -rad.y * 0.38f)) / (rad * float2(0.55f, 0.68f))) - 1.0f;
    float lobes = min(min(d, d1), min(d2, d3));
    float flatBase = (q.y - rad.y * 0.42f) / max(rad.y, 1e-4f);
    return max(lobes, flatBase) * min(rad.x, rad.y);
}

static inline float3 viz24_paperCut(
    float2 uv,
    float2 pn,
    constant VisualizerUniforms &u,
    texture1d<float> audioTex
) {
    float t = u.viewportAndTime.z;
    float bass = clamp(u.audioEnergy.x, 0.0f, 1.2f);
    float mid = clamp(u.audioEnergy.y, 0.0f, 1.2f);
    float treble = clamp(u.audioEnergy.z, 0.0f, 1.2f);
    float beat = clamp(u.fxParams.x, 0.0f, 1.0f);
    float ptY = vizPtY(u);
    float ptN = vizPtN(u);

    // 1. Warm backlit paper-lightbox sky backdrop with tactile cotton fiber grain
    float fiberCoarse = vizFBM(uv * float2(11.0f, 18.0f) + float2(2.3f, 5.1f));
    float fiberFine = vizValueNoise(uv * u.viewportAndTime.xy * 0.16f);
    float paperGrain = (fiberCoarse - 0.5f) * 0.045f + (fiberFine - 0.5f) * 0.022f;

    float3 skyTop = mix(u.bgTop.rgb, u.stop4.rgb * 0.36f, 0.35f);
    float3 skyMid = mix(u.bgMid.rgb, u.stop1.rgb * 0.58f, 0.42f);
    float3 skyHorizon = mix(u.highlight.rgb * 0.85f, u.stop0.rgb, 0.55f);
    float3 col = mix(skyTop, skyMid, smoothstep(0.0f, 0.38f, uv.y));
    col = mix(col, skyHorizon, smoothstep(0.24f, 0.62f, uv.y));

    // 2. Backlit Die-Cut Sun / Moon Lightbox Medallion + Concentric Cut Paper Halos
    float2 sunCenter = float2(0.0f, -0.22f + bass * 0.012f);
    float2 dSun = pn - sunCenter;
    float sunDist = length(dSun);
    float sunAngle = atan2(dSun.y, dSun.x);
    float sunSpec = sampleFFT(audioTex, clamp(abs(sin(sunAngle * 3.0f)) * 0.45f + 0.05f, 0.02f, 0.90f));
    float sunR = 0.125f + bass * 0.022f + beat * 0.012f;

    // Warm lightbox backlight glow spilling through cut concentric rings
    float backLight = exp(-sunDist * 2.7f) * (0.55f + bass * 0.28f + beat * 0.18f);
    col += mix(u.highlight.rgb, u.stop0.rgb, 0.45f) * backLight * 0.72f;

    // 3 concentric scalloped cut-paper ring frames around the sun (cast crisp ring drop shadows!)
    for (int r = 2; r >= 0; --r) {
        float fr = float(r);
        float scallop = sin(sunAngle * (10.0f + fr * 4.0f) + t * (0.18f - fr * 0.06f) * (r % 2 == 0 ? 1.0f : -1.0f))
                      * (0.005f + sunSpec * 0.007f);
        float ringR = sunR + (fr + 1.0f) * 0.048f + scallop + bass * 0.009f * (fr + 1.0f);
        float ringSDF = sunDist - ringR;
        // Soft shadow cast inward from the cut paper ring opening
        float ringShadow = smoothstep(-0.026f, 0.004f, ringSDF) * (1.0f - smoothstep(0.0f, 0.005f, ringSDF));
        col *= (1.0f - ringShadow * (0.24f - fr * 0.04f));
        // Subtle translucent lit ring paper tint
        float ringBand = smoothstep(0.0f, 0.004f, ringSDF) * (1.0f - smoothstep(0.028f, 0.036f, ringSDF));
        float3 ringTint = mix(u.stop0.rgb, u.stop1.rgb, fr * 0.42f) * (0.86f - fr * 0.08f) + paperGrain;
        col = mix(col, ringTint, ringBand * 0.44f);
        // Crisp 1.2pt sunlit paper edge bevel
        float bevel = exp(-abs(ringSDF) / max(ptN * 1.4f, 0.0022f));
        col += mix(u.highlight.rgb, float3(1.0f), 0.55f) * bevel * 0.16f;
    }

    // Glowing paper-cut sun disc itself (creamy HDR core for soft warm lightbox bloom)
    float sunMask = smoothstep(sunR + ptN * 1.6f, sunR - ptN * 1.2f, sunDist);
    float3 sunPaper = mix(u.highlight.rgb, float3(1.0f, 0.96f, 0.88f), 0.62f) * (1.12f + beat * 0.22f) + paperGrain * 0.4f;
    col = mix(col, sunPaper, sunMask);

    // 3. Hand-Cut Floating Paper Clouds in Upper Sky (with directional cast shadows!)
    float2 cloudPos[3] = {
        float2(fract(0.18f + t * 0.009f) * 1.32f - 0.16f, 0.16f - treble * 0.012f),
        float2(fract(0.76f - t * 0.007f) * 1.32f - 0.16f, 0.22f + mid * 0.010f),
        float2(fract(0.46f + t * 0.005f) * 1.32f - 0.16f, 0.11f - bass * 0.008f)
    };
    float2 cloudRad[3] = {
        float2(0.115f, 0.036f),
        float2(0.135f, 0.042f),
        float2(0.088f, 0.028f)
    };
    for (int c = 0; c < 3; ++c) {
        float shD = paperCutCloudSDF(uv - float2(0.004f, 0.014f), cloudPos[c], cloudRad[c], t, float(c));
        float shMask = smoothstep(0.022f, -0.004f, shD);
        col *= (1.0f - shMask * 0.26f);

        float cd = paperCutCloudSDF(uv, cloudPos[c], cloudRad[c], t, float(c));
        float cMask = smoothstep(ptY * 1.6f, -ptY * 1.2f, cd);
        float3 cTint = mix(u.highlight.rgb, u.stop0.rgb, 0.28f + float(c) * 0.14f) * (0.95f - float(c) * 0.06f) + paperGrain;
        // Top rim light on cut cloud
        float cRim = smoothstep(-0.010f, 0.0f, cd) * cMask;
        cTint += float3(0.10f) * cRim;
        col = mix(col, cTint, cMask);
    }

    // 4. Tiny Cut-Paper Diamond Stars Twinkling in Upper Sky
    for (int s = 0; s < 10; ++s) {
        float fs = float(s);
        float2 starUV = float2(
            0.09f + vizHash11(fs * 19.31f + 3.1f) * 0.82f,
            0.07f + vizHash11(fs * 41.73f + 7.7f) * 0.30f
        );
        float2 ds = (uv - starUV) * float2(max(u.viewportAndTime.w, 0.5f), 1.0f);
        float diamond = abs(ds.x) + abs(ds.y);
        float twinkle = 0.55f + 0.45f * sin(t * (2.2f + fs * 0.4f) + fs * 2.1f);
        float sz = (0.0065f + treble * 0.004f) * twinkle;
        float starMask = smoothstep(sz + ptY * 1.4f, sz * 0.35f, diamond);
        col = mix(col, mix(u.highlight.rgb, float3(1.0f), 0.7f) * 1.15f, starMask * 0.88f);
    }

    // 5. Six Stacked 3D Cut-Paper Landscape & Spectrum Wave Layers (Back -> Front)
    // Curated depth progression: bright backlit pastel cardstock in back -> deep velvet shadowbox cardstock in front
    float3 layerColors[6] = {
        mix(u.stop0.rgb, u.highlight.rgb, 0.24f) * 0.92f,
        mix(u.stop0.rgb, u.stop1.rgb, 0.58f) * 0.80f,
        mix(u.stop1.rgb, u.stop2.rgb, 0.52f) * 0.66f,
        mix(u.stop2.rgb, u.stop3.rgb, 0.56f) * 0.50f,
        mix(u.stop3.rgb, u.stop4.rgb, 0.62f) * 0.34f,
        mix(u.stop4.rgb, u.bgBot.rgb, 0.55f) * 0.22f
    };

    for (int i = 0; i < 6; ++i) {
        float fi = float(i);
        // Subtle parallax horizontal shift on bass breathing
        float parallaxX = clamp(uv.x + sin(t * 0.32f + fi * 1.1f) * 0.006f * (1.0f + bass * 0.5f), 0.0f, 1.0f);
        float ridgeY = paperCutRidgeHeight(parallaxX, i, t, bass, mid, treble, audioTex);
        float signedDist = uv.y - ridgeY; // > 0 means inside this paper sheet

        // (A) Physical Shadowbox Cast Drop Shadow onto the layer BEHIND this sheet!
        // Shadow extends slightly upward (rim AO) and downward/angled as paper floats above rear layer
        float shadowReach = 0.036f + fi * 0.0045f + bass * 0.012f;
        float castShadow = smoothstep(-shadowReach, 0.002f, signedDist) * (1.0f - smoothstep(0.0f, 0.004f, signedDist));
        // Stronger contact AO right beside the cut contour
        float contactAO = exp(-max(-signedDist, 0.0f) / max(0.011f + bass * 0.004f, 1e-4f)) * step(signedDist, 0.0f);
        col *= (1.0f - castShadow * (0.28f + fi * 0.035f) - contactAO * 0.26f);

        // (B) Crisp Anti-Aliased Paper Cut Edge
        float sheetMask = smoothstep(-ptY * 1.35f, ptY * 1.15f, signedDist);

        // (C) Tactile 300gsm Cardstock Shading: subtle vertical gradient + cotton fiber grain + warm sunlit top bevel
        float depthInSheet = clamp(signedDist / max(0.32f, 1e-4f), 0.0f, 1.0f);
        float3 basePaper = layerColors[i];
        // Slight warm lighting near top cut edge, richer shadow deeper down the sheet
        float3 shadedPaper = basePaper * mix(1.08f, 0.78f, smoothstep(0.0f, 0.85f, depthInSheet));
        // Unique grain offset per physical paper layer
        float layerGrain = (vizFBM(uv * float2(14.0f, 22.0f) + float2(fi * 7.31f, fi * 4.17f)) - 0.5f) * 0.055f
                         + (fiberFine - 0.5f) * 0.025f;
        shadedPaper += layerGrain;

        // Crisp 1.3pt sunlit cardstock cut-edge bevel (gives unmistakable physical paper thickness!)
        float cutBevel = exp(-abs(signedDist - ptY * 0.6f) / max(ptY * 1.45f, 0.0014f));
        float3 bevelTint = mix(basePaper * 1.45f + float3(0.08f), u.highlight.rgb, 0.52f);
        shadedPaper += bevelTint * cutBevel * (0.28f - fi * 0.025f + beat * 0.08f);

        // Subtle embossed wave crease inside middle layers synced to live waveform
        float waveL = sampleWaveL(audioTex, uv.x);
        float creaseY = ridgeY + 0.034f + waveL * 0.010f;
        float crease = exp(-abs(uv.y - creaseY) / max(ptY * 1.8f, 0.002f)) * step(0.008f, signedDist);
        shadedPaper += basePaper * crease * 0.14f;

        col = mix(col, max(shadedPaper, float3(0.0f)), sheetMask);
    }

    // 6. Subtle Paper-Cut Shadowbox Frame Corners (top-left & top-right organic cardstock curtains)
    float cornerL = length((uv - float2(-0.04f, -0.02f)) * float2(1.0f, 1.35f)) - (0.20f + bass * 0.015f);
    float cornerR = length((uv - float2( 1.04f, -0.02f)) * float2(1.0f, 1.35f)) - (0.20f + bass * 0.015f);
    float frameSDF = min(cornerL, cornerR);
    float frameShadow = smoothstep(0.045f, -0.002f, frameSDF) * step(0.0f, frameSDF);
    col *= (1.0f - frameShadow * 0.34f);
    float frameMask = smoothstep(ptY * 1.5f, -ptY * 1.2f, frameSDF);
    float3 framePaper = mix(u.stop4.rgb, u.bgBot.rgb, 0.68f) * 0.24f + paperGrain * 0.7f;
    float frameBevel = exp(-abs(frameSDF) / max(ptY * 1.6f, 0.0018f));
    framePaper += mix(u.stop2.rgb, u.highlight.rgb, 0.4f) * frameBevel * 0.18f;
    col = mix(col, max(framePaper, float3(0.0f)), frameMask);

    return col;
}

// ============================================================================
// PASS 1: FULL-RES FP16 HDR SCENE FRAGMENT SHADER (DISPATCHES ALL 25 PRESETS)
// ============================================================================
fragment float4 visualizerSceneFragment(
    VizVertexOut in [[stage_in]],
    constant VisualizerUniforms &u [[buffer(0)]],
    texture1d<float> audioTex [[texture(0)]]
) {
    float2 uv = in.uv;
    float aspect = max(u.viewportAndTime.w, 0.1f);
    float minDim = min(aspect, 1.0f);
    float2 p = float2((uv.x - 0.5f) * aspect, uv.y - 0.5f);
    // Min-edge isotropic space: [-0.5, +0.5] ALWAYS spans the shorter screen edge (portrait width on iPhone!)
    float2 pn = p / minDim;
    int preset = int(round(u.fxParams.z));

    float3 col = float3(0.0f);
    switch (preset) {
        case 0:  col = viz00_audioTunnel(uv, pn, u, audioTex); break;
        case 1:  col = viz01_prismBars(uv, pn, u, audioTex); break;
        case 2:  col = viz02_mirrorHorizon(uv, pn, u, audioTex); break;
        case 3:  col = viz03_neonSkyline(uv, pn, u, audioTex); break;
        case 4:  col = viz04_liquidEQ(uv, pn, u, audioTex); break;
        case 5:  col = viz05_floatingCapsules(uv, pn, u, audioTex); break;
        case 6:  col = viz06_solarHalo(uv, pn, u, audioTex); break;
        case 7:  col = viz07_laserOscilloscope(uv, pn, u, audioTex); break;
        case 8:  col = viz08_lissajousCurve(uv, pn, u, audioTex); break;
        case 9:  col = viz09_dnaHelix(uv, pn, u, audioTex); break;
        case 10: col = viz10_auroraRibbon(uv, pn, u, audioTex); break;
        case 11: col = viz11_pulseRings(uv, pn, u, audioTex); break;
        case 12: col = viz12_nebulaParticles(uv, pn, u, audioTex); break;
        case 13: col = viz13_matrixLED(uv, pn, u, audioTex); break;
        case 14: col = viz14_vinylSpectrum(uv, pn, u, audioTex); break;
        case 15: col = viz15_duneWaves(uv, pn, u, audioTex); break;
        case 16: col = viz16_crystalShards(uv, pn, u, audioTex); break;
        case 17: col = viz17_bassFireworks(uv, pn, u, audioTex); break;
        case 18: col = viz18_sonarRadar(uv, pn, u, audioTex); break;
        case 19: col = viz19_cyberColumns(uv, pn, u, audioTex); break;
        case 20: col = viz20_harmonicSilk(uv, pn, u, audioTex); break;
        case 21: col = viz21_blackHole(uv, pn, u, audioTex); break;
        case 22: col = viz22_orbitRings(uv, pn, u, audioTex); break;
        case 23: col = viz23_classicVU(uv, pn, u, audioTex); break;
        case 24: col = viz24_paperCut(uv, pn, u, audioTex); break;
        default: col = viz00_audioTunnel(uv, pn, u, audioTex); break;
    }

    return float4(max(col, float3(0.0f)), 1.0f);
}

// ============================================================================
// PASS 2: DUAL-KAWASE HDR BLOOM PREFILTER & DOWNSAMPLE PYRAMID (ZERO GHOSTING!)
// ============================================================================
struct BloomPassParams {
    float4 texelAndThreshold; // xy = 1 / srcSize, z = threshold, w = scatterOffset
};

fragment float4 visualizerBloomPrefilter(
    VizVertexOut in [[stage_in]],
    constant BloomPassParams &bp [[buffer(0)]],
    texture2d<float> srcTex [[texture(0)]]
) {
    float2 uv = in.uv;
    float2 hp = bp.texelAndThreshold.xy * bp.texelAndThreshold.w;
    float3 s0 = srcTex.sample(kVizLinearSampler, uv).rgb * 4.0f;
    float3 s1 = srcTex.sample(kVizLinearSampler, uv + float2(-hp.x, -hp.y)).rgb;
    float3 s2 = srcTex.sample(kVizLinearSampler, uv + float2( hp.x, -hp.y)).rgb;
    float3 s3 = srcTex.sample(kVizLinearSampler, uv + float2(-hp.x,  hp.y)).rgb;
    float3 s4 = srcTex.sample(kVizLinearSampler, uv + float2( hp.x,  hp.y)).rgb;
    float3 avg = (s0 + s1 + s2 + s3 + s4) * 0.125f;

    float lum = dot(avg, float3(0.2126f, 0.7152f, 0.0722f));
    float thresh = bp.texelAndThreshold.z;
    // Tight soft-knee (0.22) so ONLY genuine HDR cores bloom — backgrounds & dark lines stay razor crisp!
    float knee = 0.22f;
    float soft = clamp(lum - thresh + knee, 0.0f, 2.0f * knee);
    soft = (soft * soft) / max(4.0f * knee, 1e-4f);
    float contrib = max(soft, lum - thresh) / max(lum, 1e-4f);
    float3 bright = avg * clamp(contrib, 0.0f, 2.5f);

    float bLum = dot(bright, float3(0.2126f, 0.7152f, 0.0722f));
    bright = max(mix(float3(bLum), bright, 1.16f), float3(0.0f));
    return float4(bright, 1.0f);
}

fragment float4 visualizerKawaseDown(
    VizVertexOut in [[stage_in]],
    constant BloomPassParams &bp [[buffer(0)]],
    texture2d<float> srcTex [[texture(0)]]
) {
    float2 uv = in.uv;
    float2 hp = bp.texelAndThreshold.xy * bp.texelAndThreshold.w;
    float3 sum = srcTex.sample(kVizLinearSampler, uv).rgb * 4.0f;
    sum += srcTex.sample(kVizLinearSampler, uv + float2(-hp.x, -hp.y)).rgb;
    sum += srcTex.sample(kVizLinearSampler, uv + float2( hp.x, -hp.y)).rgb;
    sum += srcTex.sample(kVizLinearSampler, uv + float2(-hp.x,  hp.y)).rgb;
    sum += srcTex.sample(kVizLinearSampler, uv + float2( hp.x,  hp.y)).rgb;
    return float4(sum * 0.125f, 1.0f);
}

// ============================================================================
// PASS 3: ENERGY-CONSERVING DUAL-KAWASE 8-TAP TENT UPSAMPLE (ZERO HAZE BLOAT!)
// ============================================================================
fragment float4 visualizerKawaseUp(
    VizVertexOut in [[stage_in]],
    constant BloomPassParams &bp [[buffer(0)]],
    texture2d<float> lowTex [[texture(0)]],
    texture2d<float> highTex [[texture(1)]]
) {
    float2 uv = in.uv;
    float2 hp = bp.texelAndThreshold.xy * bp.texelAndThreshold.w;
    float3 sum = float3(0.0f);
    sum += lowTex.sample(kVizLinearSampler, uv + float2(-hp.x * 2.0f, 0.0f)).rgb;
    sum += lowTex.sample(kVizLinearSampler, uv + float2(-hp.x,  hp.y)).rgb * 2.0f;
    sum += lowTex.sample(kVizLinearSampler, uv + float2( 0.0f, hp.y * 2.0f)).rgb;
    sum += lowTex.sample(kVizLinearSampler, uv + float2( hp.x,  hp.y)).rgb * 2.0f;
    sum += lowTex.sample(kVizLinearSampler, uv + float2( hp.x * 2.0f, 0.0f)).rgb;
    sum += lowTex.sample(kVizLinearSampler, uv + float2( hp.x, -hp.y)).rgb * 2.0f;
    sum += lowTex.sample(kVizLinearSampler, uv + float2( 0.0f,-hp.y * 2.0f)).rgb;
    sum += lowTex.sample(kVizLinearSampler, uv + float2(-hp.x, -hp.y)).rgb * 2.0f;
    float3 blurred = sum / 12.0f;
    float3 detail = highTex.sample(kVizLinearSampler, uv).rgb;
    // Strictly energy-conserving combine (0.44 + 0.48 = 0.92 <= 1.0): eliminates 1.73x muddy haze compounding!
    return float4(detail * 0.44f + blurred * 0.48f, 1.0f);
}

// ============================================================================
// PASS 4: FINAL ACES FILMIC COMPOSITE + TOUCH SHOCKWAVE + BLUE-NOISE DITHER
// ============================================================================
static inline float3 vizACESFilmic(float3 x) {
    float maxCh = max(x.r, max(x.g, x.b));
    if (maxCh > 1.65f) {
        float lift = clamp((maxCh - 1.65f) * 0.16f, 0.0f, 0.36f);
        x = mix(x, float3(maxCh), lift);
    }
    const float a = 2.51f;
    const float b = 0.03f;
    const float c = 2.43f;
    const float d = 0.59f;
    const float e = 0.14f;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0f, 1.0f);
}

fragment float4 visualizerCompositeFragment(
    VizVertexOut in [[stage_in]],
    constant VisualizerUniforms &u [[buffer(0)]],
    texture2d<float> sceneTex [[texture(0)]],
    texture2d<float> bloomTex [[texture(1)]]
) {
    float2 uv = in.uv;
    float aspect = max(u.viewportAndTime.w, 0.1f);
    float beat = clamp(u.fxParams.x, 0.0f, 1.0f);
    float bass = clamp(u.audioEnergy.x, 0.0f, 1.0f);

    // Subtle cinema anamorphic micro-chromatic edge shimmer strictly on bass transients (0 for tactile Paper Cut / hardware!)
    int presetIdx = int(round(u.fxParams.z));
    float2 radDir = uv - 0.5f;
    float caOffset = (presetIdx == 24 || presetIdx == 23 || presetIdx == 13 || presetIdx == 14)
        ? 0.0f
        : (beat * 0.0028f + bass * 0.0008f) * length(radDir);
    float3 scene;
    if (caOffset > 0.00015f) {
        float2 shift = radDir * caOffset;
        scene.r = sceneTex.sample(kVizLinearSampler, clamp(uv + shift, float2(0.0f), float2(1.0f))).r;
        scene.g = sceneTex.sample(kVizLinearSampler, uv).g;
        scene.b = sceneTex.sample(kVizLinearSampler, clamp(uv - shift, float2(0.0f), float2(1.0f))).b;
    } else {
        scene = sceneTex.sample(kVizLinearSampler, uv).rgb;
    }
    float3 bloom = bloomTex.sample(kVizLinearSampler, uv).rgb;

    // Beat-breathing crisp HDR optical bloom (jewel contrast stays sharp while beats genuinely pop!)
    float bloomGain = clamp(u.fxParams.y, 0.0f, 1.5f) * (0.36f + beat * 0.22f + bass * 0.08f);
    float3 hdr = scene + bloom * bloomGain;

    // Interactive Touch Resonance Shockwave (fluid iridescent energy wave on tap/drag)
    float tStr = clamp(u.touchAndVU.z, 0.0f, 1.0f);
    if (tStr > 0.005f) {
        float2 tUV = u.touchAndVU.xy;
        float minDim = min(aspect, 1.0f);
        float2 dT = float2((uv.x - tUV.x) * aspect, uv.y - tUV.y) / minDim;
        float dist = length(dT);
        float waveR = (1.0f - tStr) * 0.44f + 0.03f;
        float ring = exp(-pow(abs(dist - waveR) / 0.024f, 2.0f));
        float razor = exp(-pow(abs(dist - waveR) / 0.005f, 2.0f));
        float coreAura = exp(-pow(dist / 0.12f, 2.0f));
        hdr += u.glowA.rgb * (ring * 0.52f + coreAura * 0.24f) * tStr
             + mix(u.highlight.rgb, float3(1.0f), 0.72f) * razor * 0.65f * tStr;
    }

    // Deep studio photographic OLED border vignette
    float vig = 1.0f - smoothstep(0.45f, 1.22f, length((uv - 0.5f) * float2(1.0f, 1.12f)));
    hdr *= (0.72f + 0.28f * vig);

    // ACES Filmic Tonemap + triangular blue-noise OLED dithering (eliminates 8-bit banding!)
    float3 mapped = vizACESFilmic(hdr);
    float2 pxCoord = uv * u.viewportAndTime.xy;
    float r1 = vizHash21(pxCoord);
    float r2 = vizHash21(pxCoord + float2(17.13f, 31.71f));
    mapped += (r1 + r2 - 1.0f) * (0.52f / 255.0f);

    return float4(clamp(mapped, 0.0f, 1.0f), 1.0f);
}
