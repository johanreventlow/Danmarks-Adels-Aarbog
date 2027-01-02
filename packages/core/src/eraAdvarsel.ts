// Passer barnets fødselsår med forældrenes år? Delt af web og app. Det er kun en advarsel: kilden kan skrive det sådan.
const DOEDS_MARGIN = 1; // år efter forælders død et barn stadig kan fødes (graviditet)
const HOEJESTE_ALDER = 80; // ældre end det ved barnets fødsel er næsten altid en fejl

export function eraAdvarsel(
  barnFoedselAar: number | null,
  foraeldre: { foedsel: number | null; doed: number | null }[],
): string | null {
  if (barnFoedselAar == null) return null;
  for (const f of foraeldre) {
    if (f.foedsel != null && barnFoedselAar < f.foedsel)
      return 'Barn født før forælder — tjek kilder.';
    if (f.doed != null && barnFoedselAar > f.doed + DOEDS_MARGIN)
      return 'Barn født efter forælders død — tjek kilder.';
    if (f.foedsel != null && barnFoedselAar > f.foedsel + HOEJESTE_ALDER)
      return 'Forælder over 80 år ved barnets fødsel — tjek kilder.';
  }
  return null;
}
