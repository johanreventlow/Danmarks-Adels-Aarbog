// G: træstik (hvid-linje). Samme formler som methods/wood-engraving.ts — hold dem ens.
export const woodEngravingShader = `
uniform float u_angle;
uniform float u_curvature;
uniform float u_waveLength;
uniform float u_followForm;
uniform float u_maxCut;
uniform float u_edgeHold;
uniform float u_whiteThreshold;

const float TAU = 6.283185307179586;

float phaseAt(vec2 p, vec2 normal, float wave) {
  float along = dot(p, vec2(-normal.y, normal.x));
  return dot(p, normal) / u_spacing + u_curvature * sin(along * wave);
}

vec2 patternAt(vec2 p, vec2 tones) {
  float light = tones.x;
  float form = 2.5 * u_followForm;
  float formPhase = tones.y * form;
  // Samme differens over én pixel som på CPU. Teksturen klampes ved kanten.
  vec2 formDelta = (vec2(readTones(p + vec2(1, 0)).y, readTones(p + vec2(0, 1)).y) - tones.y) * form;
  float wave = TAU / u_waveLength;
  vec2 normal = direction(u_angle);
  float phase = phaseAt(p, normal, wave);
  vec2 delta = vec2(phaseAt(p + vec2(1, 0), normal, wave), phaseAt(p + vec2(0, 1), normal, wave)) - phase + formDelta;
  float edge = READ(u_source, p / u_size).b;
  float cutWidth = u_maxCut * pow(light, 1.2) * (1.0 - u_edgeHold * min(1.0, edge * 2.5));
  float cut = max(lineCoverage(phase + formPhase, cutWidth, delta),
    smoothstep(u_whiteThreshold, u_whiteThreshold + 0.06, light));
  return vec2(1.0 - cut, patternWeight(delta));
}
`;
