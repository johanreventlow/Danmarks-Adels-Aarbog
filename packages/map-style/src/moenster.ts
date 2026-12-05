// Træmønster til skov: fire små træer på en 16×16-flade, forskudt i to rækker, så skoven står tæt
// (PE 2/12 efter preview: »kan træerne stå tættere?«). Rastreret til 128×128 px ved alle zoomtrin.
const TRAE = (x: number, y: number) =>
  `<path d="M${x} ${y + 1.6}V${y + 3.8}"/><circle cx="${x}" cy="${y}" r="1.7" fill="rgba(61,56,47,0.28)"/>`;

const svg =
  '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16" width="128" height="128">' +
  '<g fill="none" stroke="#221f1a" stroke-width="0.6" stroke-linecap="round" stroke-linejoin="round">' +
  TRAE(4, 2.5) +
  TRAE(12, 2.5) +
  TRAE(0, 10.5) +
  TRAE(8, 10.5) +
  TRAE(16, 10.5) +
  '</g></svg>';

export const TRAE_MOENSTRE: readonly { navn: string; svg: string; pixelRatio: number; zoom: number }[] =
  [8, 9, 10, 11, 12, 13].map((zoom) => {
    const logisk = Math.round(16 * 1.3 ** (zoom - 8));
    return { navn: `traer-z${zoom}`, svg, pixelRatio: 128 / logisk, zoom };
  });
