// Er den lagrede lokale kopi forældet? Kaldes efter hver vellykket frisk indlæsning (gæst som redaktør).
// Svaret fører kun til sletning, så tvivl giver »forældet« — undtagen hvor en regel springes over
// (degraderede samlinger → null-mængder; ufuldstændige bios → bio-reglen er falsk).
import type { LoadResult } from '../load';
import type { LokalKopi } from './format';

export type FriskUdsnit = {
  canonicalIdById: Record<string, string>;
  personIds: ReadonlySet<string>;
  ikkeOffentlige: ReadonlySet<string>;
  raaIds: ReadonlySet<string>; // alle rå person-id'er (før sammenlægning)
  raaIkkeOffentlige: ReadonlySet<string>; // rå id'er med levende !== false eller privat === true (ikke kanoniseret)
  unionIds: ReadonlySet<string>;
  haendelseIds: ReadonlySet<string> | null; // null = degraderet → reglen springes over
  storyIds: ReadonlySet<string> | null;
};

export function friskUdsnit(res: LoadResult): FriskUdsnit {
  const kanon = (id: string) => res.canonicalIdById[id] ?? id;
  // Strukturkassation gælder også sessionsbærende udsnit. Her tæller privat kun ved true.
  const ikkeOffentlige = new Set(
    res.raaPersonFlag.filter((p) => p.levende !== false || p.privat === true).map((p) => kanon(p.id)),
  );
  const raaIkkeOffentlige = new Set(
    res.raaPersonFlag.filter((p) => p.levende !== false || p.privat === true).map((p) => p.id),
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
    raaIds: new Set(res.raaPersonFlag.map((p) => p.id)),
    raaIkkeOffentlige,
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
  // Rå id'er i kopien (alias-nøgler, person-id'er, proveniens): skal stadig findes og være offentlige.
  const raa = new Set<string>([...Object.keys(d.canonicalIdById ?? {}), ...d.db.persons.map((p) => p.id)]);
  for (const l of Object.values(d.mergedFrom ?? {})) for (const pr of l) raa.add(pr.personId);
  for (const id of raa) if (!frisk.raaIds.has(id) || frisk.raaIkkeOffentlige.has(id)) return true;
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
  friskCanonicalIdById: Record<string, string>,
): boolean {
  if (!friskeBios.komplet) return false;
  return Object.entries(kopi.data.bioBy ?? {}).some(
    ([id, tekst]) => tekst.trim() !== '' && (friskeBios.bioBy[friskCanonicalIdById[id] ?? id] ?? '').trim() === '',
  );
}
