// Familierækker (family_member) → unions + parentChild til visningsmodellen. Fælles for web og mobil (#622).
// Forældrene står i DISPLAY-orden (far før mor, ellers ordinal), og kanterne bærer konfidens. buildFamilyGraph
// (buildFamilyGraph.ts) gør ingen af delene: den bruges kun til kontrol før en sammenlægning.
import { KONFIDENS_VALUES, type Konfidens, type Union, type ParentChild } from './types';

export type FamilieMedlem = {
  family_id: number | string;
  person_id: number | string;
  rolle: string | null;
  ordinal: number | null;
  konfidens?: string | null;
};

const PARTNER_ROLLER = ['partner'];
// KUN blodslægt ('barn') bliver en forælder→barn-kant, så slægtskabsfinderen forbliver blod-baseret.
// adopteret_/pleje-/stedbarn (som redaktionen kan se) indgår bevidst IKKE i stamtræet/finderen.
const BARN_ROLLE = 'barn';

// Forholdets art (family.type), som redaktøren kan vælge. En familie fra bogen kan også have 'union' eller ingen art; den vises som ægteskab.
export const FAMILIE_ARTER: readonly { type: string; tekst: string }[] = [
  { type: 'vielse', tekst: 'gift' },
  { type: 'partnerskab', tekst: 'partnerskab' },
  { type: 'ugift union', tekst: 'uden for ægteskab' },
];

// Normalisér den rå streng fra basen til den typede union (ukendt → null).
export function normalizeKonfidens(k: string | null | undefined): Konfidens {
  return k != null && (KONFIDENS_VALUES as readonly string[]).includes(k) ? (k as Konfidens) : null;
}

// Sorterer forældre (partner-rolle-medlemmer af en familie) så far kommer før mor —
// DAA er patrilineær, linje/nr følger mandslinjen. `ordinal` er ægteskabs-nummer
// (1./2. ægteskab for DEN person), ikke en far/mor-markør: to forældre har typisk
// begge ordinal=1 for deres respektive første ægteskab, så en ren ordinal-sortering
// er vilkårlig og kan lige så godt vise mor som far i stamtræets forælder-slot.
// Kun tie-breaker for to forældre af samme/ukendt køn.
export function compareParentOrder(
  a: { person_id: number | string; ordinal: number | null },
  b: { person_id: number | string; ordinal: number | null },
  koenById: Record<string, string | null>,
): number {
  const rank = (k: string | null) => (k === 'mand' ? 0 : k === 'kvinde' ? 1 : 2);
  const koenDiff = rank(koenById[String(a.person_id)] ?? null) - rank(koenById[String(b.person_id)] ?? null);
  return koenDiff !== 0 ? koenDiff : (a.ordinal ?? 0) - (b.ordinal ?? 0);
}

export function byggFamilier(
  members: FamilieMedlem[],
  koenById: Record<string, string | null>,
  ugifteFamilier: readonly (number | string)[] = [],
): { unions: Union[]; parentChild: ParentChild[] } {
  const ugifte = new Set(ugifteFamilier.map(String));
  // Et objekt, ikke en Map: Object.keys giver heltals-id'er i stigende talorden, og statuslinjens »1°, 2°«
  // afhænger af den orden. En Map ville følge rækkernes orden.
  const byFam: Record<string, FamilieMedlem[]> = {};
  members.forEach((m) => { (byFam[String(m.family_id)] ??= []).push(m); });
  const unions: Union[] = [];
  const parentChild: ParentChild[] = [];
  Object.keys(byFam).forEach((fid) => {
    const mem = byFam[fid];
    const parents = mem
      .filter((m) => PARTNER_ROLLER.includes(String(m.rolle ?? '').toLowerCase()))
      .sort((a, b) => compareParentOrder(a, b, koenById));
    // Børn efter ordinal: rækkernes orden alene giver ikke søskenderækkefølgen.
    const children = mem
      .filter((m) => String(m.rolle ?? '').toLowerCase() === BARN_ROLLE)
      .sort((a, b) => (a.ordinal ?? 0) - (b.ordinal ?? 0));
    if (parents.length) {
      unions.push({ id: 'f' + fid, p1: String(parents[0].person_id), p2: parents[1] ? String(parents[1].person_id) : null, p2_name: null, year: null, ...(ugifte.has(fid) ? { ugift: true as const } : {}) });
    }
    children.forEach((c) => {
      // Konfidens sidder på BARNETS medlemskabslink (rolle='barn'), ikke forælderens.
      const konfidens = normalizeKonfidens(c.konfidens);
      parents.forEach((pa) => parentChild.push({ child: String(c.person_id), parent: String(pa.person_id), union: 'f' + fid, konfidens }));
    });
  });
  return { unions, parentChild };
}
