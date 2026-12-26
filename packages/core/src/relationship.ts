// Slægtskabs-algoritme — kernefunktionen "er vi i familie?" (README §5.4).
//
// BILINEAL (begge forældre): BFS opad over ALLE forældre (indexes.parentsByChild), så
// slægtskab via mor-linjen fanges lige så vel som via far-linjen — kritisk i en tæt
// sammengift adel, hvor grene forbindes ad flere linjer på én gang.
//
// MULTI-LINJE: returnerer ALLE distinkte forbindelses-linjer (ikke kun den nærmeste),
// nærmeste først. Anepar tæller som ÉN linje (helsøskende vises ikke som to). "Halv"
// markeres kun når den anden forælder faktisk er kendt og forskellig (ingen falske
// halvsøskende fra datahuller). Etiketter er kønsbestemte/moderne via person.koen, med
// kønsneutral fallback der matcher de oprindelige strenge.
//
// Rene funktioner (testbare).
import { KONFIDENS_RANK, KONFIDENS_VALUES } from './types';
import type { Koen, Konfidens, Model } from './types';

// Konfidens-rang (KONFIDENS_RANK, svag→stærk) bor i types.ts. null (uangivet) holdes uden
// for "svageste led"-beregningen, så en bunke uangivne links ikke får stien til at se usikker ud.
// Til sortering: uangivet (null) rangerer som "stærkt" (straffes ikke). Endelig sentinel,
// så to uangivne linjer giver 0 (ikke NaN) i komparatoren.
const weakRank = (k: Konfidens) => (k == null ? KONFIDENS_VALUES.length : KONFIDENS_RANK[k]);

// Konfidens på forælder→barn-kanten mellem x og y (retnings-uafhængigt opslag).
function edgeKonf(model: Model, x: string, y: string): Konfidens {
  const k = model.indexes.konfByEdge;
  return k[`${x}|${y}`] ?? k[`${y}|${x}`] ?? null;
}

// ── Ane-traversal ────────────────────────────────────────────────────────────

// BFS opad → mindste generations-afstand til hver ane + forgænger-pointer (prev[ane] =
// barn-knuden ét trin tættere på start, til sti-rekonstruktion).
type Reach = { dist: Record<string, number>; prev: Record<string, string> };

function ancestorReach(model: Model, startId: string): Reach {
  const dist: Record<string, number> = { [startId]: 0 };
  const prev: Record<string, string> = {};
  const queue: string[] = [startId];
  let head = 0;
  let guard = 0;
  while (head < queue.length && guard < 100000) {
    guard++;
    const cur = queue[head++];
    const d = dist[cur];
    const parents = model.indexes.parentsByChild[cur] || [];
    for (const p of parents) {
      if (!(p in dist)) {
        // BFS over uvægtede forælder-kanter ⇒ første besøg = mindste afstand.
        // `in dist`-vagten lukker også cyklusser (skulle data have en umulig løkke).
        dist[p] = d + 1;
        prev[p] = cur;
        queue.push(p);
      }
    }
  }
  return { dist, prev };
}

// Mest-nære fælles aner (MRCA-sættet): fælles aner som ikke selv er ane til en anden
// fælles ane. Hver svarer til en distinkt forbindelses-linje (anepar grupperes senere).
// Review 37 M12: én gennemgang i stedet for en BFS pr. par af fælles aner (kvadratisk). De fælles aner er
// lukket opad (enhver ane til en fælles ane er selv fælles, da ancestorReach går hele vejen op), så c er ane
// til en anden fælles ane, netop når c er FORÆLDER til en fælles ane. Selvkanter springes over som før.
function mostRecentCommon(model: Model, ra: Reach, rb: Reach): string[] {
  const common = Object.keys(ra.dist).filter((id) => id in rb.dist);
  const commonSet = new Set(common);
  const ikkeNaermest = new Set<string>();
  for (const d of common) {
    for (const p of model.indexes.parentsByChild[d] || []) {
      if (p !== d && commonSet.has(p)) ikkeNaermest.add(p);
    }
  }
  return common.filter((c) => !ikkeNaermest.has(c));
}

/** Kun til tests (review 37 M12): MRCA-sættet for to personer, som computeRelationship beregner det. */
export function mrcaIdsForTest(model: Model, aId: string, bId: string): string[] {
  return mostRecentCommon(model, ancestorReach(model, aId), ancestorReach(model, bId));
}

// Sti fra descendenten `from` op til (og med) anen `to`. prev[ane] = barn-knuden, så vi
// følger prev fra `to` NED mod `from` (langs den vej anen blev fundet) og vender om.
function pathUp(reach: Reach, from: string, to: string): string[] {
  if (from === to) return [from];
  if (!(to in reach.dist)) return [];
  const rev = [to];
  let cur = to;
  let guard = 0;
  while (cur !== from && guard < 100) {
    const child = reach.prev[cur];
    if (child == null) return [];
    rev.push(child);
    cur = child;
    guard++;
  }
  return rev.reverse();
}

// Navne sammenlignes uden store bogstaver, diakritik, tegnsætning og ekstra mellemrum.
// En ord-delmængde kan være en kortere navneform i en anden udgave, også i anden ordstilling.
const nameWords = (name: string): string[] => name.toLowerCase().normalize('NFD')
  .replace(/\p{M}/gu, '').replace(/\p{P}/gu, ' ').trim().split(/\s+/).filter(Boolean);

// Forskellige id'er kræver desuden modstridende kendt køn, adskilte mulige levetider
// eller tydeligt forskellige navne. Ens navne/ord-delmængder med kompatible datoer
// forbliver uafklarede; der udledes ingen ny samme_som-identitet.
export function definitelyDifferent(model: Model, aId: string, bId: string): boolean {
  const canonical = (id: string) => model.canonicalIdById?.[id] ?? id;
  if (canonical(aId) === canonical(bId)) return false;
  const a = model.byId[aId];
  const b = model.byId[bId];
  if (!a || !b) return false;
  if (a.koen && b.koen && a.koen !== b.koen) return true;
  const ab = a.foedtSpaend?.[0] ?? a.born;
  const ad = a.doedSpaend?.[1] ?? a.died;
  const bb = b.foedtSpaend?.[0] ?? b.born;
  const bd = b.doedSpaend?.[1] ?? b.died;
  if ((ab != null && bd != null && ab > bd) || (bb != null && ad != null && bb > ad)) return true;
  const an = nameWords(a.name);
  const bn = nameWords(b.name);
  return an.length > 0 && bn.length > 0
    && !an.every((word) => bn.includes(word)) && !bn.every((word) => an.includes(word));
}

// "Halv" KUN når ALLE mulige andre forældre er bevist forskellige på tværs af siderne.
// Uafklaret identitet eller manglende anden forælder bruger den generelle søskendeetiket.
function isHalfThrough(model: Model, ra: Reach, rb: Reach, rep: string): boolean {
  const xa = ra.prev[rep];
  const xb = rb.prev[rep];
  if (xa == null || xb == null || xa === xb) return false;
  const pa = (model.indexes.parentsByChild[xa] || []).filter((p) => p !== rep);
  const pb = (model.indexes.parentsByChild[xb] || []).filter((p) => p !== rep);
  if (!pa.length || !pb.length) return false; // anden forælder ukendt på en side
  return pa.every((p) => pb.every((q) => definitelyDifferent(model, p, q)));
}

// ── Udgaverne er uenige om en forælder (R38-11, projektejeren 2026-12-22) ─────

// Børnene ét trin tættere på start, som fører til anen i dens mindste afstand.
function led(model: Model, reach: Reach, ane: string): string[] {
  return Object.keys(reach.dist).filter((id) => reach.dist[id] === reach.dist[ane] - 1 && (model.indexes.parentsByChild[id] ?? []).includes(ane));
}

// Er to udgaver uenige om den ene forælder (Anna eller Birte), men enige om den anden (Otto), er de to mulige mødre ikke
// hver sin forbindelse: den sikre forælder bærer slægtskabet. En mulig forælder udgår derfor, når en forælder uden
// udgaveuenighed på nogen af siderne er fælles ane i samme afstand gennem de samme børn. Går en lige så kort vej til
// hende gennem andre børn, er det en forbindelse for sig, og den består. Returnerer pr. sikker forælder de børn, udgaverne er uenige om.
function udeladMuligeForaeldre(model: Model, ra: Reach, rb: Reach, mrcas: string[]): { mrcas: string[]; uenigeBoern: Map<string, Set<string>> } {
  const uenigeBoern = new Map<string, Set<string>>();
  const idx = model.indexes.udgaveUenigByEdge;
  if (!idx) return { mrcas, uenigeBoern };
  const uenig = (barn: string, foraelder: string) => !!idx[`${barn}|${foraelder}`];
  const mulige = new Set(Object.keys(idx).map((k) => k.slice(k.indexOf('|') + 1)));
  const tilbage = mrcas.filter((p) => {
    if (!mulige.has(p)) return true;
    const sider = [led(model, ra, p), led(model, rb, p)];
    const kunMulig = sider.filter((l) => l.length > 0 && l.every((x) => uenig(x, p)));
    if (!kunMulig.length) return true;
    const sikker = mrcas.find((q) => q !== p && ra.dist[q] === ra.dist[p] && rb.dist[q] === rb.dist[p]
      && sider.flat().every((x) => (model.indexes.parentsByChild[x] ?? []).includes(q) && !uenig(x, q)));
    if (!sikker) return true;
    const boern = uenigeBoern.get(sikker) ?? new Set<string>();
    for (const x of kunMulig.flat()) boern.add(x);
    uenigeBoern.set(sikker, boern);
    return false;
  });
  return { mrcas: tilbage, uenigeBoern };
}

// Hviler de to veje på hver sin af et barns mulige forældre, kan højst den ene være rigtig.
function udelukkerHinanden(model: Model, x: RelationLine, y: RelationLine): boolean {
  const idx = model.indexes.udgaveUenigByEdge;
  if (!idx) return false;
  const valg = (l: RelationLine) => {
    const out = new Map<string, string>();
    for (let i = 1; i < l.steps.length; i++) {
      const [a, b] = [l.steps[i - 1].id, l.steps[i].id];
      if (idx[`${a}|${b}`]) out.set(a, b);
      else if (idx[`${b}|${a}`]) out.set(b, a);
    }
    return out;
  };
  const vy = valg(y);
  return [...valg(x)].some(([barn, foraelder]) => vy.has(barn) && vy.get(barn) !== foraelder);
}

// ── Etiketter ────────────────────────────────────────────────────────────────

function g(k: Koen | undefined, mand: string, kvinde: string, neutral: string): string {
  return k === 'mand' ? mand : k === 'kvinde' ? kvinde : neutral;
}

// Par-etiket efter de TO køn: begge mænd / begge kvinder / blandet / ukendt (neutral).
function gendered(a: Koen | undefined, b: Koen | undefined, mm: string, kk: string, blandet: string, neutral: string): string {
  if (a === 'mand' && b === 'mand') return mm;
  if (a === 'kvinde' && b === 'kvinde') return kk;
  if ((a === 'mand' && b === 'kvinde') || (a === 'kvinde' && b === 'mand')) return blandet;
  return neutral;
}

// ── Ordkonventionen (projektejeren 3/12, #444; docs/decisions.md 2026-12-03) ──────────────────────
// Korte slægtskabsord bruges kun, så langt de er almindelige: far … tipoldefar, tiptipoldefar og derefter
// »3×tipoldefar«, »4×tipoldefar« …; onkel/tante og grandonkel/grandtante; fætter/kusine og halvfætter/halvkusine
// (næstsøskendebørn). Længere ude beskrives slægtskabet gennem de to søskende, der er børn af den fælles ane
// (»din far og hans bedstefar var brødre«). »Forskudt« og »N. grads« bruges ikke. »Halv« står kun på søskende
// (halvbror, halvsøster); på fjernere ord står »gennem halvsøskende«, fordi »halvfætter« betyder næstsøskendebarn.

const stort = (s: string) => s.charAt(0).toUpperCase() + s.slice(1);

const ANE_ORD: ReadonlyArray<readonly [string, string, string]> = [
  ['far', 'mor', 'forælder'],
  ['bedstefar', 'bedstemor', 'bedsteforælder'],
  ['oldefar', 'oldemor', 'oldeforælder'],
  ['tipoldefar', 'tipoldemor', 'tipoldeforælder'],
  ['tiptipoldefar', 'tiptipoldemor', 'tiptipoldeforælder'],
];

// Anen n slægtled op (n ≥ 1): far, bedstefar, oldefar, tipoldefar, tiptipoldefar, 3×tipoldefar, 4×tipoldefar …
export function aneOrd(n: number, k?: Koen): string {
  const [m, kv, neutral] = ANE_ORD[Math.min(n, 5) - 1];
  if (n <= 5) return g(k, m, kv, neutral);
  return `${n - 3}×${g(k, 'tipoldefar', 'tipoldemor', 'tipoldeforælder')}`;
}

// Efterkommeren n slægtled ned (n ≥ 1): søn/datter/barn, barnebarn, oldebarn, tipoldebarn, tiptipoldebarn, 3×tipoldebarn …
export function efterkommerOrd(n: number, k?: Koen): string {
  if (n === 1) return g(k, 'søn', 'datter', 'barn');
  if (n === 2) return 'barnebarn';
  if (n === 3) return 'oldebarn';
  if (n === 4) return 'tipoldebarn';
  if (n === 5) return 'tiptipoldebarn';
  return `${n - 3}×tipoldebarn`;
}

const dinDit = (ord: string) => (ord.endsWith('barn') ? 'dit ' : 'din ') + ord;
const soeskende = (k: Koen | undefined, half?: boolean) =>
  half ? g(k, 'halvbror', 'halvsøster', 'halvsøskende') : g(k, 'bror', 'søster', 'søskende');
const soeskendePar = (a: Koen | undefined, b: Koen | undefined, half?: boolean) =>
  half ? gendered(a, b, 'halvbrødre', 'halvsøstre', 'halvbror og halvsøster', 'halvsøskende')
    : gendered(a, b, 'brødre', 'søstre', 'bror og søster', 'søskende');
const GENNEM_HALV = ' · gennem halvsøskende';

// Om ordet er en beskrivelse (en sætning) frem for et kort slægtskabsord — så »Dobbelt …« ikke sættes foran en sætning.
export function erBeskrivelse(d1: number, d2: number): boolean {
  if (d1 === 0 || d2 === 0) return false;
  const minD = Math.min(d1, d2);
  const rem = Math.abs(d1 - d2);
  return minD === 1 ? rem >= 3 : rem > 0 || minD > 3;
}

// koenAneA/koenAneB: kønnet på de to børn af den fælles ane, på A's og B's side (bruges i beskrivelserne).
export type LabelOpts = { koenA?: Koen; koenB?: Koen; half?: boolean; koenAneA?: Koen; koenAneB?: Koen };

// Oversæt generations-afstande (d1 = A→LCA, d2 = B→LCA) til dansk etiket for parret. I beskrivelserne er A
// »den første« og B »den anden«, som i »Er vi i familie?«.
export function relationshipLabel(d1: number, d2: number, opts: LabelOpts = {}): string {
  const { koenA, koenB, half, koenAneA, koenAneB } = opts;
  if (d1 === 0 && d2 === 0) return 'Samme person';

  // Direkte linje — den ene er anen.
  if (d1 === 0 || d2 === 0) {
    const n = d1 + d2;
    const ancK = d1 === 0 ? koenA : koenB;
    const descK = d1 === 0 ? koenB : koenA;
    return `${stort(aneOrd(n, ancK))} & ${efterkommerOrd(n, n === 1 ? descK : undefined)}`;
  }

  const minD = Math.min(d1, d2);
  const rem = Math.abs(d1 - d2);

  if (minD === 1) {
    // Søskende-plan.
    if (rem === 0) {
      if (!half) return gendered(koenA, koenB, 'Brødre', 'Søstre', 'Bror & søster', 'Søskende');
      return gendered(koenA, koenB, 'Halvbrødre', 'Halvsøstre', 'Halvbror & halvsøster', 'Halvsøskende');
    }
    // Onkel/tante-plan: den ældre har mindst afstand til LCA.
    const aAeldst = d1 < d2;
    const elderK = aAeldst ? koenA : koenB;
    const youngerK = aAeldst ? koenB : koenA;
    if (rem >= 3) {
      // Den ældre er søskende til den yngres ane rem led op (barn af den fælles ane på den yngres side).
      const aneK = aAeldst ? koenAneB : koenAneA;
      return `${stort(soeskende(elderK, half))} til den ${aAeldst ? 'andens' : 'førstes'} ${aneOrd(rem, aneK)}`;
    }
    const s =
      rem === 1
        ? `${g(elderK, 'Onkel', 'Tante', 'Onkel/tante')} & ${g(youngerK, 'nevø', 'niece', 'niece/nevø')}`
        : `${g(elderK, 'Grandonkel', 'Grandtante', 'Grandonkel/-tante')} & ${g(youngerK, 'grandnevø', 'grandniece', 'grandniece/-nevø')}`;
    return half ? s + GENNEM_HALV : s;
  }

  // Fætter/kusine-plan.
  if (rem === 0 && minD <= 3) {
    const s = minD === 2
      ? gendered(koenA, koenB, 'Fætre', 'Kusiner', 'Fætter & kusine', 'Fætter/kusine')
      : gendered(koenA, koenB, 'Halvfætre', 'Halvkusiner', 'Halvfætter & halvkusine', 'Halvfætter/-kusine');
    return half ? s + GENNEM_HALV : s;
  }
  return `Den førstes ${aneOrd(d1 - 1, koenAneA)} og den andens ${aneOrd(d2 - 1, koenAneB)} var ${soeskendePar(koenAneA, koenAneB, half)}`;
}

// koenMinAne/koenFokusAne: kønnet på de to børn af den fælles ane, på min og fokuspersonens side.
export type TilMigOpts = { koen?: Koen; half?: boolean; koenMinAne?: Koen; koenFokusAne?: Koen };

// Ordet for fokuspersonen set fra »mig« (webredesign fase 8): d1 = mig→fælles ane, d2 = fokus→fælles
// ane, dvs. computeRelationship(model, mig, fokus). `koen` er fokuspersonens. Samme konvention som
// relationshipLabel, så personsiden og »Er vi i familie?« aldrig er uenige. (0,0) giver '' — kalderen viser »Det er dig«.
export function slaegtskabTilMig(d1: number, d2: number, opts: TilMigOpts = {}): string {
  const { koen, half, koenMinAne, koenFokusAne } = opts;
  if (d1 === 0 && d2 === 0) return '';

  // Direkte linje: d2 === 0 ⇒ fokus er min ane; d1 === 0 ⇒ fokus er min efterkommer.
  if (d2 === 0) return 'din ' + aneOrd(d1, koen);
  if (d1 === 0) return dinDit(efterkommerOrd(d2, koen));

  const minD = Math.min(d1, d2);
  const rem = Math.abs(d1 - d2);

  if (minD === 1) {
    if (rem === 0) return 'din ' + soeskende(koen, half);
    // Fokus er den ældre, når fokus har mindst afstand til den fælles ane.
    const fokusAeldst = d2 < d1;
    if (rem >= 3) {
      return fokusAeldst
        ? `${soeskende(koen, half)} til din ${aneOrd(rem, koenMinAne)}`
        : `${efterkommerOrd(rem, koen)} af din ${soeskende(koenFokusAne, half)}`;
    }
    const ord =
      rem === 1
        ? fokusAeldst ? g(koen, 'onkel', 'tante', 'onkel/tante') : g(koen, 'nevø', 'niece', 'niece/nevø')
        : fokusAeldst ? g(koen, 'grandonkel', 'grandtante', 'grandonkel/-tante') : g(koen, 'grandnevø', 'grandniece', 'grandniece/-nevø');
    return 'din ' + ord + (half ? GENNEM_HALV : '');
  }

  if (rem === 0 && minD <= 3) {
    const ord = minD === 2 ? g(koen, 'fætter', 'kusine', 'fætter/kusine') : g(koen, 'halvfætter', 'halvkusine', 'halvfætter/-kusine');
    return 'din ' + ord + (half ? GENNEM_HALV : '');
  }
  const pron = g(koen, 'hans', 'hendes', 'vedkommendes');
  return `din ${aneOrd(d1 - 1, koenMinAne)} og ${pron} ${aneOrd(d2 - 1, koenFokusAne)} var ${soeskendePar(koenMinAne, koenFokusAne, half)}`;
}

// ── Offentlig API ────────────────────────────────────────────────────────────

export type RelationStep = {
  id: string;
  name: string;
  years: string;
  isLca: boolean;
  // Konfidens på kanten der fører OP til dette trin fra det forrige (undefined for første trin).
  edgeKonfidens?: Konfidens;
  // Personens køn, så forbindelsen til forrige trin kan siges i ord (far/mor, søn/datter; #444).
  koen?: Koen;
};

// Én distinkt forbindelses-linje mellem A og B. Ved samme afstand ad flere uafhængige
// anepar (fx dobbelt-fætterskab) slås linjerne sammen til én med multiplicitet > 1.
export type RelationLine = {
  label: string;
  lcaId: string; // repræsentant (nærmeste linjes ane); ved multiplicitet > 1 se `aner`
  lcaName: string;
  coupleNames?: string; // sat når (repræsentant-)linjen går gennem et anepar ("Far & Mor")
  half: boolean;
  d1: number;
  d2: number;
  steps: RelationStep[]; // repræsentantens sti (de øvrige linjers stier udelades)
  // Svageste STATEREDE konfidens på stien (null = alle led uangivet/ingen svaghed).
  weakestKonfidens: Konfidens;
  // True når stien hviler på et sandsynligt/formodet/omstridt led.
  usikker: boolean;
  // Antal uafhængige linjer i samme afstand (1 = normal; 2 = dobbelt; 3 = tredobbelt …).
  multiplicitet: number;
  // Visningsnavn pr. sammenslået linjes ane/anepar (længde === multiplicitet).
  aner: string[];
  // Antal indbyrdes NODE-disjunkte stier med uangivet eller 'sikker' på HVERT led.
  // 0 = ingen sikker sti; ≥2 = bekræftet ad uafhængige sikre veje. ≤ multiplicitet.
  uafhaengige: number;
  // Børn på vejen, hvis anden forælder udgaverne er uenige om (R38-11); forklares med uenighedsTekst. Udeladt = ingen.
  uenigeBoern?: string[];
};

export type RelationResult = {
  found: boolean;
  // Top-niveau spejler den nærmeste linje (lines[0]) — bagudkompatibelt for relate.tsx.
  label: string;
  lcaId: string | null;
  lcaName: string;
  steps: RelationStep[];
  lines: RelationLine[]; // alle distinkte linjer, nærmeste først
  // True når den viste (nærmeste) linje er usikker, men en ANDEN linje bekræfter slægtskabet
  // solidt — så usikkerheds-flaget ikke står alene. Afledt fakta, ikke en visnings-beslutning.
  alternativSolidLinje?: boolean;
};

function buildSteps(model: Model, ra: Reach, rb: Reach, aId: string, bId: string, rep: string): RelationStep[] {
  const cA = pathUp(ra, aId, rep); // A … LCA
  const cB = pathUp(rb, bId, rep); // B … LCA
  const down = cB.slice(0, -1).reverse(); // LCA-eksklusiv, vendt nedad mod B
  const fullIds = cA.concat(down);
  const lcaIndex = cA.length - 1;
  return fullIds.map((pid, idx) => {
    const p = model.byId[pid];
    // Kanten op til dette trin = mellem forrige knude og denne (parent↔barn, retning ligegyldig).
    const edgeKonfidens = idx > 0 ? edgeKonf(model, fullIds[idx - 1], pid) : undefined;
    return { id: pid, name: p?.name ?? '', years: p?.years ?? '', isLca: idx === lcaIndex, edgeKonfidens, ...(p?.koen ? { koen: p.koen } : {}) };
  });
}

// Kønnet på de to børn af den fælles ane — trinet før og efter den på stien — til beskrivelserne
// (»din oldefar og hendes tipoldemor var søskende«). Mangler et af dem, er A eller B selv anen.
export function aneKoen(steps: readonly RelationStep[]): { koenAneA?: Koen; koenAneB?: Koen } {
  const i = steps.findIndex((s) => s.isLca);
  return { koenAneA: i > 0 ? steps[i - 1].koen : undefined, koenAneB: i >= 0 && i < steps.length - 1 ? steps[i + 1].koen : undefined };
}

// Svageste staterede konfidens på en sti (null hvis alle led er uangivet).
function weakestOnPath(steps: RelationStep[]): Konfidens {
  let weakest: Konfidens = null;
  for (const s of steps) {
    const k = s.edgeKonfidens;
    if (k == null) continue;
    if (weakest == null || KONFIDENS_RANK[k] < KONFIDENS_RANK[weakest]) weakest = k;
  }
  return weakest;
}

// Mellem-knuder på en sti (alt mellem endepunkterne A og B, inkl. LCA-regionen).
function innerNodes(steps: RelationStep[]): Set<string> {
  const out = new Set<string>();
  for (let i = 1; i < steps.length - 1; i++) out.add(steps[i].id);
  return out;
}

// Projektejerens regel 2026-11-20: uangivet og 'sikker' tæller som sikkert;
// sandsynlig/formodet/omstridt gør ikke. Første trin har ingen indgående kant.
function sikkerSti(steps: RelationStep[]): boolean {
  return steps.length > 1 && steps.slice(1).every((s) => s.edgeKonfidens == null || s.edgeKonfidens === 'sikker');
}

// Grådigt antal indbyrdes NODE-disjunkte SIKRE stier. Et fælles usikkert led udelukker
// begge stier allerede før disjunkthedstjekket. Delte sikre mellem-personer tæller kun én gang.
function uafhaengigeAntal(members: RelationLine[]): number {
  const valgt: Set<string>[] = [];
  for (const m of members) {
    if (!sikkerSti(m.steps)) continue;
    const ns = innerNodes(m.steps);
    if (valgt.every((c) => disjunkt(c, ns))) valgt.push(ns);
  }
  return valgt.length;
}

function disjunkt(a: Set<string>, b: Set<string>): boolean {
  for (const x of b) if (a.has(x)) return false;
  return true;
}

// Tællende forled til en sammenslået linje. 1 → '' (intet forled).
const MULTIPLICITET_FORLED = ['', '', 'Dobbelt', 'Tredobbelt', 'Firdobbelt', 'Femdobbelt', 'Seksdobbelt'];
export function multiplicitetForled(n: number): string {
  return MULTIPLICITET_FORLED[n] ?? `${n}-dobbelt`;
}

// Slå linjer i SAMME afstand sammen: ens etiket ⇒ samme relation ad flere uafhængige
// anepar (dobbelt-fætterskab). Etiketten er den rette grupperings-nøgle — den kanoniserer
// allerede symmetriske afstande ((d1,d2)/(d2,d1)), grad, forskydning, halv OG køn til én
// streng, så kun reelt ens relationer flettes (et råt (d1,d2)-tuple ville fejle på symmetri).
// Bevarer nærmeste-først-rækkefølgen (lines er forsorteret).
function mergeSameDistanceLines(model: Model, lines: RelationLine[]): RelationLine[] {
  const groups: { key: string; medlemmer: RelationLine[] }[] = [];
  for (const l of lines) {
    // Korte ord grupperes på etiketten som før. En beskrivelse nævner anernes køn og retning (»din far og hans
    // bedstefar«), så dér er nøglen afstanden — samme gruppering som de gamle »N. grads … forskudt«-etiketter (#444).
    const key = erBeskrivelse(l.d1, l.d2)
      ? `beskrivelse|${Math.min(l.d1, l.d2)}|${Math.abs(l.d1 - l.d2)}|${l.half}`
      : l.label;
    // En vej, der udelukker en anden, står for sig selv: hvilken af dem der er rigtig, må id'erne ikke afgøre.
    const forSigSelv = lines.some((m) => m !== l && udelukkerHinanden(model, m, l));
    const g = forSigSelv ? undefined : groups.find((x) => x.key === key);
    if (g) g.medlemmer.push(l);
    else groups.push({ key: forSigSelv ? '' : key, medlemmer: [l] });
  }
  return groups.map(({ medlemmer: group }) => {
    if (group.length === 1) return group[0];
    const rep = group[0]; // nærmeste medlem driver etiket-base, sti og konfidens-felter
    // Forled foran basen; basens første bogstav gøres lille ("Dobbelt onkel & niece", "Dobbelt fætter/kusine").
    // En beskrivelse er en sætning, så dér står »Dobbelt slægtskab: …« foran.
    const forled = multiplicitetForled(group.length) + (erBeskrivelse(rep.d1, rep.d2) ? ' slægtskab:' : '');
    const label = `${forled} ${rep.label.charAt(0).toLowerCase()}${rep.label.slice(1)}`;
    // Konfidens-felterne arves fra repræsentanten (den viste sti), så usikker og
    // weakestKonfidens forbliver konsistente med det der vises i tidslinjen. Korroborationen
    // (uafhaengige ≥ 2) udtrykker separat at slægtskabet er bekræftet ad uafhængige veje.
    const uenige = [...new Set(group.flatMap((m) => m.uenigeBoern ?? []))];
    return { ...rep, ...(uenige.length ? { uenigeBoern: uenige } : {}), label, multiplicitet: group.length, aner: group.map((m) => m.coupleNames ?? m.lcaName), uafhaengige: uafhaengigeAntal(group) };
  });
}

// Hvilken af to linjer er nærmest: mindste samlede afstand, så mest balancerede, så stærkeste led. Negativ = x først,
// 0 = lige nære. Bruges også af personsidens slægtskabslinje til at vælge mellem ægtefæller (#356), så den vælger
// som finderen.
export function naermereLinje(x: RelationLine, y: RelationLine): number {
  return x.d1 + x.d2 - (y.d1 + y.d2)
    || Math.max(x.d1, x.d2) - Math.max(y.d1, y.d2)
    || weakRank(y.weakestKonfidens) - weakRank(x.weakestKonfidens);
}

// Beregn slægtskab mellem to personer: alle distinkte linjer (etiket + trin-for-trin-kæde).
export function computeRelationship(model: Model, aId: string, bId: string): RelationResult {
  const a = model.byId[aId];
  const b = model.byId[bId];
  const none: RelationResult = { found: false, label: '', lcaId: null, lcaName: '', steps: [], lines: [] };
  if (!a || !b) return none;
  if (a.id === b.id) {
    const line: RelationLine = { label: 'Samme person', lcaId: a.id, lcaName: a.name, half: false, d1: 0, d2: 0, steps: [], weakestKonfidens: null, usikker: false, multiplicitet: 1, aner: [a.name], uafhaengige: 0 };
    return { found: true, label: line.label, lcaId: a.id, lcaName: a.name, steps: [], lines: [line] };
  }

  const ra = ancestorReach(model, a.id);
  const rb = ancestorReach(model, b.id);
  const { mrcas, uenigeBoern } = udeladMuligeForaeldre(model, ra, rb, mostRecentCommon(model, ra, rb));
  if (!mrcas.length) {
    return { found: false, label: 'Ingen påvist forbindelse', lcaId: null, lcaName: '', steps: [], lines: [] };
  }

  const mrcaSet = new Set(mrcas);
  const styrke = (id: string) => weakRank(weakestOnPath(buildSteps(model, ra, rb, a.id, b.id, id)));
  const used = new Set<string>();
  const lines: RelationLine[] = [];

  for (const c of mrcas) {
    if (used.has(c)) continue;
    // Anepar: en anden MRCA der er ægtefælle til (eller ugift medforælder med) c → samme linje (helsøskende ≠ to linjer).
    // Kun i SAMME afstand på begge sider (review 37 M12): står ægtefællen nærmere ad en anden vej (fx et
    // barn af et andet ægteskab), er det en anden forbindelse, og parrets repræsentant ville ellers give
    // etiketten fra den forkerte afstand.
    const spouseIds = [...(model.indexes.spousesBy[c] || []).map((s) => s.id), ...(model.indexes.medforaeldreBy?.[c] ?? [])].filter((id): id is string => !!id);
    const partner = spouseIds.find((id) => mrcaSet.has(id) && !used.has(id) && id !== c
      && ra.dist[id] === ra.dist[c] && rb.dist[id] === rb.dist[c]) ?? null;
    used.add(c);
    if (partner) used.add(partner);

    const couple = partner != null;
    // Parret vises gennem den, hvis vej har det stærkeste svageste led; id afgør kun ved lighed (R38-11).
    const rep = couple ? ((styrke(c) - styrke(partner!) || (c < partner! ? 1 : -1)) > 0 ? c : partner!) : c;
    const d1 = ra.dist[rep];
    const d2 = rb.dist[rep];
    const half = !couple && isHalfThrough(model, ra, rb, rep);
    const steps = buildSteps(model, ra, rb, a.id, b.id, rep);
    const { koenAneA, koenAneB } = aneKoen(steps);
    const label = relationshipLabel(d1, d2, { koenA: a.koen, koenB: b.koen, half, koenAneA, koenAneB });
    const lcaName = model.byId[rep]?.name ?? '';
    const coupleNames = couple ? `${lcaName} & ${model.byId[rep === c ? partner! : c]?.name ?? ''}` : undefined;
    const weakestKonfidens = weakestOnPath(steps);
    const usikker = weakestKonfidens != null && KONFIDENS_RANK[weakestKonfidens] <= KONFIDENS_RANK.sandsynlig;
    // Børn på den viste vej: enten udgik en mulig forælder, eller vejen går selv gennem en.
    const uenige = steps.filter((s, i) => [c, partner].some((id) => id && uenigeBoern.get(id)?.has(s.id))
      || [steps[i - 1], steps[i + 1]].some((n) => n && model.indexes.udgaveUenigByEdge?.[`${s.id}|${n.id}`])).map((s) => s.id);
    lines.push({ ...(uenige.length ? { uenigeBoern: uenige } : {}), label, lcaId: rep, lcaName, coupleNames, half, d1, d2, steps, weakestKonfidens, usikker, multiplicitet: 1, aner: [coupleNames ?? lcaName], uafhaengige: sikkerSti(steps) ? 1 : 0 });
  }

  // Nærmeste først (naermereLinje), så id.
  lines.sort((x, y) => naermereLinje(x, y) || (x.lcaId < y.lcaId ? -1 : x.lcaId > y.lcaId ? 1 : 0));

  const merged = mergeSameDistanceLines(model, lines);
  const p = merged[0];
  // Tallet kommer fra hele stier, så en uangivet alternativ sti også kan bekræfte;
  // svageste staterede konfidens alene kan ikke afgøre korroboration i en flettet gruppe.
  const alternativSolidLinje = p.usikker && merged.some((l) => l.uafhaengige > 0);
  return { found: true, label: p.label, lcaId: p.lcaId, lcaName: p.lcaName, steps: p.steps, lines: merged, alternativSolidLinje };
}
