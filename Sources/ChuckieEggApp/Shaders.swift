import Foundation

enum Shaders {
    static let source = #"""
#include <metal_stdlib>
using namespace metal;

struct FSOut {
    float4 position [[position]];
    float2 uv;
};

vertex FSOut fullscreenVertex(uint vid [[vertex_id]]) {
    float2 p = float2((vid << 1) & 2, vid & 2);
    FSOut o;
    o.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
    o.uv = float2(p.x, 1.0 - p.y);
    return o;
}

// ---------------------------------------------------------------- noise helpers

float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float vnoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float a = hash21(i);
    float b = hash21(i + float2(1, 0));
    float c = hash21(i + float2(0, 1));
    float d = hash21(i + float2(1, 1));
    float2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(float2 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 4; i++) {
        v += a * vnoise(p);
        p = p * 2.04 + float2(13.1, 7.3);
        a *= 0.5;
    }
    return v;
}

// ---------------------------------------------------------------- 2027 sunlit barn interior backdrop

struct BackdropU {
    float4 params;     // x: time, y: mood (0=morning, 1=sunset/danger, 2=midnight, 3=dawn), z: duckLoose, w: clockFrozen
    float4 res;        // x: picW (1024), y: picH (768), z: bottomBand (24), w: topBand (44)
    float4 lightPos[8];// xy: picture coords (y up), z: radius, w: active
    float4 lightCol[8];// rgb linear HDR light color
};

fragment float4 barn_backdrop_frag(FSOut in [[stage_in]], constant BackdropU& u [[buffer(0)]]) {
    float2 sp = float2(in.uv.x * u.res.x, (1.0 - in.uv.y) * u.res.y);
    float t = u.params.x;
    int mood = int(u.params.y + 0.5);
    float duckDanger = u.params.z;
    float frozen = u.params.w;

    // Palette by round time-of-day mood
    float3 plankBase, plankAccent, beamCol, skyTop, skyBot, sunCol;
    if (mood == 1) {
        // Golden-crimson sunset loft
        plankBase = float3(0.11, 0.042, 0.022);
        plankAccent = float3(0.20, 0.085, 0.04);
        beamCol = float3(0.055, 0.025, 0.012);
        skyTop = float3(0.42, 0.14, 0.22);
        skyBot = float3(1.15, 0.50, 0.16);
        sunCol = float3(1.20, 0.56, 0.20);
    } else if (mood == 2) {
        // Moonlit midnight coop
        plankBase = float3(0.022, 0.032, 0.068);
        plankAccent = float3(0.045, 0.062, 0.12);
        beamCol = float3(0.012, 0.016, 0.035);
        skyTop = float3(0.02, 0.04, 0.14);
        skyBot = float3(0.14, 0.28, 0.56);
        sunCol = float3(0.32, 0.54, 0.96);
    } else if (mood == 3) {
        // Cool misty morning dawn
        plankBase = float3(0.055, 0.052, 0.072);
        plankAccent = float3(0.11, 0.095, 0.115);
        beamCol = float3(0.030, 0.026, 0.038);
        skyTop = float3(0.20, 0.34, 0.62);
        skyBot = float3(0.95, 0.72, 0.58);
        sunCol = float3(0.88, 0.78, 0.66);
    } else {
        // Classic warm sunlit golden-morning barn
        plankBase = float3(0.095, 0.048, 0.022);
        plankAccent = float3(0.185, 0.098, 0.044);
        beamCol = float3(0.048, 0.024, 0.011);
        skyTop = float3(0.24, 0.52, 0.88);
        skyBot = float3(1.12, 0.90, 0.52);
        sunCol = float3(1.22, 0.92, 0.44);
    }

    // Subtle cool shift when grain freezes the timer
    if (frozen > 0.01) {
        plankBase = mix(plankBase, float3(0.03, 0.08, 0.13), 0.32 * frozen);
        sunCol = mix(sunCol, float3(0.45, 0.95, 1.35), 0.45 * frozen);
    }

    // Weathered vertical oak planks with procedural grain & seams
    float plankW = 58.0;
    float plankIdx = floor(sp.x / plankW);
    float pf = fract(sp.x / plankW);
    float plankTone = hash21(float2(plankIdx, 3.7));
    float grain = fbm(float2(sp.x * 0.14 + plankIdx * 5.1, sp.y * 0.018));
    float fineGrain = vnoise(float2(sp.x * 0.65, sp.y * 0.045));
    float seam = smoothstep(0.045, 0.0, min(pf, 1.0 - pf));
    float plankShade = 0.72 + 0.42 * plankTone + (grain - 0.5) * 0.24 + (fineGrain - 0.5) * 0.06;
    float3 wall = mix(plankBase, plankAccent, smoothstep(0.22, 0.82, grain)) * plankShade;
    wall *= (1.0 - seam * 0.72);

    // Subtle vertical ambient gradient (brighter toward hayloft rafters, grounded near floor)
    float hGrad = clamp((sp.y - 24.0) / 700.0, 0.0, 1.0);
    wall *= (0.72 + 0.46 * hGrad);

    // Dark recessed horizontal cross-beams & diagonal barn truss braces
    float beamMask = 0.0;
    if (abs(sp.y - 706.0) < 16.0 || abs(sp.y - 498.0) < 11.0 || abs(sp.y - 268.0) < 10.0) {
        beamMask = 1.0;
    }
    // Corner gable diagonal rafters
    if (sp.y > 520.0) {
        float leftDiag = abs((sp.y - 520.0) - sp.x * 0.72);
        float rightDiag = abs((sp.y - 520.0) - (1024.0 - sp.x) * 0.72);
        if (leftDiag < 15.0 || rightDiag < 15.0) { beamMask = 1.0; }
    }
    // Structural vertical posts framing the playfield
    if (sp.x < 78.0 || sp.x > 946.0) {
        float edgeBevel = smoothstep(0.0, 18.0, min(abs(sp.x - 78.0), abs(sp.x - 946.0)));
        wall = mix(beamCol * 1.15, beamCol * 0.75, edgeBevel);
    }
    if (beamMask > 0.5) {
        float bGrain = vnoise(float2(sp.x * 0.03, sp.y * 0.35));
        wall = beamCol * (0.85 + 0.35 * bGrain);
    }

    // Two arched hayloft windows showing drifting sky & glowing sun/moon
    float2 winCenters[2] = { float2(275.0, 566.0), float2(749.0, 566.0) };
    float winMaskTotal = 0.0;
    for (int wi = 0; wi < 2; wi++) {
        float2 wc = winCenters[wi];
        float2 rel = sp - wc;
        bool inRect = (abs(rel.x) < 56.0 && rel.y > -74.0 && rel.y <= 14.0);
        bool inArch = (rel.y > 14.0 && length(rel - float2(0.0, 14.0)) < 56.0);
        if (inRect || inArch) {
            float wy = clamp((rel.y + 74.0) / 144.0, 0.0, 1.0);
            float3 wSky = mix(skyBot, skyTop, pow(wy, 0.85));
            float cloud = fbm(float2(rel.x * 0.02 + t * 0.08 + float(wi) * 3.1, wy * 3.2));
            wSky += float3(0.24, 0.22, 0.20) * smoothstep(0.45, 0.82, cloud);
            // Moon disc at midnight
            if (mood == 2 && wi == 0) {
                float md = length(rel - float2(-14.0, 22.0));
                wSky += float3(0.95, 1.0, 1.2) * smoothstep(18.0, 12.0, md);
            }
            // Window timber mullions
            bool mullion = abs(rel.x) < 3.5 || abs(rel.y + 14.0) < 3.5;
            if (mullion) {
                wall = beamCol * 0.9;
            } else {
                wall = wSky * (0.95 + 0.12 * wy);
                winMaskTotal = 1.0;
            }
        }
        // Timber arch frame glow rim
        float frameDist = abs(length(float2(rel.x, max(0.0, rel.y - 14.0))) - 59.0);
        if (rel.y > -76.0 && frameDist < 6.0 && rel.y > 10.0) {
            wall = beamCol * 1.1;
        }
    }

    // Soft glowing danger pulse along edges if Mother Duck is loose
    if (duckDanger > 0.01) {
        float pulse = 0.5 + 0.5 * sin(t * 5.0);
        float rimDist = min(min(sp.x, u.res.x - sp.x), min(sp.y, u.res.y - sp.y));
        wall += float3(0.55, 0.08, 0.03) * exp(-rimDist / 120.0) * (0.28 + 0.25 * pulse) * duckDanger;
    }

    // Volumetric diagonal sun/moonlight shafts from both arched windows
    float3 shafts = float3(0.0);
    for (int wi = 0; wi < 2; wi++) {
        float2 wc = winCenters[wi] + float2(0.0, 10.0);
        float2 dir = normalize(float2(0.42, -0.91));
        float2 v = sp - wc;
        float along = dot(v, dir);
        float across = dot(v, float2(-dir.y, dir.x));
        if (along > -20.0) {
            float halfW = 54.0 + along * 0.18;
            float beam = smoothstep(halfW, halfW * 0.25, abs(across));
            float fade = smoothstep(-20.0, 35.0, along) * exp(-along / 490.0);
            float shimmer = 0.86 + 0.14 * fbm(float2(across * 0.04 + t * 0.15, along * 0.01));
            shafts += sunCol * beam * fade * shimmer * 0.22;
        }
    }
    wall += shafts * (1.0 - winMaskTotal * 0.65);

    // Dynamic HDR radial point lights (hanging lanterns, Harry halo, glowing eggs, Mother Duck)
    float3 lit = float3(0.0);
    for (int i = 0; i < 8; i++) {
        if (u.lightPos[i].w > 0.5) {
            float2 lp = u.lightPos[i].xy;
            float rad = max(10.0, u.lightPos[i].z);
            float d = length(sp - lp);
            float fall = exp(-(d * d) / (rad * rad * 0.36));
            lit += u.lightCol[i].rgb * fall;
        }
    }
    wall += lit * (0.42 + 0.58 * (1.0 - beamMask));

    // Gentle floating background straw/warmth tint at very bottom of barn
    float floorBounce = exp(-max(0.0, sp.y - 24.0) / 140.0);
    wall += sunCol * floorBounce * 0.045;

    return float4(max(wall, float3(0.0)), 1.0);
}

// ---------------------------------------------------------------- sprite rendering

struct SpriteInstance {
    float4 posSize;  // center xy, width/height (or u vector when extra.w == 1)
    float4 uv;       // u0, v0, u1, v1
    float4 color;    // premultiplied linear HDR RGBA
    float4 extra;    // x: rotation rad (or v.x when extra.w == 1), y: shearY (or v.y), z: unused, w: 1 for parallelogram
};

struct SpriteOut {
    float4 position [[position]];
    float2 uv;
    float4 color;
};

vertex SpriteOut sprite_vert(uint vid [[vertex_id]],
                             uint iid [[instance_id]],
                             constant SpriteInstance *inst [[buffer(0)]],
                             constant float4 &xform [[buffer(1)]]) {
    const float2 corners[6] = {
        float2(-0.5, -0.5), float2( 0.5, -0.5), float2( 0.5,  0.5),
        float2(-0.5, -0.5), float2( 0.5,  0.5), float2(-0.5,  0.5)
    };
    SpriteInstance s = inst[iid];
    float2 local;
    if (s.extra.w > 0.5) {
        float2 u = s.posSize.zw;
        float2 v = s.extra.xy;
        local = corners[vid].x * u + corners[vid].y * v;
    } else {
        local = corners[vid] * s.posSize.zw;
        if (s.extra.y != 0.0) {
            local.y += local.x * s.extra.y;
        }
        float rot = s.extra.x;
        if (rot != 0.0) {
            float cs = cos(rot), sn = sin(rot);
            local = float2(local.x * cs - local.y * sn, local.x * sn + local.y * cs);
        }
    }
    float2 p = s.posSize.xy + local;
    float2 ndc = (p - xform.xy) * xform.zw * 2.0 - 1.0;

    SpriteOut out;
    out.position = float4(ndc, 0.0, 1.0);
    float2 t = corners[vid] + 0.5;
    out.uv = mix(s.uv.xy, s.uv.zw, float2(t.x, 1.0 - t.y));
    out.color = s.color;
    return out;
}

fragment float4 sprite_frag(SpriteOut in [[stage_in]],
                            texture2d<float> tex [[texture(0)]],
                            sampler samp [[sampler(0)]]) {
    return tex.sample(samp, in.uv) * in.color;
}

// ---------------------------------------------------------------- bloom pyramid + ACES filmic composite

fragment float4 bloom_prefilter_frag(FSOut in [[stage_in]],
                                     texture2d<float> src [[texture(0)]],
                                     sampler s [[sampler(0)]]) {
    float3 c = src.sample(s, in.uv).rgb;
    float l = max(c.r, max(c.g, c.b));
    float threshold = 1.18;
    float knee = 0.50;
    float soft = clamp(l - threshold + knee, 0.0, 2.0 * knee);
    soft = soft * soft / (4.0 * knee + 1e-4);
    float contrib = max(soft, l - threshold) / max(l, 1e-4);
    return float4(c * contrib, 1.0);
}

fragment float4 bloom_down_frag(FSOut in [[stage_in]],
                                texture2d<float> src [[texture(0)]],
                                sampler s [[sampler(0)]]) {
    float2 texel = 1.0 / float2(src.get_width(), src.get_height());
    float3 c = src.sample(s, in.uv).rgb * 0.25;
    c += src.sample(s, in.uv + texel * float2(-1, -1)).rgb * 0.125;
    c += src.sample(s, in.uv + texel * float2( 1, -1)).rgb * 0.125;
    c += src.sample(s, in.uv + texel * float2(-1,  1)).rgb * 0.125;
    c += src.sample(s, in.uv + texel * float2( 1,  1)).rgb * 0.125;
    c += src.sample(s, in.uv + texel * float2(-1,  0)).rgb * 0.0625;
    c += src.sample(s, in.uv + texel * float2( 1,  0)).rgb * 0.0625;
    c += src.sample(s, in.uv + texel * float2( 0, -1)).rgb * 0.0625;
    c += src.sample(s, in.uv + texel * float2( 0,  1)).rgb * 0.0625;
    return float4(c, 1.0);
}

fragment float4 bloom_up_frag(FSOut in [[stage_in]],
                              texture2d<float> baseTex [[texture(0)]],
                              texture2d<float> blurTex [[texture(1)]],
                              sampler s [[sampler(0)]]) {
    float2 texel = 1.0 / float2(blurTex.get_width(), blurTex.get_height());
    float3 b = blurTex.sample(s, in.uv).rgb * 0.25;
    b += blurTex.sample(s, in.uv + texel * float2(-1, 0)).rgb * 0.125;
    b += blurTex.sample(s, in.uv + texel * float2( 1, 0)).rgb * 0.125;
    b += blurTex.sample(s, in.uv + texel * float2( 0,-1)).rgb * 0.125;
    b += blurTex.sample(s, in.uv + texel * float2( 0, 1)).rgb * 0.125;
    b += blurTex.sample(s, in.uv + texel * float2(-1,-1)).rgb * 0.0625;
    b += blurTex.sample(s, in.uv + texel * float2( 1,-1)).rgb * 0.0625;
    b += blurTex.sample(s, in.uv + texel * float2(-1, 1)).rgb * 0.0625;
    b += blurTex.sample(s, in.uv + texel * float2( 1, 1)).rgb * 0.0625;
    return float4(baseTex.sample(s, in.uv).rgb + b * 0.85, 1.0);
}

struct CompositeU {
    float4 flash; // rgb flash tint, w strength
    float4 shake; // xy uv shake offset, z bloom strength, w vignette strength
};

float3 acesToneMap(float3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

fragment float4 composite_frag(FSOut in [[stage_in]],
                               texture2d<float> sceneTex [[texture(0)]],
                               texture2d<float> bloomTex [[texture(1)]],
                               constant CompositeU& u [[buffer(0)]],
                               sampler s [[sampler(0)]]) {
    float2 uv = clamp(in.uv + u.shake.xy, float2(0.0), float2(1.0));
    float3 hdr = sceneTex.sample(s, uv).rgb + bloomTex.sample(s, uv).rgb * u.shake.z;
    // Slight warm golden exposure boost before ACES
    float3 mapped = acesToneMap(hdr * 1.12);
    // Gentle cinema vignette around edges
    float2 d = in.uv - 0.5;
    float vig = 1.0 - dot(d, d) * u.shake.w;
    mapped *= clamp(vig, 0.55, 1.0);
    // Screen flash (death / extra life)
    mapped = mix(mapped, u.flash.rgb, clamp(u.flash.w, 0.0, 0.85));
    return float4(mapped, 1.0);
}
"""#
}
