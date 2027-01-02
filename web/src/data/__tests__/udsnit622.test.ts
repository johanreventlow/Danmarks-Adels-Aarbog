// #622 punkt 1b, trin 1, opgave 7: bygger web den samme model af et udsnit som af hele registret? Svarene er databasens egne
// (tests/fixtures/udsnit-622.json og -redaktoer.json, skrevet og kontrolleret af tests/sql/test-udsnit-622.sh); testpersonerne står i tests/sql/fixtures/udsnit-622-data.sql.
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import {
  besiddelsensSlaegter, computeRelationship, coordinateRowToExtId, erBesiddelse, evidensRaekker, ingenForbindelseTekst, medSynligeSlaegter, modelForSlaegt, opstilTrae,
  slaegtensGeo, slaegtskabsKontekst, visesUnder, type LaeserSlaegt,
} from '@daa/core';
import { attrapBase } from '@daa/core/test/attrapBase';
import { describe, expect, it, vi } from 'vitest';
const base = vi.hoisted(() => ({ supabase: {} as Record<string, unknown> }));
vi.mock('../../supabase', () => base);
import { bygModel } from '../bygModel';
import { hentSlaegtGeo } from '../slaegtGeo';
import { bygUdsnit, slaegtsModel, type UdsnitRaekker } from '../udsnit';
import type { Model } from '../types';
import type { FuldRaekker } from './facitKreds';

type Raekker = Omit<FuldRaekker, 'linjer' | 'skemaer' | 'skemaindgange' | 'skemalinjer' | 'kilder'>;
type Pladser = { [felt: string]: number[] | Pladser };
type Fil = {
  slaegter: { id: number; navn: string; slug: string }[]; ejere: { estate_id: number; person_id: number; rolle: string }[]; godser: number[];
  besiddelser: { estate_id: number; slaegter: number[] }[]; fuld: FuldRaekker; opslag: Record<string, number | null>;
  svar: (Pladser & { slaegter: number[]; kant: number[] })[];
};
// Hvad én læser får: gæstens svar prøves grundigt nedenfor, redaktørens på slægternes sider (sidst i filen).
function laes(navn: string) {
  const fil = JSON.parse(readFileSync(resolve(import.meta.dirname, '../../../../tests/fixtures', navn), 'utf8')) as Fil;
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
  const bygAlt = (r: Raekker) => bygModel({
    persons: r.personer, members: r.familiemedlemmer, extIds: r.koordinater.map(coordinateRowToExtId), lineageRows: fuld.linjer, schemes: fuld.skemaer,
    schemeEntries: fuld.skemaindgange, schemeMappings: fuld.skemalinjer, sources: fuld.kilder,
    ...evidensRaekker(r), foraeldreUkendt: hele.foraeldreUkendt(r), udenLinje: r.slaegter_uden_linje,
  }, { collapse: true });
  const byg = (r: Raekker): Model => medSynligeSlaegter(bygAlt(r).model, synlige, slaegtNavne);
  const hele = {
    foraeldreUkendt: ({ foraeldre_ukendt: f }: Raekker) => ({ facts: f.fakta, conclusions: f.konklusioner, assertions: f.paastande, citations: f.henvisninger }),
  };

  const model = byg(fuld);
  const modeller = svar.map((s) => byg(s.raekker));
  const kanon = (m: Model, id: string) => m.canonicalIdById?.[id] ?? id;
  const ider = (r: Raekker) => r.personer.map((p) => String(p.id));
  const navneFor = (i: number) => Object.keys(fil.opslag).filter((k) => fil.opslag[k] === i);
  const udsnit = svar.flatMap((s, i) => (s.slaegter ? [{ ...s, m: modeller[i], navn: navneFor(i)[0] }] : []));
  // Klientens egen vej fra svaret til siden (udsnit.ts).
  const faelles = { lineageRows: fuld.linjer, schemes: fuld.skemaer, schemeEntries: fuld.skemaindgange, schemeMappings: fuld.skemalinjer, sources: fuld.kilder };
  const sider = udsnit.filter((s) => s.navn.startsWith('slægt ') && s.slaegter.length === 1).map((s) => {
    const raa = bygUdsnit({ ...s.raekker, version: 1, slaegter: s.slaegter, kant: [...s.kant] } as unknown as UdsnitRaekker, faelles);
    return { ...s, slaegt: s.slaegter[0], raa, u: medSynligeSlaegter(raa, synlige, slaegtNavne) };
  });
  const laeser: LaeserSlaegt[] = [{ slug: 'reventlow', navn: 'Standard' }, ...fil.slaegter.map((s) => ({ id: String(s.id), slug: `s${s.id}`, navn: s.navn }))];
  const godser = fil.godser.map((id) => ({
    id, ejerIds: fil.ejere.filter((e) => e.estate_id === id && erBesiddelse(e.rolle)).map((e) => String(e.person_id)),
    slaegtIder: fil.besiddelser.find((b) => b.estate_id === id)!.slaegter.map(String),
  }));
  return { fil, fuld, svar, spoerg, synlige, slaegtNavne, bygAlt, byg, model, modeller, kanon, ider, navneFor, udsnit, sider, laeser, godser };
}
const { fil, fuld, svar, spoerg, bygAlt, byg, model, modeller, kanon, ider, navneFor, udsnit, sider, laeser, godser } = laes('udsnit-622.json');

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
  // To koder kan være samme linje (A1 og B3 er begge 920011): derfor skal svaret have alle linjers stiftere, ikke kun dem, personerne bruger.
  it('hvert svar har samme navn og stifter for de linjer, dets personer står i', () => {
    let udenfor = 0;
    for (const [i, s] of svar.entries()) {
      const m = modeller[i], stiftere = (x: Model) => new Map(x.lineage!.list.map((l) => [l.linje, [l.navn, l.headId && kanon(model, l.headId)]]));
      const [her, vil] = [stiftere(m), stiftere(model)], brugte = new Set(ider(s.raekker).flatMap((id) => m.lineage!.byPerson[kanon(m, id)] ?? []));
      for (const l of m.lineage!.list) if ([l.linje, ...Object.keys(m.lineage!.kanonisk ?? {}).filter((k) => m.lineage!.kanonisk![k] === l.linje)].some((k) => brugte.has(k))) {
        expect(her.get(l.linje), `${navneFor(i)[0]} ${l.linje}`).toEqual(vil.get(l.linje));
        if (l.headId && !m.byId[kanon(m, l.headId)]) udenfor++;
      }
    }
    expect(model.lineage!.list.find((l) => l.linje === 'slaegt:920101:lineage:920011:scheme:canonical')!.headId).toBe('920121'); // B3's, ikke A1's
    expect(udenfor).toBeGreaterThan(5);
  });

  it.each(udsnit.filter((s) => s.slaegter.length === 1))('$navn: slægtens sider har samme personer, linjer og navn', ({ m, slaegter: [s] }) => {
    const a = modelForSlaegt(m, s), b = modelForSlaegt(model, s);
    expect(b.persons.length).toBeGreaterThan(0);
    expect(a.persons.map((p) => p.id)).toEqual(b.persons.map((p) => p.id));
    expect([a.lineage!.list, a.slaegtsnavn]).toEqual([b.lineage!.list, b.slaegtsnavn]);
  });
});

// Klientens egen vej fra svaret til siden (udsnit.ts) mod den, hele registret går.
describe('udsnittet, som slægtens sider bruger det', () => {
  const hos = (e: { ejerIds: string[]; slaegtIder?: string[] }, m: Parameters<typeof besiddelsensSlaegter>[1]) => besiddelsensSlaegter(e, m, laeser).map((s) => s.slug).sort();

  it('testdata har mindst tre slægter med hver sin kant', () => {
    expect(sider.length).toBeGreaterThanOrEqual(3);
    expect(sider.filter((s) => s.u.ikkeHeltHentet.size > 0).length).toBeGreaterThanOrEqual(2);
  });
  it.each(sider)('$navn: samme personer i samme orden, linjer og slægtsnavn som modelForSlaegt af hele registret', ({ u, slaegt }) => {
    const a = slaegtsModel(u, slaegt), b = modelForSlaegt(model, slaegt);
    expect(a.persons.map((p) => p.id)).toEqual(b.persons.map((p) => p.id));
    expect([a.lineage!.list, a.slaegtsnavn]).toEqual([b.lineage!.list, b.slaegtsnavn]);
  });
  it.each(sider)('$navn: kanten er netop dem, der kun har poster på den, og ingen af slægtens egne', ({ u, raekker, kant, slaegt }) => {
    const iKernen = new Set(ider(raekker).filter((id) => !kant.has(id)).map((id) => kanon(model, id)));
    expect([...u.ikkeHeltHentet].sort()).toEqual(u.personerIUdsnit.map((p) => p.id).filter((id) => !iKernen.has(id)).sort());
    expect(slaegtsModel(u, slaegt).persons.filter((p) => u.ikkeHeltHentet.has(p.id))).toEqual([]);
  });
  it.each(sider)('$navn: hver besiddelse står hos de samme slægter som med hele registret', ({ u }) => {
    for (const { id, ejerIds, slaegtIder } of godser) expect(hos({ ejerIds, slaegtIder }, u), String(id)).toEqual(hos({ ejerIds }, model));
  });

  // Steder, fakta og ejerperioder er opdigtede: hver person født i samme by, hver familie viet der, hvert gods i byen.
  it('kortet: samme punkter; mangler en ejer i udsnittet, siger godset, at dets årstal ikke er hele', async () => {
    const familier = [...new Set(fuld.familiemedlemmer.map((m) => m.family_id))];
    const fakta = [...alle.map((id) => ['person', id, 'fødsel']), ...familier.map((id) => ['family', id, 'vielse'])]
      .map(([subjekt_type, subjekt_id, faktatype], i) => ({ id: i + 1, subjekt_type, subjekt_id, faktatype, sted_id: 1 }));
    // Et gods med en ejer fra hver sin slægt, som den anden slægts udsnit ikke har.
    const [x, y] = sider.slice(0, 2).map(({ u }, i) => u.personerIUdsnit.find((p) => !sider[1 - i].u.byId[p.id])!.id);
    const faelles = { id: 999, ejerIds: [x, y], slaegtIder: [sider[0].slaegt, sider[1].slaegt] }, alleGodser = [...godser, faelles];
    const ejere = [...fil.ejere, ...[x, y].map((id) => ({ estate_id: 999, person_id: Number(id), rolle: 'ejer' }))];
    const aar = { ejerperiode_start_min: '1700-01-01', ejerperiode_start_max: '1700-12-31', ejerperiode_end_min: '1710-01-01', ejerperiode_end_max: '1710-12-31', ejerperiode_type: 'closed' };
    const estate = alleGodser.map(({ id }) => ({ id, navn: `Gods ${id}`, slags: 'gods', sted_id: null, godssted_id: 1 }));
    const sb = attrapBase({
      estate, place: [{ id: 1, navn: 'Prøveby', lat: 55, lon: 11, parent_id: null, type: 'by', koord_sikkerhed: 'sikker', wikidata_qid: null, koord_kilde: null }],
      fact: fakta, conclusion: [], assertion: [], fact_steddetalje: [],
      relation: ejere.map((e, i) => ({ id: i + 1, subjekt_type: 'person', subjekt_id: e.person_id, objekt_type: 'estate', objekt_id: e.estate_id, rolle: e.rolle, ...aar })),
    });
    Object.assign(base.supabase, sb);
    const hel = (await hentSlaegtGeo(sb as never, estate, bygAlt(fuld).collapsed)).geo;
    let delvise = 0;
    for (const { u, raa, slaegt, navn } of sider) {
      const personerHer = new Set(slaegtsModel(u, slaegt).persons.map((p) => p.id)), her = new Set(alleGodser.filter((g) => g.slaegtIder.includes(slaegt)).map((g) => String(g.id)));
      const [fik, vil] = [(await raa.loadGeo()).geo, hel].map((g) => slaegtensGeo(g, personerHer, her));
      const uden = (g: typeof hel) => g.points.filter((p) => p.estateId == null);
      expect(uden(fik).length, navn).toBeGreaterThan(0);
      expect(uden(fik), navn).toEqual(uden(vil));
      expect(Object.keys(fik.byEstate), navn).toEqual([...her]);
      for (const g of alleGodser.filter((e) => her.has(String(e.id)))) {
        const a = fik.byEstate[g.id], b = vil.byEstate[g.id];
        if (g.ejerIds.every((id) => u.byId[kanon(u as never, id)])) expect(a, navn).toEqual(b);
        else { delvise++; expect({ ...a, aar: b.aar }, navn).toEqual({ ...b, aarUfuldstaendig: true }); }
      }
    }
    expect(delvise).toBeGreaterThan(0);
  });
});

describe('hvilke slægter en person og en besiddelse vises under', () => {
  // Databasen følger registrets rækker. Klienten fjerner en forælder, der er født efter barnet (131), afviser at samle to poster, hvis levetider
  // ikke passer (133 og hans kone 134), regner kun barnets første fødselsfamilie (135) og viser kun to partnere i en familie som gift (140).
  // Derfor kan databasen have en slægt for meget. Afvises en samling, og har den ene posts ægtefælle selv en slægt, kan den også vælge den forkerte; det
  // tilfælde er ikke i testdata. Personsiden lader visesUnder afgøre det på udsnittet.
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

  it('besiddelserne har de samme slægter, også ingen', () => {
    expect(fil.besiddelser.map((b) => b.estate_id)).toEqual(fil.godser);
    for (const b of fil.besiddelser) {
      const ejerIds = fil.ejere.filter((e) => e.estate_id === b.estate_id && erBesiddelse(e.rolle)).map((e) => String(e.person_id));
      const klient = besiddelsensSlaegter({ ejerIds }, model, laeser).map((s) => s.id ?? 'standard').sort();
      expect(b.slaegter.map(String), String(b.estate_id)).toEqual(klient);
    }
    expect(fil.besiddelser.filter((b) => b.slaegter.length).length).toBeGreaterThan(4);
  });
});

// En forespørgsel om to er summen af to om én, bortset fra koblinger mellem poster på hver sin side. Det prøves mod databasens egne svar om to.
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

// Redaktøren ser også skjulte personer og slægter, der ikke er udgivet. Hendes sider skal være de samme, hvad enten de er bygget af udsnittet eller af hele registret.
describe('redaktørens sider', () => {
  const red = laes('udsnit-622-redaktoer.json');
  const gaestens = new Set(ider(fuld));

  it('testdata rummer det, kun redaktøren ser', () => {
    expect(red.sider.length).toBe(red.fil.slaegter.length);
    expect(red.fil.slaegter.length).toBeGreaterThan(fil.slaegter.length);
    expect(red.sider.some((s) => s.raekker.personer.some((p) => p.levende && !gaestens.has(String(p.id))))).toBe(true);
  });
  it.each(red.sider)('$navn: samme personer, linjer og navn, og kernen har hele sin familie', ({ u, m, raekker, kant, slaegt }) => {
    const a = slaegtsModel(u, slaegt), b = modelForSlaegt(red.model, slaegt);
    expect(a.persons.map((p) => p.id)).toEqual(b.persons.map((p) => p.id));
    expect([a.lineage!.list, a.slaegtsnavn, a.presensSlaegter]).toEqual([b.lineage!.list, b.slaegtsnavn, b.presensSlaegter]);
    for (const id of red.ider(raekker)) {
      expect(red.kanon(m, id), id).toBe(red.kanon(red.model, id));
      if (red.kanon(m, id) === id) expect(omPerson(m, id, !kant.has(id)), id).toEqual(omPerson(red.model, id, !kant.has(id)));
    }
  });
  it.each(red.sider)('$navn: hver besiddelse står hos de samme slægter', ({ u }) => {
    for (const { ejerIds, slaegtIder, id } of red.godser) {
      const hos = (e: Parameters<typeof besiddelsensSlaegter>[0], m: Parameters<typeof besiddelsensSlaegter>[1]) => besiddelsensSlaegter(e, m, red.laeser).map((s) => s.slug).sort();
      expect(hos({ ejerIds, slaegtIder }, u), String(id)).toEqual(hos({ ejerIds }, red.model));
    }
  });
});

// Stamtræet tegnes af udsnittet, til hele registret er hentet. Kortene må ikke vise et antal, der kan være forkert; ellers er træet det samme.
describe('det store stamtræ', () => {
  type Kortet = { slags: string; id?: string | null; noegle: string; boern?: number; soeskende?: number };
  const VISNINGER = [{ op: 2, ned: 1, soeskende: true }, { op: 1, ned: 0, soeskende: false }, { op: 3, ned: 2, soeskende: true }, { op: 6, ned: 2, soeskende: true }];
  it('hvert træ er det samme som af hele registret, bortset fra antal, der ikke kendes endnu', () => {
    const skjult = { boern: 0, soeskende: 0 };
    for (const l of [{ sider, model }, laes('udsnit-622-redaktoer.json')]) {
      for (const { u, slaegt, navn } of l.sider) {
        for (const { id: midte } of slaegtsModel(u, slaegt).persons) {
          for (const v of VISNINGER) {
            // Først som det åbnes, så med alle de børn og søskende foldet ud, som udsnittet selv viser en knap til.
            const lukket = opstilTrae(u, { midte, ...v }).noder as Kortet[];
            const aabne = Object.fromEntries(lukket.flatMap((n) => (n.id ? [...(n.boern ? [[`n${n.id}`, true]] : []), ...(n.soeskende ? [[`s${n.id}`, true]] : [])] : [])));
            const kort = (noder: Kortet[]) => new Map(noder.map((n) => [n.noegle, n]));
            const foldetInd = kort(lukket), foldet = kort(opstilTrae(u, { midte, ...v, aabne }).noder as Kortet[]);
            for (const a of [{}, aabne]) for (const n of opstilTrae(l.model, { midte, ...v, aabne: a }).noder as Kortet[]) {
              const her = a === aabne ? foldet : foldetInd;
              const m = her.get(n.noegle), hvor = `${navn}, midte ${midte}, ${v.op} led${a === aabne ? ', foldet ud' : ''}, ${n.noegle}`;
              if (!m) { expect.fail(`${hvor}: kortet mangler`); }
              expect([m.slags, m.id], hvor).toEqual([n.slags, n.id]);
              for (const felt of ['boern', 'soeskende'] as const) {
                if (m[felt] === undefined) { if (n[felt]) skjult[felt]++; } else expect(m[felt], `${hvor}: ${felt}`).toBe(n[felt]);
              }
            }
          }
        }
      }
    }
    expect(skjult.boern).toBeGreaterThan(0);
    expect(skjult.soeskende).toBeGreaterThan(0);
  });
});
