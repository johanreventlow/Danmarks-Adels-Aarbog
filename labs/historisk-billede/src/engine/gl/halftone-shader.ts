// J: rastertryk (AM-raster). Samme formler som methods/halftone.ts — hold dem ens.
// u_spot = (wu, wv); u_remapA/B = polynomiets koefficienter c1, c3, c5 / c7, c9, c11.
export const halftoneShader = `
uniform float u_angle;
uniform float u_dotGain;
uniform vec2 u_spot;
uniform vec3 u_remapA;
uniform vec3 u_remapB;

const float TAU = 6.283185307179586;
const float PI = 3.141592653589793;

float spotThreshold(float area) {
  float d = area - 0.5;
  float d2 = d * d;
  float sum = u_remapB.z;
  sum = u_remapB.y + d2 * sum;
  sum = u_remapB.x + d2 * sum;
  sum = u_remapA.z + d2 * sum;
  sum = u_remapA.y + d2 * sum;
  sum = u_remapA.x + d2 * sum;
  return 0.5 + d * sum;
}

vec2 patternAt(vec2 p, vec2 tones) {
  float angle = radians(u_angle);
  float c = cos(angle);
  float s = sin(angle);
  vec2 g = vec2(p.x * c + p.y * s, -p.x * s + p.y * c) / u_spacing;
  vec2 cell = floor(g);
  vec2 uv = TAU * (g - cell - 0.5);
  vec2 middle = cell + 0.5;
  vec2 center = vec2(middle.x * c - middle.y * s, middle.x * s + middle.y * c) * u_spacing;
  // Lyset aflæses i cellens midte (nærmeste texel, klampet ved kanten som på CPU).
  vec2 texel = clamp(floor(center), vec2(0.0), u_size - 1.0) + 0.5;
  float dark = 1.0 - readTones(texel).y;
  float area = clamp(dark + u_dotGain * 4.0 * dark * (1.0 - dark), 0.0, 1.0);
  float spot = 0.5 - 0.5 * (u_spot.x * cos(uv.x) + u_spot.y * cos(uv.y));
  float dFx = PI * u_spot.x * sin(uv.x);
  float dFy = PI * u_spot.y * sin(uv.y);
  float spotX = (dFx * c - dFy * s) / u_spacing;
  float spotY = (dFx * s + dFy * c) / u_spacing;
  float aa = clamp(0.5 * (abs(spotX) + abs(spotY)), 0.0005, 0.5);
  float dotInk = smoothstep(-aa, aa, spotThreshold(area) - spot);
  float ink = max(dotInk * smoothstep(0.0, 0.02, area), smoothstep(0.98, 1.0, area));
  return vec2(ink, patternWeight(vec2(1.0 / u_spacing, 0.0)));
}
`;
