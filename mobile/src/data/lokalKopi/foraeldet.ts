// Er den lagrede lokale kopi forældet? Kaldes efter hver vellykket frisk indlæsning (gæst som redaktør).
// Svaret fører kun til sletning, så tvivl giver »forældet« — undtagen hvor en regel springes over
// (degraderede samlinger → null-mængder; ufuldstændige bios → bio-reglen er falsk).
import type { LoadResult } from '../load';
import type { LokalKopi } from './format';

export type FriskUdsnit = {
  canonicalIdById: Record<string, string>;
  personIds: ReadonlySet<string>;
  ikkeOffentlige: ReadonlySet<string>;
  unionIds: ReadonlySet<string>;
  haendelseIds: ReadonlySet<string> | null; // null = degraderet → reglen springes over
  storyIds: ReadonlySet<string> | null;
};

export function friskUdsnit(res: LoadResult): FriskUdsnit {
  const kanon = (id: string) => res.canonicalIdById[id] ?? id;
  // Samme regel som byggKopi: levende skal være præcis false; privat tæller kun ved true.
  const ikkeOffentlige = new Set(
    res.raaPersonFlag.filter((p) => p.levende !== false || p.privat === true).map((p) => kanon(p.id)),
  );
  const haendelseIds = res.degraderet.haendelser
    ? null
    : new Set(Object.values(res.haendelserBy).flatMap((l) => l.map((h) => h.id)));
  const storyIds = res.degraderet.historier
    ? null
    : new Set(Object.values(res.storieBy).flatMap((l) => l.map((s) => s.id)));
  return {
    canonicalIdById: res.canonicalIdById,
    personIds: new Set(res.db.persons.map((p) => p.id)),
    ikkeOffentlige,
    unionIds: new Set(res.db.unions.map((u) => u.id)),
    haendelseIds,
    storyIds,
  };
}

export function kopiStrukturForaeldet(kopi: LokalKopi, frisk: FriskUdsnit): boolean {
  const d = kopi.data;
  for (const p of d.db.persons) {
    const id = frisk.canonicalIdById[p.id] ?? p.id;
    if (!frisk.personIds.has(id) || frisk.ikkeOffentlige.has(id)) return true;
  }
  if (d.db.unions.some((u) => !frisk.unionIds.has(u.id))) return true;
  if (frisk.haendelseIds != null) {
    for (const l of Object.values(d.haendelserBy ?? {})) if (l.some((h) => !frisk.haendelseIds!.has(h.id))) return true;
  }
  if (frisk.storyIds != null) {
    for (const l of Object.values(d.storieBy ?? {})) if (l.some((s) => !frisk.storyIds!.has(s.id))) return true;
  }
  return false;
}

// Teksten sammenlignes aldrig (redaktørens kan være kladde); kun om en bio er forsvundet.
export function kopiBiosForaeldet(
  kopi: LokalKopi,
  friskeBios: { bioBy: Record<string, string>; komplet: boolean },
): boolean {
  if (!friskeBios.komplet) return false;
  return Object.entries(kopi.data.bioBy ?? {}).some(
    ([id, tekst]) => tekst.trim() !== '' && (friskeBios.bioBy[id] ?? '').trim() === '',
  );
}
