// #530: embedets etiket på personsiden (web og mobil). Bogens konvention »<dato> <embede>« betyder tiltrædelse. Står der
// »var 1675 ritmester« eller »1333 beseglede som landstingshører«, dokumenterer datoen kun, at personen havde embedet
// den dag (floruit, invariant 5). Redaktionen markerer sådanne embeder med relation.period_type = 'floruit' (spejlet af
// den valgte påstands date_qualifier), og læseren ser »nævnt som …« ved datoen (projektejeren 2026-12-02).
export function embedeEtiket(label: string, periodType: string | null | undefined): string {
  return periodType === 'floruit' && label ? `nævnt som ${label}` : label;
}
