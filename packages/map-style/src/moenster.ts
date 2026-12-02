// Træmønster til skov: fire små træer på en 16×16-flade, forskudt i to rækker, så skoven står tæt
// (PE 2/12 efter preview: »kan træerne stå tættere?«). Rastreres til 32 px og registreres med
// pixelRatio 2, så det står som 16 px på kortet.
const TRAE = (x: number, y: number) =>
  `<path d="M${x} ${y + 1.6}V${y + 3.8}"/><circle cx="${x}" cy="${y}" r="1.7" fill="rgba(61,56,47,0.28)"/>`;

export const TRAE_MOENSTER = {
  navn: 'traer',
  svg:
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16" width="32" height="32">' +
    '<g fill="none" stroke="#221f1a" stroke-width="0.6" stroke-linecap="round" stroke-linejoin="round">' +
    TRAE(4, 2.5) +
    TRAE(12, 2.5) +
    TRAE(0, 10.5) +
    TRAE(8, 10.5) +
    TRAE(16, 10.5) +
    '</g></svg>',
  pixelRatio: 2,
} as const;
