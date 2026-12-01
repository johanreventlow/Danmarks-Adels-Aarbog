// Farver og skrifter til DAA-kortet (1700-tals-papirstil). Konstanter fra den godkendte prototype;
// ink hentes fra designsystemet, så kortet følger resten af appen.
import { color } from '@daa/theme';

/** Jordfarven (papir). */
export const PAPIR = '#f8f3e6';

/** Fontstack-navne = glyph-mappenavne (ingen mellemrum). */
export const KORT_SKRIFTER = {
  normal: ['eb_garamond_regular'],
  kursiv: ['eb_garamond_italic'],
  halvfed: ['eb_garamond_semibold'],
} as const;

const BLAEK = color.ink; // #221f1a
const SEPIA = color.inkSecondary; // #3d382f

/** Overskrivninger af basemaps' »light«-flavor. */
export const KORT_FARVER = {
  background: '#ebe4d2',
  earth: PAPIR,
  water: '#ebe4d2',
  wood_a: '#efe8d6',
  wood_b: '#ebe3cf',
  park_a: '#f4eee0',
  park_b: '#efe8d6',
  scrub_a: '#f4eee0',
  scrub_b: '#efe8d6',
  sand: '#f3ecdb',
  beach: '#f3ecdb',
  glacier: PAPIR,
  landcover: {
    grassland: '#f6f0e2',
    barren: '#f6f0e2',
    urban_area: '#eee6d4',
    farmland: '#f6f0e2',
    glacier: PAPIR,
    scrub: '#f2ecdd',
    forest: '#ede6d3',
  },
  major: '#b9ad97',
  major_casing_early: '#b9ad97',
  major_casing_late: '#b9ad97',
  highway: '#8f826b',
  highway_casing_early: '#8f826b',
  highway_casing_late: '#8f826b',
  minor_a: PAPIR,
  minor_b: PAPIR,
  minor_casing: PAPIR,
  link: '#b9ad97',
  link_casing: '#b9ad97',
  bridges_major: '#b9ad97',
  bridges_highway: '#8f826b',
  railway: '#a89c86',
  boundaries: SEPIA,
  city_label: BLAEK,
  city_label_halo: PAPIR,
  state_label: SEPIA,
  state_label_halo: PAPIR,
  country_label: SEPIA,
  ocean_label: SEPIA,
  subplace_label: SEPIA,
  subplace_label_halo: PAPIR,
  // Skrift: også format-sektionerne i basemaps' stednavne bruger DAA-skrifterne.
  regular: KORT_SKRIFTER.normal[0],
  italic: KORT_SKRIFTER.kursiv[0],
  bold: KORT_SKRIFTER.halvfed[0],
};

export const KORT_BLAEK = BLAEK;
export const KORT_SEPIA = SEPIA;
