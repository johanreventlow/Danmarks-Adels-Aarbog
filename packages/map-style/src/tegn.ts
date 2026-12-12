// Kortets segl som selvstændige SVG-er (spor 4, mål 1: »B · Segl«).
// Egen indgang (`@daa/map-style/tegn`): må kun importere @daa/theme og ./farver, så grundkortbiblioteket
// (@protomaps/basemaps) ikke havner i web-startbundtet. Tegnene er tegnet som stier, ikke som skrift,
// fordi kortets glyphs ikke bruges til billederne.
import { color } from '@daa/theme';
import { PAPIR } from './farver';

/** Samme strenge som core's KortLag (kopieret med vilje: kortpakken må ikke importere @daa/core). */
export type SeglLag = 'foedsel' | 'vielse' | 'doed' | 'begravelse' | 'gods';
export type SeglArt = SeglLag | 'samlet';
export type SeglVariant = 'fuld' | 'hul' | 'graa' | 'graa-hul';

export const SEGL_ARTER: readonly SeglArt[] = ['foedsel', 'vielse', 'doed', 'begravelse', 'gods', 'samlet'];
export const SEGL_VARIANTER: readonly SeglVariant[] = ['fuld', 'hul', 'graa', 'graa-hul'];

/** Seglets side i CSS-px. */
export const SEGL_PX = 26;
/** Det samlede segls side i CSS-px (heltal, så rasteriseringen ikke bliver uskarp). */
export const SEGL_SAMLET_PX = 32;
/** Små tegn over det samlede segl. */
export const MINITEGN_PX = 12;

export const seglId = (art: SeglArt, variant: SeglVariant): string => `segl-${art}-${variant}`;
export const minitegnId = (lag: SeglLag): string => `minitegn-${lag}`;

const HVID = '#ffffff';

interface Maling {
  fyld: string;
  kant: string;
  tegn: string;
  opacity: number;
}

function maling(variant: SeglVariant): Maling {
  switch (variant) {
    case 'fuld':
      return { fyld: color.bordeaux, kant: PAPIR, tegn: HVID, opacity: 1 };
    case 'hul':
      return { fyld: PAPIR, kant: color.bordeaux, tegn: color.bordeaux, opacity: 1 };
    case 'graa':
      return { fyld: color.inkMuted, kant: PAPIR, tegn: HVID, opacity: 0.6 };
    case 'graa-hul':
      return { fyld: PAPIR, kant: color.inkMuted, tegn: color.inkMuted, opacity: 0.6 };
  }
}

const fmt = (n: number): string => String(Math.round(n * 100) / 100);

/** Tegnet for et lag, centreret i (cx, cy); `r` er tegnets halve udstrækning. */
function tegn(lag: SeglLag, cx: number, cy: number, r: number, farve: string, linje: number): string {
  const s = `stroke="${farve}" stroke-width="${fmt(linje)}" stroke-linecap="round" fill="none"`;
  switch (lag) {
    case 'foedsel': {
      // ✱: tre streger gennem midten
      const d: string[] = [];
      for (const v of [90, 30, -30]) {
        const a = (v * Math.PI) / 180;
        const dx = Math.cos(a) * r;
        const dy = Math.sin(a) * r;
        d.push(`M${fmt(cx - dx)} ${fmt(cy - dy)}L${fmt(cx + dx)} ${fmt(cy + dy)}`);
      }
      return `<path d="${d.join('')}" ${s}/>`;
    }
    case 'vielse': {
      // ⚭: to sammenlåste ringe
      const rr = r * 0.62;
      const o = r * 0.42;
      return `<circle cx="${fmt(cx - o)}" cy="${fmt(cy)}" r="${fmt(rr)}" ${s}/><circle cx="${fmt(cx + o)}" cy="${fmt(cy)}" r="${fmt(rr)}" ${s}/>`;
    }
    case 'doed':
      // †
      return `<path d="M${fmt(cx)} ${fmt(cy - r)}V${fmt(cy + r)}M${fmt(cx - r * 0.55)} ${fmt(cy - r * 0.4)}H${fmt(cx + r * 0.55)}" ${s}/>`;
    case 'begravelse': {
      // † over en lav gravhøj (bue)
      const top = cy - r;
      const bund = cy + r * 0.55;
      const kors = `M${fmt(cx)} ${fmt(top)}V${fmt(cy + r * 0.1)}M${fmt(cx - r * 0.45)} ${fmt(top + r * 0.45)}H${fmt(cx + r * 0.45)}`;
      const hoej = `M${fmt(cx - r)} ${fmt(bund)}Q${fmt(cx)} ${fmt(cy - r * 0.25)} ${fmt(cx + r)} ${fmt(bund)}`;
      return `<path d="${kors}${hoej}" ${s}/>`;
    }
    case 'gods':
      // Gods tegnes af seglet selv (prik + vimpel); som minitegn en lille vimpel
      return `<path d="M${fmt(cx - r * 0.5)} ${fmt(cy + r)}V${fmt(cy - r)}" ${s}/><path d="M${fmt(cx - r * 0.5)} ${fmt(cy - r)}L${fmt(cx + r)} ${fmt(cy - r * 0.45)}L${fmt(cx - r * 0.5)} ${fmt(cy + r * 0.1)}Z" fill="${color.gold}" stroke="${color.goldInk}" stroke-width="${fmt(linje * 0.5)}" stroke-linejoin="round"/>`;
  }
}

// Billederne registreres i MapLibre med pixelRatio: 2, så width/height er det dobbelte af CSS-størrelsen
// (rasteriseres i dobbelt opløsning), mens viewBox forbliver i CSS-px, så tegningen er uændret.
const svgOmslag = (px: number, indhold: string, opacity: number): string => {
  const g = opacity < 1 ? `<g opacity="${opacity}">${indhold}</g>` : indhold;
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${fmt(px * 2)}" height="${fmt(px * 2)}" viewBox="0 0 ${fmt(px)} ${fmt(px)}">${g}</svg>`;
};

/** Komplet SVG for et segl. Seglets cirkel er altid første `<circle>`. */
export function seglSvg(art: SeglArt, variant: SeglVariant): string {
  const m = maling(variant);
  if (art === 'samlet') {
    const px = SEGL_SAMLET_PX;
    const c = px / 2;
    const guld = variant === 'graa' || variant === 'graa-hul' ? color.inkMuted : color.gold;
    const kant = variant === 'hul' ? color.bordeaux : guld;
    const cirkel = `<circle cx="${fmt(c)}" cy="${fmt(c)}" r="${fmt(c - 2)}" fill="${m.fyld}" stroke="${kant}" stroke-width="2.4"/>`;
    // hule varianter får en guldring indeni, så de stadig er genkendelige som samlet
    const ring =
      variant === 'hul' ? `<circle cx="${fmt(c)}" cy="${fmt(c)}" r="${fmt(c - 5)}" fill="none" stroke="${color.gold}" stroke-width="1"/>` : '';
    return svgOmslag(px, cirkel + ring, m.opacity);
  }
  const c = SEGL_PX / 2;
  if (art === 'gods') {
    const pind = `<path d="M${fmt(c)} ${fmt(c)}V1.5" stroke="${color.goldInk}" stroke-width="1.3" stroke-linecap="round" fill="none"/>`;
    const vimpel = `<path d="M${fmt(c)} 1.5L${fmt(c + 9)} 5L${fmt(c)} 8.5Z" fill="${color.gold}" stroke="${color.goldInk}" stroke-width="0.7" stroke-linejoin="round"/>`;
    const prik = `<circle cx="${fmt(c)}" cy="${fmt(c)}" r="6.2" fill="${m.fyld}" stroke="${m.kant}" stroke-width="1.8"/>`;
    return svgOmslag(SEGL_PX, pind + vimpel + prik, m.opacity);
  }
  const cirkel = `<circle cx="${fmt(c)}" cy="${fmt(c)}" r="${fmt(c - 1.6)}" fill="${m.fyld}" stroke="${m.kant}" stroke-width="1.8"/>`;
  return svgOmslag(SEGL_PX, cirkel + tegn(art, c, c, 5.2, m.tegn, 1.7), m.opacity);
}

/** Lille bordeaux tegn uden segl, til at stå over det samlede segl. */
export function minitegnSvg(lag: SeglLag): string {
  const c = MINITEGN_PX / 2;
  return svgOmslag(MINITEGN_PX, tegn(lag, c, c, 3.6, color.bordeaux, 1.3), 1);
}

export function svgDataUrl(svg: string): string {
  return `data:image/svg+xml;charset=utf-8,${encodeURIComponent(svg)}`;
}
