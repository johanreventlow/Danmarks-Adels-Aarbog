// Rækkefølgen i den liste, den åbne post kom fra (#552, etape 3), så man kan gå fra post til post og tilbage. Den huskes, som
// listen så ud ved åbningen: en post, der falder ud af filteret efter en rettelse, flytter ikke de næste.
const NOEGLE = 'redaktion.liste';

/** tilbage = listens fulde adresse; rul = hvor langt der var rullet. */
export type AabnetListe = { entity: string; ids: string[]; tilbage: string; rul: number };

export function huskListe(l: AabnetListe): void {
  try { window.sessionStorage.setItem(NOEGLE, JSON.stringify(l)); } catch { /* utilgængelig eller fuld — »Næste« vises blot ikke */ }
}

export function husketListe(): AabnetListe | null {
  try { return JSON.parse(window.sessionStorage.getItem(NOEGLE) ?? 'null') as AabnetListe | null; } catch { return null; }
}

/** null: posten står ikke i den huskede liste. */
export function plads(entity: string, id: string): { nr: number; af: number; forrige: string | null; naeste: string | null; tilbage: string } | null {
  const l = husketListe();
  const i = l?.entity === entity ? l.ids.indexOf(id) : -1;
  if (!l || i < 0) return null;
  return { nr: i + 1, af: l.ids.length, forrige: l.ids[i - 1] ?? null, naeste: l.ids[i + 1] ?? null, tilbage: l.tilbage };
}
