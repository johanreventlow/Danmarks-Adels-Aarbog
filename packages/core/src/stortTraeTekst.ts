// Ordene i det store stamtræ: slægtskabet som én sætning og de flere veje til samme ane. Selve slægtskabsordene er relationship.ts'.
import { konfTekst } from './konfTekst';
import { parentsOf } from './modelTraversering';
import { erBeskrivelse, slaegtskabTilMig, type RelationLine } from './relationship';
import type { FamilieModel } from './types';

export const ejefald = (navn: string): string => navn + (/[sxz]$/i.test(navn) ? '’' : 's');
export const medStort = (s: string): string => s.charAt(0).toUpperCase() + s.slice(1);
const TAL = ['nul', 'ét', 'to', 'tre', 'fire', 'fem', 'seks', 'syv', 'otte', 'ni', 'ti', 'elleve', 'tolv'];
export const talord = (n: number): string => TAL[n] ?? String(n);

/** Hvem b er for a, fx »Anna Ask var din oldemor.« `linje` er computeRelationship(model, a, b).lines[n]; `migId` er læseren selv. */
export function slaegtskabsSaetning(model: FamilieModel, linje: RelationLine, migId: string | null): string {
  const s = linje.steps, a = s[0], b = s[s.length - 1];
  if (a.id === b.id) return 'Det er den samme person.';
  const ord = slaegtskabTilMig(linje.d1, linje.d2, { koen: b.koen, half: linje.half, koenMinAne: s[linje.d1 - 1]?.koen, koenFokusAne: s[linje.d1 + 1]?.koen })
    .replace(/\b(din|dit) /, a.id === migId ? '$1 ' : `${ejefald(a.name)} `).replace(' · ', ' ');
  if (Math.min(linje.d1, linje.d2) > 1 && erBeskrivelse(linje.d1, linje.d2)) return `${b.name}: ${ord}.`;
  return `${b.name} ${model.byId[b.id]?.levende ? 'er' : 'var'} ${ord}.`;
}

/** De flere veje op til samme ane (fra vejeOp): hvem hver går gennem, og hvilke der er usikre. */
export function vejeTekst(model: FamilieModel, veje: readonly (readonly string[])[], migId: string | null): { titel: string; tekst: string } {
  const fra = veje[0][0], til = veje[0][veje[0].length - 1], navn = (id: string) => model.byId[id]?.name ?? '', egne = fra === migId;
  const beskriv = (v: readonly string[], i: number) => {
    // De personer, hvor denne vej skiller sig fra en af de andre.
    const gennem = v.slice(1, -1).filter((q, n) => veje.some((w) => w.length > n + 1 && w[n + 1] !== q && v.slice(0, n + 1).every((x, k) => w[k] === x)))
      .map((q) => (egne && v[1] === q ? `din ${model.byId[q]?.koen === 'mand' ? 'far' : model.byId[q]?.koen === 'kvinde' ? 'mor' : 'forælder'}` : navn(q)));
    const n = v.findIndex((id, k) => k + 1 < v.length && !!konfTekst(model.indexes.konfByEdge?.[`${id}|${v[k + 1]}`]));
    const usikker = n < 0 ? '' : `, men den er usikker: at ${navn(v[n + 1])} er forælder til ${navn(v[n])}, er ${konfTekst(model.indexes.konfByEdge?.[`${v[n]}|${v[n + 1]}`])}`;
    return `${['Én', 'En anden', 'En tredje', 'En fjerde'][i]} vej går ${gennem.length ? `gennem ${gennem.join(' og ')}` : 'direkte'}${usikker}.`;
  };
  const flere = veje.length - 4;
  return {
    titel: `${navn(til)} står ${talord(veje.length)} steder i ${egne ? 'dit' : ejefald(navn(fra))} stamtræ.`,
    tekst: veje.slice(0, 4).map(beskriv).join(' ') + (flere > 0 ? ` Der er ${flere === 1 ? 'én vej' : `${talord(flere)} veje`} mere.` : ''),
  };
}

/** Aner højst `led` led oppe, hvor to af midtens veje mødes: de nås gennem mere end ét barn. Nærmeste først. */
export function moedeAner(model: FamilieModel, midte: string, led: number): string[] {
  const gennem = new Map<string, Set<string>>(), set = new Set([midte]);
  let raekke = [midte];
  for (let l = 0; l < led && raekke.length; l++) {
    const naeste: string[] = [];
    for (const barn of raekke) for (const p of parentsOf(model, barn)) {
      (gennem.get(p.id) ?? gennem.set(p.id, new Set()).get(p.id)!).add(barn);
      if (!set.has(p.id)) { set.add(p.id); naeste.push(p.id); }
    }
    raekke = naeste;
  }
  return [...gennem].filter(([, b]) => b.size > 1).map(([id]) => id);
}
