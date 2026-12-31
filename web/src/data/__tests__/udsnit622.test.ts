// #622 punkt 1b, trin 1, opgave 7: bygger web den samme model af et udsnit som af hele registret? Svarene er databasens egne
// (tests/fixtures/udsnit-622.json, skrevet og kontrolleret af tests/sql/test-udsnit-622.sh); testpersonerne står i tests/sql/fixtures/udsnit-622-data.sql.
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import {
  besiddelsensSlaegter, computeRelationship, coordinateRowToExtId, erBesiddelse, evidensRaekker, ingenForbindelseTekst, medSynligeSlaegter, modelForSlaegt,
  slaegtskabsKontekst, visesUnder, type LaeserSlaegt,
} from '@daa/core';
import { describe, expect, it } from 'vitest';
import { bygModel } from '../bygModel';
import type { Model } from '../types';
import type { FuldRaekker } from './facitKreds';

type Raekker = Omit<FuldRaekker, 'linjer' | 'skemaer' | 'skemaindgange' | 'skemalinjer' | 'kilder'>;
type Pladser = { [felt: string]: number[] | Pladser };
type Fil = {
  slaegter: { id: number; navn: string; slug: string }[]; ejere: { estate_id: number; person_id: number; rolle: string }[]; godser: number[];
  besiddelser: { estate_id: number; slaegter: number[] }[]; fuld: FuldRaekker; opslag: Record<string, number | null>;
  svar: (Pladser & { slaegter: number[]; kant: number[] })[];
};
const fil = JSON.parse(readFileSync(resolve(import.meta.dirname, '../../../../tests/fixtures/udsnit-622.json'), 'utf8')) as Fil;
const { fuld } = fil;

// Pladserne i `fuld` tilbage til rækker.
const hent = (p: Pladser, kilde: unknown): unknown => Object.fromEntries(Object.entries(p).map(([k, v]) => {
  const her = (kilde as Record<string, unknown>)[k];
  return [k, Array.isArray(v) ? v.map((i) => (her as unknown[])[i]) : hent(v, her)];
}));
const svar = fil.svar.map(({ slaegter, kant, ...p }) => ({ raekker: hent(p, fuld) as Raekker, slaegter: slaegter?.map(String), kant: new Set(kant?.map(String)) }));
const spoerg = (navn: string) => { const i = fil.opslag[navn]; return i == null ? null : svar[i]; };

const synlige = new Set(fil.slaegter.map((s) => String(s.id)));
const slaegtNavne = Object.fromEntries(fil.slaegter.map((s) => [String(s.id), s.navn]));
// Som loadModel og Folgesvend: de små fælles tabeller hentes altid helt, og linjer i slægter, gæsten ikke ser, tages ud.
const byg = (r: Raekker): Model => medSynligeSlaegter(bygModel({
  persons: r.personer, members: r.familiemedlemmer, extIds: r.koordinater.map(coordinateRowToExtId), lineageRows: fuld.linjer, schemes: fuld.skemaer,
  schemeEntries: fuld.skemaindgange, schemeMappings: fuld.skemalinjer, sources: fuld.kilder,
  ...evidensRaekker(r), foraeldreUkendt: hele.foraeldreUkendt(r), udenLinje: r.slaegter_uden_linje,
}, { collapse: true }).model, synlige, slaegtNavne);
const hele = {
  foraeldreUkendt: ({ foraeldre_ukendt: f }: Raekker) => ({ facts: f.fakta, conclusions: f.konklusioner, assertions: f.paastande, citations: f.henvisninger }),
};

const model = byg(fuld);
const modeller = svar.map((s) => byg(s.raekker));
const kanon = (m: Model, id: string) => m.canonicalIdById?.[id] ?? id;
const ider = (r: Raekker) => r.personer.map((p) => String(p.id));
const N = 920000;


// Alt, modellen siger om én person. `familie`: også ægtefæller, forældre og børn, som kun kernen har fuldt.
function omPerson(m: Model, id: string, familie: boolean) {
  const { parentId, spouse, ...person } = m.byId[id];
  const x = m.indexes;
  const alene = {
    person, slaegtled: m.genCoordsByPerson?.[id], bogNr: m.bogNrBy?.[id], kilder: m.sourcesBy?.[id], linjer: m.linjeRaekkerBy?.[id], linjenoegler: m.lineage?.byPerson[id],
    udenLinje: m.lineage?.udenLinje?.[id], foedenavn: m.foedenavne?.[id], ukendteForaeldre: m.parentsUnknownByPerson?.[id],
  };
  if (!familie) return alene;
  const familier = Object.keys(x.childrenByUnion[id] ?? {});
  return {
    ...alene, parentId, spouse, aegtefaeller: x.spousesBy[id], medforaeldre: x.medforaeldreBy[id], foraeldre: x.parentsByChild[id], boern: [...(x.childIdx[id] ?? [])],
    boernPrFamilie: x.childrenByUnion[id], familier: familier.map((f) => x.unionById[f]), foersteFamilie: x.foersteFamilieByChild?.[id],
    konfidens: (x.parentsByChild[id] ?? []).map((f) => [x.konfByEdge[`${id}|${f}`], x.udgaveUenigByEdge?.[`${id}|${f}`]]),
  };
}

const navneFor = (i: number) => Object.keys(fil.opslag).filter((k) => fil.opslag[k] === i);
const udsnit = svar.flatMap((s, i) => (s.slaegter ? [{ ...s, m: modeller[i], navn: navneFor(i)[0] }] : []));
const alle = ider(fuld);
const personer = model.persons.map((p) => p.id);

describe('slægtsudsnittet', () => {
  it('testdata rummer det, der skal prøves', () => {
    expect(udsnit.length).toBeGreaterThan(20);
    expect(udsnit.filter((s) => s.navn.startsWith('slægt ')).length).toBeGreaterThanOrEqual(4);
    expect(udsnit.some((s) => s.kant.size > 10)).toBe(true);
    expect(kanon(model, '920081')).toBe('920080'); // kæden 80-87 samles, 90-97 falder
    expect(kanon(model, '920091')).toBe('920091');
  });

  it.each(udsnit)('$navn: alle i udsnittet er som i hele registret, og kernen har hele sin familie', ({ m, raekker, kant }) => {
    for (const id of ider(raekker)) {
      expect(kanon(m, id), id).toBe(kanon(model, id));
      if (kanon(m, id) === id) expect(omPerson(m, id, !kant.has(id)), id).toEqual(omPerson(model, id, !kant.has(id)));
    }
  });

  // Tallene i linjelisten gælder kun udsnittet; stifteren er hele registrets, også når linjen er en anden slægts, og han ikke selv er med.
  // KENDT AFVIGELSE: databasen finder stifteren pr. bog og kode. Er to koder samme linje (A1 og B3 er begge 920011), og har udsnittet kun
  // personer fra den ene, mangler den andens stifter, og klienten vælger den, den har: 920001, hvor hele registret siger 920121.
  it('hvert svar har samme navn og stifter for de linjer, dets personer står i', () => {
    let udenfor = 0;
    const forkerte: Record<string, unknown> = {};
    for (const [i, s] of svar.entries()) {
      const m = modeller[i], stiftere = (x: Model) => new Map(x.lineage!.list.map((l) => [l.linje, [l.navn, l.headId && kanon(model, l.headId)]]));
      const [her, vil] = [stiftere(m), stiftere(model)], brugte = new Set(ider(s.raekker).flatMap((id) => m.lineage!.byPerson[kanon(m, id)] ?? []));
      for (const l of m.lineage!.list) if ([l.linje, ...Object.keys(m.lineage!.kanonisk ?? {}).filter((k) => m.lineage!.kanonisk![k] === l.linje)].some((k) => brugte.has(k))) {
        if (JSON.stringify(her.get(l.linje)) !== JSON.stringify(vil.get(l.linje))) forkerte[l.linje] = [her.get(l.linje), vil.get(l.linje)];
        if (l.headId && !m.byId[kanon(m, l.headId)]) udenfor++;
      }
    }
    expect(forkerte).toEqual({ 'slaegt:920101:lineage:920011:scheme:canonical': [['Linje A1', '920001'], ['Linje A1', '920121']] });
    expect(udenfor).toBeGreaterThan(5);
  });

  it.each(udsnit.filter((s) => s.slaegter.length === 1))('$navn: slægtens sider har samme personer, linjer og navn', ({ m, slaegter: [s] }) => {
    const a = modelForSlaegt(m, s), b = modelForSlaegt(model, s);
    expect(b.persons.length).toBeGreaterThan(0);
    expect(a.persons.map((p) => p.id)).toEqual(b.persons.map((p) => p.id));
    expect([a.lineage!.list, a.slaegtsnavn]).toEqual([b.lineage!.list, b.slaegtsnavn]);
  });
});

describe('hvilke slægter en person og en besiddelse vises under', () => {
  // Databasen følger registrets rækker. Klienten fjerner en forælder, der er født efter barnet (131), afviser at samle to poster, hvis levetider
  // ikke passer (133 og hans kone 134), regner kun barnets første fødselsfamilie (135) og viser kun to partnere i en familie som gift (140).
  // Derfor kan databasen have en slægt for meget, men aldrig en for lidt.
  const FOR_MEGET: Record<string, string[]> = {
    920131: ['920101'], 920133: ['920101'], 920134: ['920101'], 920135: ['920102'], 920140: ['920101'],
  };

  it('databasens slægter er klientens på hele registret, bortset fra de fem kendte', () => {
    const forMeget: Record<string, string[]> = {};
    for (const id of alle) {
      const db = spoerg(`person ${id}`)!.slaegter, klient = visesUnder(model, kanon(model, id));
      expect(db, id).toEqual(expect.arrayContaining(klient));
      if (db.length > klient.length) forMeget[id] = db.filter((s) => !klient.includes(s));
    }
    expect(forMeget).toEqual(FOR_MEGET);
  });

  it('klientens egen regel giver det samme på personens udsnit som på hele registret, også for de fem', () => {
    for (const id of alle) {
      const m = modeller[fil.opslag[`person ${id}`]!];
      expect(visesUnder(m, kanon(m, id)).sort(), id).toEqual(visesUnder(model, kanon(model, id)).sort());
    }
  });

  it('besiddelserne har de samme slægter; standardslægten er et særskilt svar her', () => {
    const laeser: LaeserSlaegt[] = [{ slug: 'reventlow', navn: 'Standard' }, ...fil.slaegter.map((s) => ({ id: String(s.id), slug: `s${s.id}`, navn: s.navn }))];
    expect(fil.besiddelser.map((b) => b.estate_id)).toEqual(fil.godser);
    for (const b of fil.besiddelser) {
      const ejerIds = fil.ejere.filter((e) => e.estate_id === b.estate_id && erBesiddelse(e.rolle)).map((e) => String(e.person_id));
      const klient = besiddelsensSlaegter({ ejerIds }, model, laeser).map((s) => s.id ?? 'standard').sort();
      expect(b.slaegter.length ? b.slaegter.map(String) : ['standard'], String(b.estate_id)).toEqual(klient);
    }
    expect(fil.besiddelser.filter((b) => b.slaegter.length).length).toBeGreaterThan(4);
  });
});

// En forespørgsel om to er summen af to om én, bortset fra koblinger mellem poster på hver sin side. Det prøves mod databasens egne svar om to.
const saet = (navn: string) => { const s = spoerg(navn); return s && new Set(ider(s.raekker)); };
const koordinatNr = new Map(fuld.koordinater.map((k, i) => [k, i]));
function raekkerOm(med: ReadonlySet<string>, koordinater: Raekker['koordinater'], fra: Raekker = fuld): Raekker {
  const har = (id: unknown) => med.has(String(id));
  const familiemedlemmer = fra.familiemedlemmer.filter((m) => har(m.person_id)), familier = new Set(familiemedlemmer.map((m) => String(m.family_id)));
  const evidens = <E extends Raekker['foedenavne']>(e: E, valgt: (id: unknown) => boolean): E => {
    const fakta = e.fakta.filter((f) => valgt(f.subjekt_id)), f = new Set(fakta.map((x) => x.id));
    const konklusioner = e.konklusioner.filter((k) => f.has(k.target_id)), a = new Set(konklusioner.map((k) => k.valgt_assertion_id));
    const h = (e as { henvisninger?: { assertion_id: number }[] }).henvisninger;
    return { ...e, fakta, konklusioner, paastande: e.paastande.filter((x) => a.has(x.id)), ...(h && { henvisninger: h.filter((x) => a.has(x.assertion_id)) }) };
  };
  return {
    ...fra, familiemedlemmer, koordinater, personer: fra.personer.filter((p) => har(p.id)), ugifte_familier: fra.ugifte_familier!.filter((f) => familier.has(String(f))),
    samme_som: fra.samme_som.filter((e) => har(e.alias) && har(e.canonical)), postmarkeringer: fra.postmarkeringer.filter((e) => har(e.subjekt_id) && har(e.objekt_id)),
    slaegter_uden_linje: fra.slaegter_uden_linje!.filter((u) => har(u.person_id)), skilsmisser: evidens(fra.skilsmisser as never, (id) => familier.has(String(id))),
    foedenavne: evidens(fra.foedenavne, har), foraeldre_ukendt: evidens(fra.foraeldre_ukendt as never, har),
  };
}
const kredsOmTo = (a: string, b: string): Raekker => {
  const [x, y] = [a, b].map((id) => spoerg(`aner ${id}`)!.raekker);
  return raekkerOm(new Set([...ider(x), ...ider(y)]), [...new Set([...x.koordinater, ...y.koordinater])].sort((p, q) => koordinatNr.get(p)! - koordinatNr.get(q)!));
};

describe('anekredsen', () => {
  it('to personer: databasens svar er summen af de to enkelte', () => {
    const par = Object.keys(fil.opslag).filter((k) => /^aner \d+ \d+$/.test(k) && fil.opslag[k] != null);
    expect(par.length).toBeGreaterThan(80);
    for (const k of par) {
      const [, a, b] = k.split(' ');
      expect(kredsOmTo(a, b), k).toMatchObject(spoerg(k)!.raekker); // de fælles tabeller står kun i `fuld`
    }
  });

  it('alle par, begge veje: samme slægtskab, samme linje over navnet og samme tekst uden fælles ane', () => {
    const fundet = { slaegt: 0, gift: 0, ingen: 0 };
    for (const [i, a] of personer.entries()) for (const b of personer.slice(i)) {
      const m = byg(kredsOmTo(a, b));
      for (const [x, y] of [[a, b], [b, a]]) {
        const ventet = computeRelationship(model, x, y), kontekst = slaegtskabsKontekst(model, x, y);
        // Billigst først: næsten alle par er ens, og toEqual koster.
        const fik = [computeRelationship(m, x, y), slaegtskabsKontekst(m, x, y), ingenForbindelseTekst(m, x, y)], vil = [ventet, kontekst, ingenForbindelseTekst(model, x, y)];
        if (JSON.stringify(fik) !== JSON.stringify(vil)) expect(fik, `${x} og ${y}`).toEqual(vil);
        if (ventet.found) fundet.slaegt++; else if (kontekst.art === 'gift') fundet.gift++; else fundet.ingen++;
      }
    }
    expect(Object.values(fundet).every((n) => n > 20), JSON.stringify(fundet)).toBe(true);
  }, 120_000);
});

describe('samme person i to bøger, når koblingerne er forkerte', () => {
  type Kant = { alias: string; canonical: string };
  const foraeldre = new Map<string, string[]>();
  for (const m of fuld.familiemedlemmer) if (m.rolle === 'barn') {
    const id = String(m.person_id);
    foraeldre.set(id, [...(foraeldre.get(id) ?? []), ...fuld.familiemedlemmer.filter((x) => x.family_id === m.family_id && String(x.rolle).toLowerCase() === 'partner').map((x) => String(x.person_id))]);
  }
  // Personernes øvrige poster og, med `aner`, alle deres aner: det, databasen lægger til en kerne og en kant.
  function udvid(start: Iterable<string>, kanter: Kant[], aner: boolean): Set<string> {
    const ud = new Set(start), koe = [...ud];
    for (let i = 0; i < koe.length; i++) {
      const naeste = [...kanter.flatMap((e) => (e.alias === koe[i] ? [e.canonical] : e.canonical === koe[i] ? [e.alias] : [])), ...(aner ? foraeldre.get(koe[i]) ?? [] : [])];
      for (const n of naeste) if (!ud.has(n)) { ud.add(n); koe.push(n); }
    }
    return ud;
  }
  const rigtige = fuld.samme_som.map((e) => ({ alias: String(e.alias), canonical: String(e.canonical) }));

  it('databasens udsnit og anekredse er lukket opad: ingen post og ingen ane mangler', () => {
    for (const s of svar) expect(udvid(ider(s.raekker), rigtige, true).size).toBe(s.raekker.personer.length);
  });

  // 100 runder med 12 opdigtede koblinger. Udsnit, hele og fire personer fra dem, udvides, som databasen ville gøre det. Tallet er antal poster, der får et andet kanonisk id.
  function forskelle(aner: boolean): number {
    let s = 622, n = 0;
    const tal = (max: number) => { s = (s * 48271) % 2147483647; return s % max; };
    for (let runde = 0; runde < 100; runde++) {
      const nye = Array.from({ length: 12 }, () => ({ alias: alle[tal(alle.length)], canonical: alle[tal(alle.length)] })).filter((e) => e.alias !== e.canonical);
      const kanter = [...rigtige, ...nye], fra = { ...fuld, samme_som: kanter } as Raekker, hel = byg(fra);
      for (let k = 0; k < 6; k++) {
        const start = ider(svar[tal(svar.length)].raekker), med = udvid(k < 3 ? start : start.slice(0, 4), kanter, aner);
        const del = byg(raekkerOm(med, fuld.koordinater, fra));
        for (const id of med) if (kanon(del, id) !== kanon(hel, id)) n++;
      }
    }
    return n;
  }
  it('samme kanoniske post for alle i udsnittet', () => expect(forskelle(true)).toBe(0), 60_000);
  it('uden anerne ville det gå galt', () => expect(forskelle(false)).toBeGreaterThan(0), 60_000);
});
