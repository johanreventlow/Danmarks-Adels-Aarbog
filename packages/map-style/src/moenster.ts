// Træmønster til skov: to små træer på en 16×16-flade (som prototypens tegn('traer')).
// Rastreres til 32 px og registreres med pixelRatio 2, så det står som 16 px på kortet.
const TRAE = (x: number, y: number) =>
  `<path d="M${x} ${y + 2}V${y + 5}"/><circle cx="${x}" cy="${y}" r="2.3" fill="rgba(61,56,47,0.28)"/>`;

export const TRAE_MOENSTER = {
  navn: 'traer',
  svg:
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16" width="32" height="32">' +
    '<g fill="none" stroke="#221f1a" stroke-width="0.7" stroke-linecap="round" stroke-linejoin="round">' +
    TRAE(4, 3) +
    TRAE(12, 11) +
    '</g></svg>',
  pixelRatio: 2,
} as const;
