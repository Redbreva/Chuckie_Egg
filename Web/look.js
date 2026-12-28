// What Chuckie Egg looks like: its own Metal shaders (Shaders.swift), translated. BBCGameKit/Web/page/render.js has the rest.
export const bloom = { threshold: 1.18, knee: 0.50, gain: 0.85, levels: 4 };
export const onTop = true;            // the lettering goes on the finished picture, clear of the glow and the blur
export const plain = true;            // artwork is smoothed only from the full-size picture, as on the Mac
export const numbers = 18;            // this game's BackdropUniforms
export const room = 0;                // it makes its own echo
export const rate = 44100;            // samples a second
export const volume = 0.54;

export const prefilter = `
uniform sampler2D src;
uniform vec4 p;
void main() {
  vec3 c = drawn(src, uv).rgb;
  float l = max(c.r, max(c.g, c.b)), soft = clamp(l - p.x + p.y, 0.0, 2.0 * p.y);
  soft = soft * soft / (4.0 * p.y + 1e-4);
  colour = vec4(c * max(soft, l - p.x) / max(l, 1e-4), 1.0);
}`;

export const down = `
uniform sampler2D src;
uniform vec4 p;
void main() {
  vec2 t = p.zw;
  vec3 c = drawn(src, uv).rgb * 0.25;
  c += (drawn(src, uv + t * vec2(-1, -1)).rgb + drawn(src, uv + t * vec2(1, -1)).rgb
      + drawn(src, uv + t * vec2(-1, 1)).rgb + drawn(src, uv + t * vec2(1, 1)).rgb) * 0.125;
  c += (drawn(src, uv + t * vec2(-1, 0)).rgb + drawn(src, uv + t * vec2(1, 0)).rgb
      + drawn(src, uv + t * vec2(0, -1)).rgb + drawn(src, uv + t * vec2(0, 1)).rgb) * 0.0625;
  colour = vec4(c, 1.0);
}`;

export const backdrop = `
#undef params
#undef lightPos
#undef lightCol
#undef skyTop
#define params u[0]
#define res u[1]
#define lightPos(i) u[2 + (i)]
#define lightCol(i) u[10 + (i)]
float fbm4(vec2 p) {
  float v = 0.0, a = 0.5;
  for (int i = 0; i < 4; i++) { v += a * vnoise(p); p = p * 2.04 + vec2(13.1, 7.3); a *= 0.5; }
  return v;
}
void main() {
  vec2 sp = vec2(uv.x * res.x, (1.0 - uv.y) * res.y);
  float t = params.x;
  int mood = int(params.y + 0.5);
  float duckDanger = params.z;
  float frozen = params.w;

  // Palette by round time-of-day mood
  vec3 plankBase, plankAccent, beamCol, skyTop, skyBot, sunCol;
  if (mood == 1) {
    // Golden-crimson sunset loft
    plankBase = vec3(0.11, 0.042, 0.022);
    plankAccent = vec3(0.20, 0.085, 0.04);
    beamCol = vec3(0.055, 0.025, 0.012);
    skyTop = vec3(0.42, 0.14, 0.22);
    skyBot = vec3(1.15, 0.50, 0.16);
    sunCol = vec3(1.20, 0.56, 0.20);
  } else if (mood == 2) {
    // Moonlit midnight coop
    plankBase = vec3(0.022, 0.032, 0.068);
    plankAccent = vec3(0.045, 0.062, 0.12);
    beamCol = vec3(0.012, 0.016, 0.035);
    skyTop = vec3(0.02, 0.04, 0.14);
    skyBot = vec3(0.14, 0.28, 0.56);
    sunCol = vec3(0.32, 0.54, 0.96);
  } else if (mood == 3) {
    // Cool misty morning dawn
    plankBase = vec3(0.055, 0.052, 0.072);
    plankAccent = vec3(0.11, 0.095, 0.115);
    beamCol = vec3(0.030, 0.026, 0.038);
    skyTop = vec3(0.20, 0.34, 0.62);
    skyBot = vec3(0.95, 0.72, 0.58);
    sunCol = vec3(0.88, 0.78, 0.66);
  } else {
    // Classic warm sunlit golden-morning barn
    plankBase = vec3(0.095, 0.048, 0.022);
    plankAccent = vec3(0.185, 0.098, 0.044);
    beamCol = vec3(0.048, 0.024, 0.011);
    skyTop = vec3(0.24, 0.52, 0.88);
    skyBot = vec3(1.12, 0.90, 0.52);
    sunCol = vec3(1.22, 0.92, 0.44);
  }

  // Subtle cool shift when grain freezes the timer
  if (frozen > 0.01) {
    plankBase = mix(plankBase, vec3(0.03, 0.08, 0.13), 0.32 * frozen);
    sunCol = mix(sunCol, vec3(0.45, 0.95, 1.35), 0.45 * frozen);
  }

  // Weathered vertical oak planks with procedural grain & seams
  float plankW = 58.0;
  float plankIdx = floor(sp.x / plankW);
  float pf = fract(sp.x / plankW);
  float plankTone = hash21(vec2(plankIdx, 3.7));
  float grain = fbm4(vec2(sp.x * 0.14 + plankIdx * 5.1, sp.y * 0.018));
  float fineGrain = vnoise(vec2(sp.x * 0.65, sp.y * 0.045));
  float seam = mstep(0.045, 0.0, min(pf, 1.0 - pf));
  float plankShade = 0.72 + 0.42 * plankTone + (grain - 0.5) * 0.24 + (fineGrain - 0.5) * 0.06;
  vec3 wall = mix(plankBase, plankAccent, smoothstep(0.22, 0.82, grain)) * plankShade;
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
    float bGrain = vnoise(vec2(sp.x * 0.03, sp.y * 0.35));
    wall = beamCol * (0.85 + 0.35 * bGrain);
  }

  // Two arched hayloft windows showing drifting sky & glowing sun/moon
  vec2 winCenters[2] = vec2[2](vec2(275.0, 566.0), vec2(749.0, 566.0));
  float winMaskTotal = 0.0;
  for (int wi = 0; wi < 2; wi++) {
    vec2 wc = winCenters[wi];
    vec2 rel = sp - wc;
    bool inRect = (abs(rel.x) < 56.0 && rel.y > -74.0 && rel.y <= 14.0);
    bool inArch = (rel.y > 14.0 && length(rel - vec2(0.0, 14.0)) < 56.0);
    if (inRect || inArch) {
      float wy = clamp((rel.y + 74.0) / 144.0, 0.0, 1.0);
      vec3 wSky = mix(skyBot, skyTop, pow(wy, 0.85));
      float cloud = fbm4(vec2(rel.x * 0.02 + t * 0.08 + float(wi) * 3.1, wy * 3.2));
      wSky += vec3(0.24, 0.22, 0.20) * smoothstep(0.45, 0.82, cloud);
      // Moon disc at midnight
      if (mood == 2 && wi == 0) {
        float md = length(rel - vec2(-14.0, 22.0));
        wSky += vec3(0.95, 1.0, 1.2) * mstep(18.0, 12.0, md);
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
    float frameDist = abs(length(vec2(rel.x, max(0.0, rel.y - 14.0))) - 59.0);
    if (rel.y > -76.0 && frameDist < 6.0 && rel.y > 10.0) {
      wall = beamCol * 1.1;
    }
  }

  // Soft glowing danger pulse along edges if Mother Duck is loose
  if (duckDanger > 0.01) {
    float pulse = 0.5 + 0.5 * sin(t * 5.0);
    float rimDist = min(min(sp.x, res.x - sp.x), min(sp.y, res.y - sp.y));
    wall += vec3(0.55, 0.08, 0.03) * exp(-rimDist / 120.0) * (0.28 + 0.25 * pulse) * duckDanger;
  }

  // Volumetric diagonal sun/moonlight shafts from both arched windows
  vec3 shafts = vec3(0.0);
  for (int wi = 0; wi < 2; wi++) {
    vec2 wc = winCenters[wi] + vec2(0.0, 10.0);
    vec2 dir = normalize(vec2(0.42, -0.91));
    vec2 v = sp - wc;
    float along = dot(v, dir);
    float across = dot(v, vec2(-dir.y, dir.x));
    if (along > -20.0) {
      float halfW = 54.0 + along * 0.18;
      float beam = mstep(halfW, halfW * 0.25, abs(across));
      float fade = smoothstep(-20.0, 35.0, along) * exp(-along / 490.0);
      float shimmer = 0.86 + 0.14 * fbm4(vec2(across * 0.04 + t * 0.15, along * 0.01));
      shafts += sunCol * beam * fade * shimmer * 0.22;
    }
  }
  wall += shafts * (1.0 - winMaskTotal * 0.65);

  // Dynamic HDR radial point lights (hanging lanterns, Harry halo, glowing eggs, Mother Duck)
  vec3 lit = vec3(0.0);
  for (int i = 0; i < 8; i++) {
    if (lightPos(i).w > 0.5) {
      vec2 lp = lightPos(i).xy;
      float rad = max(10.0, lightPos(i).z);
      float d = length(sp - lp);
      float fall = exp(-(d * d) / (rad * rad * 0.36));
      lit += lightCol(i).rgb * fall;
    }
  }
  wall += lit * (0.42 + 0.58 * (1.0 - beamMask));

  // Gentle floating background straw/warmth tint at very bottom of barn
  float floorBounce = exp(-max(0.0, sp.y - 24.0) / 140.0);
  wall += sunCol * floorBounce * 0.045;

  colour = vec4(max(wall, vec3(0.0)), 1.0);
}`;

export const composite = `void main() {
  if (int(a.x + 0.5) == 2) {          // BBC Micro: straight from the sprites
    colour = vec4(drawn(scene, uv).rgb, 1.0);
    return;
  }
  vec2 at = clamp(uv + twist.xy, vec2(0.0), vec2(1.0)), d = uv - 0.5;
  vec3 c = aces((drawn(scene, at).rgb + drawn(bloom, at).rgb * twist.z) * 1.12);      // a slight warm lift
  c *= clamp(1.0 - dot(d, d) * twist.w, 0.55, 1.0);
  colour = vec4(mix(c, flash.rgb, clamp(flash.w, 0.0, 0.85)), 1.0);
}`;
