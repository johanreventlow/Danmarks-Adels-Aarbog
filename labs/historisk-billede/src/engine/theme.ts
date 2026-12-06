// Billedernes farver = adelsårbogens tema. Indstillingerne gemmer kun tokennavne; hex-værdierne slås op her
// i packages/theme (via ../theme), så et ændret tema flytter både brugerfladen og billederne.
import { color } from '../theme';
import type { ColorToken } from '../theme';
import { hexToRgb } from './color';
import type { GlobalSettings } from './types';

// Fladen billedet ligger på. »Papirfarven« er fladens farve; ved mørk flade tegnes billedet som et tryk
// på lyst papir (surfaceRaised) og vises som indsat tryk — se printPaper/effectiveBlend.
export const SURFACES = ['raised', 'ground', 'sunken', 'inverse'] as const;
export type Surface = typeof SURFACES[number];

export const SURFACE_TOKENS: Record<Surface, ColorToken> = {
  raised: 'surfaceRaised', ground: 'surfaceGround', sunken: 'surfaceSunken', inverse: 'surfaceInverse',
};
export const SURFACE_NAMES: Record<Surface, string> = {
  raised: 'Hævet flade', ground: 'Sidebund', sunken: 'Fordybet flade', inverse: 'Mørk flade',
};

// Blæk: temaets mørke farver. bordeaux er slægtens farve.
export const INK_TOKENS = ['ink', 'inkSecondary', 'goldInk', 'bordeaux'] as const;
export type InkToken = typeof INK_TOKENS[number];

// Lavering og litografiens tonplade.
export const WASH_TOKENS = ['gold', 'goldInk', 'inkMutedOnInverse', 'surfaceSunken', 'bordeauxTint'] as const;
export type WashToken = typeof WASH_TOKENS[number];

// Gradientkortets stopfarver: temaets tekst-, accent- og flade-farver samt »paper« = fladens farve.
export const STOP_TOKENS = [
  'ink', 'inkSecondary', 'inkMuted', 'inkMutedOnInverse', 'goldInk', 'gold', 'bordeaux', 'bordeauxTint',
  'surfaceSunken', 'surfaceGround', 'surfaceRaised', 'paper',
] as const;
export type StopToken = typeof STOP_TOKENS[number];

export type ThemeColor = InkToken | WashToken | Exclude<StopToken, 'paper'>;

// Alle valgbare tokens (undtagen »paper«) er #rrggbb-farver i temaet.
export const themeHex = (token: ThemeColor): string => color[token];

// Papiret billedet er trykt på. På mørk flade er det surfaceRaised (indsat tryk), ellers fladens egen farve.
export const printPaper = (background: Surface): string =>
  color[SURFACE_TOKENS[background === 'inverse' ? 'raised' : background]];
export const paperHex = (global: Pick<GlobalSettings, 'background'>): string => printPaper(global.background);
export const inkHex = (global: Pick<GlobalSettings, 'ink'>): string => color[global.ink];
export const surfaceHex = (background: Surface): string => color[SURFACE_TOKENS[background]];
export const stopHex = (token: StopToken, global: Pick<GlobalSettings, 'background'>): string =>
  token === 'paper' ? paperHex(global) : color[token];

// Multiply mod en mørk bund giver ingen mening, så et tryk på mørk flade blandes normalt.
export const effectiveBlend = (global: Pick<GlobalSettings, 'blend' | 'background'>): 'normal' | 'multiply' =>
  global.background === 'inverse' ? 'normal' : global.blend;

// Nærmeste temafarve (euklidisk afstand i sRGB) blandt tokens med en #rrggbb-farve; bruges til gamle hex-filer.
export function nearestToken<T extends string>(hex: string, options: readonly T[], hexOf: (token: T) => string | undefined): T {
  const target = hexToRgb(hex);
  let best = options[0];
  let bestDistance = Infinity;
  for (const option of options) {
    const candidate = hexOf(option);
    if (!candidate) continue;
    const rgb = hexToRgb(candidate);
    const distance = (rgb[0] - target[0]) ** 2 + (rgb[1] - target[1]) ** 2 + (rgb[2] - target[2]) ** 2;
    if (distance < bestDistance) { best = option; bestDistance = distance; }
  }
  return best;
}
