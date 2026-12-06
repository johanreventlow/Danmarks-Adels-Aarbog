import { engravingShader } from './engraving-shader';
import { halftoneShader } from './halftone-shader';
import { hatchShader } from './hatch-shader';
import { woodEngravingShader } from './wood-engraving-shader';

// Metoder med GLSL. Øvrige linjemetoder (CPU-only) tegnes altid af CPU-stien.
export type GlMethodId = 'hatch' | 'engraving' | 'woodEngraving' | 'halftone';
export type LineMethodId = GlMethodId | 'mezzotint' | 'lithograph';

const shaders: Record<GlMethodId, string> = {
  hatch: hatchShader, engraving: engravingShader, woodEngraving: woodEngravingShader, halftone: halftoneShader,
};

export const hasGlShader = (id: LineMethodId): id is GlMethodId => id in shaders;

export function vertexShader(webgl2: boolean): string {
  return `${webgl2 ? '#version 300 es\nin' : 'attribute'} vec2 a_position;
void main() { gl_Position = vec4(a_position, 0.0, 1.0); }`;
}

export function fragmentShader(id: GlMethodId, webgl2: boolean): string {
  const version = webgl2 ? '#version 300 es' : '#extension GL_OES_standard_derivatives : enable';
  const outputs = webgl2 ? '#define READ texture\nout vec4 color;\n#define OUTPUT color' : '#define READ texture2D\n#define OUTPUT gl_FragColor';
  return `${version}
precision highp float;
${outputs}
uniform sampler2D u_tones;
uniform sampler2D u_source;
uniform sampler2D u_palette;
uniform vec2 u_size;
uniform float u_spacing;
uniform float u_lineWidth;
uniform float u_minPeriod;
uniform float u_sizeWeight;
uniform float u_edgeStrength;
uniform float u_inkIntensity;
uniform float u_opacity;
uniform float u_wash;
uniform float u_washGrain;
uniform float u_washGrainPx;
uniform vec3 u_washPaper;
uniform vec3 u_washColor;

float unpack16(vec2 bytes) {
  return dot(bytes, vec2(65280.0, 255.0)) / 65535.0;
}

vec2 readTones(vec2 p) {
  vec4 bytes = READ(u_tones, p / u_size);
  return vec2(unpack16(bytes.rg), unpack16(bytes.ba));
}

float hashCell(vec2 cell) {
  vec2 v = mod(cell, 251.0);
  return mod(v.x * v.x + v.y * v.y + 37.0 * v.x * v.y + 17.0 * v.x + 71.0 * v.y, 251.0) / 250.0;
}

float valueNoise(vec2 p) {
  vec2 cell = floor(p);
  vec2 f = smoothstep(vec2(0), vec2(1), fract(p));
  float a = mix(hashCell(cell), hashCell(cell + vec2(1, 0)), f.x);
  float b = mix(hashCell(cell + vec2(0, 1)), hashCell(cell + vec2(1, 1)), f.x);
  return mix(a, b, f.y);
}

vec2 direction(float degrees) {
  float angle = radians(mod(degrees, 360.0));
  return vec2(sin(angle), -cos(angle));
}

float strokeBand(float distance, float halfWidth, float aa) {
  return smoothstep(-halfWidth - aa, -halfWidth + aa, distance)
    - smoothstep(halfWidth - aa, halfWidth + aa, distance);
}

float lineCoverage(float phase, float width, vec2 delta) {
  float distanceToLine = abs(fract(phase) - 0.5);
  // L1-differensen i fasen er pixelfodaftrykket (fwidth).
  float aa = clamp(0.5 * (abs(delta.x) + abs(delta.y)), 0.00001, 0.5);
  return clamp(strokeBand(distanceToLine, 0.5 * width, aa)
    + strokeBand(1.0 - distanceToLine, 0.5 * width, aa), 0.0, 1.0);
}

float patternWeight(vec2 delta) {
  // u_sizeWeight: få linjer på tværs af billedet → tone i stedet for mønster (se line-renderer.ts).
  return u_sizeWeight * smoothstep(u_minPeriod, u_minPeriod + 1.0, 1.0 / max(0.00001, length(delta)));
}

float overInk(float a, float b) { return a + b - a * b; }

${shaders[id]}

vec3 palette(float value, float row) {
  // Første og sidste sampel rammer texelcentrene i den samme LUT som på CPU.
  return READ(u_palette, vec2((clamp(value, 0.0, 1.0) * 255.0 + 0.5) / 256.0, row)).rgb;
}

void main() {
  vec2 p = vec2(gl_FragCoord.x, u_size.y - gl_FragCoord.y);
  vec4 source = READ(u_source, p / u_size);
  if (source.a == 0.0) {
    OUTPUT = vec4(0.0);
    return;
  }
  vec2 pattern = patternAt(p, readTones(p));
  float ink = clamp(max(pattern.x, source.b * u_edgeStrength) * u_inkIntensity, 0.0, 1.0);
  // Lavering: samme formel som CPU-stien (se line-renderer.ts). Med u_wash = 0 er shift 0.
  float luma = unpack16(source.rg);
  float shadow = pow(max(1.0 - luma, 0.0), 0.8);
  float washAmount = u_wash * shadow;
  if (u_washGrain > 0.0 && washAmount > 0.0) {
    // Akvatinte-korn: samme maske som CPU (washGrainMask i line-renderer.ts).
    vec2 grainCell = floor(p / u_washGrainPx);
    float h = fract(hashCell(grainCell) + 0.61803 * hashCell(grainCell.yx + vec2(101.0, 53.0)));
    washAmount *= 1.0 + (smoothstep(h - 0.12, h + 0.12, shadow) - 1.0) * u_washGrain;
  }
  vec3 shift = washAmount * (u_washColor - u_washPaper);
  vec3 tone = palette(luma, 0.75) + luma * shift;
  vec3 stroke = palette(1.0 - ink, 0.25) + (1.0 - ink) * shift;
  OUTPUT = vec4(mix(tone, stroke, pattern.y), source.a * u_opacity);
}`;
}
