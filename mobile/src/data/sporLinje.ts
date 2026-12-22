// Sporets linjevalg i Slægt: mandslinjen har far som standard i hvert led, kvindelinjen mor.
export type SporLinje = 'mand' | 'kvinde';

export function parseSporLinje(v: string | null): SporLinje {
  return v === 'kvinde' ? 'kvinde' : 'mand';
}
