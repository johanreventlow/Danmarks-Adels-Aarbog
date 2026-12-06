export const engravingShader = `
uniform float u_angle;
uniform float u_curvature;
uniform float u_waveLength;
uniform float u_followForm;
uniform float u_crossThreshold;
uniform float u_crossAngle;
uniform float u_localContrast;
uniform float u_stipple;
uniform float u_printTexture;
uniform float u_ripple;
uniform vec2 u_rippleCenter;

const float TAU = 6.283185307179586;

vec2 rotateField(vec2 p, float wave) {
  if (u_ripple == 0.0) return p;
  vec2 center = u_rippleCenter * u_size;
  vec2 d = p - center;
  float radius = length(d);
  float twist = u_ripple * (0.25 * sin(radius * wave * 0.5) - 0.18 * radius / (u_waveLength + radius));
  float s = sin(twist);
  float c = cos(twist);
  return center + vec2(d.x * c - d.y * s, d.x * s + d.y * c);
}

float phaseAt(vec2 p, vec2 normal, float wave) {
  float along = dot(p, vec2(-normal.y, normal.x));
  return dot(p, normal) / u_spacing + u_curvature * sin(along * wave);
}

float dots(vec2 p, float light) {
  float amount = smoothstep(0.55, 0.72, light) * (1.0 - smoothstep(0.78, 0.95, light));
  float dotSpacing = max(3.5, u_spacing);
  vec2 cell = floor(p / dotSpacing);
  vec2 jitter = vec2(hashCell(cell), hashCell(cell + vec2(31, 17))) - 0.5;
  vec2 center = (cell + 0.5 + 0.24 * jitter) * dotSpacing;
  vec2 offset = p - center;
  float distanceToDot = length(offset);
  float radius = 0.95 * sqrt(amount * u_stipple);
  float aa = 0.5 * clamp((abs(offset.x) + abs(offset.y)) / max(distanceToDot, 0.00001), 1.0, 1.41421356237);
  return strokeBand(distanceToDot, radius, aa);
}

vec2 patternAt(vec2 p, vec2 tones) {
  float light = clamp(tones.x + u_localContrast * (tones.x - tones.y), 0.0, 1.0);
  float form = 2.5 * u_followForm;
  float formPhase = tones.y * form;
  // Samme differens over én pixel som på CPU. Teksturen klampes ved kanten.
  vec2 formDelta = (vec2(readTones(p + vec2(1, 0)).y, readTones(p + vec2(0, 1)).y) - tones.y) * form;
  float wave = TAU / u_waveLength;
  vec2 here = rotateField(p, wave);
  vec2 nextX = rotateField(p + vec2(1, 0), wave);
  vec2 nextY = rotateField(p + vec2(0, 1), wave);

  vec2 normal = direction(u_angle);
  float phase = phaseAt(here, normal, wave);
  vec2 delta = vec2(phaseAt(nextX, normal, wave), phaseAt(nextY, normal, wave)) - phase + formDelta;
  float ink = lineCoverage(phase + formPhase, u_lineWidth * pow(1.0 - light, 1.25), delta);
  float weight = patternWeight(delta);

  if (light < u_crossThreshold) {
    float shadow = clamp((u_crossThreshold - light) / u_crossThreshold, 0.0, 1.0);
    float gate = smoothstep(0.0, 0.15, shadow);
    vec2 crossNormal = direction(u_angle + u_crossAngle);
    float crossPhase = phaseAt(here, crossNormal, wave);
    vec2 crossDelta = vec2(phaseAt(nextX, crossNormal, wave), phaseAt(nextY, crossNormal, wave)) - crossPhase + formDelta;
    float crossInk = lineCoverage(crossPhase + formPhase + 0.25, 0.75 * u_lineWidth * shadow * gate, crossDelta);
    ink = overInk(ink, crossInk);
    weight = min(weight, 1.0 - gate * (1.0 - patternWeight(crossDelta)));
  }
  if (u_stipple > 0.0 && light > 0.55 && light < 0.95) ink = overInk(ink, dots(p, light));
  if (u_printTexture > 0.0) {
    float unevenInk = valueNoise(p / 37.0) - 0.5;
    float grain = hashCell(floor(p)) - 0.5;
    ink = clamp(ink * (1.0 + u_printTexture * (0.25 * unevenInk + 0.2 * grain)), 0.0, 1.0);
  }
  return vec2(ink, weight);
}
`;
