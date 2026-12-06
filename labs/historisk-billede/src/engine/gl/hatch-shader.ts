export const hatchShader = `
uniform float u_angle;
uniform float u_layerAngleStep;
uniform int u_layers;
uniform vec3 u_thresholds;
uniform float u_jitter;

float jitterAt(vec2 p) {
  return (valueNoise(p / (u_spacing * 5.0)) - 0.5) * 0.8 * u_jitter;
}

vec2 patternAt(vec2 p, vec2 tones) {
  float ink = 0.0;
  float weight = 1.0;
  float noise = u_jitter > 0.0 ? jitterAt(p) : 0.0;
  vec2 noiseDelta = u_jitter > 0.0 ? vec2(jitterAt(p + vec2(1, 0)), jitterAt(p + vec2(0, 1))) - noise : vec2(0);
  bool repeating = abs(sin(radians(2.0 * u_layerAngleStep))) < 0.00001;
  float halfPeriod = patternWeight(vec2(2.0 / u_spacing, 0.0));

  for (int k = 0; k < 4; k++) {
    if (k >= u_layers) break;
    float threshold = k == 0 ? 1.0 : k == 1 ? u_thresholds.x : k == 2 ? u_thresholds.y : u_thresholds.z;
    float darkness = clamp((threshold - tones.x) / max(threshold, 0.00001), 0.0, 1.0);
    if (darkness == 0.0) continue;
    vec2 normal = direction(u_angle + float(k) * u_layerAngleStep);
    float phase = dot(p, normal) / u_spacing + noise + (k >= 2 ? 0.5 : 0.0);
    vec2 delta = normal / u_spacing + noiseDelta;
    float gate = smoothstep(0.0, 0.12, darkness);
    ink = overInk(ink, lineCoverage(phase, u_lineWidth * darkness, delta) * gate);
    float period = patternWeight(delta);
    float effective = repeating && k >= 2 ? min(period, halfPeriod) : period;
    weight = min(weight, 1.0 - gate * (1.0 - effective));
  }

  return vec2(ink, min(weight, patternWeight(vec2(1.0 / u_spacing, 0.0))));
}
`;
