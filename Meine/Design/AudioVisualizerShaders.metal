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

// Physical incandescent filament glow: razor-crisp anti-aliased white-hot core + silky exponential optical scatter
static inline float3 vizNeonFilament(float d, float coreW, float haloW, float3 tint, float3 hi, float intensity) {
    float core = smoothstep(coreW * 1.6f, coreW * 0.25f, d);
    float innerGlow = exp(-d / max(haloW * 0.35f, 1e-4f));
    float outerGlow = exp(-d / max(haloW * 1.65f, 1e-4f));
    float3 c = tint * (innerGlow * 0.85f + outerGlow * 0.32f) + mix(tint, hi, 0.80f) * core * 1.35f;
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
    float sz = mix(0.018f, 0.055f, fract(rnd.x * 19.7f));
    return smoothstep(sz, 0.0f, d) * tw;
}

// ============================================================================
// PRESET 00: ĐƯỜNG HẦM ÂM THANH (Audio Tunnel — Fileso IMG_5546 Elevated!)
// Perspective 3D heptagonal wireframe neon tunnel + radial struts + plasma core
// ============================================================================
static inline float3 viz00_audioTunnel(float2 uv, float2 p, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float mid = u.audioEnergy.y;
    float beat = u.fxParams.x;
    float px = 1.0f / max(u.viewportAndTime.y, 1.0f);

    float3 col = vizBackdrop(u, uv);
    float r = length(p);
    float ang = atan2(p.y, p.x);

    // Central luminous violet-white optical portal core
    float portalCore = exp(-r * r * (58.0f - bass * 18.0f));
    float portalHalo = exp(-r * (4.4f - bass * 0.9f));
    col += mix(u.glowA.rgb, u.stop2.rgb, 0.45f) * portalHalo * (0.48f + bass * 0.35f);
    col += mix(u.highlight.rgb, float3(1.0f), 0.75f) * portalCore * (1.55f + beat * 0.45f);

    // 7-sided perspective heptagonal tunnel rings receding smoothly into infinity
    const int kSides = 7;
    const float segAng = kTau / float(kSides);
    const int kRings = 18;
    float scroll = fract(t * (0.42f + bass * 0.12f));

    // Radial corner depth struts connecting vertices across depth
    float twistBase = t * 0.22f;
    float strutTwist = sin(t * 0.45f) * 0.12f;
    for (int s = 0; s < kSides; ++s) {
        float a0 = twistBase + float(s) * segAng;
        float a1 = a0 + strutTwist * 1.4f;
        float2 innerPt = float2(cos(a1), sin(a1)) * 0.09f;
        float2 outerPt = float2(cos(a0 - strutTwist * 0.6f), sin(a0 - strutTwist * 0.6f)) * 1.25f;
        float dStrut = vizSdSegment(p, innerPt, outerPt);
        float depthFade = smoothstep(0.06f, 0.24f, r) * (1.0f - smoothstep(0.65f, 1.15f, r));
        float3 sCol = vizPalette5(u, clamp(1.0f - r * 0.95f, 0.0f, 1.0f));
        col += sCol * exp(-dStrut / (px * 2.4f)) * 0.34f * depthFade;
    }

    for (int i = 0; i < kRings; ++i) {
        // z in [0.05..1.0] where small z is far away, large z is foreground
        float fracDepth = (float(i) + scroll) / float(kRings);
        float persp = pow(fracDepth, 2.35f);
        float bin = sampleFFT(audioTex, 1.0f - fracDepth * 0.85f);
        float rad = mix(0.085f, 1.12f, persp) * (1.0f + bin * 0.085f + beat * 0.035f * persp);
        float rot = twistBase + (1.0f - fracDepth) * (0.85f + sin(t * 0.55f) * 0.35f);

        // Exact analytic regular heptagon boundary SDF in polar-folded sector!
        float localAng = ang - rot;
        float sector = vizWrap(localAng, segAng) - segAng * 0.5f;
        float2 q = float2(cos(sector), abs(sin(sector))) * r;
        float apothem = rad * cos(segAng * 0.5f);
        float halfEdge = rad * sin(segAng * 0.5f);
        float dPoly = abs(q.x - apothem);
        if (q.y > halfEdge) {
            dPoly = length(q - float2(apothem, halfEdge));
        }

        float fadeIn = smoothstep(0.02f, 0.20f, fracDepth);
        float fadeOut = 1.0f - smoothstep(0.92f, 1.02f, fracDepth);
        float depthWeight = fadeIn * fadeOut;
        float lineW = mix(px * 1.15f, px * 2.85f, persp);
        float haloW = mix(px * 4.0f, px * 11.0f, persp);
        // Chromatic depth transition: hot coral-pink outer -> electric violet -> crisp cyan center
        float3 ringTint = vizPalette5(u, clamp(1.0f - fracDepth * 0.95f + mid * 0.08f, 0.0f, 1.0f));
        float energyBoost = (0.72f + bin * 0.72f + beat * 0.25f) * depthWeight;
        col += vizNeonFilament(dPoly, lineW, haloW, ringTint, u.highlight.rgb, energyBoost);
    }

    return col;
}

// ============================================================================
// PRESET 01: THANH LĂNG TRỤ (Prism Bars — Fileso IMG_5547 Elevated!)
// Slender incandescent glass bars + decoupled peak caps + mirror floor & perspective grid
// ============================================================================
static inline float3 viz01_prismBars(float2 uv, float2 p, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float mid = u.audioEnergy.y;
    float px = 1.0f / max(u.viewportAndTime.y, 1.0f);

    float3 col = vizBackdrop(u, uv);
    float horizonY = 0.635f;

    // Ambient volumetric light pool hovering behind bars
    float backPool = exp(-pow((uv.y - (horizonY - 0.14f)) / 0.22f, 2.0f)) * exp(-pow((uv.x - 0.5f) / 0.52f, 2.0f));
    col += mix(u.glowA.rgb, u.glowB.rgb, uv.x) * backPool * (0.20f + bass * 0.16f);

    // Perspective synthwave mirror floor grid below horizon (analytic screen-space derivatives — zero quad seam!)
    if (uv.y > horizonY) {
        float dy = max(uv.y - horizonY, 0.002f);
        float depthZ = 0.14f / dy;
        float worldX = (uv.x - 0.5f) * depthZ * 2.15f;
        float worldZ = depthZ + t * 0.45f;

        float dWorldX = max(depthZ * 2.15f * 2.2f / max(u.viewportAndTime.x, 1.0f), 0.012f);
        float dWorldZ = max((0.14f / (dy * dy)) * 1.45f * px, 0.012f);
        float gx = abs(fract(worldX * 2.2f + 0.5f) - 0.5f) / dWorldX;
        float gz = abs(fract(worldZ * 1.45f) - 0.5f) / dWorldZ;
        float lineX = 1.0f - smoothstep(0.55f, 1.55f, gx);
        float lineZ = 1.0f - smoothstep(0.55f, 1.55f, gz);
        float grid = max(lineX, lineZ);
        float gridFade = smoothstep(0.0f, 0.025f, dy) * exp(-dy * 4.4f);
        float3 gridTint = mix(u.stop1.rgb, u.stop2.rgb, uv.x);
        col += gridTint * grid * gridFade * (0.48f + mid * 0.22f);
    }

    // 36 slender glowing prism bars across [0.05..0.95]
    const float barSpanL = 0.045f;
    const float barSpanR = 0.955f;
    const float numBars = 36.0f;
    float normX = (uv.x - barSpanL) / (barSpanR - barSpanL);
    if (normX >= -0.02f && normX <= 1.02f) {
        float cellF = clamp(normX * numBars, 0.0f, numBars - 0.001f);
        float barIdx = floor(cellF);
        float barU = (barIdx + 0.5f) / numBars;
        float cellX = fract(cellF) - 0.5f; // [-0.5..0.5]
        float barW = 0.27f; // slender crisp proportion matching Fileso IMG_5547!

        float spec = sampleFFT(audioTex, barU * 0.88f);
        float pk = max(samplePeak(audioTex, barU * 0.88f), spec);
        float maxH = 0.34f;
        float barH = max(0.012f, spec * maxH);
        float peakH = max(barH + 0.012f, pk * maxH + 0.014f);
        float3 barTint = vizPalette5(u, barU);

        float aspect = u.viewportAndTime.w;
        float cellWidthWorld = (barSpanR - barSpanL) / numBars;
        float localX = cellX * cellWidthWorld * aspect;
        float halfW = barW * cellWidthWorld * aspect;

        // Upper primary glowing prism bar
        if (uv.y <= horizonY + 0.02f) {
            float yAbove = horizonY - uv.y;
            float2 q = float2(localX, yAbove - barH * 0.5f);
            float dBar = vizSdRoundBox(q, float2(halfW, barH * 0.5f), halfW * 0.92f);

            // Crisp filled bar body with vertical gradient + luminous white-hot vertical core
            float fillMask = smoothstep(px * 1.6f, -px * 0.6f, dBar);
            float heightGrad = smoothstep(0.0f, max(barH, 0.02f), yAbove);
            float centerCore = exp(-pow(localX / max(halfW * 0.52f, 1e-4f), 2.0f));
            float3 bodyCol = mix(barTint * 0.55f, mix(barTint, u.highlight.rgb, 0.58f), heightGrad * 0.72f + centerCore * 0.45f);
            col += bodyCol * fillMask * (1.05f + spec * 0.55f);

            // Soft optical aura right around bar
            float aura = exp(-max(dBar, 0.0f) / (px * 14.0f));
            col += barTint * aura * (0.28f + spec * 0.24f);

            // Decoupled glowing floating peak cap pill!
            float2 qCap = float2(localX, yAbove - peakH);
            float dCap = vizSdRoundBox(qCap, float2(halfW * 1.02f, px * 2.2f), px * 2.0f);
            float capMask = smoothstep(px * 1.4f, -px * 0.4f, dCap);
            float capGlow = exp(-max(dCap, 0.0f) / (px * 8.0f));
            col += mix(barTint, float3(1.0f), 0.75f) * capMask * 1.35f + barTint * capGlow * 0.42f;
        }

        // Inverted mirror floor reflection below horizon
        if (uv.y > horizonY) {
            float yBelow = uv.y - horizonY;
            float reflH = barH * 0.72f;
            float2 qRefl = float2(localX, yBelow - reflH * 0.5f);
            float dRefl = vizSdRoundBox(qRefl, float2(halfW * 0.95f, reflH * 0.5f), halfW * 0.8f);
            float reflMask = smoothstep(px * 2.5f, -px * 0.4f, dRefl);
            float vFade = exp(-yBelow * 9.5f) * 0.42f;
            col += barTint * reflMask * vFade * (0.85f + spec * 0.4f);
        }
    }

    // Razor-sharp incandescent horizon laser line
    float dHoriz = abs(uv.y - horizonY);
    float horizMask = smoothstep(0.02f, 0.08f, uv.x) * (1.0f - smoothstep(0.92f, 0.98f, uv.x));
    float3 hTint = mix(u.stop0.rgb, u.stop4.rgb, uv.x);
    col += vizNeonFilament(dHoriz, px * 1.2f, px * 7.5f, hTint, u.highlight.rgb, 0.95f * horizMask);

    return col;
}

// ============================================================================
// PRESET 02: CHÂN TRỜI GƯƠNG (Mirror Horizon — Fileso IMG_5548 Elevated!)
// Symmetrical jewel spectrum (bass center -> blue treble outer) + mirror reflection + floating embers
// ============================================================================
static inline float3 viz02_mirrorHorizon(float2 uv, float2 p, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float beat = u.fxParams.x;
    float px = 1.0f / max(u.viewportAndTime.y, 1.0f);

    float3 col = vizBackdrop(u, uv);
    float horizonY = 0.50f;

    // Warm atmospheric halo behind center crest
    float centerGlow = exp(-pow((uv.x - 0.5f) / 0.36f, 2.0f)) * exp(-pow((uv.y - horizonY) / 0.22f, 2.0f));
    col += mix(u.glowA.rgb, u.stop1.rgb, 0.5f) * centerGlow * (0.24f + bass * 0.22f);

    // 46 slender symmetrical mirror bars (bass centered, tapering cleanly to cool blue outer dots)
    const float spanL = 0.035f;
    const float spanR = 0.965f;
    const float numBars = 46.0f;
    float normX = (uv.x - spanL) / (spanR - spanL);
    if (normX >= 0.0f && normX <= 1.0f) {
        float cellF = clamp(normX * numBars, 0.0f, numBars - 0.001f);
        float barIdx = floor(cellF);
        float barU = (barIdx + 0.5f) / numBars;
        float symDist = abs(barU - 0.5f) * 2.0f; // 0 at center, 1 at outer edges
        float cellX = fract(cellF) - 0.5f;

        // Symmetrical frequency mapping: center = energetic low-mids/bass, outer = delicate treble
        float spec = sampleFFT(audioTex, symDist * 0.78f);
        float env = pow(max(1.0f - symDist * 0.88f, 0.08f), 0.72f);
        float barH = max(0.009f, spec * env * 0.32f);
        // Jewel color spectrum matching Fileso IMG_5548: coral center -> amber -> lime -> teal -> sky blue outer!
        float3 barTint = vizPalette5(u, clamp(symDist * 1.05f, 0.0f, 1.0f));

        float aspect = u.viewportAndTime.w;
        float cellW = (spanR - spanL) / numBars;
        float localX = cellX * cellW * aspect;
        float halfW = 0.26f * cellW * aspect;

        // Upper luminous white-capped rounded bar
        if (uv.y <= horizonY + 0.015f) {
            float yUp = horizonY - uv.y;
            float2 q = float2(localX, yUp - barH * 0.5f - 0.005f);
            float dBar = vizSdRoundBox(q, float2(halfW, barH * 0.5f), halfW * 0.95f);
            float fillMask = smoothstep(px * 1.4f, -px * 0.5f, dBar);
            float tipHot = smoothstep(barH * 0.45f, barH, yUp);
            float3 body = mix(barTint, u.highlight.rgb, 0.25f + tipHot * 0.65f);
            col += body * fillMask * (1.12f + spec * 0.55f);
            col += barTint * exp(-max(dBar, 0.0f) / (px * 13.0f)) * (0.26f + spec * 0.24f);
        }

        // Deep segmented mirror reflection below horizon
        if (uv.y > horizonY) {
            float yDn = uv.y - horizonY;
            float reflH = barH * 0.78f;
            float2 qR = float2(localX, yDn - reflH * 0.5f - 0.006f);
            float dR = vizSdRoundBox(qR, float2(halfW * 0.96f, reflH * 0.5f), halfW * 0.8f);
            float maskR = smoothstep(px * 2.0f, -px * 0.4f, dR);
            // Subtle mirror ripple striping
            float scanRipple = 0.78f + 0.22f * sin(yDn * 220.0f - t * 3.5f);
            float fadeR = exp(-yDn * 8.2f) * 0.44f * scanRipple;
            col += barTint * maskR * fadeR * (0.9f + spec * 0.35f);
        }
    }

    // Glowing horizon seam with central white optical flare
    float dH = abs(uv.y - horizonY);
    float edgeFade = 1.0f - smoothstep(0.38f, 0.50f, abs(uv.x - 0.5f));
    float3 hCol = vizPalette5(u, abs(uv.x - 0.5f) * 2.0f);
    col += vizNeonFilament(dH, px * 1.1f, px * 6.5f, hCol, u.highlight.rgb, 1.05f * edgeFade);
    float centerFlare = exp(-length((uv - float2(0.5f, horizonY)) * float2(3.5f, 22.0f)));
    col += float3(1.0f, 0.96f, 0.90f) * centerFlare * (0.85f + beat * 0.55f);

    // Floating warm dust bokeh motes rising above spectrum
    for (int i = 0; i < 18; ++i) {
        float fi = float(i);
        float rx = 0.12f + vizHash11(fi * 17.3f + 1.7f) * 0.76f;
        float ry = fract(vizHash11(fi * 31.1f + 3.1f) - t * (0.045f + vizHash11(fi * 7.9f) * 0.05f));
        float py = mix(horizonY - 0.30f, horizonY + 0.04f, ry);
        float dx = (uv.x - rx) * u.viewportAndTime.w;
        float dy = uv.y - py;
        float dm = length(float2(dx, dy));
        float mote = exp(-dm * dm / (px * px * 22.0f));
        float3 mCol = vizPalette5(u, abs(rx - 0.5f) * 2.0f);
        col += mix(mCol, u.highlight.rgb, 0.5f) * mote * (0.35f + bass * 0.35f) * sin(ry * kPi);
    }

    return col;
}

// ============================================================================
// PRESET 03: ĐƯỜNG CHÂN TRỜI NEON (Neon Skyline — Fileso IMG_5550 Elevated!)
// Layered synthwave skyscrapers + glowing moon + lit windows + waterline reflection & scanlines
// ============================================================================
static inline float3 viz03_neonSkyline(float2 uv, float2 p, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float mid = u.audioEnergy.y;
    float px = 1.0f / max(u.viewportAndTime.y, 1.0f);
    float aspect = u.viewportAndTime.w;

    float3 col = vizBackdrop(u, uv);
    float waterY = 0.64f;

    // Crisp night starfield in upper sky
    if (uv.y < waterY) {
        float stars = vizStarLayer(uv * float2(aspect, 1.0f), 14.0f, t, 0.84f)
                    + vizStarLayer(uv * float2(aspect, 1.0f) + 3.7f, 26.0f, t * 0.8f, 0.90f) * 0.65f;
        col += mix(u.highlight.rgb, u.stop3.rgb, 0.3f) * stars * (1.0f - smoothstep(0.15f, waterY, uv.y));
    }

    // Translucent frosted Synthwave Moon behind towers (and striped reflection below water)
    float2 moonCenter = float2(0.50f, waterY - 0.065f);
    float moonR = 0.125f + bass * 0.008f;
    float2 mp = float2((uv.x - moonCenter.x) * aspect, uv.y - moonCenter.y);
    float dMoon = length(mp) - moonR;
    if (uv.y < waterY) {
        float moonMask = smoothstep(px * 2.0f, -px * 2.0f, dMoon);
        float moonGrad = smoothstep(moonR, -moonR, mp.y);
        float3 moonCol = mix(u.stop1.rgb * 0.45f, u.highlight.rgb, moonGrad * 0.85f);
        col += moonCol * moonMask * 0.48f;
        col += u.stop0.rgb * exp(-max(dMoon, 0.0f) * 14.0f) * 0.22f;
    } else {
        // Horizontal synthwave scanline-sliced moon reflection on water!
        float2 mrp = float2((uv.x - moonCenter.x) * aspect, (waterY - (uv.y - waterY)) - moonCenter.y);
        float dMoonRefl = length(mrp) - moonR * 1.02f;
        float stripe = smoothstep(0.25f, 0.65f, sin((uv.y - waterY) * 290.0f - t * 4.5f));
        float moonReflMask = smoothstep(px * 2.5f, -px * 1.5f, dMoonRefl) * stripe * exp(-(uv.y - waterY) * 7.5f);
        col += mix(u.stop0.rgb, u.stop1.rgb, 0.35f) * moonReflMask * 0.58f;
    }

    // Distant atmospheric silhouette towers (depth layer)
    if (uv.y < waterY) {
        float bgIdx = floor(uv.x * 18.0f);
        float bgH = 0.09f + vizHash11(bgIdx * 11.7f + 2.3f) * 0.16f + sampleFFT(audioTex, (bgIdx + 0.5f) / 18.0f) * 0.035f;
        if (waterY - uv.y < bgH) {
            col = mix(col, mix(u.bgMid.rgb, u.stop2.rgb, 0.24f), 0.72f);
        }
    }

    // Foreground neon-outlined architectural skyscrapers (14 precision towers across width)
    const float kTowers = 14.0f;
    float yLocal = (uv.y < waterY) ? (waterY - uv.y) : (uv.y - waterY);
    bool isRefl = (uv.y >= waterY);

    float tx = uv.x * kTowers;
    float tIdx = floor(tx);
    float fX = fract(tx) - 0.5f;
    float tU = (tIdx + 0.5f) / kTowers;
    float bin = sampleFFT(audioTex, abs(tU - 0.5f) * 1.6f + 0.05f);
    float baseH = 0.075f + vizHash11(tIdx * 23.17f + 5.1f) * 0.155f;
    float towerH = baseH + bin * (0.115f + 0.04f * vizHash11(tIdx * 9.3f));
    float halfW = (0.38f + vizHash11(tIdx * 4.7f) * 0.08f) * (1.0f / kTowers) * aspect;
    float lx = fX * (1.0f / kTowers) * aspect;

    // Slight water shimmer distortion on reflection
    float reflWarp = isRefl ? (sin(yLocal * 160.0f - t * 5.0f) * px * 2.2f) : 0.0f;
    float2 qBox = float2(lx + reflWarp, yLocal - towerH * 0.5f);
    float dBox = vizSdRoundBox(qBox, float2(halfW, towerH * 0.5f), px * 1.0f);

    if (!isRefl) {
        // Dark crisp obsidian tower interior occluding moon & back towers
        float inside = smoothstep(px * 1.0f, -px * 0.5f, dBox);
        float3 glassShade = mix(u.bgBot.rgb * 0.85f, u.bgMid.rgb * 1.15f, clamp(yLocal / max(towerH, 0.01f), 0.0f, 1.0f));
        col = mix(col, glassShade, inside * 0.94f);

        // Procedural glowing cyan & magenta skyscraper windows
        if (dBox < -px * 4.5f) {
            float2 wGrid = float2((lx + halfW) / max(halfW * 2.0f, 0.01f) * 4.0f, yLocal * 65.0f);
            float2 wID = floor(wGrid);
            float2 wF = fract(wGrid);
            float wRnd = vizHash21(wID + float2(tIdx * 13.0f, 7.0f));
            float winOn = step(0.68f, wRnd);
            float winBox = step(0.28f, wF.x) * step(wF.x, 0.72f) * step(0.30f, wF.y) * step(wF.y, 0.70f);
            float3 winCol = (fract(wRnd * 19.3f) > 0.42f) ? u.stop3.rgb : u.stop0.rgb;
            float flicker = 0.75f + 0.25f * sin(t * 2.5f + wRnd * 30.0f);
            col += winCol * winOn * winBox * flicker * (0.95f + mid * 0.45f);
        }

        // Razor-crisp magenta-pink neon skyscraper outline (top + side edges)
        float dEdge = abs(dBox);
        float3 neonEdge = mix(u.stop0.rgb, u.stop1.rgb, clamp(yLocal / max(towerH, 0.01f), 0.0f, 1.0f));
        col += vizNeonFilament(dEdge, px * 1.25f, px * 7.5f, neonEdge, u.highlight.rgb, 1.05f + bin * 0.35f);

        // Glowing rooftop antenna mast + beacon orb on tall towers
        if (vizHash11(tIdx * 41.3f) > 0.48f) {
            float mastH = 0.022f + vizHash11(tIdx * 12.1f) * 0.018f;
            float dMast = vizSdSegment(float2(lx, yLocal), float2(0.0f, towerH), float2(0.0f, towerH + mastH));
            col += vizNeonFilament(dMast, px * 0.9f, px * 4.5f, u.stop0.rgb, u.highlight.rgb, 0.95f);
            float dBeacon = length(float2(lx, yLocal - (towerH + mastH)));
            col += vizNeonFilament(dBeacon, px * 2.4f, px * 8.0f, u.stop0.rgb, float3(1.0f), 1.25f + bass * 0.5f);
        }
    } else {
        // Shimmering water reflection of neon skyline + horizontal synthwave water lines
        float dEdgeR = abs(dBox);
        float reflFade = exp(-yLocal * 5.6f);
        float3 reflCol = mix(u.stop0.rgb, u.stop2.rgb, clamp(yLocal * 3.0f, 0.0f, 1.0f));
        col += reflCol * exp(-dEdgeR / (px * 2.6f)) * reflFade * 0.48f;

        // Horizontal cyan/violet water scanlines receding cleanly
        float lineDist = abs(fract(yLocal * 44.0f - t * 0.35f) - 0.5f);
        float waterLine = smoothstep(0.08f, 0.0f, lineDist) * reflFade;
        col += mix(u.stop3.rgb, u.stop1.rgb, clamp(yLocal * 3.2f, 0.0f, 1.0f)) * waterLine * 0.22f;
    }

    // Razor-sharp cyan neon waterline horizon
    float dWater = abs(uv.y - waterY);
    col += vizNeonFilament(dWater, px * 1.35f, px * 9.0f, u.stop3.rgb, u.highlight.rgb, 1.25f + bass * 0.35f);

    return col;
}

// ============================================================================
// PRESET 04: EQ CHẤT LỎNG (Liquid EQ — Fileso IMG_5551 Elevated!)
// 4 silky glowing liquid wave crests + submerged sapphire caustic body + refractive bubbles
// ============================================================================
static inline float vizLiquidWaveHeight(float x, float layerIdx, float t, float bass, texture1d<float> audioTex) {
    // Center-weighted mountain crest envelope matching Fileso IMG_5551!
    float bell = exp(-pow((x - 0.5f) / 0.36f, 2.0f));
    float spec = sampleFFT(audioTex, clamp(abs(x - 0.5f) * 1.65f + layerIdx * 0.06f, 0.02f, 0.96f));
    float w1 = sin(x * 16.0f + t * (1.8f + layerIdx * 0.35f) + layerIdx * 1.7f) * 0.022f;
    float w2 = sin(x * 31.0f - t * (2.6f + layerIdx * 0.25f) + layerIdx * 3.1f) * 0.011f;
    float w3 = cos(x * 52.0f + t * 3.4f - layerIdx * 2.2f) * 0.005f;
    float baseLine = 0.66f - layerIdx * 0.024f;
    float lift = (0.045f + spec * (0.175f - layerIdx * 0.016f) + bass * 0.03f) * (0.28f + 0.72f * bell);
    return baseLine - lift + (w1 + w2 + w3) * (0.55f + spec * 0.85f);
}

static inline float3 viz04_liquidEQ(float2 uv, float2 p, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float mid = u.audioEnergy.y;
    float px = 1.0f / max(u.viewportAndTime.y, 1.0f);
    float aspect = u.viewportAndTime.w;

    float3 col = vizBackdrop(u, uv);

    // Evaluate 4 layered translucent liquid wave curves (back-to-front: magenta -> violet -> cobalt -> electric cyan)
    float frontWaveY = 1.0f;
    for (int li = 3; li >= 0; --li) {
        float fl = float(li);
        float yC = vizLiquidWaveHeight(uv.x, fl, t, bass, audioTex);
        // Compute analytic derivative via tight finite difference for constant-thickness screen-space stroke!
        float eps = 0.0025f;
        float yR = vizLiquidWaveHeight(uv.x + eps, fl, t, bass, audioTex);
        float slope = (yR - yC) / eps;
        float distPerp = abs(uv.y - yC) / sqrt(1.0f + slope * slope);

        if (li == 0) frontWaveY = yC;

        float3 layerCol = vizPalette5(u, (3.0f - fl) / 3.5f);

        // Translucent submerged water fill below each wave crest
        if (uv.y > yC) {
            float depth = clamp((uv.y - yC) / 0.42f, 0.0f, 1.0f);
            float fillAlpha = (li == 0) ? 0.56f : (0.14f + (3.0f - fl) * 0.05f);
            float3 bodyTint = mix(layerCol * 0.68f, u.bgBot.rgb * 1.45f + u.stop1.rgb * 0.25f, depth);
            col = mix(col, bodyTint, fillAlpha * (1.0f - depth * 0.35f));
        }

        // Silky luminous glowing wave crest ribbon (razor-sharp front cyan crest!)
        float coreW = (li == 0) ? (px * 1.9f) : (px * 1.25f);
        float haloW = (li == 0) ? (px * 11.0f) : (px * 6.5f);
        float crestIntensity = (li == 0) ? (1.35f + bass * 0.35f) : (0.72f + (3.0f - fl) * 0.14f);
        col += vizNeonFilament(distPerp, coreW, haloW, layerCol, u.highlight.rgb, crestIntensity);

        // Sparkling pearl-white crest glint nodes on sharp peaks of front two waves
        if (li <= 1) {
            float yL = vizLiquidWaveHeight(uv.x - eps, fl, t, bass, audioTex);
            float curv = max(0.0f, (yL + yR - 2.0f * yC) * 420.0f);
            float peakSpark = smoothstep(0.45f, 1.8f, curv) * exp(-distPerp / (px * 4.5f));
            col += float3(1.0f, 0.99f, 1.0f) * peakSpark * 1.25f;
        }
    }

    // Animated underwater optical caustics inside the front submerged liquid volume
    if (uv.y > frontWaveY) {
        float subMask = smoothstep(frontWaveY, frontWaveY + 0.05f, uv.y);
        float2 q = float2(uv.x * aspect, uv.y) * 5.2f;
        float c1 = sin(q.x * 1.4f + t * 1.3f + cos(q.y * 1.5f - t * 0.9f));
        float c2 = cos(q.x * 2.1f - q.y * 1.7f + t * 0.8f);
        float caustic = pow(clamp(0.5f + 0.5f * c1 * c2, 0.0f, 1.0f), 4.0f);
        col += mix(u.stop3.rgb, u.highlight.rgb, 0.4f) * caustic * subMask * (0.20f + mid * 0.16f);

        // Crisp rising refractive glass bubbles with rim glow & miniature specular glint (Fileso IMG_5551!)
        for (int b = 0; b < 24; ++b) {
            float fb = float(b);
            float bx = 0.06f + vizHash11(fb * 19.7f + 0.4f) * 0.88f;
            float rise = fract(vizHash11(fb * 37.3f + 2.1f) - t * (0.045f + vizHash11(fb * 11.3f) * 0.045f));
            float by = mix(frontWaveY + 0.02f, 0.98f, rise);
            float bRad = mix(px * 3.0f, px * 7.8f, vizHash11(fb * 53.1f));
            float2 bp = float2((uv.x - bx) * aspect, uv.y - by);
            float bd = length(bp);
            float rim = exp(-abs(bd - bRad) / (px * 1.15f)) * 0.65f;
            float specDot = exp(-length(bp - float2(-bRad * 0.34f, -bRad * 0.34f)) / (px * 1.4f)) * 0.95f;
            float bAlpha = smoothstep(frontWaveY, frontWaveY + 0.06f, by) * (1.0f - smoothstep(0.92f, 1.0f, by));
            col += mix(u.stop3.rgb, float3(1.0f), 0.65f) * (rim + specDot) * bAlpha;
        }
    }

    return col;
}

// ============================================================================
// PRESET 05: VIÊN NANG NỔI (Floating Capsules — Fileso IMG_5552 Elevated!)
// 3D studio-lit specular floating capsules along flowing silk wave + reflective studio floor bar
// ============================================================================
static inline float3 viz05_floatingCapsules(float2 uv, float2 p, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float mid = u.audioEnergy.y;
    float px = 1.0f / max(u.viewportAndTime.y, 1.0f);
    float aspect = u.viewportAndTime.w;

    float3 col = vizBackdrop(u, uv);

    // Warm smoked studio gallery spotlight pool
    float studioPool = exp(-pow(length((uv - float2(0.5f, 0.49f)) * float2(1.15f, 1.45f)) / 0.45f, 2.0f));
    col += mix(u.glowA.rgb, u.glowB.rgb, smoothstep(0.15f, 0.85f, uv.x)) * studioPool * (0.16f + bass * 0.12f);

    // 28 studio-lit 3D floating capsules across [0.055..0.945]
    const float spanL = 0.055f;
    const float spanR = 0.945f;
    const float numCaps = 28.0f;
    float normX = (uv.x - spanL) / (spanR - spanL);

    // Flowing sine wave ribbon spine weaving across capsule centers
    float spineY = 0.495f + sin(normX * kTau * 0.85f - t * 1.6f) * (0.036f + mid * 0.014f);

    if (normX >= -0.02f && normX <= 1.02f) {
        float cellF = clamp(normX * numCaps, 0.0f, numCaps - 0.001f);
        float cIdx = floor(cellF);
        float cU = (cIdx + 0.5f) / numCaps;
        float cellX = fract(cellF) - 0.5f;

        float spec = sampleFFT(audioTex, cU * 0.85f);
        float cCenterY = 0.495f + sin(cU * kTau * 0.85f - t * 1.6f) * (0.036f + mid * 0.014f);
        float bell = 0.35f + 0.65f * exp(-pow((cU - 0.28f) / 0.42f, 2.0f));
        float halfH = max(0.012f, (0.018f + spec * 0.125f * (0.65f + 0.35f * bell)));

        float cellW = (spanR - spanL) / numCaps;
        float localX = cellX * cellW * aspect;
        float halfW = 0.31f * cellW * aspect;

        float2 q = float2(localX, uv.y - cCenterY);
        float dCap = vizSdRoundBox(q, float2(halfW, halfH), halfW * 0.98f);
        float3 capTint = vizPalette5(u, cU);

        // Creamy 3D cylindrical glass shading inside capsule
        float mask = smoothstep(px * 1.5f, -px * 0.6f, dCap);
        if (mask > 0.001f) {
            float nx = clamp(localX / max(halfW, 1e-4f), -1.0f, 1.0f);
            float ny = clamp((uv.y - cCenterY) / max(halfH, 1e-4f), -1.0f, 1.0f);
            float nz = sqrt(max(0.0f, 1.0f - nx * nx));
            // Vertical gradient: warm golden-white top -> rich jewel bottom
            float topLight = smoothstep(0.85f, -0.95f, ny);
            float cylSpec = pow(max(0.0f, dot(normalize(float3(nx, ny * 0.2f, nz)), normalize(float3(-0.35f, -0.35f, 0.86f)))), 6.0f);
            float rimFresnel = pow(1.0f - nz, 2.2f);
            float3 shade = mix(capTint * 0.68f, mix(capTint, u.highlight.rgb, 0.72f), topLight * 0.82f);
            shade += u.highlight.rgb * (cylSpec * 0.55f + rimFresnel * 0.30f);
            col += shade * mask * (1.05f + spec * 0.38f);
        }

        // Soft volumetric golden-mint aura behind each capsule
        float aura = exp(-max(dCap, 0.0f) / (px * 15.0f));
        col += capTint * aura * (0.28f + spec * 0.25f);
    }

    // Razor-crisp silk wave filament weaving seamlessly across capsule centers
    if (normX >= 0.0f && normX <= 1.0f) {
        float slope = cos(normX * kTau * 0.85f - t * 1.6f) * kTau * 0.85f * (0.036f + mid * 0.014f) / (spanR - spanL);
        float dSilk = abs(uv.y - spineY) / sqrt(1.0f + slope * slope);
        float3 silkCol = vizPalette5(u, normX);
        col += vizNeonFilament(dSilk, px * 1.15f, px * 7.0f, silkCol, float3(1.0f, 0.99f, 0.92f), 1.15f);
    }

    // Subtle reflective studio floor spectrum sheen bar at bottom (Fileso IMG_5552!)
    float floorY = 0.79f;
    float2 qFloor = float2((uv.x - 0.5f) * aspect, (uv.y - floorY) * 14.0f);
    float dFloor = vizSdRoundBox(qFloor, float2(0.45f * aspect, 0.055f), 0.05f);
    float floorMask = smoothstep(0.04f, -0.02f, dFloor);
    float3 floorCol = vizPalette5(u, clamp(normX, 0.0f, 1.0f));
    float floorMod = 0.45f + 0.55f * sampleFFT(audioTex, clamp(normX, 0.02f, 0.98f));
    col += floorCol * floorMask * floorMod * 0.28f;

    return col;
}

// ============================================================================
// PRESET 06: NHẬT THỰC HÀO QUANG (Solar Halo — Total Eclipse Plasma Corona!)
// Volumetric FBM solar corona streamers + diamond-ring Fresnel rim + dark obsidian moon
// ============================================================================
static inline float3 viz06_solarHalo(float2 uv, float2 p, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float beat = u.fxParams.x;
    float px = 1.0f / max(u.viewportAndTime.y, 1.0f);

    float3 col = vizBackdrop(u, uv);
    float2 c = p * float2(1.0f, 1.0f);
    float r = length(c);
    float ang = atan2(c.y, c.x);
    float angU = fract(ang / kTau + 0.5f);

    // Subtle background starfield
    col += u.highlight.rgb * vizStarLayer(p + 1.5f, 16.0f, t, 0.88f) * smoothstep(0.24f, 0.48f, r) * 0.55f;

    float moonR = 0.165f + bass * 0.012f;
    float spec = sampleFFT(audioTex, abs(angU * 2.0f - 1.0f) * 0.85f);

    // Volumetric polar FBM plasma corona radiating outward
    if (r > moonR * 0.92f) {
        float radial = max(0.0f, r - moonR);
        float2 polarP = float2(ang * 3.0f, r * 7.5f - t * 0.65f);
        float n1 = vizFBM(polarP + float2(t * 0.15f, 0.0f));
        float n2 = vizFBM(polarP * 2.1f - float2(t * 0.28f, t * 0.45f));
        float rays = 0.55f + 0.45f * sin(ang * 14.0f + n1 * 4.2f - t * 0.7f);
        float coronaReach = 0.16f + spec * 0.20f + bass * 0.08f + n1 * 0.11f;
        float corona = exp(-radial / max(coronaReach, 0.02f)) * (0.55f + 0.45f * rays) * (0.65f + 0.55f * n2);
        float3 coronaCol = vizPalette5(u, clamp(radial * 2.8f + n1 * 0.25f, 0.0f, 1.0f));
        col += coronaCol * corona * (1.25f + bass * 0.65f);

        // Audio-reactive delicate radial plasma filaments
        float filamentAngle = fract(ang / kTau * 64.0f) - 0.5f;
        float filDist = abs(filamentAngle) * r * kTau / 64.0f;
        float filLen = 0.04f + spec * 0.14f;
        float filMask = smoothstep(filLen, 0.0f, radial) * exp(-filDist / (px * 1.8f));
        col += mix(u.stop1.rgb, u.highlight.rgb, 0.5f) * filMask * (0.55f + spec * 0.75f);
    }

    // Razor-bright incandescent Fresnel eclipse rim + Baily's bead diamond flare
    float dRim = abs(r - moonR);
    float3 rimTint = mix(u.stop0.rgb, u.stop2.rgb, 0.35f + 0.35f * sin(ang * 2.0f + t));
    col += vizNeonFilament(dRim, px * 1.4f, px * 10.0f, rimTint, float3(1.0f, 0.98f, 0.90f), 1.35f + beat * 0.55f);

    // Diamond-ring optical flare orbiting top-right edge
    float beadAng = -0.68f + sin(t * 0.32f) * 0.28f;
    float2 beadPos = float2(cos(beadAng), sin(beadAng)) * moonR;
    float dBead = length(c - beadPos);
    float beadCore = exp(-dBead * dBead / (0.00055f + bass * 0.0004f));
    float anamorphicStreak = exp(-abs(c.y - beadPos.y) / (px * 3.5f)) * exp(-abs(c.x - beadPos.x) * 6.5f);
    col += float3(1.0f, 0.95f, 0.85f) * (beadCore * (1.45f + beat * 0.8f) + anamorphicStreak * (0.45f + bass * 0.45f));

    // Pitch-black obsidian occulting moon disc with faint ash-blue earthshine
    float moonMask = smoothstep(moonR + px * 1.6f, moonR - px * 1.6f, r);
    float3 earthshine = u.bgTop.rgb * 0.45f;
    col = mix(col, earthshine, moonMask * 0.97f);

    return col;
}

// ============================================================================
// PRESET 07: DAO ĐỘNG KÝ CRT (Laser Oscilloscope — True Phosphor Electron Beam!)
// Curved studio oscilloscope graticule + velocity-brightened dual phosphor beams
// ============================================================================
static inline float3 viz07_laserOscilloscope(float2 uv, float2 p, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float mid = u.audioEnergy.y;
    float px = 1.0f / max(u.viewportAndTime.y, 1.0f);

    // Subtle CRT glass barrel curvature
    float2 c = uv - 0.5f;
    float r2 = dot(c, c);
    float2 crtUV = c * (1.0f + r2 * 0.14f) + 0.5f;
    float3 col = vizBackdrop(u, crtUV);

    // Precision studio oscilloscope graticule grid + fine center-axis calibration ticks
    float2 gridPos = (crtUV - 0.5f) * float2(10.0f, 16.0f);
    float2 gLine = abs(fract(gridPos + 0.5f) - 0.5f);
    float gridMask = max(smoothstep(0.025f, 0.0f, gLine.x), smoothstep(0.025f, 0.0f, gLine.y));
    float centerCross = max(smoothstep(px * 1.6f, 0.0f, abs(crtUV.x - 0.5f)), smoothstep(px * 1.6f, 0.0f, abs(crtUV.y - 0.5f)));
    float tickX = smoothstep(px * 6.0f, 0.0f, abs(crtUV.y - 0.5f)) * smoothstep(0.04f, 0.0f, abs(fract(gridPos.x * 5.0f + 0.5f) - 0.5f));
    float tickY = smoothstep(px * 6.0f, 0.0f, abs(crtUV.x - 0.5f)) * smoothstep(0.04f, 0.0f, abs(fract(gridPos.y * 5.0f + 0.5f) - 0.5f));
    col += u.stop0.rgb * (gridMask * 0.065f + centerCross * 0.14f + max(tickX, tickY) * 0.16f);

    // Dual-channel electron beam with velocity-dependent phosphor brightness!
    float xN = clamp(crtUV.x, 0.005f, 0.995f);
    float eps = 0.004f;
    float amp = 0.175f + bass * 0.045f;

    // Channel A (Primary bright emerald-cyan phosphor beam)
    float wL0 = sampleWaveL(audioTex, xN) * amp;
    float wL1 = sampleWaveL(audioTex, xN + eps) * amp;
    float slopeL = (wL1 - wL0) / eps;
    float dL = abs((crtUV.y - 0.50f) - wL0) / sqrt(1.0f + slopeL * slopeL);
    float velBrightL = 1.0f / (0.65f + abs(slopeL) * 0.25f);
    float3 beamColL = mix(u.stop0.rgb, u.stop1.rgb, xN);
    col += vizNeonFilament(dL, px * 1.45f, px * 10.5f, beamColL, u.highlight.rgb, (1.15f + mid * 0.35f) * velBrightL);

    // Channel B (Secondary harmonic cyan-violet persistence trace)
    float wR0 = sampleWaveR(audioTex, xN) * amp * 0.72f;
    float wR1 = sampleWaveR(audioTex, xN + eps) * amp * 0.72f;
    float slopeR = (wR1 - wR0) / eps;
    float dR = abs((crtUV.y - 0.50f) - wR0) / sqrt(1.0f + slopeR * slopeR);
    float3 beamColR = mix(u.stop2.rgb, u.stop3.rgb, xN);
    col += vizNeonFilament(dR, px * 1.05f, px * 7.5f, beamColR, u.highlight.rgb, 0.58f);

    // Delicate phosphor CRT micro-scanlines & subtle tube corner vignette
    col *= 0.94f + 0.06f * sin(crtUV.y * u.viewportAndTime.y * 0.95f + t * 2.0f);
    float crtMask = smoothstep(0.0f, 0.02f, crtUV.x) * smoothstep(1.0f, 0.98f, crtUV.x)
                  * smoothstep(0.0f, 0.02f, crtUV.y) * smoothstep(1.0f, 0.98f, crtUV.y);
    col *= crtMask;

    return col;
}

// ============================================================================
// PRESET 08: ĐỒ THỊ LISSAJOUS (Lissajous Curve — Fileso IMG_5561 Elevated!)
// Continuous integrated parametric stereo plasma knot + ghost trail + incandescent crossing flares
// ============================================================================
static inline float2 vizLissajousPt(float s, float t, float bass, float mid, float treble, texture1d<float> audioTex) {
    float a = s * kTau;
    float wL = sampleWaveL(audioTex, s) * (0.048f + bass * 0.042f);
    float wR = sampleWaveR(audioTex, s) * (0.048f + mid * 0.042f);
    float r = 0.255f + bass * 0.045f;
    float x = sin(3.0f * a + t * 0.72f) * r * 0.88f
            + sin(5.0f * a - t * 0.45f) * (0.048f + treble * 0.035f)
            + wL * cos(a * 2.0f);
    float y = sin(4.0f * a + t * 0.58f + 0.95f) * r * 0.96f
            + cos(2.0f * a + t * 0.85f) * (0.052f + mid * 0.035f)
            + wR * sin(a * 2.0f);
    return float2(x, y);
}

static inline float3 viz08_lissajousCurve(float2 uv, float2 p, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float mid = u.audioEnergy.y;
    float treble = u.audioEnergy.z;
    float beat = u.fxParams.x;
    float px = 1.0f / max(u.viewportAndTime.y, 1.0f);

    float3 col = vizBackdrop(u, uv);

    // Velvety obsidian-plum central aura
    float aura = exp(-dot(p, p) * 7.5f);
    col += mix(u.glowA.rgb, u.glowB.rgb, 0.5f + 0.5f * sin(t * 0.4f)) * aura * (0.14f + bass * 0.12f);

    // Quick bounding radius early-exit outside knot envelope for peak 120fps thermal efficiency!
    if (length(p) < 0.48f) {
        const int kSegs = 80;
        float2 prevMain = vizLissajousPt(0.0f, t, bass, mid, treble, audioTex);
        float2 prevGhost = vizLissajousPt(0.0f, t - 0.16f, bass * 0.9f, mid * 0.9f, treble * 0.9f, audioTex) * 1.05f;
        float accumHeat = 0.0f;

        for (int i = 1; i <= kSegs; ++i) {
            float s = float(i) / float(kSegs);
            float2 curMain = vizLissajousPt(s, t, bass, mid, treble, audioTex);
            float2 curGhost = vizLissajousPt(s, t - 0.16f, bass * 0.9f, mid * 0.9f, treble * 0.9f, audioTex) * 1.05f;

            float dM = vizSdSegment(p, prevMain, curMain);
            float dG = vizSdSegment(p, prevGhost, curGhost);
            float3 segTint = vizPalette5(u, fract(s * 1.5f + t * 0.06f));

            // Razor-crisp variable-glow neon plasma thread (exact Fileso IMG_5561 delicacy!)
            float core = exp(-dM * dM / (px * px * 4.8f));
            float soft = exp(-dM / (px * 11.5f));
            accumHeat += core;
            col += segTint * (soft * 0.085f + core * 0.34f);

            // Delicate gossamer echo trail
            col += mix(segTint, u.stop3.rgb, 0.45f) * exp(-dG / (px * 3.2f)) * 0.042f;

            prevMain = curMain;
            prevGhost = curGhost;
        }

        // Overlapping knot intersections naturally ignite into pearl-white optical flare hotspots!
        float hotspot = smoothstep(0.65f, 2.2f, accumHeat);
        col += float3(1.0f, 0.97f, 1.0f) * hotspot * (0.95f + beat * 0.55f);

        // 3 traveling bright optical energy beads gliding along the Lissajous plasma knot
        for (int b = 0; b < 3; ++b) {
            float bs = fract(t * (0.14f + float(b) * 0.03f) + float(b) * 0.333f);
            float2 bp = vizLissajousPt(bs, t, bass, mid, treble, audioTex);
            float bd = length(p - bp);
            float3 bCol = vizPalette5(u, float(b) * 0.42f);
            col += bCol * exp(-bd / 0.048f) * 0.55f + float3(1.0f) * exp(-bd * bd / 0.00028f) * (1.35f + beat * 0.5f);
        }
    }

    return col;
}

// ============================================================================
// PRESET 09: XOẮN DNA (DNA Helix — Glossy 3D Translucent Double Helix!)
// Depth-sorted 3D helical strands + FFT base-pair rungs + specular phosphate orbs
// ============================================================================
static inline float3 viz09_dnaHelix(float2 uv, float2 p, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float px = 1.0f / max(u.viewportAndTime.y, 1.0f);

    float3 col = vizBackdrop(u, uv);
    // Gentle artistic diagonal presentation (~18 degrees)
    float2 q = vizRot(p, 0.28f);

    // Subtle biological ambient light spine
    col += mix(u.glowA.rgb, u.glowB.rgb, uv.y) * exp(-abs(q.x) * 5.5f) * (0.13f + bass * 0.09f);

    const int kPairs = 18;
    float2 prevA = float2(0.0f);
    float2 prevB = float2(0.0f);
    float prevZA = 0.0f;
    float prevZB = 0.0f;

    for (int i = 0; i < kPairs; ++i) {
        float fi = float(i) / float(kPairs - 1);
        float yPos = mix(-0.42f, 0.42f, fi);
        float bin = sampleFFT(audioTex, fi * 0.85f);
        float twist = fi * kTau * 1.85f - t * 1.25f;
        float helixR = 0.135f + bin * 0.048f + bass * 0.015f;

        float xA = cos(twist) * helixR;
        float zA = sin(twist); // [-1..1]
        float xB = -xA;
        float zB = -zA;

        float scaleA = 1.0f / (1.0f - zA * 0.22f);
        float scaleB = 1.0f / (1.0f - zB * 0.22f);
        float2 ptA = float2(xA * scaleA, yPos);
        float2 ptB = float2(xB * scaleB, yPos);

        // Luminous base-pair hydrogen bond rung connecting strand A <-> strand B
        float dRung = vizSdSegment(q, ptA, ptB);
        float rungU = clamp((q.x - ptA.x) / ((ptB.x - ptA.x) + sign(ptB.x - ptA.x + 1e-5f) * 1e-4f), 0.0f, 1.0f);
        float3 rungCol = mix(u.stop0.rgb, u.stop3.rgb, rungU);
        float rungDepth = 0.55f + 0.45f * max(zA, zB);
        col += vizNeonFilament(dRung, px * 1.1f, px * 5.8f, rungCol, u.highlight.rgb, (0.45f + bin * 0.55f) * rungDepth);

        // Helical backbone segments
        if (i > 0) {
            float depthA = smoothstep(-1.2f, 1.0f, (zA + prevZA) * 0.5f);
            float depthB = smoothstep(-1.2f, 1.0f, (zB + prevZB) * 0.5f);
            float dSegA = vizSdSegment(q, prevA, ptA);
            float dSegB = vizSdSegment(q, prevB, ptB);
            col += vizNeonFilament(dSegA, px * mix(1.0f, 2.3f, depthA), px * mix(5.0f, 10.5f, depthA), u.stop0.rgb, u.highlight.rgb, 0.42f + 0.75f * depthA);
            col += vizNeonFilament(dSegB, px * mix(1.0f, 2.3f, depthB), px * mix(5.0f, 10.5f, depthB), u.stop3.rgb, u.highlight.rgb, 0.42f + 0.75f * depthB);
        }

        // 3D glossy illuminated phosphate nucleotide spheres at both strand joints
        float rA = mix(0.0085f, 0.0175f, smoothstep(-1.0f, 1.0f, zA)) * (1.0f + bin * 0.28f);
        float rB = mix(0.0085f, 0.0175f, smoothstep(-1.0f, 1.0f, zB)) * (1.0f + bin * 0.28f);
        float2 dPA = q - ptA;
        float2 dPB = q - ptB;
        float lA = length(dPA);
        float lB = length(dPB);
        if (lA < rA * 2.5f) {
            float mA = smoothstep(rA + px, rA - px, lA);
            float specA = exp(-length(dPA - float2(-rA * 0.3f, -rA * 0.3f)) / max(rA * 0.35f, 1e-4f));
            col += (u.stop0.rgb * (0.75f + 0.4f * zA) + float3(1.0f) * specA * 0.85f) * mA;
            col += u.stop0.rgb * exp(-max(lA - rA, 0.0f) / (px * 8.0f)) * 0.38f;
        }
        if (lB < rB * 2.5f) {
            float mB = smoothstep(rB + px, rB - px, lB);
            float specB = exp(-length(dPB - float2(-rB * 0.3f, -rB * 0.3f)) / max(rB * 0.35f, 1e-4f));
            col += (u.stop3.rgb * (0.75f + 0.4f * zB) + float3(1.0f) * specB * 0.85f) * mB;
            col += u.stop3.rgb * exp(-max(lB - rB, 0.0f) / (px * 8.0f)) * 0.38f;
        }

        prevA = ptA; prevB = ptB; prevZA = zA; prevZB = zB;
    }

    return col;
}

// ============================================================================
// PRESET 10: CỰC QUANG BẮC CỰC (Aurora Ribbon — Volumetric Raymarched Curtains!)
// True volumetric vertical FBM light curtains + starlit fjord mountains + glassy reflection
// ============================================================================
static inline float3 vizAuroraCurtains(float2 uv, float t, float bass, float mid, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float3 accum = float3(0.0f);
    for (int layer = 0; layer < 4; ++layer) {
        float fl = float(layer);
        float speed = (0.14f + fl * 0.055f) * (1.0f + mid * 0.2f);
        float x = uv.x * (2.6f + fl * 0.8f) + t * speed * ((layer % 2 == 0) ? 1.0f : -0.8f);
        float spec = sampleFFT(audioTex, clamp(uv.x * 0.85f + fl * 0.04f, 0.02f, 0.96f));
        float waveY = 0.34f + fl * 0.06f
                    + sin(x * 1.45f + fl * 2.1f) * 0.055f
                    + cos(x * 2.8f - t * 0.42f) * 0.028f
                    - spec * 0.085f;

        // Vertical luminous shimmer striations (characteristic of real Aurora Borealis!)
        float rays = vizFBM(float2(x * 3.8f + sin(uv.y * 2.0f + t * 0.3f) * 0.4f, fl * 5.3f + t * 0.12f));
        float fineStreaks = 0.55f + 0.45f * sin(x * 24.0f + rays * 8.0f);

        // Sharp glowing bottom curtain rim fading smoothly upward into space
        float dy = waveY - uv.y;
        float bottomEdge = smoothstep(-0.025f, 0.015f, dy);
        float upFade = exp(-max(dy, 0.0f) / (0.16f + spec * 0.14f + bass * 0.05f));
        float curtain = bottomEdge * upFade * pow(clamp(rays * 1.35f, 0.0f, 1.0f), 1.6f) * fineStreaks;

        // Realistic altitude gradient: electric emerald base -> cyan -> luminous violet-magenta crown!
        float altT = clamp(max(dy, 0.0f) * 3.2f + fl * 0.14f, 0.0f, 1.0f);
        float3 curCol = vizPalette5(u, altT);
        accum += curCol * curtain * (0.72f + spec * 0.65f);
    }
    return accum;
}

static inline float3 viz10_auroraRibbon(float2 uv, float2 p, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float mid = u.audioEnergy.y;
    float aspect = u.viewportAndTime.w;
    float horizonY = 0.69f;

    float3 col = vizBackdrop(u, uv);

    // Alpine snow-capped fjord mountain silhouette
    float mX = uv.x * 5.2f;
    float mountain = horizonY - (0.045f + 0.055f * abs(sin(mX * 1.15f + 0.7f))
                               + 0.028f * vizValueNoise(float2(mX * 2.8f, 1.3f))
                               + 0.016f * sin(mX * 3.7f - 1.1f));

    if (uv.y < horizonY) {
        // Starlit Arctic night sky
        float stars = vizStarLayer(uv * float2(aspect, 1.0f), 16.0f, t, 0.83f)
                    + vizStarLayer(uv * float2(aspect, 1.0f) + 5.1f, 30.0f, t * 0.7f, 0.90f) * 0.6f;
        col += u.highlight.rgb * stars * (1.0f - smoothstep(0.45f, horizonY, uv.y));

        // Volumetric Aurora Borealis curtains
        col += vizAuroraCurtains(uv, t, bass, mid, u, audioTex);

        // Dark alpine ridge silhouette with subtle aurora rim bounce
        if (uv.y > mountain) {
            float rim = exp(-(uv.y - mountain) * 140.0f);
            col = mix(u.bgBot.rgb * 0.55f, u.stop0.rgb * 0.35f, rim * 0.45f);
        }
    } else {
        // Calm Arctic fjord water mirroring the volumetric aurora with gentle wind ripples!
        float yRefl = horizonY - (uv.y - horizonY) * 1.18f;
        float ripple = sin((uv.y - horizonY) * 140.0f - t * 2.8f + vizValueNoise(float2(uv.x * 16.0f, uv.y * 40.0f)) * 4.0f) * 0.014f;
        float2 reflUV = float2(clamp(uv.x + ripple, 0.0f, 1.0f), clamp(yRefl, 0.0f, horizonY));
        float3 aurRefl = vizAuroraCurtains(reflUV, t, bass, mid, u, audioTex);
        float fade = exp(-(uv.y - horizonY) * 3.8f);
        col += aurRefl * fade * 0.58f;
        // Subtle water surface glint line
        col += u.stop1.rgb * exp(-abs(uv.y - horizonY) * 180.0f) * 0.35f;
    }

    return col;
}

// ============================================================================
// PRESET 11: MƯA RƠI MẶT NƯỚC (Pulse Rings — Realistic Moonlit Rain Ripples!)
// Physically foreshortened multi-crest water ripples + falling rain streaks + mist sheen
// ============================================================================
static inline float3 viz11_pulseRings(float2 uv, float2 p, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float mid = u.audioEnergy.y;
    float px = 1.0f / max(u.viewportAndTime.y, 1.0f);
    float aspect = u.viewportAndTime.w;

    float3 col = vizBackdrop(u, uv);
    float waterHorizon = 0.44f;

    // Moonlit misty night sky reflection band near horizon
    float mist = exp(-pow((uv.y - waterHorizon) / 0.14f, 2.0f));
    col += mix(u.glowA.rgb, u.glowB.rgb, 0.5f) * mist * (0.20f + bass * 0.12f);

    // 10 concentric capillary raindrop ripple rings across foreshortened water plane
    if (uv.y > waterHorizon - 0.04f) {
        float waterMask = smoothstep(waterHorizon - 0.02f, waterHorizon + 0.06f, uv.y);
        for (int i = 0; i < 10; ++i) {
            float fi = float(i);
            float cycleLen = 2.1f + vizHash11(fi * 13.7f) * 1.4f;
            float phase = fract((t * (0.85f + bass * 0.15f) + vizHash11(fi * 29.3f) * 5.0f) / cycleLen);
            float seed = floor((t * (0.85f + bass * 0.15f) + vizHash11(fi * 29.3f) * 5.0f) / cycleLen);
            float rx = 0.14f + vizHash11(fi * 17.1f + seed * 3.7f) * 0.72f;
            float ry = mix(waterHorizon + 0.06f, 0.88f, vizHash11(fi * 43.9f + seed * 7.1f));
            float depthScale = mix(0.45f, 1.15f, (ry - waterHorizon) / (0.90f - waterHorizon));

            float bin = sampleFFT(audioTex, fract(fi * 0.13f));
            float maxR = (0.14f + bin * 0.08f) * depthScale;
            float curR = phase * maxR;
            // Perspective ellipse foreshortening (flat circles viewed at angle)
            float2 dp = float2((uv.x - rx) * aspect, (uv.y - ry) * 3.25f);
            float dist = length(dp);

            // Multi-crest realistic capillary ripple wave (primary + 2 trailing harmonics!)
            float fade = (1.0f - phase) * smoothstep(0.0f, 0.08f, phase);
            float3 rCol = vizPalette5(u, fract(fi * 0.19f + phase * 0.25f));
            float d0 = abs(dist - curR);
            float d1 = abs(dist - max(0.0f, curR - 0.018f * depthScale));
            float d2 = abs(dist - max(0.0f, curR - 0.034f * depthScale));
            float rWave = exp(-d0 / (px * 3.8f)) * 1.15f
                        + exp(-d1 / (px * 4.5f)) * 0.58f * smoothstep(0.12f, 0.35f, phase)
                        + exp(-d2 / (px * 5.5f)) * 0.28f * smoothstep(0.24f, 0.50f, phase);

            // Specular highlight stronger on front/back rim facing moon
            float specBoost = 0.72f + 0.52f * abs(dp.y / max(dist, 1e-4f));
            col += mix(rCol, u.highlight.rgb, 0.45f * exp(-d0 / (px * 1.8f))) * rWave * fade * specBoost * waterMask * (0.78f + bin * 0.45f);

            // Tiny impact splash pearl right when drop hits water (phase < 0.12)
            if (phase < 0.14f) {
                float sp = sin(phase / 0.14f * kPi);
                float dSplash = length(float2((uv.x - rx) * aspect, (uv.y - (ry - sp * 0.016f * depthScale))));
                col += float3(1.0f) * exp(-dSplash / (px * 3.5f)) * sp * 1.2f * waterMask;
            }
        }
    }

    // Crisp gossamer falling rain streaks drifting diagonally across sky & water
    for (int r = 0; r < 18; ++r) {
        float fr = float(r);
        float speed = 1.55f + vizHash11(fr * 11.3f) * 1.15f;
        float dropP = fract(t * speed * 0.55f + vizHash11(fr * 27.9f));
        float startX = 0.08f + vizHash11(fr * 7.3f + floor(t * speed * 0.55f + vizHash11(fr * 27.9f)) * 1.9f) * 0.88f;
        float yHead = mix(-0.08f, 0.84f, dropP);
        float len = 0.032f + mid * 0.015f;
        float2 head = float2(startX * aspect, yHead);
        float2 tail = head + float2(len * 0.16f, -len);
        float dRain = vizSdSegment(float2(uv.x * aspect, uv.y), tail, head);
        float rainAlpha = smoothstep(0.0f, 0.15f, dropP) * (1.0f - smoothstep(0.82f, 1.0f, dropP));
        col += mix(u.stop0.rgb, u.highlight.rgb, 0.65f) * exp(-dRain / (px * 1.25f)) * 0.42f * rainAlpha;
    }

    return col;
}

// ============================================================================
// PRESET 12: TINH VÂN HẠT SÁNG (Nebula Particles — Domain-Warped Cosmic Nebula!)
// Volumetric domain-warped FBM gas clouds + multi-layer warp starfield + diffraction flares
// ============================================================================
static inline float3 viz12_nebulaParticles(float2 uv, float2 p, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float mid = u.audioEnergy.y;
    float beat = u.fxParams.x;

    float3 col = vizBackdrop(u, uv);
    float r = length(p);

    // Multi-octave domain-warped cosmic nebula gas clouds
    float2 q = vizRot(p, t * 0.055f) * 2.6f;
    float2 warp = float2(
        vizFBM(q + float2(t * 0.08f, -t * 0.06f)),
        vizFBM(q + float2(-t * 0.07f + 4.1f, t * 0.09f + 2.3f))
    );
    float neb1 = vizFBM(q + warp * 1.65f);
    float neb2 = vizFBM(q * 1.9f - warp * 1.35f + float2(3.1f, 1.7f));
    float radialEnv = exp(-r * r * 2.2f);
    float spec = sampleFFT(audioTex, clamp(r * 1.25f, 0.02f, 0.96f));

    float3 cloudA = vizPalette5(u, clamp(neb1 * 0.9f + 0.1f, 0.0f, 1.0f));
    float3 cloudB = vizPalette5(u, clamp(neb2 * 0.85f + 0.25f, 0.0f, 1.0f));
    col += cloudA * pow(max(neb1, 0.001f), 2.2f) * radialEnv * (0.95f + bass * 0.65f);
    col += cloudB * pow(max(neb2, 0.001f), 2.8f) * radialEnv * (0.72f + mid * 0.55f + spec * 0.45f);

    // Central luminous supernova heart
    float core = exp(-r * r * (22.0f - bass * 6.5f));
    col += mix(u.glowA.rgb, u.highlight.rgb, 0.65f) * core * (0.85f + beat * 0.55f);

    // 3 parallax layers of crisp hyperspace stars streaming outward with diffraction spikes
    for (int layer = 0; layer < 3; ++layer) {
        float fl = float(layer);
        float z = fract(t * (0.14f + fl * 0.04f) + fl * 0.333f);
        float scale = mix(18.0f, 3.2f, z);
        float fade = smoothstep(0.0f, 0.22f, z) * (1.0f - smoothstep(0.80f, 1.0f, z));
        float2 sp = p * scale + float2(fl * 7.3f, fl * 11.9f);
        float2 id = floor(sp);
        float2 f = fract(sp) - 0.5f;
        float2 rnd = vizHash22(id + fl * 19.0f);
        if (rnd.x > 0.62f) {
            float2 off = (rnd - 0.5f) * 0.65f;
            float2 dVec = f - off;
            float d = length(dVec);
            float sz = mix(0.03f, 0.09f, fract(rnd.y * 13.7f)) * (1.0f + bass * 0.35f);
            float star = exp(-d / sz) + exp(-abs(dVec.x) / (sz * 0.16f)) * exp(-abs(dVec.y) / (sz * 2.2f)) * 0.55f
                                     + exp(-abs(dVec.y) / (sz * 0.16f)) * exp(-abs(dVec.x) / (sz * 2.2f)) * 0.55f;
            float3 sCol = mix(vizPalette5(u, fract(rnd.y * 7.1f)), float3(1.0f), 0.55f);
            col += sCol * star * fade * 0.85f;
        }
    }

    return col;
}

// ============================================================================
// PRESET 13: DÀN RACK HI-FI LED (Matrix LED — Studio Anodized Spectrum Rack!)
// Precision 16×22 beveled backlit glass LED analyzer + peak-hold diodes + brushed bezel
// ============================================================================
static inline float3 viz13_matrixLED(float2 uv, float2 p, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float bass = u.audioEnergy.x;
    float px = 1.0f / max(u.viewportAndTime.y, 1.0f);

    // Dark anodized brushed studio aluminum chassis
    float brush = vizValueNoise(float2(uv.x * 12.0f, uv.y * 420.0f)) * 0.018f;
    float3 col = vizBackdrop(u, uv) + brush;

    // Centered studio glass display window
    float2 winMin = float2(0.06f, 0.27f);
    float2 winMax = float2(0.94f, 0.74f);
    float2 winCenter = (winMin + winMax) * 0.5f;
    float2 winHalf = (winMax - winMin) * 0.5f;
    float dWin = vizSdRoundBox((uv - winCenter) * float2(u.viewportAndTime.w, 1.0f),
                               float2(winHalf.x * u.viewportAndTime.w, winHalf.y), 0.022f);

    // Metallic beveled glass bezel frame
    float bezel = exp(-abs(dWin) / (px * 2.2f));
    col += float3(0.28f, 0.32f, 0.38f) * bezel * 0.45f;

    if (dWin < 0.0f) {
        // Recessed deep smoked acrylic panel
        col = float3(0.016f, 0.020f, 0.028f);
        float2 gUV = (uv - winMin) / (winMax - winMin);
        const float cols = 16.0f;
        const float rows = 22.0f;
        float2 cellCoord = float2(gUV.x * cols, (1.0f - gUV.y) * rows);
        float2 id = floor(cellCoord);
        float2 f = fract(cellCoord) - 0.5f;

        float colU = (id.x + 0.5f) / cols;
        float rowU = (id.y + 0.5f) / rows;
        float spec = sampleFFT(audioTex, colU * 0.88f);
        float pk = max(samplePeak(audioTex, colU * 0.88f), spec);

        float litLevel = spec * rows * 0.96f;
        float peakRow = floor(clamp(pk * rows * 0.96f, 0.0f, rows - 1.0f));
        bool isLit = (id.y < litLevel);
        bool isPeak = (abs(id.y - peakRow) < 0.5f) && (pk > 0.04f);

        // Beveled micro-LED lens capsule SDF
        float dCell = vizSdRoundBox(f, float2(0.36f, 0.30f), 0.10f);
        float cellMask = smoothstep(0.06f, -0.04f, dCell);

        // Classic audiophile Hi-Fi LED gradient: emerald -> lime -> warm amber -> hot crimson peak!
        float3 ledCol = vizPalette5(u, clamp(rowU * 1.05f, 0.0f, 1.0f));
        // Subtle 3D lens specular dome inside each LED
        float lensDome = 0.72f + 0.48f * exp(-dot(f + float2(0.0f, 0.08f), f + float2(0.0f, 0.08f)) * 12.0f);

        if (isLit) {
            float topSoft = clamp(litLevel - id.y, 0.25f, 1.0f);
            col += ledCol * lensDome * cellMask * (1.12f + bass * 0.20f) * topSoft;
            col += ledCol * exp(-max(dCell, 0.0f) * 8.5f) * 0.26f * topSoft;
        } else if (isPeak) {
            col += mix(ledCol, float3(1.0f), 0.45f) * lensDome * cellMask * 1.35f;
            col += ledCol * exp(-max(dCell, 0.0f) * 7.5f) * 0.35f;
        } else {
            // Subtle unlit smoked glass diode recess
            col += float3(0.045f, 0.055f, 0.068f) * cellMask;
        }

        // Diagonal glossy glass cover sheen over LED display
        float glassSheen = smoothstep(0.55f, 0.0f, gUV.x * 0.6f + gUV.y) * 0.045f;
        col += float3(0.7f, 0.85f, 1.0f) * glassSheen;
    }

    return col;
}

// ============================================================================
// PRESET 14: ĐĨA THAN TURNTABLE (Vinyl Spectrum — Realistic Audiophile Deck!)
// Anisotropic micro-groove vinyl specular reflections + spinning label + spectrum ring + S-tonearm
// ============================================================================
static inline float3 viz14_vinylSpectrum(float2 uv, float2 p, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float isPlaying = u.fxParams.w;
    float px = 1.0f / max(u.viewportAndTime.y, 1.0f);

    float3 col = vizBackdrop(u, uv);
    float2 center = float2(-0.02f, 0.01f);
    float2 q = p - center;
    float r = length(q);
    float ang = atan2(q.y, q.x);
    float spin = t * (isPlaying > 0.5f ? 1.55f : 0.15f);

    float discR = 0.245f;
    float labelR = 0.088f;

    // Outer optical spectrum halo orbiting the vinyl platter
    float angU = fract((ang + kPi) / kTau);
    float spec = sampleFFT(audioTex, abs(angU * 2.0f - 1.0f) * 0.85f);
    if (r > discR + 0.008f) {
        float barLen = 0.012f + spec * 0.105f;
        float radialD = r - (discR + 0.014f);
        float sector = fract(angU * 64.0f) - 0.5f;
        float barMask = smoothstep(0.32f, 0.18f, abs(sector))
                      * smoothstep(-px * 2.0f, px * 2.0f, radialD)
                      * smoothstep(barLen + px * 2.0f, barLen - px * 2.0f, radialD);
        float3 sCol = vizPalette5(u, abs(angU * 2.0f - 1.0f));
        col += mix(sCol, u.highlight.rgb, 0.35f * (radialD / max(barLen, 0.01f))) * barMask * (1.05f + spec * 0.55f);
        col += sCol * exp(-abs(radialD - barLen * 0.5f) * 28.0f) * smoothstep(0.45f, 0.0f, abs(sector)) * 0.18f * (0.4f + spec);
    }

    // Soft platter drop shadow + champagne rim ring
    float shadow = exp(-max(r - discR, 0.0f) * 24.0f) * 0.45f;
    col *= (1.0f - shadow);
    col += mix(u.stop0.rgb, float3(0.85f, 0.78f, 0.65f), 0.5f) * exp(-abs(r - discR) / (px * 2.2f)) * 0.75f;

    // Realistic vinyl record surface with anisotropic micro-grooves & twin diagonal specular sheen!
    if (r < discR) {
        float discMask = smoothstep(discR, discR - px * 2.0f, r);
        // Micro-groove concentric modulation
        float grooves = 0.5f + 0.5f * sin(r * 780.0f + sin(ang * 2.0f + spin) * 0.6f);
        float fineGroove = 0.5f + 0.5f * sin(r * 1950.0f);
        // Anisotropic twin-lobe light reflection (the hallmark of real vinyl!)
        float sheenAng = sin(2.0f * (ang - 0.65f));
        float anisoSpec = pow(max(0.0f, sheenAng), 5.0f) * 0.36f + pow(max(0.0f, -sheenAng), 10.0f) * 0.14f;
        float trackBands = 0.82f + 0.18f * smoothstep(0.02f, 0.0f, abs(fract(r * 26.0f) - 0.5f));
        float3 vinylCol = float3(0.032f, 0.030f, 0.035f) * (0.78f + 0.22f * grooves)
                        + mix(u.stop0.rgb, float3(0.95f, 0.92f, 0.88f), 0.65f) * anisoSpec * (0.55f + 0.45f * fineGroove) * trackBands;
        col = mix(col, vinylCol, discMask);

        // Spinning warm artistic center vinyl record label
        if (r < labelR) {
            float lMask = smoothstep(labelR, labelR - px * 1.5f, r);
            float lAng = ang - spin;
            float3 lCol = mix(u.stop0.rgb, u.stop2.rgb, 0.5f + 0.5f * sin(lAng + r * 14.0f));
            float lRing = smoothstep(px * 1.8f, 0.0f, abs(r - labelR * 0.62f));
            lCol = lCol * (0.75f + 0.25f * sin(lAng * 2.0f)) + u.highlight.rgb * lRing * 0.55f;
            col = mix(col, lCol, lMask);
        }
        // Brushed chrome center spindle pin
        float spindle = smoothstep(0.011f, 0.008f, r);
        col = mix(col, float3(0.88f, 0.86f, 0.82f) * (0.6f + 0.4f * (q.x - q.y) * 55.0f), spindle);
    }

    // Sleek metallic audiophile S-shaped tonearm on right side
    float2 pivot = center + float2(discR * 1.06f, -discR * 0.78f);
    float2 elbow = center + float2(discR * 0.96f, 0.04f);
    float2 stylus = center + float2(discR * 0.66f, discR * 0.34f + sin(t * 2.0f) * 0.002f);
    float dArm1 = vizSdSegment(p, pivot, elbow);
    float dArm2 = vizSdSegment(p, elbow, stylus);
    float dArm = min(dArm1, dArm2);
    float armBody = smoothstep(px * 4.5f, px * 1.8f, dArm);
    float armHighlight = smoothstep(px * 1.8f, 0.0f, dArm);
    col = mix(col, float3(0.55f, 0.54f, 0.52f) + float3(0.45f) * armHighlight, armBody);
    // Pivot gimbal ring & glowing amber stylus head
    float dPivot = length(p - pivot);
    col = mix(col, float3(0.42f, 0.40f, 0.38f), smoothstep(0.032f, 0.028f, dPivot));
    col += u.stop0.rgb * exp(-abs(dPivot - 0.028f) / (px * 1.6f)) * 0.6f;
    float dStylus = length(p - stylus);
    col += vizNeonFilament(dStylus, px * 2.5f, px * 9.0f, u.stop0.rgb, float3(1.0f), 1.15f + bass * 0.45f);

    return col;
}

// ============================================================================
// PRESET 15: ĐÊM SA MẠC SAHARA (Dune Waves — Starlit Desert & Rim-Lit Dunes!)
// Layered wind-sculpted desert ridges + glowing crescent moon + acoustic golden wind silk
// ============================================================================
static inline float3 viz15_duneWaves(float2 uv, float2 p, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float mid = u.audioEnergy.y;
    float px = 1.0f / max(u.viewportAndTime.y, 1.0f);
    float aspect = u.viewportAndTime.w;

    float3 col = vizBackdrop(u, uv);

    // Desert twilight atmospheric horizon glow
    float dusk = exp(-pow((uv.y - 0.56f) / 0.24f, 2.0f));
    col += mix(u.stop2.rgb, u.stop1.rgb, 0.5f) * dusk * (0.28f + bass * 0.14f);

    // Crisp desert starfield
    float stars = vizStarLayer(uv * float2(aspect, 1.0f), 15.0f, t, 0.83f)
                + vizStarLayer(uv * float2(aspect, 1.0f) + 2.9f, 28.0f, t * 0.8f, 0.89f) * 0.6f;
    col += u.highlight.rgb * stars * (1.0f - smoothstep(0.18f, 0.56f, uv.y));

    // Luminous sculpted Crescent Moon (exact dual-circle SDF subtraction!)
    float2 moonC = float2(0.72f, 0.24f);
    float2 mp = float2((uv.x - moonC.x) * aspect, uv.y - moonC.y);
    float dOuter = length(mp) - 0.068f;
    float dCut = length(mp - float2(-0.026f, -0.012f)) - 0.060f;
    float dCrescent = max(dOuter, -dCut);
    float crescentMask = smoothstep(px * 1.5f, -px * 1.2f, dCrescent);
    col += mix(u.stop0.rgb, float3(1.0f, 0.98f, 0.90f), 0.72f) * crescentMask * 1.45f;
    col += u.stop1.rgb * exp(-length(mp) * 9.0f) * (0.36f + bass * 0.16f);

    // Shimmering desert gold wind-sand harmonic ribbon drifting above dunes
    float wY = 0.48f + sin(uv.x * 7.5f - t * 0.95f) * 0.032f + sampleWaveL(audioTex, uv.x) * 0.028f;
    float dWind = abs(uv.y - wY);
    col += vizNeonFilament(dWind, px * 1.0f, px * 9.0f, u.stop0.rgb, u.highlight.rgb, 0.68f + mid * 0.35f);

    // 4 layered perspective Sahara sand dunes with glowing moonlight rim-lit crests!
    for (int d = 0; d < 4; ++d) {
        float fd = float(d);
        float baseY = 0.54f + fd * 0.088f;
        float freq = 2.6f + fd * 0.95f;
        float phase = t * (0.14f + fd * 0.045f) * ((d % 2 == 0) ? 1.0f : -0.7f);
        float spec = sampleFFT(audioTex, clamp(uv.x * 0.75f + fd * 0.06f, 0.02f, 0.96f));
        float ridge = baseY
                    - sin(uv.x * freq + phase + fd * 1.7f) * (0.045f - fd * 0.005f)
                    - cos(uv.x * freq * 1.85f - phase * 0.6f) * 0.018f
                    - spec * (0.042f - fd * 0.005f);

        float distRidge = uv.y - ridge;
        float3 duneFill = mix(u.stop3.rgb * (0.42f - fd * 0.07f), u.bgBot.rgb * 0.85f, clamp(distRidge * 4.5f, 0.0f, 1.0f));
        float fillMask = smoothstep(-px * 1.5f, px * 1.5f, distRidge);
        col = mix(col, duneFill, fillMask * 0.96f);

        // Glowing golden-amber crest rim light tracing the wind-carved dune edge!
        float3 rimCol = vizPalette5(u, fd / 3.5f);
        col += vizNeonFilament(abs(distRidge), px * 1.25f, px * (8.5f - fd * 1.2f), rimCol, u.highlight.rgb, (0.95f - fd * 0.14f) + spec * 0.45f);
    }

    return col;
}

// ============================================================================
// PRESET 16: LĂNG KÍNH CẦU VỒNG (Crystal Shards — Optical Glass Prism & Rainbow!)
// Faceted optical crystal prism + white incident laser + continuous 7-band Newton dispersion fan
// ============================================================================
static inline float3 viz16_crystalShards(float2 uv, float2 p, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float beat = u.fxParams.x;
    float px = 1.0f / max(u.viewportAndTime.y, 1.0f);

    float3 col = vizBackdrop(u, uv);
    float2 prismC = float2(-0.02f, 0.01f);
    float prismR = 0.165f + bass * 0.008f;

    // 1. Crisp coherent white incident light beam striking left face of prism
    float2 beamStart = float2(-0.65f, 0.095f);
    float2 beamHit = prismC + float2(-prismR * 0.46f, 0.015f);
    float dInBeam = vizSdSegment(p, beamStart, beamHit);
    col += vizNeonFilament(dInBeam, px * 2.1f, px * 13.0f, float3(0.88f, 0.95f, 1.0f), float3(1.0f), 1.35f + bass * 0.35f);

    // 2. Continuous 7-band Newton spectral dispersion rainbow fan exiting right face!
    float2 exitCenter = prismC + float2(prismR * 0.44f, 0.018f);
    if (p.x > exitCenter.x - 0.06f) {
        float2 dE = p - exitCenter;
        float distOut = max(dE.x, 0.0f);
        float fanAng = atan2(dE.y, max(dE.x, 0.001f));
        // Fan spans angles [-0.36 .. +0.44] radians
        float fanMin = -0.34f - bass * 0.04f;
        float fanMax =  0.42f + bass * 0.04f;
        float fanT = (fanAng - fanMin) / max(fanMax - fanMin, 0.01f);
        if (fanT >= -0.08f && fanT <= 1.08f) {
            float cT = clamp(fanT, 0.0f, 1.0f);
            float spec = sampleFFT(audioTex, cT * 0.88f);
            // Smooth Newton spectral rainbow color (Crimson -> Orange -> Gold -> Emerald -> Cyan -> Cobalt -> Violet)
            float3 rainbow = 0.55f + 0.45f * cos(kTau * (cT * 0.82f + float3(0.0f, 0.33f, 0.67f)));
            float beamEdge = smoothstep(-0.06f, 0.04f, fanT) * (1.0f - smoothstep(0.96f, 1.06f, fanT));
            float ripple = 0.72f + 0.28f * sin(cT * 7.0f * kTau + sin(t * 2.5f + distOut * 12.0f) * 0.6f);
            float distFade = exp(-distOut * 0.65f) * smoothstep(-0.02f, 0.04f, dE.x);
            col += rainbow * beamEdge * ripple * distFade * (0.72f + spec * 0.95f + beat * 0.25f);
        }
    }

    // 3. Internal refracted luminous caustic wedge inside the glass prism
    float2 tp = p - prismC;
    float dTri = vizSdEquilateralTriangle(float2(tp.x, -tp.y), prismR);
    if (dTri < 0.0f) {
        // Internal white-to-spectral caustic gradient bridging entry -> exit face
        float dInternal = vizSdSegment(p, beamHit, exitCenter);
        float spread = clamp((p.x - beamHit.x) / max(exitCenter.x - beamHit.x, 0.01f), 0.0f, 1.0f);
        float innerBeam = exp(-dInternal / (0.012f + spread * 0.042f));
        float3 glassTint = mix(float3(0.10f, 0.16f, 0.26f), float3(0.24f, 0.32f, 0.46f), smoothstep(0.15f, -0.15f, tp.y));
        float3 caust = mix(float3(1.0f), vizPalette5(u, clamp((tp.y + 0.08f) * 6.0f, 0.0f, 1.0f)), spread * 0.75f);
        col = mix(col, glassTint, 0.62f) + caust * innerBeam * (0.95f + bass * 0.45f);
        // Internal faceted bevel highlight
        float facet = smoothstep(0.008f, 0.0f, abs(tp.x - tp.y * 0.35f)) * 0.16f;
        col += float3(0.85f, 0.96f, 1.0f) * facet;
    }

    // 4. Razor-crisp optical crystal prism Fresnel outline + specular vertex glints
    float dEdge = abs(dTri);
    col += vizNeonFilament(dEdge, px * 1.45f, px * 9.0f, float3(0.75f, 0.92f, 1.0f), float3(1.0f), 1.25f + beat * 0.35f);

    // Floating micro-crystal glints orbiting softly
    for (int i = 0; i < 10; ++i) {
        float fi = float(i);
        float a = fi * 0.628f + t * 0.22f * ((i % 2 == 0) ? 1.0f : -1.0f);
        float rr = 0.25f + vizHash11(fi * 17.3f) * 0.18f;
        float2 sp = prismC + float2(cos(a) * rr, sin(a) * rr * 1.15f);
        float ds = length(p - sp);
        float3 sc = vizPalette5(u, fi / 10.0f);
        col += mix(sc, float3(1.0f), 0.5f) * exp(-ds / (px * 4.5f)) * (0.45f + 0.45f * sin(t * 3.0f + fi * 4.0f));
    }

    return col;
}

// ============================================================================
// PRESET 17: PHÁO HOA BẦU TRỜI ĐÊM (Bass Fireworks — GPU Pyrotechnic Night Bay!)
// Staggered ascending rockets + parabolic chrysanthemum spark bursts + bay water reflections
// ============================================================================
static inline float3 vizFireworkSky(float2 uv, float t, float bass, float aspect, float px, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float3 accum = float3(0.0f);
    for (int s = 0; s < 6; ++s) {
        float fs = float(s);
        float period = 2.15f + vizHash11(fs * 11.7f) * 0.95f;
        float rawT = t * (0.88f + bass * 0.12f) + fs * 0.47f;
        float cycle = floor(rawT / period);
        float phase = fract(rawT / period);

        float bx = 0.16f + vizHash11(fs * 19.3f + cycle * 7.1f) * 0.68f;
        float by = 0.17f + vizHash11(fs * 31.1f + cycle * 13.3f) * 0.34f;
        float3 shellCol = vizPalette5(u, fract(vizHash11(fs * 5.7f + cycle * 11.9f)));
        float bin = sampleFFT(audioTex, fract(fs * 0.17f));

        // Phase 0..0.24: Luminous ascending rocket comet from bay horizon up to burst point
        if (phase < 0.24f) {
            float uAsc = phase / 0.24f;
            float ease = 1.0f - pow(1.0f - uAsc, 2.2f);
            float ry = mix(0.76f, by, ease);
            float2 head = float2(bx * aspect, ry);
            float2 tail = float2(bx * aspect, min(0.76f, ry + 0.055f));
            float dRocket = vizSdSegment(float2(uv.x * aspect, uv.y), head, tail);
            accum += vizNeonFilament(dRocket, px * 1.4f, px * 8.0f, float3(1.0f, 0.85f, 0.50f), float3(1.0f), 1.15f * (1.0f - uAsc * 0.25f));
        } else {
            // Phase 0.24..1.0: Parabolic gravity-arcing chrysanthemum star burst!
            float bt = (phase - 0.24f) / 0.76f;
            float fade = pow(max(1.0f - bt, 0.0f), 1.55f);
            float2 center = float2(bx * aspect, by);
            float2 qp = float2(uv.x * aspect, uv.y) - center;

            // Initial hot flash burst right on detonation
            if (bt < 0.22f) {
                float fl = 1.0f - bt / 0.22f;
                accum += mix(shellCol, float3(1.0f, 0.96f, 0.85f), 0.7f) * exp(-length(qp) / (0.045f + bt * 0.18f)) * fl * 1.45f;
            }

            // Fast bounding-box check around burst radius
            if (length(qp) < 0.34f) {
                const int kSparks = 28;
                float burstR = (0.145f + bin * 0.065f) * (1.0f - exp(-bt * 4.2f));
                float grav = bt * bt * 0.095f;
                for (int k = 0; k < kSparks; ++k) {
                    float fk = float(k);
                    float ang = (fk / float(kSparks)) * kTau + vizHash11(fk * 13.1f + fs) * 0.18f;
                    float spd = 0.65f + vizHash11(fk * 29.7f + cycle) * 0.45f;
                    float2 dir = float2(cos(ang), sin(ang));
                    float2 sparkPos = dir * (burstR * spd) + float2(0.0f, grav);
                    float2 trailPos = dir * (burstR * spd * 0.72f) + float2(0.0f, grav * 0.65f);
                    float dTrail = vizSdSegment(qp, trailPos, sparkPos);
                    float dHead = length(qp - sparkPos);
                    float twinkle = 0.65f + 0.35f * sin(t * 22.0f + fk * 9.0f);
                    float3 spCol = mix(shellCol, u.highlight.rgb, 0.35f + 0.45f * (1.0f - bt));
                    accum += spCol * (exp(-dTrail / (px * 1.6f)) * 0.32f + exp(-dHead / (px * 3.0f)) * 1.15f) * fade * twinkle;
                }
            }
        }
    }
    return accum;
}

static inline float3 viz17_bassFireworks(float2 uv, float2 p, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float px = 1.0f / max(u.viewportAndTime.y, 1.0f);
    float aspect = u.viewportAndTime.w;
    float bayY = 0.755f;

    float3 col = vizBackdrop(u, uv);
    if (uv.y < bayY) {
        col += u.highlight.rgb * vizStarLayer(uv * float2(aspect, 1.0f), 18.0f, t, 0.87f) * 0.55f;
        col += vizFireworkSky(uv, t, bass, aspect, px, u, audioTex);
        // Distant refined harbor skyline silhouette with micro lit harbor lights
        float hIdx = floor(uv.x * 34.0f);
        float hRoof = bayY - (0.012f + vizHash11(hIdx * 17.3f) * 0.038f);
        if (uv.y > hRoof) {
            col = u.bgBot.rgb * 0.72f;
            float wLit = step(0.84f, vizHash21(floor(float2(uv.x * 130.0f, uv.y * 220.0f))));
            col += float3(1.0f, 0.86f, 0.58f) * wLit * 0.38f;
        }
    } else {
        // Shimmering night bay water mirroring the exploding fireworks!
        float dy = uv.y - bayY;
        float ripple = sin(dy * 190.0f - t * 4.2f) * 0.012f;
        float2 reflUV = float2(clamp(uv.x + ripple, 0.0f, 1.0f), clamp(bayY - dy * 1.85f, 0.05f, bayY));
        col += vizFireworkSky(reflUV, t, bass, aspect, px * 1.5f, u, audioTex) * exp(-dy * 6.8f) * 0.52f;
        col += u.stop3.rgb * exp(-dy * 140.0f) * 0.32f;
    }

    return col;
}

// ============================================================================
// PRESET 18: RADAR TÀU NGẦM (Sonar Radar — Tactical Phosphor Submarine Sonar!)
// Precision range rings + exponential phosphor sweep decay + live audio echo blips
// ============================================================================
static inline float3 viz18_sonarRadar(float2 uv, float2 p, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float px = 1.0f / max(u.viewportAndTime.y, 1.0f);

    float3 col = vizBackdrop(u, uv);
    float r = length(p);
    float ang = atan2(p.y, p.x);
    float radarR = 0.335f;

    // Subtle interior phosphor CRT disc
    if (r < radarR) {
        col += u.stop0.rgb * 0.045f * (1.0f - r / radarR);

        // 4 precision concentric range rings + degree hairline crosshairs
        for (int k = 1; k <= 4; ++k) {
            float rr = radarR * (float(k) / 4.0f);
            float dRing = abs(r - rr);
            col += u.stop0.rgb * exp(-dRing / (px * 1.3f)) * (k == 4 ? 0.65f : 0.24f);
        }
        float crossH = exp(-abs(p.y) / (px * 1.1f)) * 0.18f;
        float crossV = exp(-abs(p.x) / (px * 1.1f)) * 0.18f;
        float diag1 = exp(-abs(p.x - p.y) * 0.7071f / (px * 1.1f)) * 0.09f;
        float diag2 = exp(-abs(p.x + p.y) * 0.7071f / (px * 1.1f)) * 0.09f;
        col += u.stop0.rgb * (crossH + crossV + diag1 + diag2);

        // Outer compass tick marks
        if (r > radarR * 0.92f) {
            float tick = smoothstep(0.08f, 0.0f, abs(fract(ang / kTau * 36.0f + 0.5f) - 0.5f));
            col += u.stop0.rgb * tick * 0.35f;
        }

        // Rotating emerald phosphor radar sweep beam with authentic exponential angular decay!
        float sweepAng = vizWrap(t * 1.45f, kTau) - kPi;
        float delta = vizWrap(sweepAng - ang, kTau);
        float sweepCone = exp(-delta * 2.65f) * smoothstep(radarR, radarR - 0.01f, r);
        float leadingEdge = exp(-delta * 48.0f);
        col += u.stop0.rgb * sweepCone * (0.48f + bass * 0.25f);
        col += mix(u.stop0.rgb, u.highlight.rgb, 0.78f) * leadingEdge * 1.25f;

        // Live audio-reactive circular echo waveform ring inside radar
        float angU = fract((ang + kPi) / kTau);
        float spec = sampleFFT(audioTex, angU * 0.85f);
        float echoR = radarR * (0.28f + spec * 0.54f);
        float dEcho = abs(r - echoR);
        col += vizNeonFilament(dEcho, px * 1.1f, px * 6.5f, u.stop1.rgb, u.highlight.rgb, (0.38f + sweepCone * 0.95f) * (0.5f + spec));

        // 8 tactical target echo blips that flash crisp white-emerald when swept!
        for (int b = 0; b < 8; ++b) {
            float fb = float(b);
            float bAng = vizHash11(fb * 23.7f + 1.1f) * kTau - kPi;
            float bRad = radarR * (0.24f + vizHash11(fb * 41.3f + 2.9f) * 0.64f);
            float bDelta = vizWrap(sweepAng - bAng, kTau);
            float bPersistence = exp(-bDelta * 1.45f);
            float bEnergy = sampleFFT(audioTex, fb / 9.0f);
            float2 bp = float2(cos(bAng), sin(bAng)) * bRad;
            float dBlip = length(p - bp);
            col += mix(u.stop0.rgb, float3(1.0f), 0.55f * bPersistence) * exp(-dBlip / (px * (4.0f + bEnergy * 5.0f))) * bPersistence * (0.85f + bEnergy * 0.85f);
        }
    }

    // Precision outer instrument bezel ring & central origin dot
    col += vizNeonFilament(abs(r - radarR), px * 1.6f, px * 9.0f, u.stop0.rgb, u.highlight.rgb, 0.92f);
    col += float3(1.0f) * exp(-r / (px * 4.5f)) * 1.15f;

    return col;
}

// ============================================================================
// PRESET 19: CỘT ĐỐI XỨNG CYBER (Cyber Columns — Holographic Energy Wings!)
// Glowing vertical plasma spine + 32 symmetrical mirrored beveled holographic wing blades
// ============================================================================
static inline float3 viz19_cyberColumns(float2 uv, float2 p, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float beat = u.fxParams.x;
    float px = 1.0f / max(u.viewportAndTime.y, 1.0f);
    float aspect = u.viewportAndTime.w;

    float3 col = vizBackdrop(u, uv);

    // Subtle holographic telemetry grid
    float2 g = abs(fract(uv * float2(18.0f, 34.0f)) - 0.5f);
    float grid = max(smoothstep(0.02f, 0.0f, g.x), smoothstep(0.02f, 0.0f, g.y));
    col += u.stop1.rgb * grid * 0.032f;

    // 32 horizontal mirrored holographic wing blades extending symmetrically left & right
    const float spanT = 0.18f;
    const float spanB = 0.80f;
    const float numBlades = 32.0f;
    float normY = (uv.y - spanT) / (spanB - spanT);
    if (normY >= -0.02f && normY <= 1.02f) {
        float cellF = clamp(normY * numBlades, 0.0f, numBlades - 0.001f);
        float bIdx = floor(cellF);
        float bU = (bIdx + 0.5f) / numBlades;
        float symY = abs(bU - 0.5f) * 2.0f; // 0 at center waist, 1 at tips
        float cellY = fract(cellF) - 0.5f;

        float spec = sampleFFT(audioTex, symY * 0.85f);
        float pk = max(samplePeak(audioTex, symY * 0.85f), spec);
        float wingEnv = 0.35f + 0.65f * cos(symY * kPi * 0.45f);
        float bladeLen = max(0.018f, (0.035f + spec * 0.34f) * wingEnv) * aspect;
        float tipPos = max(bladeLen + 0.015f, (0.045f + pk * 0.34f) * wingEnv * aspect + 0.014f);

        float cellH = (spanB - spanT) / numBlades;
        float localY = cellY * cellH;
        float halfH = 0.28f * cellH;
        float absX = abs(p.x);

        float3 bladeTint = vizPalette5(u, clamp(symY * 0.9f + absX * 0.8f, 0.0f, 1.0f));
        float2 q = float2(absX - (0.016f + bladeLen * 0.5f), localY);
        float dBlade = vizSdRoundBox(q, float2(bladeLen * 0.5f, halfH), halfH * 0.88f);
        float mask = smoothstep(px * 1.4f, -px * 0.5f, dBlade);
        float gradX = clamp((absX - 0.016f) / max(bladeLen, 0.01f), 0.0f, 1.0f);
        col += mix(bladeTint, u.highlight.rgb, 0.22f + gradX * 0.58f) * mask * (1.05f + spec * 0.55f);
        col += bladeTint * exp(-max(dBlade, 0.0f) / (px * 10.0f)) * (0.24f + spec * 0.22f);

        // Floating mirrored holographic chevron tip cap
        float2 qTip = float2(absX - (0.016f + tipPos), localY);
        float dTip = vizSdRoundBox(qTip, float2(px * 2.8f, halfH * 0.95f), px * 1.5f);
        col += mix(bladeTint, float3(1.0f), 0.72f) * smoothstep(px * 1.4f, -px * 0.4f, dTip) * 1.30f;
    }

    // Incandescent vertical central reactor spine
    float spineMask = smoothstep(spanT - 0.04f, spanT + 0.02f, uv.y) * (1.0f - smoothstep(spanB - 0.02f, spanB + 0.04f, uv.y));
    float3 spineCol = vizPalette5(u, clamp(normY, 0.0f, 1.0f));
    col += vizNeonFilament(abs(p.x), px * 1.5f, px * 11.0f, spineCol, u.highlight.rgb, (1.20f + bass * 0.45f + beat * 0.3f) * spineMask);
    // Travelling pulse node along reactor spine
    float pulseY = mix(spanT, spanB, 0.5f + 0.5f * sin(t * 2.2f));
    col += float3(1.0f) * exp(-length(float2(p.x, uv.y - pulseY)) / 0.028f) * (0.75f + beat * 0.5f);

    return col;
}

// ============================================================================
// PRESET 20: DẢI LỤA HARMONIC (Harmonic Silk — Iridescent 3D Silk Ribbons!)
// 7 translucent gossamer thin-film silk waves with luminous caustic bright edges
// ============================================================================
static inline float vizSilkCurve(float x, float idx, float t, float bass, float mid, texture1d<float> audioTex) {
    float env = sin(clamp(x, 0.0f, 1.0f) * kPi);
    float spec = sampleFFT(audioTex, clamp(x * 0.80f + idx * 0.03f, 0.02f, 0.96f));
    float w = sampleWaveL(audioTex, x) * (0.042f + bass * 0.035f);
    float f1 = sin(x * (4.2f + idx * 0.48f) - t * (1.25f + idx * 0.14f) + idx * 0.85f) * (0.075f + spec * 0.065f);
    float f2 = cos(x * (8.5f + idx * 0.72f) + t * (1.75f - idx * 0.11f) + idx * 1.9f) * (0.030f + mid * 0.028f);
    return 0.50f + (f1 + f2 + w) * (0.35f + 0.65f * env);
}

static inline float3 viz20_harmonicSilk(float2 uv, float2 p, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float mid = u.audioEnergy.y;
    float px = 1.0f / max(u.viewportAndTime.y, 1.0f);

    float3 col = vizBackdrop(u, uv);

    // Subtle dreamy pearl bokeh glow behind silk ribbons
    float silkAura = exp(-pow((uv.y - 0.50f) / 0.24f, 2.0f));
    col += mix(u.glowA.rgb, u.glowB.rgb, uv.x) * silkAura * (0.16f + bass * 0.12f);

    // 7 overlapping iridescent thin-film silk ribbons
    float eps = 0.003f;
    for (int i = 0; i < 7; ++i) {
        float fi = float(i);
        float yTop = vizSilkCurve(uv.x, fi, t, bass, mid, audioTex);
        float yTopR = vizSilkCurve(uv.x + eps, fi, t, bass, mid, audioTex);
        float yBot = vizSilkCurve(uv.x, fi + 0.42f, t - 0.18f, bass * 0.9f, mid * 0.9f, audioTex);
        float slope = (yTopR - yTop) / eps;
        float distEdge = abs(uv.y - yTop) / sqrt(1.0f + slope * slope);

        // Translucent silk fabric fill between top & bottom wave edge
        float yLo = min(yTop, yBot);
        float yHi = max(yTop, yBot);
        float fabric = smoothstep(yLo - px * 2.0f, yLo + px * 3.0f, uv.y)
                     * (1.0f - smoothstep(yHi - px * 3.0f, yHi + px * 2.0f, uv.y));
        float3 irid = vizPalette5(u, fract(fi / 7.0f + uv.x * 0.35f + sin(t * 0.3f) * 0.1f));
        col += irid * fabric * (0.13f + 0.06f * (1.0f - abs(uv.y - (yLo + yHi) * 0.5f) / max(yHi - yLo, 0.01f)));

        // Razor-crisp pearlescent silk edge thread
        col += vizNeonFilament(distEdge, px * 1.1f, px * 7.5f, irid, u.highlight.rgb, 0.62f + bass * 0.25f);
    }

    return col;
}

// ============================================================================
// PRESET 21: HỐ ĐEN VŨ TRỤ (Black Hole — Relativistic Gargantua Lensing!)
// Pitch-black event horizon + razor photon sphere + Doppler-beamed accretion disk + lensed arches
// ============================================================================
static inline float3 viz21_blackHole(float2 uv, float2 p, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float mid = u.audioEnergy.y;
    float beat = u.fxParams.x;
    float px = 1.0f / max(u.viewportAndTime.y, 1.0f);

    float3 col = vizBackdrop(u, uv);
    float2 q = vizRot(p, -0.14f); // cinematic Interstellar tilt!
    float r = length(q);
    float ang = atan2(q.y, q.x);
    float ehR = 0.125f + bass * 0.008f;

    // Gravitationally deflected background starfield around event horizon
    float deflect = (ehR * ehR * 1.45f) / max(r * r, ehR * ehR * 0.7f);
    float2 lensedUV = q * (1.0f - min(deflect, 0.55f));
    col += u.highlight.rgb * vizStarLayer(lensedUV + 2.3f, 18.0f, t, 0.87f) * smoothstep(ehR * 1.25f, ehR * 2.4f, r) * 0.65f;

    // 1. Gravitationally lensed UPPER & LOWER Einstein light arches bending over the black hole shadow!
    float archBand = exp(-pow((r - ehR * 1.26f) / (0.042f + bass * 0.014f), 2.0f));
    float archNoise = vizFBM(float2(ang * 4.0f - t * 1.4f, r * 18.0f));
    float dopplerArch = 0.68f + 0.52f * smoothstep(0.25f, -0.25f, q.x); // relativistic beaming brighter on left!
    float3 archCol = vizPalette5(u, clamp((r - ehR) * 3.8f + archNoise * 0.35f, 0.0f, 1.0f));
    col += archCol * archBand * (0.55f + 0.65f * archNoise) * dopplerArch * (1.05f + bass * 0.45f);

    // 2. Pitch-black gravitational event horizon shadow (masks stars & back of disk)
    float shadowMask = smoothstep(ehR + px * 2.5f, ehR - px * 2.5f, r);
    col *= (1.0f - shadowMask * 0.99f);

    // 3. Razor-bright incandescent Photon Sphere ring clinging to the event horizon!
    float dPhoton = abs(r - ehR * 1.035f);
    col += vizNeonFilament(dPhoton, px * 1.35f, px * 8.0f, u.stop1.rgb, float3(1.0f, 0.97f, 0.88f), 1.35f + beat * 0.55f);

    // 4. Swirling turbulent equatorial accretion disk passing IN FRONT of the lower hemisphere
    float2 diskP = float2(q.x, q.y * 5.6f);
    float dR = length(diskP);
    if (dR > ehR * 0.95f && dR < 0.48f) {
        // Mask rear half behind shadow except front crossing band (q.y > -0.025)
        float frontPass = smoothstep(-0.045f, 0.012f, q.y) + (1.0f - shadowMask);
        frontPass = min(frontPass, 1.0f);
        float dAng = atan2(diskP.y, diskP.x);
        float swirl = vizFBM(float2(dR * 16.0f, dAng * 2.5f - t * 2.1f + 3.8f / max(dR, 0.08f)));
        float fineRings = 0.62f + 0.38f * sin(dR * 115.0f - t * 3.5f + swirl * 4.0f);
        float spec = sampleFFT(audioTex, clamp((dR - ehR) * 2.2f, 0.02f, 0.96f));
        float diskEnv = smoothstep(ehR * 0.96f, ehR * 1.35f, dR) * exp(-(dR - ehR) * 6.2f)
                      * exp(-pow(q.y / (0.024f + spec * 0.014f), 2.0f));
        float doppler = 0.60f + 0.72f * smoothstep(0.32f, -0.32f, q.x);
        float3 diskCol = vizPalette5(u, clamp((dR - ehR) * 2.8f, 0.0f, 1.0f));
        float3 hotDisk = mix(diskCol, float3(1.0f, 0.97f, 0.88f), smoothstep(0.55f, 1.0f, swirl * fineRings) * 0.68f);
        col += hotDisk * diskEnv * fineRings * (0.55f + 0.65f * swirl) * doppler * frontPass * (1.45f + bass * 0.65f + mid * 0.35f);
    }

    return col;
}

// ============================================================================
// PRESET 22: QUỸ ĐẠO HÀNH TINH (Orbit Rings — 3D Celestial Orrery!)
// Radiant star corona + 5 tilted 3D perspective elliptical orbits + illuminated 3D planets & rings
// ============================================================================
static inline float3 viz22_orbitRings(float2 uv, float2 p, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float t = u.viewportAndTime.z;
    float bass = u.audioEnergy.x;
    float beat = u.fxParams.x;
    float px = 1.0f / max(u.viewportAndTime.y, 1.0f);

    float3 col = vizBackdrop(u, uv);
    col += u.highlight.rgb * vizStarLayer(p + 4.1f, 16.0f, t, 0.85f) * 0.62f;

    // Radiant central star with soft volumetric corona
    float rC = length(p);
    float starR = 0.052f + bass * 0.010f;
    col += u.stop0.rgb * exp(-rC * 7.5f) * (0.55f + bass * 0.35f);
    float starMask = smoothstep(starR + px * 2.0f, starR - px * 2.0f, rC);
    col += mix(u.stop0.rgb, float3(1.0f, 0.98f, 0.90f), 0.78f) * starMask * (1.45f + beat * 0.45f);

    // 5 tilted 3D elliptical planetary tracks + shaded 3D spheres
    for (int i = 0; i < 5; ++i) {
        float fi = float(i);
        float tilt = -0.32f + fi * 0.16f + sin(t * 0.18f + fi) * 0.05f;
        float2 q = vizRot(p, tilt);
        float rx = 0.115f + fi * 0.056f;
        float ry = rx * (0.36f + 0.06f * sin(fi * 2.1f));
        float bin = sampleFFT(audioTex, fi / 5.5f + 0.05f);

        // Exact normalized ellipse ring SDF approximation
        float2 ep = q / float2(rx, ry);
        float eLen = length(ep);
        float dOrbit = abs(eLen - 1.0f) * min(rx, ry);
        float3 oCol = vizPalette5(u, fi / 4.2f);
        col += vizNeonFilament(dOrbit, px * 0.95f, px * 5.2f, oCol, u.highlight.rgb, 0.42f + bin * 0.38f);

        // Orbiting 3D planet along the ellipse
        float pAng = t * (0.85f / (1.0f + fi * 0.35f)) + fi * 1.45f;
        float2 plLocal = float2(cos(pAng) * rx, sin(pAng) * ry);
        float2 plWorld = vizRot(plLocal, -tilt);
        float zDepth = sin(pAng); // +1 front, -1 back
        float plR = (0.014f + 0.0045f * fmod(fi * 1.7f, 2.0f)) * (1.0f + zDepth * 0.18f) * (1.0f + bin * 0.22f);

        // Luminous orbital comet tail behind the planet
        for (int tr = 1; tr <= 4; ++tr) {
            float ta = pAng - float(tr) * 0.09f;
            float2 tpW = vizRot(float2(cos(ta) * rx, sin(ta) * ry), -tilt);
            float dt = length(p - tpW);
            col += oCol * exp(-dt / (plR * 1.1f)) * (0.35f / float(tr));
        }

        // Illuminated 3D sphere shading (lit by the central star!)
        float2 dP = p - plWorld;
        float lP = length(dP);
        if (lP < plR * 2.4f) {
            float mP = smoothstep(plR + px, plR - px, lP);
            if (mP > 0.001f) {
                float2 nXY = dP / max(plR, 1e-4f);
                float nZ = sqrt(max(0.0f, 1.0f - dot(nXY, nXY)));
                float3 N = normalize(float3(nXY, nZ));
                float3 L = normalize(float3(-plWorld, 0.35f));
                float diff = max(0.08f, dot(N, L));
                float rim = pow(1.0f - nZ, 2.4f);
                float3 plCol = oCol * (0.28f + 1.05f * diff) + mix(oCol, float3(1.0f), 0.7f) * rim * 0.65f;
                col = mix(col, plCol, mP);
            }
            col += oCol * exp(-max(lP - plR, 0.0f) / (px * 7.5f)) * (0.32f + bin * 0.3f);
        }

        // Saturn-style glowing ring on outer planet #3!
        if (i == 3) {
            float2 rp = vizRot(dP, 0.38f);
            float rRing = length(float2(rp.x, rp.y * 3.4f));
            float satRing = smoothstep(plR * 1.35f, plR * 1.55f, rRing) * (1.0f - smoothstep(plR * 2.1f, plR * 2.3f, rRing));
            col += mix(oCol, u.highlight.rgb, 0.45f) * satRing * 0.65f;
        }
    }

    return col;
}

// ============================================================================
// PRESET 23: ĐỒNG HỒ VU CỔ ĐIỂN (Classic VU — Backlit Vintage Studio Analog Meters!)
// Dual champagne tungsten backlit glass VU dials + logarithmic dB arc + red zone + parallax needle
// ============================================================================
static inline float3 vizDrawSingleVU(
    float2 localP, float2 boxHalf, float vuLevel, float peakLevel,
    float px, constant VisualizerUniforms &u
) {
    float3 res = float3(0.0f);
    float dFrame = vizSdRoundBox(localP, boxHalf, 0.024f);

    // Brushed champagne-brass vintage studio bezel
    float bezelMask = smoothstep(px * 4.5f, 0.0f, abs(dFrame));
    res += float3(0.52f, 0.42f, 0.26f) * bezelMask * 0.65f;

    if (dFrame < 0.0f) {
        // Warm edge-lit tungsten parchment dial backlight (glows softly from top filament lamps!)
        float2 dialUV = (localP + boxHalf) / max(boxHalf * 2.0f, float2(0.01f));
        float lampL = exp(-length((dialUV - float2(0.24f, 0.08f)) * float2(1.4f, 1.8f)) * 2.6f);
        float lampR = exp(-length((dialUV - float2(0.76f, 0.08f)) * float2(1.4f, 1.8f)) * 2.6f);
        float vig = 1.0f - smoothstep(0.35f, 0.92f, length(dialUV - float2(0.5f, 0.55f)));
        float3 parchment = mix(float3(0.28f, 0.20f, 0.09f), float3(0.95f, 0.78f, 0.44f), clamp(0.45f + (lampL + lampR) * 0.52f, 0.0f, 1.0f));
        parchment *= (0.72f + 0.28f * vig);
        res = parchment;

        // Pivot sits below bottom center of dial face
        float2 pivot = float2(0.0f, boxHalf.y * 1.18f);
        float2 q = localP - pivot;
        float r = length(q);
        float ang = atan2(q.x, -q.y); // 0 = straight up, -0.72 = left (-20dB), +0.72 = right (+3dB)
        float arcR = boxHalf.y * 1.62f;

        // Curved logarithmic dB scale arc (-0.68 .. +0.68 rad) with crimson +0..+3 dB red zone!
        if (abs(ang) < 0.70f) {
            bool isRedZone = (ang > 0.22f);
            float3 ink = isRedZone ? float3(0.82f, 0.12f, 0.14f) : float3(0.10f, 0.08f, 0.06f);
            float dArc = abs(r - arcR);
            float arcW = isRedZone ? (px * 2.8f) : (px * 1.4f);
            float arcMask = smoothstep(arcW + px, arcW * 0.3f, dArc);
            res = mix(res, ink, arcMask * 0.92f);

            // Precision major & minor scale tick marks along arc
            float tickSpace = 0.068f;
            float tickDist = abs(fract(ang / tickSpace + 0.5f) - 0.5f) * tickSpace * arcR;
            bool isMajor = (abs(fract(ang / (tickSpace * 2.0f) + 0.5f) - 0.5f) < 0.18f);
            float tickLen = isMajor ? 0.022f : 0.012f;
            float inTickR = step(arcR - tickLen * 0.25f, r) * step(r, arcR + tickLen);
            float tickMask = smoothstep(px * 1.5f, px * 0.3f, tickDist) * inTickR;
            res = mix(res, ink, tickMask * 0.88f);
        }

        // Peak LED indicator jewel in upper right corner
        float2 ledPos = float2(boxHalf.x * 0.74f, -boxHalf.y * 0.62f);
        float dLed = length(localP - ledPos);
        float ledOn = smoothstep(0.68f, 0.86f, peakLevel);
        float3 ledC = mix(float3(0.22f, 0.06f, 0.06f), float3(1.65f, 0.18f, 0.22f), ledOn);
        res = mix(res, ledC, smoothstep(0.012f, 0.009f, dLed));
        res += float3(1.0f, 0.15f, 0.20f) * exp(-dLed / 0.025f) * ledOn * 0.55f;

        // Damped ballistic analog needle with realistic soft parallax drop shadow on dial face!
        float needleAng = mix(-0.66f, 0.66f, clamp(vuLevel, 0.0f, 1.0f));
        float2 nDir = float2(sin(needleAng), -cos(needleAng));
        float2 nBase = pivot + nDir * (boxHalf.y * 0.22f);
        float2 nTip = pivot + nDir * (arcR + 0.024f);

        // Soft offset shadow on parchment
        float dShadow = vizSdSegment(localP - float2(px * 4.0f, px * 4.5f), nBase, nTip);
        res *= (1.0f - smoothstep(px * 4.5f, 0.0f, dShadow) * 0.28f);

        // Crisp dark tapered studio needle with subtle warm-red tip
        float dNeedle = vizSdSegment(localP, nBase, nTip);
        float needleMask = smoothstep(px * 2.1f, px * 0.5f, dNeedle);
        float3 nCol = mix(float3(0.08f, 0.07f, 0.06f), float3(0.88f, 0.18f, 0.16f), smoothstep(arcR * 0.82f, arcR, r));
        res = mix(res, nCol, needleMask);

        // Curved protective instrument glass reflection sheen
        float glassArc = smoothstep(0.32f, 0.0f, dialUV.y + dialUV.x * 0.18f) * 0.14f;
        res += float3(1.0f, 0.96f, 0.88f) * glassArc;
        // Inner dark bezel recessed shadow
        res *= smoothstep(0.0f, -0.018f, dFrame) * 0.35f + 0.65f;
    }
    return res;
}

static inline float3 viz23_classicVU(float2 uv, float2 p, constant VisualizerUniforms &u, texture1d<float> audioTex) {
    float px = 1.0f / max(u.viewportAndTime.y, 1.0f);
    float aspect = u.viewportAndTime.w;
    float vuL = clamp(u.touchAndVU.w, 0.0f, 1.0f);
    float vuR = clamp(u.extraState.x, 0.0f, 1.0f);
    float pkL = clamp(u.extraState.y, 0.0f, 1.0f);
    float pkR = clamp(u.extraState.z, 0.0f, 1.0f);

    // Warm smoked studio walnut/anodized console faceplate
    float grain = vizValueNoise(float2(uv.x * 8.0f, uv.y * 360.0f)) * 0.018f;
    float3 col = vizBackdrop(u, uv) + grain;

    float2 boxHalf = float2(min(0.41f * aspect, 0.36f), 0.135f);
    float2 topCenter = float2(0.0f, -0.165f);
    float2 botCenter = float2(0.0f,  0.155f);

    float3 vuTop = vizDrawSingleVU(p - topCenter, boxHalf, vuL, pkL, px, u);
    float3 vuBot = vizDrawSingleVU(p - botCenter, boxHalf, vuR, pkR, px, u);

    float dTop = vizSdRoundBox(p - topCenter, boxHalf, 0.024f);
    float dBot = vizSdRoundBox(p - botCenter, boxHalf, 0.024f);
    if (dTop < px * 6.0f) col = mix(col, vuTop, smoothstep(px * 6.0f, 0.0f, dTop));
    if (dBot < px * 6.0f) col = mix(col, vuBot, smoothstep(px * 6.0f, 0.0f, dBot));

    // Warm tungsten spill onto surrounding faceplate
    col += u.glowA.rgb * exp(-max(min(dTop, dBot), 0.0f) * 14.0f) * 0.14f;

    return col;
}

// ============================================================================
// PASS 1: FULL-RES FP16 HDR SCENE FRAGMENT SHADER (DISPATCHES ALL 24 PRESETS)
// ============================================================================
fragment float4 visualizerSceneFragment(
    VizVertexOut in [[stage_in]],
    constant VisualizerUniforms &u [[buffer(0)]],
    texture1d<float> audioTex [[texture(0)]]
) {
    float2 uv = in.uv;
    float aspect = max(u.viewportAndTime.w, 0.1f);
    float2 p = float2((uv.x - 0.5f) * aspect, uv.y - 0.5f);
    int preset = int(round(u.fxParams.z));

    float3 col = float3(0.0f);
    switch (preset) {
        case 0:  col = viz00_audioTunnel(uv, p, u, audioTex); break;
        case 1:  col = viz01_prismBars(uv, p, u, audioTex); break;
        case 2:  col = viz02_mirrorHorizon(uv, p, u, audioTex); break;
        case 3:  col = viz03_neonSkyline(uv, p, u, audioTex); break;
        case 4:  col = viz04_liquidEQ(uv, p, u, audioTex); break;
        case 5:  col = viz05_floatingCapsules(uv, p, u, audioTex); break;
        case 6:  col = viz06_solarHalo(uv, p, u, audioTex); break;
        case 7:  col = viz07_laserOscilloscope(uv, p, u, audioTex); break;
        case 8:  col = viz08_lissajousCurve(uv, p, u, audioTex); break;
        case 9:  col = viz09_dnaHelix(uv, p, u, audioTex); break;
        case 10: col = viz10_auroraRibbon(uv, p, u, audioTex); break;
        case 11: col = viz11_pulseRings(uv, p, u, audioTex); break;
        case 12: col = viz12_nebulaParticles(uv, p, u, audioTex); break;
        case 13: col = viz13_matrixLED(uv, p, u, audioTex); break;
        case 14: col = viz14_vinylSpectrum(uv, p, u, audioTex); break;
        case 15: col = viz15_duneWaves(uv, p, u, audioTex); break;
        case 16: col = viz16_crystalShards(uv, p, u, audioTex); break;
        case 17: col = viz17_bassFireworks(uv, p, u, audioTex); break;
        case 18: col = viz18_sonarRadar(uv, p, u, audioTex); break;
        case 19: col = viz19_cyberColumns(uv, p, u, audioTex); break;
        case 20: col = viz20_harmonicSilk(uv, p, u, audioTex); break;
        case 21: col = viz21_blackHole(uv, p, u, audioTex); break;
        case 22: col = viz22_orbitRings(uv, p, u, audioTex); break;
        case 23: col = viz23_classicVU(uv, p, u, audioTex); break;
        default: col = viz00_audioTunnel(uv, p, u, audioTex); break;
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
    // 5-tap Dual-Kawase downsample with soft-knee HDR bright extraction
    float3 s0 = srcTex.sample(kVizLinearSampler, uv).rgb * 4.0f;
    float3 s1 = srcTex.sample(kVizLinearSampler, uv + float2(-hp.x, -hp.y)).rgb;
    float3 s2 = srcTex.sample(kVizLinearSampler, uv + float2( hp.x, -hp.y)).rgb;
    float3 s3 = srcTex.sample(kVizLinearSampler, uv + float2(-hp.x,  hp.y)).rgb;
    float3 s4 = srcTex.sample(kVizLinearSampler, uv + float2( hp.x,  hp.y)).rgb;
    float3 avg = (s0 + s1 + s2 + s3 + s4) * 0.125f;

    float lum = dot(avg, float3(0.2126f, 0.7152f, 0.0722f));
    float thresh = bp.texelAndThreshold.z;
    float knee = 0.35f;
    float soft = clamp(lum - thresh + knee, 0.0f, 2.0f * knee);
    soft = (soft * soft) / max(4.0f * knee, 1e-4f);
    float contrib = max(soft, lum - thresh) / max(lum, 1e-4f);
    float3 bright = avg * clamp(contrib, 0.0f, 3.0f);

    // Subtle chromatic saturation lift so neon blooms stay jewel-deep
    float bLum = dot(bright, float3(0.2126f, 0.7152f, 0.0722f));
    bright = max(mix(float3(bLum), bright, 1.18f), float3(0.0f));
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
// PASS 3: DUAL-KAWASE 8-TAP TENT UPSAMPLE PYRAMID (SILKY CONTINUOUS BLOOM!)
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
    return float4(detail * 0.55f + blurred * 0.65f, 1.0f);
}

// ============================================================================
// PASS 4: FINAL ACES FILMIC COMPOSITE + TOUCH SHOCKWAVE + BLUE-NOISE DITHER
// ============================================================================
static inline float3 vizACESFilmic(float3 x) {
    // Narkowicz ACES Filmic curve with delicate incandescent white highlight roll-off
    float maxCh = max(x.r, max(x.g, x.b));
    if (maxCh > 1.05f) {
        float lift = clamp((maxCh - 1.05f) * 0.35f, 0.0f, 0.68f);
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
    float3 scene = sceneTex.sample(kVizLinearSampler, uv).rgb;
    float3 bloom = bloomTex.sample(kVizLinearSampler, uv).rgb;

    float bloomGain = clamp(u.fxParams.y, 0.0f, 1.5f) * (0.58f + u.fxParams.x * 0.14f);
    float3 hdr = scene + bloom * bloomGain;

    // Interactive Touch Resonance Shockwave (fluid iridescent energy wave on tap/drag)
    float tStr = clamp(u.touchAndVU.z, 0.0f, 1.0f);
    if (tStr > 0.005f) {
        float2 tUV = u.touchAndVU.xy;
        float2 dT = float2((uv.x - tUV.x) * aspect, uv.y - tUV.y);
        float dist = length(dT);
        float waveR = (1.0f - tStr) * 0.38f + 0.03f;
        float ring = exp(-pow(abs(dist - waveR) / 0.024f, 2.0f));
        float razor = exp(-pow(abs(dist - waveR) / 0.005f, 2.0f));
        float coreAura = exp(-pow(dist / 0.12f, 2.0f));
        hdr += u.glowA.rgb * (ring * 0.52f + coreAura * 0.24f) * tStr
             + mix(u.highlight.rgb, float3(1.0f), 0.7f) * razor * 0.65f * tStr;
    }

    // Subtle photographic OLED border vignette
    float vig = 1.0f - smoothstep(0.46f, 1.20f, length((uv - 0.5f) * float2(1.0f, 1.12f)));
    hdr *= (0.76f + 0.24f * vig);

    // ACES Filmic Tonemap + triangular blue-noise OLED dithering (eliminates 8-bit banding!)
    float3 mapped = vizACESFilmic(hdr);
    float2 pxCoord = uv * u.viewportAndTime.xy;
    float r1 = vizHash21(pxCoord);
    float r2 = vizHash21(pxCoord + float2(17.13f, 31.71f));
    mapped += (r1 + r2 - 1.0f) * (0.52f / 255.0f);

    return float4(clamp(mapped, 0.0f, 1.0f), 1.0f);
}
