// Flere slægter i samme register. Opdigtede slægter og personer.
import { describe, expect, it } from 'vitest';
import {
  buildBidirectionalColumns, childrenOf, erIndgiftet, indgiftetsSlaegter, parentsOf,
  besiddelsensSlaegter, ikkeUdgivne, medMedlemmerUdenLinje, personSlaegter, standardSlaegtId, traeSlug, vaabenLinjeIder,
  buildModel, buildLineage, buildSources, byggAboutSections, byggLinjeRaekker, bogensNummer, foedtISlaegten, ingenForbindelseTekst, kunModellensPersoner, linjerPrSlaegt,
  linjernesStamfaedre, medSynligeSlaegter, modelForSlaegt, personensSlaegter, slaegtensPersoner, slaegtensStamfader, slaegtsnavnePrSlaegt,
  slaegtsnavnFor, stamtavleSkemaOpslag, byggStatuslinje, synligeLinjer, synligeSlaegter, vaabenOversigt, visesUnder, soeg, STANDARD_FILTRE, erKunSlaegten, type AppPerson, type Db, type Model, type RawExtId, type RawLineageContext,
} from '../index';

describe('synligeSlaegter', () => {
  const raekker = [
    { id: 1, navn: 'Ask', slug: 'ask', sorteringsnavn: null, status: 'active' },
    { id: 2, navn: 'von Birk', slug: 'birk', sorteringsnavn: 'Birk', status: 'historical' },
    { id: 3, navn: 'Ahorn', slug: 'ahorn', sorteringsnavn: 'Ahorn', status: 'inactive' },
    { id: 4, navn: 'Ny', slug: 'ny', sorteringsnavn: null, status: 'afventer' },
  ];
  it('læseren ser udgivne, alfabetisk efter sorteringsnavn', () =>
    expect(synligeSlaegter([...raekker].reverse(), false, 'ask')?.map((s) => s.slug)).toEqual(['ask', 'birk']));
  it('redaktøren ser også ikke udgivne, mærket; en ukendt status vises for ingen', () => {
    const s = synligeSlaegter(raekker, true, 'ask')!;
    expect(s.map((x) => [x.slug, x.ikkeUdgivet])).toEqual([['ahorn', true], ['ask', false], ['birk', false]]);
  });
  it('tom liste eller liste uden standardslægten er en fejl', () => {
    expect(synligeSlaegter([], false, 'ask')).toBeNull();
    expect(synligeSlaegter(raekker.slice(1), true, 'ask')).toBeNull();
  });
});

// Ask (1): linje A og B. Birk (2): én linje med eget navn. Revn (10): én linje, der hedder som slægten (kode S9).
const LINJER: RawLineageContext[] = [
  { id: 11, source_id: 5, kode: null as unknown as string, navn: 'Ask', slaegt_id: 1, slaegtsnavn: 'Ask' },
  { id: 12, source_id: 5, kode: 'I', navn: 'Den gamle linje', slaegt_id: 1, parent_lineage_id: 11 },
  { id: 13, source_id: 5, kode: 'II', navn: 'Den unge linje', slaegt_id: 1, parent_lineage_id: 11 },
  { id: 21, source_id: 5, kode: null as unknown as string, navn: 'Birk', slaegt_id: 2, slaegtsnavn: 'Birk' },
  { id: 22, source_id: 5, kode: 'VIII', navn: 'Birk til Skov', slaegt_id: 2, parent_lineage_id: 21 },
  { id: 101, source_id: 5, kode: null as unknown as string, navn: 'Revn', slaegt_id: 10, slaegtsnavn: 'Revn' },
  { id: 102, source_id: 5, kode: 'S9', navn: 'Revn', slaegt_id: 10, parent_lineage_id: 101 },
];
const SKEMA = {
  schemes: [{ id: 1, slaegt_id: 1, source_id: 5, kind: 'stamtavle' }],
  entries: LINJER.filter((l) => l.kode).map((l) => ({ id: Number(l.id) * 10, scheme_id: 1, code: l.kode!, label: `${l.kode}. ${l.navn}` })),
  mappings: LINJER.filter((l) => l.kode).map((l) => ({ entry_id: Number(l.id) * 10, lineage_id: l.id!, relation_kind: 'canonical' })),
};
const KILDER = [{ id: 5, slags: 'DAA-udgave', titel: 'Bog', udgave: 'Bog 1', aar: 2000, ekstern: null }];
const P = (id: string): AppPerson => ({ id, name: `Person ${id}`, born: null, died: null, years: '', title: '', bio: '', privat: false, koen: null });

function byg(steder: Record<string, string>, par: [string, string][] = [], boern: [string, string, string?][] = [], ekstra: string[] = []): Model {
  const ider = [...new Set([...Object.keys(steder), ...par.flat(), ...boern.flatMap(([b, f]) => [b, f]), ...ekstra])];
  const ext: RawExtId[] = Object.entries(steder).flatMap(([p, koder]) => koder.split(',').map((linje, i) => ({ person_id: p, source_id: 5, linje, nr: Number(p.replace(/\D/g, '')) || i + 1 }) as unknown as RawExtId));
  const db: Db = {
    persons: ider.map(P),
    unions: par.map(([a, b], i) => ({ id: `f${i}`, p1: a, p2: b, p2_name: null, year: null })),
    parentChild: boern.map(([child, parent, union = `x${parent}`]) => ({ child, parent, union })),
  };
  // Hver slægt har sit eget skema i databasen; testens koder er forskellige, så nøglerne bygges af linjerækkerne.
  return {
    ...buildModel(db), lineage: buildLineage(ext, LINJER), slaegtsnavne: slaegtsnavnePrSlaegt(LINJER), slaegtsnavn: 'Ask',
    sourcesBy: buildSources(ext, KILDER, {}, stamtavleSkemaOpslag(SKEMA)), linjeRaekkerBy: byggLinjeRaekker(ext, KILDER, {}, SKEMA),
  };
}

describe('personens slægt', () => {
  const m = byg({ a1: 'I', b1: 'VIII', r1: 'S9', ab: 'II,VIII' }, [['a1', 'g'], ['b1', 'g'], ['b1', 'h']], [], ['fri']);
  it('findes gennem linjen, også når personen har flere', () => {
    expect(personensSlaegter(m, 'a1')).toEqual(['1']);
    expect(personensSlaegter(m, 'ab')).toEqual(['1', '2']);
    expect(personensSlaegter(m, 'g')).toEqual([]);
  });
  it('slægtsnavnet er personens eget, ikke registrets første', () => {
    expect(slaegtsnavnFor(m, 'b1')).toBe('Birk');
    expect(slaegtsnavnFor(m, 'r1')).toBe('Revn');
    expect(slaegtsnavnFor(m, 'h')).toBe('Birk'); // indgift: ægtefællens
    expect(slaegtsnavnFor(m, 'ab')).toBeNull(); // to slægter: intet gæt
  });
  it('en model uden navne pr. slægt beholder det ene navn', () =>
    expect(slaegtsnavnFor({ ...m, slaegtsnavne: undefined }, 'b1')).toBe('Ask'));
  it('statuslinjen: »gift grevinde Birk«, uden tilføjet »von«', () => {
    const med: Model = { ...m, byId: { ...m.byId, h: { ...m.byId.h, koen: 'kvinde' }, b1: { ...m.byId.b1, koen: 'mand', title: 'Greve' } }, skilsmisser: {} };
    expect(byggStatuslinje(med, 'h', null)).toBe('Gift grevinde Birk');
  });
});

describe('personerne på en slægts sider', () => {
  // a1 ⚭ g ⚭ b1; g's bror er ukendt; b1's barn b2 er ikke i Ask.
  const m = byg({ a1: 'I', b1: 'VIII', b2: 'VIII' }, [['a1', 'g'], ['b1', 'g']], [['b2', 'b1'], ['g', 'gfar']], ['fri']);
  it('familien følges til og med første medlem af en anden slægt', () => {
    expect([...slaegtensPersoner(m, '1')].sort()).toEqual(['a1', 'b1', 'g', 'gfar']);
    expect([...slaegtensPersoner(m, '2')].sort()).toEqual(['a1', 'b1', 'b2', 'g', 'gfar']);
  });
  it('visesUnder: egen slægt, ellers dem familien fører til, ellers ingen', () => {
    expect(visesUnder(m, 'b1')).toEqual(['2']);
    expect(visesUnder(m, 'g').sort()).toEqual(['1', '2']);
    expect(visesUnder(m, 'gfar').sort()).toEqual(['1', '2']);
    expect(visesUnder(m, 'fri')).toEqual([]);
  });
  it('modelForSlaegt: kun slægtens personer og linjer i listerne, men hele familien i opslagene', () => {
    const b = modelForSlaegt(m, '2');
    expect(b.persons.map((p) => p.id).sort()).toEqual(['b1', 'b2', 'g', 'gfar']); // a1 er fra en anden slægt; g har ingen egen
    expect(b.byId.a1).toBeDefined();
    expect(b.lineage!.list.map((l) => l.navn)).toEqual(['Birk til Skov']);
    expect(b.byId.fri).toBeDefined();
    expect(b.slaegtsnavn).toBe('Birk');
    expect(personensSlaegter(b, 'a1')).toEqual(['1']); // en indgift beholder sin egen slægt
    expect(modelForSlaegt(m, '2')).toBe(b); // regnes én gang
    expect(kunModellensPersoner(b).byId.fri).toBeUndefined();
  });
  it('en far fra en anden slægt står ikke i listen, men findes stadig som forælder; en person i to slægter står i begge', () => {
    const x = byg({ far: 'I', barn: 'VIII', ab: 'I,VIII' }, [], [['barn', 'far']]);
    expect(modelForSlaegt(x, '2').persons.map((p) => p.id).sort()).toEqual(['ab', 'barn']);
    expect(modelForSlaegt(x, '1').persons.map((p) => p.id).sort()).toEqual(['ab', 'far']);
    expect(modelForSlaegt(x, '2').indexes.parentsByChild.barn).toEqual(['far']);
  });
  it('slægt nr. 10 kommer ikke før nr. 1 som startperson', () => {
    const x = byg({ a1: 'I', r1: 'S9' });
    expect(slaegtensStamfader(modelForSlaegt(x, '1'))).toBe('a1');
    expect(slaegtensStamfader(modelForSlaegt(x, '10'))).toBe('r1');
  });
});

// Personer, som en udgave regner til slægten uden at sætte dem i en linje. u ⚭ uk er i Birk; v er i Birk med sin mor uv; a1 har linje i Ask.
describe('medlemmer uden linje', () => {
  const uden = byg({ a1: 'I', a2: 'II', b1: 'VIII' }, [['u', 'uk'], ['a1', 'v'], ['a2', 'a2k']], [['v', 'uv']], ['fri', 'x']);
  const raekker = [{ person_id: 'u', slaegt_id: 2 }, { person_id: 'v', slaegt_id: 2 }, { person_id: 'x', slaegt_id: 10 }, { person_id: 'a2', slaegt_id: 2 }];
  const med = (r = raekker, canon: Record<string, string> = {}): Model => ({ ...uden, lineage: medMedlemmerUdenLinje(uden.lineage!, r, canon) });
  const m = med();

  it('står i et felt for sig: linjerne, tallene og byPerson er urørt', () => {
    expect(m.lineage!.udenLinje).toEqual({ u: ['2'], v: ['2'], x: ['10'], a2: ['2'] });
    const { udenLinje: _u, ...resten } = m.lineage!;
    expect(resten).toEqual(uden.lineage);
    expect(foedtISlaegten(m, 'u')).toBe(false);
    expect(vaabenLinjeIder(m, 'u')).toBeNull(); // forsidens kort følger fortsat linjen
  });
  it('hører til slægten, og familien følges herfra', () => {
    expect(personensSlaegter(m, 'u')).toEqual(['2']);
    expect(personensSlaegter(m, 'uk')).toEqual([]);
    expect([...slaegtensPersoner(m, '2')].sort()).toEqual(['a1', 'a2', 'a2k', 'b1', 'u', 'uk', 'uv', 'v']);
    expect(modelForSlaegt(m, '2').persons.map((p) => p.id).sort()).toEqual(['a2', 'a2k', 'b1', 'u', 'uk', 'uv', 'v']); // a1, vs mand, har sin egen slægt
    expect(modelForSlaegt(m, '2').lineage!.list).toEqual(modelForSlaegt(uden, '2').lineage!.list);
    expect(visesUnder(m, 'u')).toEqual(['2']);
    expect(visesUnder(m, 'uk')).toEqual(['2']);
    expect(visesUnder(m, 'fri')).toEqual([]);
    expect([...slaegtensPersoner(uden, '2')]).toEqual(['b1']); // uden feltet: som før
  });
  it('en anden slægts side følger ikke længere familien gennem en person, der nu har sin egen slægt', () => {
    // a1 (Ask) ⚭ v, og uv er vs mor: uden feltet har v ingen slægt, og hendes mor tæller med hos Ask; med feltet standser det ved v.
    expect([...slaegtensPersoner(uden, '1')].sort()).toEqual(['a1', 'a2', 'a2k', 'uv', 'v']);
    expect([...slaegtensPersoner(m, '1')].sort()).toEqual(['a1', 'a2', 'a2k', 'v']);
    expect([visesUnder(uden, 'uv'), visesUnder(m, 'uv')]).toEqual([['1'], ['2']]);
    // Listen og tallet: v er nu selv fra en anden slægt og står kun i stamtræet hos Ask.
    expect([uden, m].map((x) => modelForSlaegt(x, '1').persons.map((p) => p.id).sort())).toEqual([['a1', 'a2', 'a2k', 'uv', 'v'], ['a1', 'a2', 'a2k']]);
    expect(modelForSlaegt(m, '1').byId.v).toBeDefined();
  });
  it('slægtsnavnet er deres egen slægts, og ægtefællens er familiens; med en linje er det fortsat linjens', () => {
    expect([slaegtsnavnFor(uden, 'u'), slaegtsnavnFor(uden, 'uk')]).toEqual(['Ask', 'Ask']); // fejlen: registrets første navn
    expect([slaegtsnavnFor(m, 'u'), slaegtsnavnFor(m, 'uk'), slaegtsnavnFor(m, 'x')]).toEqual(['Birk', 'Birk', 'Revn']);
    expect(personensSlaegter(m, 'a2')).toEqual(['1', '2']);
    expect([slaegtsnavnFor(m, 'a2'), slaegtsnavnFor(m, 'a2k')]).toEqual(['Ask', 'Ask']);
    expect(slaegtsnavnFor(m, 'fri')).toBe('Ask');
  });
  it('statuslinjen er den samme som uden feltet: ægtemanden er ikke født ind i en linje', () => {
    const titler = (x: Model): Model => ({ ...x, skilsmisser: {}, foedenavne: { u: 'Birk' }, byId: { ...x.byId, uk: { ...x.byId.uk, koen: 'kvinde' }, u: { ...x.byId.u, koen: 'mand', title: 'Greve' } } });
    for (const id of ['u', 'uk']) expect(byggStatuslinje(titler(m), id, null)).toBe(byggStatuslinje(titler(uden), id, null));
  });
  it('slægtslistens navne: personen får slægten i etiketten, stamtræet og mærket »Ikke udgivet«', () => {
    const slaegter = [{ id: '1', slug: 'ask', navn: 'Ask' }, { id: '2', slug: 'birk', navn: 'Birk', ikkeUdgivet: true }];
    expect(personSlaegter(m, 'u', slaegter).map((s) => s.navn)).toEqual(['Birk']);
    expect(personSlaegter(m, 'uk', slaegter)).toEqual([]);
    expect(personSlaegter(m, 'x', slaegter)).toEqual([]); // slægten er ikke på brugerens liste
    expect([traeSlug(m, 'u', slaegter), traeSlug(m, 'uk', slaegter)]).toEqual(['birk', 'birk']);
    expect([ikkeUdgivne(m, 'u', slaegter), ikkeUdgivne(m, 'uk', slaegter)]).toEqual([['Birk'], ['Birk']]);
    expect(standardSlaegtId(m)).toBe(standardSlaegtId(uden));
    const ejet = (x: Model, id: string) => besiddelsensSlaegter({ ejerIds: [id] }, x, slaegter).map((e) => e.navn);
    expect([ejet(uden, 'v'), ejet(m, 'v'), ejet(m, 'uk')]).toEqual([['Ask'], ['Birk'], ['Birk']]); // hendes godser står hos hendes egen slægt, ikke mandens
  });
  it('»Er vi i familie?« uden forbindelse nævner slægten', () =>
    expect(ingenForbindelseTekst(m, 'a1', 'u').tekst).toContain('Person u til slægten Birk'));
  it('id foldes til den kanoniske post, og et medlemskab, personen har en linje i, er ikke uden linje', () => {
    const f = med([{ person_id: 'alias', slaegt_id: 2 }, { person_id: 'u', slaegt_id: 2 }, { person_id: 'b1b', slaegt_id: 2 }], { alias: 'u', b1b: 'b1' });
    expect(f.lineage!.udenLinje).toEqual({ u: ['2'] });
    expect(personensSlaegter(f, 'b1')).toEqual(['2']);
  });
  it('en skjult slægt er væk af feltet, også når den ikke har en eneste linje', () => {
    const v = medSynligeSlaegter(m, new Set(['1', '2']));
    expect(v.lineage!.udenLinje).toEqual({ u: ['2'], v: ['2'], a2: ['2'] });
    expect(slaegtsnavnFor(medSynligeSlaegter(m, new Set(['1'])), 'u')).toBe('Ask');
    const kunFeltet: Model = { ...uden, lineage: { ...uden.lineage!, raekker: [], byPerson: { a1: uden.lineage!.byPerson.a1 }, udenLinje: { x: ['10'] } } };
    const skjult = medSynligeSlaegter(kunFeltet, new Set(['1']));
    expect(personensSlaegter(skjult, 'x')).toEqual([]);
    expect(skjult.lineage!.udenLinje).toBeUndefined();
    expect(medSynligeSlaegter(m, null).lineage!.udenLinje).toEqual(m.lineage!.udenLinje);
  });
  it('feltet mangler (ældre database, gammel kopi på telefonen) eller er tomt: samme linjelag', () => {
    for (const r of [undefined, []]) expect(medMedlemmerUdenLinje(uden.lineage!, r)).toBe(uden.lineage);
  });
});

describe('medSynligeSlaegter', () => {
  const m = byg({ a1: 'I', b1: 'VIII', r1: 'S9' });
  it('en skjult slægts linje er væk overalt, også hvis personen er synlig', () => {
    const v = medSynligeSlaegter(m, new Set(['1']));
    expect(foedtISlaegten(v, 'b1')).toBe(false);
    expect(v.lineage!.list.map((l) => l.navn)).toEqual(['Den gamle linje']);
    expect(v.sourcesBy!.b1).toBeUndefined();
    expect(v.linjeRaekkerBy!.b1).toBeUndefined();
    expect(v.slaegtsnavne).toEqual({ 1: 'Ask' });
    expect(v.persons).toBe(m.persons);
  });
  it('intet at skjule og ingen linje, der kun er slægten: samme model', () => {
    const kunEn = byg({ a1: 'I', a2: 'II' });
    const uden = { ...kunEn, lineage: { ...kunEn.lineage!, raekker: kunEn.lineage!.raekker!.filter((r) => r.slaegtId === '1') } };
    expect(medSynligeSlaegter(uden, new Set(['1']))).toBe(uden);
  });
  it('listen er ikke hentet: intet skjules', () =>
    expect(personensSlaegter(medSynligeSlaegter(m, null), 'b1')).toEqual(['2']));
  it('linjen, der kun er slægten selv, er ikke en linje at vælge, men personen er født i slægten', () => {
    const v = medSynligeSlaegter(m, new Set(['1', '2', '10']));
    expect(synligeLinjer(v.lineage!.list).map((l) => l.navn)).toEqual(['Den gamle linje', 'Birk til Skov']);
    expect(foedtISlaegten(v, 'r1')).toBe(true);
    expect(linjernesStamfaedre(v).map((s) => s.id)).toContain('r1');
    expect(bogensNummer(v.sourcesBy, 'r1', 'fuld')).toBe('nr. 1');
    expect(bogensNummer(v.sourcesBy, 'b1', 'fuld')).toBe('Birk til Skov · VIII, nr. 1');
  });
  it('navnet fra tabellen tæller også, og to linjerækker slår reglen fra', () => {
    const uden = { ...m, slaegtsnavne: { 1: 'Ask', 2: 'Birk' } };
    expect(medSynligeSlaegter(uden, null).lineage!.list.some((l) => l.kunSlaegten)).toBe(false);
    expect(medSynligeSlaegter(uden, null, { 10: 'revn' }).lineage!.list.filter((l) => l.kunSlaegten).map((l) => l.navn)).toEqual(['Revn']);
    const to = { ...m, lineage: { ...m.lineage!, raekker: [...m.lineage!.raekker!, { id: '103', slaegtId: '10', navne: ['Revn'] }] } };
    expect(medSynligeSlaegter(to, null).lineage!.list.some((l) => l.kunSlaegten)).toBe(false);
  });
});

it('linjerPrSlaegt: grupper i slægternes orden, uden slægter der ingen linje har at vise', () => {
  const m = medSynligeSlaegter(byg({ a1: 'I', b1: 'VIII', r1: 'S9' }), null);
  const g = linjerPrSlaegt([{ id: '2', navn: 'Birk' }, { id: '1', navn: 'Ask' }, { id: '10', navn: 'Revn' }], m.lineage!.list);
  expect(g.map((x) => [x.slaegt.navn, x.linjer.map((l) => l.navn)])).toEqual([['Birk', ['Birk til Skov']], ['Ask', ['Den gamle linje']]]);
});

it('»Er vi i familie?« uden forbindelse nævner slægterne, når de er fra hver sin', () =>
  expect(ingenForbindelseTekst(byg({ a1: 'I', b1: 'VIII' }), 'a1', 'b1').tekst)
    .toBe('Person a1 hører til slægten Ask og Person b1 til slægten Birk. Det er ikke registreret, hvordan slægterne hænger sammen.'));

it('»Om slægten« viser kun slægtens egne tekster', () => {
  const r = (id: number, type: string, sid: number, tekst: string) => ({ id, subjekt_type: type, subjekt_id: sid, source_id: 5, tekst, source: { slags: 'DAA-udgave', aar: 2000, udgave: 'Bog 1' } });
  const rows = [r(1, 'slaegt', 2, 'Om Birk'), r(2, 'slaegt', 1, 'Om Ask'), r(3, 'lineage', 22, 'Om skoven')];
  const linjer = [{ id: 12, navn: 'Den gamle linje', kode: 'I', slaegt_id: 1 }, { id: 22, navn: 'Birk til Skov', kode: 'VIII', slaegt_id: 2 }];
  expect(byggAboutSections(rows, linjer, '1').map((s) => s.tekst)).toEqual(['Om Ask']);
  expect(byggAboutSections(rows, linjer, '2').map((s) => s.tekst)).toEqual(['Om Birk', 'Om skoven']);
  expect(byggAboutSections(rows, linjer, '10')).toEqual([]);
});

it('våbenoversigten: kun slægtens linjer, og ukoblede våben kun når der bedes om dem', () => {
  const v = vaabenOversigt({
    vaaben: [{ id: 'v1', blasonering: '', note: '' }, { id: 'v2', blasonering: '', note: '' }, { id: 'v3', blasonering: '', note: '' }],
    koblinger: [{ ejerType: 'lineage', ejerId: '12', vaabenId: 'v1' }, { ejerType: 'lineage', ejerId: '22', vaabenId: 'v2' }],
    medierPrVaaben: {}, slaegtId: '2', medOevrige: false,
    linjer: [{ id: '12', navn: 'Den gamle linje', slaegtId: '1' }, { id: '22', navn: 'Birk til Skov', slaegtId: '2' }],
  });
  expect(v.linjer.map((l) => l.vaaben.vaaben.id)).toEqual(['v2']);
  expect(v.oevrige).toEqual([]);
});

it('samme linjekode i to slægter (hver sin udgave) holdes adskilt', () => {
  const linjer: RawLineageContext[] = [
    { id: 11, source_id: 5, kode: null as unknown as string, navn: 'Ask', slaegt_id: 1, slaegtsnavn: 'Ask' },
    { id: 12, source_id: 5, kode: 'I', navn: 'Den gamle linje', slaegt_id: 1, parent_lineage_id: 11 },
    { id: 21, source_id: 6, kode: null as unknown as string, navn: 'Birk', slaegt_id: 2, slaegtsnavn: 'Birk' },
    { id: 22, source_id: 6, kode: 'I', navn: 'Birk til Skov', slaegt_id: 2, parent_lineage_id: 21 },
  ];
  const skema = {
    schemes: [{ id: 1, slaegt_id: 1, source_id: 5, kind: 'stamtavle' }, { id: 2, slaegt_id: 2, source_id: 6, kind: 'stamtavle' }],
    entries: [{ id: 120, scheme_id: 1, code: 'I', label: 'I' }, { id: 220, scheme_id: 2, code: 'I', label: 'I' }],
    mappings: [{ entry_id: 120, lineage_id: 12, relation_kind: 'canonical' }, { entry_id: 220, lineage_id: 22, relation_kind: 'canonical' }],
  };
  const ext = [{ person_id: 'a', source_id: 5, linje: 'I', nr: 1 }, { person_id: 'b', source_id: 6, linje: 'I', nr: 1 }] as unknown as RawExtId[];
  const m = { ...buildModel({ persons: ['a', 'b'].map(P), unions: [], parentChild: [] }), lineage: buildLineage(ext, linjer, {}, skema), slaegtsnavne: slaegtsnavnePrSlaegt(linjer) };
  expect([personensSlaegter(m, 'a'), personensSlaegter(m, 'b')]).toEqual([['1'], ['2']]);
  expect(m.lineage.list.map((l) => [l.navn, l.count])).toEqual([['Den gamle linje', 1], ['Birk til Skov', 1]]);
  const fund = (navn: string) => soeg(m, [], { ...STANDARD_FILTRE, linje: m.lineage.list.find((l) => l.navn === navn)!.linje }).personer.map((p) => p.id);
  expect(fund('Den gamle linje')).toEqual(['a']);
  expect(fund('Birk til Skov')).toEqual(['b']);
  expect(modelForSlaegt(medSynligeSlaegter(m, new Set(['1'])), '1').persons.map((p) => p.id)).toEqual(['a']);
});

it('erKunSlaegten: også gennem den kanoniske nøgle', () => {
  const lin = { list: [{ linje: 'k', count: 1, headId: null, navn: 'Revn', kunSlaegten: true }], kanonisk: { u: 'k' }, byPerson: {}, navn: {} };
  expect(['k', 'u', 'x'].map((n) => erKunSlaegten(lin, n))).toEqual([true, true, false]);
});

// Opdigtet: a2 er søn af a1 og g; g er uden slægt, hendes forældre også. a3 er søn af a2 og w fra Birk. d er en datters barn.
describe('slægtens stamtræ stopper ved indgiftede (#792)', () => {
  const m = byg({ a1: 'I', a2: 'I', a3: 'I', w: 'VIII', wf: 'VIII', dat: 'I' },
    [['a1', 'g'], ['gf', 'gm'], ['a2', 'w'], ['dat', 'dm'], ['af', 'am'], ['d', 'dk']],
    [['a1', 'af', 'f4'], ['a1', 'am', 'f4'], ['af', 'aff'], ['g', 'gf', 'f1'], ['g', 'gm', 'f1'], ['a2', 'a1', 'f0'], ['a2', 'g', 'f0'], ['a3', 'a2', 'f2'], ['a3', 'w', 'f2'],
      ['w', 'wf'], ['d', 'dat', 'f3'], ['d', 'dm', 'f3'], ['dm', 'dmf'], ['dk', 'dkf']], ['fri']);
  const model: Model = { ...m, byId: { ...m.byId, w: { ...m.byId.w, koen: 'kvinde' }, a2: { ...m.byId.a2, koen: 'mand' } } };
  const slaegter = [{ id: '1', slug: 'ask', navn: 'Ask' }, { id: '2', slug: 'birk', navn: 'Birk' }];
  const ind = (id: string, s = '1') => erIndgiftet(model, s, id);
  it('indgiftede: fra en anden slægt, eller uden slægt og gift med en af slægtens egne', () => {
    expect(['g', 'w', 'dm', 'dk'].map((x) => ind(x))).toEqual([true, true, true, true]);
    expect(ind('a2', '2')).toBe(true); // set fra hendes slægt er det ham
  });
  it('ikke indgiftede: slægtens egne, en datters børn, stamfaderens forældre og uforbundne', () =>
    expect(['a1', 'a2', 'a3', 'dat', 'd', 'af', 'am', 'aff', 'fri'].filter((x) => ind(x))).toEqual([]));
  it('en person i begge slægter er hjemme i begge', () => {
    const x = byg({ ab: 'I,VIII', far: 'VIII' }, [], [['ab', 'far']]);
    expect([erIndgiftet(x, '1', 'ab'), erIndgiftet(x, '2', 'ab')]).toEqual([false, false]);
  });
  it('en ring i forældrene stopper ikke beregningen', () =>
    expect(erIndgiftet(byg({ a: 'I' }, [['a', 'r1']], [['r1', 'r2'], ['r2', 'r1']]), '1', 'r1')).toBe(true));
  it('vejen til hendes slægt nævner kun en slægt, læseren kan se', () => {
    expect(indgiftetsSlaegter(model, 'w', '1', slaegter)).toEqual([{ slug: 'birk', tekst: 'Hendes slægt: Birk' }]);
    expect(indgiftetsSlaegter(model, 'a2', '2', slaegter)).toEqual([{ slug: 'ask', tekst: 'Hans slægt: Ask' }]);
    expect(indgiftetsSlaegter(model, 'w', '1', slaegter.slice(0, 1))).toEqual([]);
    expect(indgiftetsSlaegter(model, 'g', '1', slaegter)).toEqual([]);
    const faders = byg({ a: 'I', bf: 'VIII' }, [['a', 'b']], [['b', 'bf']]); // b står ikke selv i en slægt, men hendes far gør
    expect(indgiftetsSlaegter(faders, 'b', '1', slaegter)).toEqual([{ slug: 'birk', tekst: 'Egen slægt: Birk' }]);
    expect(indgiftetsSlaegter(model, 'a1', '1', slaegter)).toEqual([]);
  });
  it('kolonnerne går op gennem slægten, men ikke gennem den indgiftede; uden stop som før', () => {
    const op = (up: string[], stop?: (id: string) => boolean) =>
      buildBidirectionalColumns(model, 'a3', up, [], childrenOf, parentsOf, undefined, undefined, stop).map((c) => c.people.map((p) => p.id));
    expect(op(['w'], ind)).toEqual([['a2', 'w'], ['a3']]);
    expect(op(['a2'], ind)).toEqual([['a1', 'g'], ['a2', 'w'], ['a3']]);
    expect(op(['w'])).toEqual([['wf'], ['a2', 'w'], ['a3']]);
  });
});
