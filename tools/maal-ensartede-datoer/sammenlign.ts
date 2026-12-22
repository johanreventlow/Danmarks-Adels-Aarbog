// Ren sammenligning af én persons visning før og efter (ingen netværk og ingen filer, så den kan testes).
// Hver forskel returneres; `tilsigtet` navngiver den regel, der forklarer den. En forskel uden regel er uventet.
import type { UdgaveFaktaVisning } from '../../packages/core/src/index';
import { andreOrdOgTegn, tjekVist } from './tjek';

export type Visning = UdgaveFaktaVisning;
export type Fund = { art: string; noegle: string; tilsigtet?: string; mere?: Record<string, unknown> };
type Linje = Visning['linjer'][number];
type Kilde = Linje['kilder'][number];

export const factIds = (noegle: string) => noegle.slice(noegle.indexOf(':') + 1).split('+');

// En visning flad: hvad står der pr. faktum, og hvilke noter har det?
export function flad(v: Visning) {
  const linje = new Map<string, Linje>();
  const enig = new Set<string>(), stednote = new Map<string, string[]>(), kunI = new Map<string, string[]>();
  const skriver = new Map<string, string[]>(), skriverSted = new Map<string, string[]>(), kunISted = new Map<string, string[]>();
  const andre = new Map<string, string>(), andreKilde = new Map<string, Kilde>();
  const antal = { linjer: v.linjer.length, enig: 0, skriver: 0, sted: 0, kunI: v.kunI.length, kunIVaerdier: 0, ogsaaSom: 0, daempet: 0 };
  const steder = (s: (string | null)[] | undefined) => (s ?? []).filter((x): x is string => !!x);
  for (const l of v.linjer) {
    const ids = factIds(l.noegle);
    for (const id of ids) linje.set(id, l);
    antal.ogsaaSom += l.ogsaaSom?.length ?? 0;
    if (l.daempet) antal.daempet++;
    for (const a of l.andre) { andre.set(a.assertionId, a.value); andreKilde.set(a.assertionId, a.source); }
    for (const n of l.noter) {
      antal[n.art === 'sted' ? 'sted' : n.art]++;
      for (const id of ids) {
        const k = `${id}|${n.udgave.sourceId}`;
        if (n.art === 'enig') enig.add(k);
        else if (n.art === 'sted') stednote.set(k, n.steder);
        else { skriver.set(k, n.vaerdier); skriverSted.set(k, steder(n.steder)); }
      }
    }
  }
  for (const u of v.kunI) {
    const k = `${u.udgave.sourceId}|${u.faktatype}`;
    kunI.set(k, u.vaerdier);
    kunISted.set(k, steder(u.steder));
    antal.kunIVaerdier += u.vaerdier.length;
  }
  return { linje, enig, stednote, skriver, skriverSted, kunI, kunISted, andre, andreKilde, antal };
}

// Ordene uden for datoerne (og skråstreg og streger) skal være de samme: en datoomskrivning rører kun månedsord,
// forbehold og tegnsætning, som ikke er med i listen, så enhver forskel her er et tabt eller tilføjet ord.
export const tekstAendret = (foer: string, efter: string): boolean =>
  andreOrdOgTegn(foer).join(' ') !== andreOrdOgTegn(efter).join(' ');

// De rå personrækker, der ikke indgår i nogen persons medlemmer, og medlemmer uden en række.
export function medlemsForskel(raa: Iterable<string>, medlemmer: Iterable<string[]>): { mangler: string[]; fremmede: string[] } {
  const r = new Set(raa), m = new Set([...medlemmer].flat());
  return { mangler: [...r].filter((x) => !m.has(x)), fremmede: [...m].filter((x) => !r.has(x)) };
}

const kildeNoegle = (k: Kilde) => JSON.stringify([k.kind, k.label, k.recordRef, !!k.vurdering]);
const mistede = (foer: string[], efter: string[]) => foer.filter((x) => !efter.includes(x));

export function sammenlignVisninger(foer: Visning, efter: Visning, valg: {
  erRelativFoer: (v: string) => boolean;
  erRelativEfter: (v: string) => boolean;
  relativeFakta: ReadonlySet<string>; // fakta, hvis opløsning er ændret og forklaret (parentesdato eller ABT/AFT/BEF)
  relativePaastande?: ReadonlySet<string>; // de samme fakta som påstand-id'er (andre udsagn)
}): { fund: Fund[]; tjekket: number } {
  const a = flad(foer), b = flad(efter);
  const fund: Fund[] = [];
  let tjekket = 0;
  const meld = (art: string, noegle: string, tilsigtet?: string, mere?: Record<string, unknown>) =>
    void fund.push({ art, noegle, ...(tilsigtet ? { tilsigtet } : {}), ...(mere ? { mere } : {}) });
  const relativ = (ids: string[]) => (ids.some((id) => valg.relativeFakta.has(id)) ? 'relativ dato' : undefined);
  const statusSkifter = (v: string, w: string) => valg.erRelativFoer(v) !== valg.erRelativEfter(w);
  const vaerdi = (hvor: string, noegle: string, v: string, w: string, forklaret: string | undefined, tael = true) => {
    if (v === w) return;
    const mere = { hvor, foer: v, efter: w };
    if (statusSkifter(v, w)) return meld(`${hvor}: relativ dato uden forklaring`, noegle, forklaret, mere);
    if (tael) tjekket++;
    const fejl = tjekVist(v, w);
    if (fejl.length) meld(`${hvor}: dato ændret`, noegle, undefined, { ...mere, fejl });
    if (tekstAendret(v, w)) meld(`${hvor}: tekst uden for datoen ændret`, noegle, undefined, { ...mere, fejl: ['tekst'] });
  };
  const paa = (f: typeof a, id: string) => ({ vaerdi: f.linje.get(id)?.vaerdi, linje: f.linje.get(id)?.noegle });
  const faktum = (k: string) => k.split('|')[0];
  const harAlle = (x: Linje, y: Linje) => !mistede(x.kilder.map(kildeNoegle), y.kilder.map(kildeNoegle)).length;

  for (const id of a.linje.keys()) if (!b.linje.has(id)) meld('faktum forsvundet fra linjerne', id, undefined, paa(a, id));
  for (const id of b.linje.keys()) if (!a.linje.has(id)) meld('faktum nyt på linjerne', id, undefined, paa(b, id));

  // linjer delt eller lagt sammen; `forventet` = det fald i antal linjer, reglerne forklarer
  const grupper = (f: typeof a) => new Map([...f.linje.values()].map((l) => [l.noegle, l]));
  const ga = grupper(a), gb = grupper(b);
  let forventet = 0;
  for (const g of ga.keys()) {
    const nye = new Set(factIds(g).flatMap((id) => (b.linje.has(id) ? [b.linje.get(id)!.noegle] : [])));
    if (nye.size < 2) continue;
    const regel = relativ(factIds(g));
    meld('linje delt i flere (ny linje)', g, regel);
    if (regel) forventet -= nye.size - 1;
  }
  for (const [g, ny] of gb) {
    const gamle = [...new Set(factIds(g).flatMap((id) => (a.linje.has(id) ? [a.linje.get(id)!.noegle] : [])))];
    if (gamle.length < 2) continue;
    // tilsigtet sammenlægning: begge linjers fakta og kilder står på den tilbageværende, og værdierne siger det samme
    const hele = gamle.every((n) => {
      const l = ga.get(n)!;
      return factIds(n).every((id) => factIds(g).includes(id)) && harAlle(l, ny)
        && (l.vaerdi === ny.vaerdi || (!statusSkifter(l.vaerdi, ny.vaerdi) && !tjekVist(l.vaerdi, ny.vaerdi).length
          && !tekstAendret(l.vaerdi, ny.vaerdi)));
    });
    const regel = relativ(factIds(g)) ?? (hele ? 'sammenlagt linje' : undefined);
    meld('linjer lagt sammen', g, regel, { foer: gamle, vaerdi: factIds(g).map((id) => a.linje.get(id)?.vaerdi) });
    if (regel) forventet += gamle.length - 1;
  }
  // et faktum kan leve videre på en anden linje, selv om en linje er tabt: antallet skal også gå op
  if (foer.linjer.length - efter.linjer.length !== forventet) {
    meld('linjeregnskab', `${foer.linjer.length}→${efter.linjer.length}`, undefined, { forventet });
  }

  // ✓ og noter
  // Et nyt ✓ er kun forklaret, når udgaven før »skrev« noget andet på samme faktum, og hvert af de udsagn er samme dato
  // og tekst som linjens værdi nu — ellers er ✓ falsk. Tjekket er det uafhængige, i begge retninger.
  const afloestAfEnig = (k: string) => {
    const linje = b.linje.get(faktum(k)), gamle = a.skriver.get(k) ?? [];
    return b.enig.has(k) && !!linje && gamle.length > 0 && gamle.every((v) =>
      !tjekVist(v, linje.vaerdi).length && !tjekVist(linje.vaerdi, v).length && !tekstAendret(v, linje.vaerdi));
  };
  const afloest = (k: string) => (afloestAfEnig(k) ? '»skriver« afløst af ✓' : undefined);
  for (const k of a.enig) if (!b.enig.has(k)) {
    meld(b.stednote.has(k) ? '✓ blevet til stednote' : '✓ mistet', k, relativ([faktum(k)]),
      { ...paa(a, faktum(k)), efter: b.linje.get(faktum(k))?.vaerdi });
  }
  for (const k of b.enig) if (!a.enig.has(k)) meld('✓ nyt', k, relativ([faktum(k)]) ?? afloest(k), paa(b, faktum(k)));
  for (const [k, v] of b.skriver) {
    const g = a.skriver.get(k);
    if (!g) meld('»skriver« ny', k, relativ([faktum(k)]), { efter: v });
    else if (v.length > g.length) meld('»skriver« med flere værdier', k, relativ([faktum(k)]), { foer: g, efter: v });
    else if (v.length < g.length) meld('»skriver« med færre værdier', k, relativ([faktum(k)]), { foer: g, efter: v });
    if (mistede(a.skriverSted.get(k) ?? [], b.skriverSted.get(k) ?? []).length) meld('»skriver« mistet sted', k);
  }
  for (const [k, v] of a.skriver) if (!b.skriver.has(k)) {
    meld('»skriver« væk', k, relativ([faktum(k)]) ?? afloest(k), { foer: v });
  }
  for (const [k, v] of b.kunI) if (v.length > (a.kunI.get(k)?.length ?? 0)) meld('»Kun i« ny', k, undefined, { efter: v });
  for (const [k, v] of a.kunI) {
    if (v.length > (b.kunI.get(k)?.length ?? 0)) meld('»Kun i« væk', k, undefined, { foer: v });
    else if (mistede(a.kunISted.get(k)!, b.kunISted.get(k)!).length) meld('»Kun i« mistet sted', k);
  }
  for (const [k, v] of b.stednote) {
    if (!a.stednote.has(k)) meld('stednote ny', k, 'tilføjelse');
    else if (mistede(a.stednote.get(k)!, v).length) meld('stednote mistet sted', k);
  }
  for (const k of a.stednote.keys()) if (!b.stednote.has(k)) meld('stednote væk', k, relativ([faktum(k)]));

  // værdierne i »Kun i …«, »skriver« og andre udsagn: samme plads før og efter skal sige det samme (ingen ombytning)
  const par = (hvor: string, k: string, x: string[] | undefined, y: string[], forklaret?: string) => {
    if (!x || x.length !== y.length) return;
    x.forEach((v, i) => { if (!statusSkifter(v, y[i])) vaerdi(hvor, k, v, y[i], forklaret); });
  };
  for (const [k, v] of b.kunI) par('»Kun i«', k, a.kunI.get(k), v);
  for (const [k, v] of b.skriver) par('»skriver«', k, a.skriver.get(k), v);
  const udsagnRegel = (k: string) => (valg.relativePaastande?.has(k) ? 'relativ dato' : undefined);
  for (const [k, v] of b.andre) {
    const g = a.andre.get(k);
    if (g == null) meld('andet udsagn nyt', k, udsagnRegel(k));
    else vaerdi('andet udsagn', k, g, v, udsagnRegel(k));
  }
  for (const k of a.andre.keys()) if (!b.andre.has(k)) meld('andet udsagn væk', k, udsagnRegel(k));
  for (const [k, s] of a.andreKilde) {
    const t = b.andreKilde.get(k);
    if (t && kildeNoegle(s) !== kildeNoegle(t)) meld('tabt kilde', `påstand ${k}`);
  }

  // pr. faktum: kilder, sted, navn og linjens viste værdi
  for (const [id, l] of a.linje) {
    const m = b.linje.get(id);
    if (!m) continue;
    if (!harAlle(l, m)) meld('tabt kilde', id, undefined, { foer: l.kilder, efter: m.kilder });
    if (l.sted && !m.sted) meld('d: linje viste et sted, men gør ikke efter', id, undefined, { foer: [l.vaerdi, l.sted], efter: m.vaerdi });
    else if (!l.sted && m.sted) meld('sted nyt på linje', id, 'tilføjelse', { efter: [m.vaerdi, m.sted] });
    else if (l.sted !== m.sted) meld('sted ændret på linje', id, undefined, { foer: l.sted, efter: m.sted });
    const fast = (x: Linje) => JSON.stringify([x.omstridt, x.fornavne, x.bogensNavn?.vaerdi, x.valgtNavn?.vaerdi, !!x.daempet]);
    if (fast(l) !== fast(m)) meld('navn/omstridt/dæmpet ændret', id);
    const gn = l.ogsaaSom ?? [], nn = m.ogsaaSom ?? [];
    if (nn.length < gn.length) meld('dæmpet note tabt', id);
    else if (nn.length === gn.length) gn.forEach((o, i) => vaerdi('»også«-note', id, o.vaerdi, nn[i].vaerdi, relativ([id]), false));
    // linjens viste værdi (også opløste relative datoer), når linjen samler de samme fakta før og efter
    if (l.noegle === m.noegle) vaerdi('linjeværdi', l.noegle, l.vaerdi, m.vaerdi, relativ(factIds(l.noegle)));
  }
  return { fund, tjekket };
}
