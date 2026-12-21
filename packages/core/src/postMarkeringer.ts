// #541: markeringer mellem poster (henvisnings- og fejlposter) og koordinat-etiketter (»på s. 15« / »som IV-1«).
export type PostMarkering = { fra: string; til: string; rolle: 'henviser_til' | 'fejlpost_af' };
export type RawPostMarkering = { subjekt_id: number | string; objekt_id: number | string; rolle: string | null };

const ROLLER = new Set<string>(['henviser_til', 'fejlpost_af']);

export function byggPostMarkeringer(rows: RawPostMarkering[]): PostMarkering[] {
  const set = new Set<string>();
  const ud: PostMarkering[] = [];
  for (const r of rows) {
    if (r.rolle === null || !ROLLER.has(r.rolle)) continue;
    const fra = String(r.subjekt_id);
    const til = String(r.objekt_id);
    const nøgle = `${r.rolle}|${fra}|${til}`;
    if (set.has(nøgle)) continue;
    set.add(nøgle);
    ud.push({ fra, til, rolle: r.rolle as PostMarkering['rolle'] });
  }
  return ud;
}

// Postens koordinat i en udgave: trykt nr. (linje-nr) og/eller bogens side.
export type Koordinat = {
  sourceId: string;
  nr: string | null;
  side: string | null;
  provenance: 'placement' | 'legacy_external_id' | null;
};

export function postSted(k: Koordinat): string | null {
  return k.side !== null ? `s. ${k.side}` : k.nr;
}

export function postFrase(k: Koordinat): string | null {
  if (k.side !== null) return `på s. ${k.side}`;
  return k.nr !== null ? `som ${k.nr}` : null;
}
