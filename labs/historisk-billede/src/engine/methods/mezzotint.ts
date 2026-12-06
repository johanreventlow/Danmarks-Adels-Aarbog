import { GRAIN_PERIOD, uniformize } from './grain';
import { patternWeight, smoothstep, valueNoise } from './line-math';
import { lineParamsKey, renderLines } from './line-renderer';
import type { LinePattern } from './line-renderer';
import type { MethodDescriptor, MezzotintSettings } from '../types';

// Mezzotinte (sortkunst): hele pladen er rued med en »vugge«, så den trykker fløjlssort; lyset skrabes frem.
// Kornet er summen af R drejede, aflange valueNoise-lag (vuggens retninger) plus et fint pixelkorn, gjort
// tilnærmet ensfordelt 0–1 (grain.ts). Blækket er en blød tærskel mod kornet:
//   light' = light^(1 + 0.4·shadowDepth) · smoothstep(0, 0.08, light)   (dybere skygger)
//   ink    = smoothstep(light' − aa, light' + aa, grain), aa = 0.04 + 0.4·softness
//   light > 0.95 er rent papir; light < 0.03 er rent blæk (blød overgang op til 0.08).
// Dækningen bliver ca. 1 − light' — uden streger og uden periode.
function mezzotintPattern(settings: MezzotintSettings): LinePattern {
  const { grainSize: size, softness, shadowDepth, edgeStrength, minPeriodPx } = settings;
  const rockers = Math.min(4, Math.max(1, Math.round(settings.rockerAngles)));
  // Mild skyggekurve og bred tærskel: på skærm skal mezzotinte læses som jævn, fløjlsagtig tone med kornstruktur,
  // ikke som binær støj (en hård tærskel mod groft korn ødelægger ansigtstræk).
  const curve = 1 + 0.4 * shadowDepth;
  const aa = 0.04 + 0.4 * softness;
  const grainMix = 1 - 0.7 * softness;
  const angles = Array.from({ length: rockers }, (_, k) => (k + 0.5) * Math.PI / rockers + 0.3);
  const rotations = angles.map(angle => [Math.cos(angle), Math.sin(angle)] as const);

  const rawGrain = (x: number, y: number) => {
    let sum = 0;
    rotations.forEach(([cos, sin], k) => {
      // Aflange korn: længere langs vuggeretningen end på tværs.
      sum += valueNoise((x * cos + y * sin) / (size * 1.7) + 17.3 * k, (-x * sin + y * cos) / (size * 0.75) + 5.1 * k);
    });
    return 0.72 * (sum / rockers) + 0.28 * valueNoise(x / (size * 0.6) + 91.7, y / (size * 0.6) + 37.9);
  };
  const weight = patternWeight(minPeriodPx, 1 / (GRAIN_PERIOD * size), 0);

  return {
    id: 'mezzotint', edgeStrength, formRadiusPx: 0, wash: settings.wash, washColor: settings.washColor,
    washGrain: settings.washGrain,
    // Ingen GLSL; u_spacing bruges kun til størrelsesvægten (antal korn på tværs af billedet).
    uniforms: { u_spacing: size },
    createSampler: (_, { toned }) => {
      const uniform = uniformize(rawGrain);
      return (x, y, index) => {
        const light = toned[index];
        const lifted = Math.min(1, light ** curve * smoothstep(0, 0.08, light));
        const grain = uniform(rawGrain(x, y));
        // Kornet blandes med den jævne tone (1 − light'): grainMix = 1 − 0,7·softness. Ren tærskel (softness 0) giver
        // binær støj på skærm; mezzotintens fløjl er en jævn tone med kornstruktur.
        const dark = (1 - grainMix) * (1 - lifted) + grainMix * smoothstep(lifted - aa, lifted + aa, grain);
        const ink = Math.max(dark, 1 - smoothstep(0.03, 0.08, light)) * (1 - smoothstep(0.88, 0.95, light));
        return { ink, weight };
      };
    },
  };
}

export const mezzotint: MethodDescriptor = {
  id: 'mezzotint', letter: 'H', title: 'Mezzotinte', kind: 'canvas', available: true,
  description: 'Sortkunst fra 1700-tallet: en rueret plade, der trykker fløjlssort, med lys skrabet frem som bløde overgange uden streger.',
  paramsKey: settings => lineParamsKey(settings, 'mezzotint'),
  // Kornstørrelsen angives i CSS-px og skaleres med DPR.
  renderToCanvas: (source, settings, width, dpr, mode) => {
    const s = settings.methods.mezzotint;
    return renderLines(source, settings, width, dpr, mezzotintPattern({ ...s, grainSize: s.grainSize * dpr }), mode);
  },
};
