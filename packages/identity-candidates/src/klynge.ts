// Trin 7b L1b, Task 5: klyngning af en imports personas og kandidatgate mod prod (og, i led B, mod importens egne
// nye personer). Rent TypeScript uden I/O; cli.ts' `import-gate` er den tynde skal om `koerGate`.
//
// Kontrakt:
//  - Scoringen er `buildScored` fra @daa/core UDEN top-K og UDEN selvpar, og med navne-floor'en slået fra
//    (reviewCutoff 0): intet par pruned før scoring. `buildScored`'s blocking (første bogstav i den foldede navnenøgle +
//    fødselsårsvindue) er en del af kontrakten (B6): »alle par« betyder alle par INDEN FOR blocking.
//  - STANDARDSKALAEN (`scorePair`, ikke evidens-normaliseret): navn 0,6 + fødsel 0,2 + død 0,1 + køn 0,1. Et navn uden
//    årstal scorer højst 0,6. (Den evidens-normaliserede skala gav en score på op til 1,0 for et rent navnematch og
//    oversvømmede gaten med kort; måling på kopi 3, B31.)
//  - B31 (projektejeren 10/12): et par er et KANDIDATPAR, når standardscoren er >= cfg.kandidat OG (fødsels- eller
//    dødsår overlapper, ELLER det første navn har mindst to ord og samme efternavn (sidste ord i navnenøglen) som det
//    andet). Et navn på ét ord uden årstal giver aldrig et kandidatpar. Tilføjelse (afvejning, dokumenteret): et år, der
//    er kendt på begge sider og IKKE overlapper, nedlægger veto mod kandidatparret, også ved samme efternavn.
//  - C1/N1: et par er SIKKERT kun hvis navnenøglerne er IDENTISKE (ikke blot ens: `frederik lind` og `frederikke lind` er ikke
//    sikre), standardscoren >= cfg.sikker, mindst ét kendt år overlapper og intet år kendt på begge sider modsiger (veto).
//    Sikre par er altid kandidatpar. Accepteret rest: samme fulde navn og samme fødselsår sammenlægges, medmindre Task 7's
//    regel (to medlemmer med stamtavleplacering -> `kort`) fanger det.
//  - Klynger = union-find over sikre par. En klynge er `sikker` kun hvis ALLE medlemspar er sikre (komplet kobling, B6)
//    og intet kandidatpar, der ikke er sikkert, rører et medlem. Ellers `usikker` -> gate-udfald `kort`.
import { createHash } from 'node:crypto';
import { buildScored, defaultCfg, scorePair, type MatchCfg, type MatchFrame } from '@daa/core';
import { personaFrames, personFrames, type MatchPayload, type PersonaExportRow } from './frames';
import type { Candidate, Tier } from './rank';

export const GATE_VERSION = 'import-gate-2';

export type KlyngeCfg = { kandidat: number; sikker: number };
export type KlyngePar = { a: string; b: string; score: number };
export type Klynge = { id: string; medlemmer: string[]; udfald: 'sikker' | 'usikker'; par: KlyngePar[]; aarsag: string[] };

const round4 = (x: number) => Math.round(x * 10000) / 10000;

export function tjekCfg(cfg: KlyngeCfg): void {
  if (!(cfg.kandidat > 0 && cfg.kandidat <= cfg.sikker && cfg.sikker <= 1)) {
    throw new Error('tærsklerne skal opfylde 0 < kandidat <= sikker <= 1');
  }
}

/** sha256 af de sorterede persona_key'er (kanonisk JSON-liste, så ingen skilletegn kan flyde sammen). */
export function klyngeId(keys: string[]): string {
  return createHash('sha256').update(JSON.stringify([...keys].sort())).digest('hex');
}

type Par = {
  a: string; b: string; score: number; nameSim: number; birthOverlap: boolean; deathOverlap: boolean; sexEq: boolean;
  birthKendt: boolean; deathKendt: boolean; kandidat: boolean; sikker: boolean;
};

function scoringCfg(): MatchCfg {
  return { ...defaultCfg(), topK: Number.MAX_SAFE_INTEGER, reviewCutoff: 0 };
}

const ord = (nameKey: string) => nameKey.split(' ').filter(Boolean);
/** B31: første navn har >= 2 ord og samme sidste ord (efternavn) som det andet. */
const sammeEfternavn = (a: string, b: string) => { const x = ord(a), y = ord(b); return x.length >= 2 && y.length >= 1 && x[x.length - 1] === y[y.length - 1]; };

/** Alle par inden for blocking, vurderet på standardskalaen. `symmetrisk`: efternavnsreglen gælder begge veje (personas mod
 *  personas); ellers er a persona-siden (B31). */
function vurder(a: MatchFrame[], b: MatchFrame[], cfg: KlyngeCfg, symmetrisk: boolean): Par[] {
  const sc = scoringCfg();
  const fa = new Map(a.map((f) => [String(f.id), f] as const));
  const fb = new Map(b.map((f) => [String(f.id), f] as const));
  return buildScored(a, b, sc).map((p) => {
    const score = round4(Math.min(1, Math.max(0, scorePair(p.nameSim, p.birthOverlap, p.deathOverlap, p.sexEq, sc))));
    const aId = String(p.aId), bId = String(p.bId);
    const ka = fa.get(aId)!.nameKey, kb = fb.get(bId)!.nameKey;
    const birthKendt = Boolean(p.birthKendt), deathKendt = Boolean(p.deathKendt);
    const veto = (birthKendt && !p.birthOverlap) || (deathKendt && !p.deathOverlap);
    const aar = p.birthOverlap || p.deathOverlap;
    const efternavn = sammeEfternavn(ka, kb) || (symmetrisk && sammeEfternavn(kb, ka));
    const kandidat = score >= cfg.kandidat && !veto && (aar || efternavn);
    const sikker = score >= cfg.sikker && ka === kb && ka !== '' && aar && !veto;
    return { a: aId, b: bId, score, nameSim: p.nameSim, birthOverlap: p.birthOverlap, deathOverlap: p.deathOverlap,
             sexEq: p.sexEq, birthKendt, deathKendt, kandidat, sikker };
  });
}

const parNoegle = (a: string, b: string) => JSON.stringify(a < b ? [a, b] : [b, a]);
const cmp = (x: string, y: string) => (x < y ? -1 : x > y ? 1 : 0);

/** Personas mod hinanden: ét vurderet par pr. uordnet par (a < b), uden selvpar. */
function internePar(personas: MatchFrame[], cfg: KlyngeCfg): Par[] {
  const set = new Map<string, Par>();
  for (const p of vurder(personas, personas, cfg, true)) {
    if (p.a === p.b) continue;
    const k = parNoegle(p.a, p.b);
    if (!set.has(k)) set.set(k, p.a < p.b ? p : { ...p, a: p.b, b: p.a });
  }
  return [...set.values()].sort((x, y) => cmp(x.a, y.a) || cmp(x.b, y.b));
}

export function klyngPersonas(personas: MatchFrame[], cfg: KlyngeCfg): Klynge[] {
  tjekCfg(cfg);
  const keys = personas.map((p) => String(p.id));
  if (new Set(keys).size !== keys.length) throw new Error('persona_key skal være unik');
  const par = internePar(personas, cfg);
  const rod = new Map<string, string>(keys.map((k) => [k, k]));
  const find = (x: string): string => { while (rod.get(x) !== x) { rod.set(x, rod.get(rod.get(x)!)!); x = rod.get(x)!; } return x; };
  for (const p of par) if (p.sikker) { const ra = find(p.a), rb = find(p.b); if (ra !== rb) rod.set(rb, ra); }
  const komp = new Map<string, string[]>();
  for (const k of keys) { const r = find(k); (komp.get(r) ?? komp.set(r, []).get(r)!).push(k); }
  const out: Klynge[] = [];
  for (const m of komp.values()) {
    const medlemmer = [...m].sort();
    const mset = new Set(medlemmer);
    const beroerer = par.filter((p) => (mset.has(p.a) || mset.has(p.b)) && p.kandidat);
    const aarsag: string[] = [];
    const sikreInde = new Set(par.filter((p) => mset.has(p.a) && mset.has(p.b) && p.sikker).map((p) => parNoegle(p.a, p.b)));
    if (sikreInde.size !== (medlemmer.length * (medlemmer.length - 1)) / 2) aarsag.push('ikke_alle_par_sikre');
    if (beroerer.some((p) => !p.sikker)) aarsag.push('graensepar');
    out.push({
      id: klyngeId(medlemmer), medlemmer, udfald: aarsag.length === 0 ? 'sikker' : 'usikker',
      par: beroerer.map((p) => ({ a: p.a, b: p.b, score: p.score })), aarsag,
    });
  }
  return out.sort((x, y) => cmp(x.medlemmer[0], y.medlemmer[0]));
}

// ---------------------------------------------------------------------------------------------------------------------
// Gaten
// ---------------------------------------------------------------------------------------------------------------------

export type GatePersonaRow = PersonaExportRow & { persona_key?: string };
/** En af importens egne nye personer, med de personas (persona_key'er), der er bundet til den. */
export type EgenPerson = { person_id: number; persona_keys: string[] };
/** Gate-input (R5b): personas, prod-personer (MatchPayload), importens skriveliste af person-id'er og, til led B,
 *  importens egne nye personer (én række pr. person; personens navn og år står i `persons`). */
export type GateInput = { personas: GatePersonaRow[]; persons: MatchPayload; write_list: number[]; egne_personer: EgenPerson[] };
export type GateUdfald = 'ny_person' | 'kort' | 'samme_klynge';
export type GateKlynge = {
  klynge_id: string; medlemmer: string[]; klynge_udfald: 'sikker' | 'usikker';
  prod_kandidater: Array<{ person_id: number; score: number }>;
  egne_kandidater: Array<{ person_id: number; persona_keys: string[]; score: number }>;
  udfald: GateUdfald; aarsag: string[]; uden_navn: boolean;
  /** Lokal hash (I3): medlemmernes frames, kandidaternes frames og scores, tærskler, led, gate-version og udfald. Ingen
   *  lokale id'er for importens egne personer (de er forskellige fra kopi til prod); prod-person-id'er er stabile. */
  kort_hash: string;
};
export type GateResult = {
  gate_version: string; led: 'A' | 'B'; cfg: KlyngeCfg;
  klynger: GateKlynge[];
  /** Prod-kandidater (B31) i `red_record_identity_candidates`' format (rank.ts Candidate), pr. persona
   *  (source_persona_id). Aldrig importens egne personer. Selve kaldet ligger i kæden (Task 20). */
  registrering: Candidate[];
};

/** `red_record_identity_candidates`' `p_run`: serveren kræver præcis disse fem nøgler (schema.sql, IDENTITY_CANDIDATE_RUN_INVALID). */
export const REGISTRERING_RUN_NOEGLER = ['config', 'generator_version', 'input_sha256', 'input_spec', 'source_id'] as const;

/** Registreringens kørsel for en gate: serverens rene kandidatinput (`input_spec`/`input_sha256`/`source_id`, som registreringen
 *  genberegner) plus gatens egen version og konfiguration. `config` bærer led og tærskler, så led A og B ikke deler kørsel. */
export function registreringRun(exp: { source_id?: number; input_spec?: unknown; input_sha256?: string }, led: 'A' | 'B', cfg: KlyngeCfg) {
  return { config: { kandidat: cfg.kandidat, sikker: cfg.sikker, led }, generator_version: GATE_VERSION,
    input_sha256: exp.input_sha256 ?? null, input_spec: exp.input_spec ?? null, source_id: exp.source_id ?? null };
}

const frameJson = (f: MatchFrame) => ({ nameKey: f.nameKey, birthMin: f.birthMin, birthMax: f.birthMax, deathMin: f.deathMin,
  deathMax: f.deathMax, sex: f.sex });

export function koerGate(input: GateInput, led: 'A' | 'B', cfg: KlyngeCfg): GateResult {
  tjekCfg(cfg);
  const key = (r: GatePersonaRow) => r.persona_key ?? r.source_persona_id;
  const { frames, origins } = personaFrames(input.personas);
  const byKey = new Map(input.personas.map((r, i) => [key(r), i] as const));
  if (byKey.size !== input.personas.length) throw new Error('persona_key skal være unik');
  const klyngeFrames = frames.map((fr, i) => ({ ...fr, id: key(input.personas[i]) }));

  const skrevet = new Set(input.write_list.map(Number));
  const alle = personFrames(input.persons);
  const alleById = new Map(alle.map((p) => [Number(p.id), p] as const));
  const prod = alle.filter((p) => !skrevet.has(Number(p.id)));
  const sc = scoringCfg();

  // Prod-kandidater (B31): kandidatpar, rangeret pr. persona; tier som generatoren ville sætte den på standardskalaen.
  const alleProdPar = new Map<string, Par[]>();
  for (const p of vurder(frames, prod, cfg, false)) (alleProdPar.get(p.a) ?? alleProdPar.set(p.a, []).get(p.a)!).push(p);
  const registrering: Candidate[] = [];
  const prodPrPersona = new Map<string, Candidate[]>();
  for (const persona of frames) {
    const pid = String(persona.id);
    const sorteret = (alleProdPar.get(pid) ?? []).sort((x, y) => y.score - x.score || Number(x.b) - Number(y.b));
    const margin = sorteret.length < 2 ? Infinity : sorteret[0].score - sorteret[1].score;
    const origin = origins.get(pid) ?? { name: null, birth: null, death: null };
    const liste: Candidate[] = [];
    sorteret.filter((p) => p.kandidat).forEach((p, i) => {
      const kunNavn = !p.birthKendt && !p.deathKendt;
      const tier: Tier = i === 0 && !kunNavn && p.score >= sc.autoCutoff && margin >= sc.ambiguityMargin ? 'auto'
        : p.score >= sc.reviewCutoff ? 'review' : 'none';
      const signals = ['name', ...(p.birthOverlap ? ['birth'] : []), ...(p.deathOverlap ? ['death'] : []), ...(p.sexEq ? ['sex'] : [])];
      liste.push({ source_persona_id: pid, candidate_person_id: Number(p.b), rank: i + 1, score: p.score, tier,
        basis: { signals, name_origin: origin.name ?? 'unknown', birth_origin: origin.birth, death_origin: origin.death,
                 member_scores: [{ person_id: Number(p.b), score_raw: p.score, signals }] } });
    });
    prodPrPersona.set(pid, liste);
    registrering.push(...liste);
  }

  // Egne personer (kun led B): kandidatpar og sikre par pr. (persona, egen person).
  const egnePar = new Map<string, Map<number, Par>>();
  if (led === 'B' && input.egne_personer.length > 0) {
    const egneFrames = input.egne_personer.map((e) => {
      const fr = alleById.get(Number(e.person_id));
      if (!fr) throw new Error(`egen person ${e.person_id} findes ikke i persons-payloaden`);
      return { ...fr, id: String(e.person_id) };
    });
    for (const p of vurder(klyngeFrames, egneFrames, cfg, false)) {
      (egnePar.get(p.a) ?? egnePar.set(p.a, new Map()).get(p.a)!).set(Number(p.b), p);
    }
  }
  const egenKeys = new Map(input.egne_personer.map((e) => [Number(e.person_id), [...e.persona_keys].sort()] as const));

  const klynger: GateKlynge[] = klyngPersonas(klyngeFrames, cfg).map((k) => {
    const prodScore = new Map<number, number>();
    for (const m of k.medlemmer) {
      for (const c of prodPrPersona.get(input.personas[byKey.get(m)!].source_persona_id) ?? []) {
        prodScore.set(c.candidate_person_id, Math.max(prodScore.get(c.candidate_person_id) ?? 0, c.score));
      }
    }
    const prodKand = [...prodScore].map(([person_id, score]) => ({ person_id, score }))
      .sort((x, y) => y.score - x.score || x.person_id - y.person_id);
    const egneScore = new Map<number, number>();
    for (const m of k.medlemmer) for (const [pid, p] of egnePar.get(m) ?? []) {
      if (p.kandidat) egneScore.set(pid, Math.max(egneScore.get(pid) ?? 0, p.score));
    }
    const egneKand = [...egneScore].map(([person_id, score]) => ({ person_id, persona_keys: egenKeys.get(person_id) ?? [], score }))
      .sort((x, y) => y.score - x.score || x.person_id - y.person_id);

    const udenNavn = k.medlemmer.some((m) => !klyngeFrames[byKey.get(m)!].nameKey);
    const aarsag = [...k.aarsag];
    let udfald: GateUdfald;
    if (udenNavn) { udfald = 'kort'; aarsag.push('uden_navn'); }
    else if (k.udfald === 'usikker') { udfald = 'kort'; aarsag.push('usikker_klynge'); }
    else if (prodKand.length > 0) { udfald = 'kort'; aarsag.push('prod_kandidat'); }
    else if (egneKand.length > 0) {
      // Én egen person, sikker mod ALLE klyngens medlemmer, og ingen anden egen kandidat: samme klynge. Alt andet er et kort.
      const sikre = egneKand.filter((e) => k.medlemmer.every((m) => egnePar.get(m)?.get(e.person_id)?.sikker === true));
      if (egneKand.length === 1 && sikre.length === 1) udfald = 'samme_klynge';
      else { udfald = 'kort'; aarsag.push('egen_kandidat_uafklaret'); }
    } else udfald = 'ny_person';

    const hashGrundlag = {
      gate_version: GATE_VERSION, led, cfg: { kandidat: cfg.kandidat, sikker: cfg.sikker }, udfald,
      medlemmer: k.medlemmer.map((m) => ({ persona_key: m, frame: frameJson(klyngeFrames[byKey.get(m)!]) })),
      prod: prodKand.map((c) => ({ person_id: c.person_id, score: c.score, frame: frameJson(alleById.get(c.person_id)!) })),
      egne: egneKand.map((c) => ({ persona_keys: c.persona_keys, score: c.score, frame: frameJson(alleById.get(c.person_id)!) })),
    };
    const kortHash = createHash('sha256').update(JSON.stringify(hashGrundlag)).digest('hex');
    return { klynge_id: k.id, medlemmer: k.medlemmer, klynge_udfald: k.udfald, prod_kandidater: prodKand, egne_kandidater: egneKand,
             udfald, aarsag, uden_navn: udenNavn, kort_hash: kortHash };
  });

  return { gate_version: GATE_VERSION, led, cfg, klynger, registrering };
}
