import type { ParentChild, Union } from '../types';
import { describe, test, it, expect } from 'vitest';
import {
  buildMatchFrame,
  buildMatchPersoner,
  matchLivsdato,
  matchUdgaver,
  parseIkkeSammeSomPar,
  udledKilderForAegtefaeller,
  afstemUdeholdte,
  udeholdtOversigt,
  markerFoedtEfterAndreUdgaver,
  assignTiers,
  defaultCfg,
  type ScoredPair,
} from '../matchUdgaver';

describe('buildMatchPersoner — DB-rækker → MatchFrame-input (§11)', () => {
  const persons = [
    { id: 1, visning_navn: 'Ludvig Alexander Eduard', koen: 'mand', staged: true },
    { id: 2, visning_navn: 'Uden datoer', koen: 'kvinde', staged: false },
  ];
  const facts = [
    { id: 10, subjekt_id: 1, faktatype: 'fødsel' },
    { id: 11, subjekt_id: 1, faktatype: 'død' },
    { id: 12, subjekt_id: 1, faktatype: 'erhverv' }, // ignoreres
    { id: 13, subjekt_id: 2, faktatype: 'fødsel' },
  ];
  const concs = [
    { target_id: 10, valgt_assertion_id: 100 },
    { target_id: 11, valgt_assertion_id: 110 },
    { target_id: 13, valgt_assertion_id: null }, // ingen valgt → intet interval
  ];
  const assertions = [
    { id: 100, date_min: '1848-11-05', date_max: '1848-11-05' },
    { id: 110, date_min: '1916-06-19', date_max: '1916-06-19' },
    { id: 999, date_min: '1700-01-01', date_max: '1700-01-01' }, // ikke valgt → må ikke bruges
  ];
  const extIds = [
    { person_id: 1, source_id: 5 },
    { person_id: 1, source_id: 7 },
  ];

  test('fødsel/død fra VALGT assertions date_min/date_max', () => {
    const p1 = buildMatchPersoner(persons, facts, concs, assertions, extIds).find((x) => x.id === '1')!;
    expect(p1.foedsel).toEqual({ date_min: '1848-11-05', date_max: '1848-11-05' });
    expect(p1.doed).toEqual({ date_min: '1916-06-19', date_max: '1916-06-19' });
  });

  test('erhverv-fakta ignoreres; ikke-valgt assertion bruges aldrig', () => {
    const p1 = buildMatchPersoner(persons, facts, concs, assertions, extIds).find((x) => x.id === '1')!;
    expect(p1.foedsel?.date_min).not.toBe('1700-01-01');
  });

  test('kilde-medlemskab samles pr. person', () => {
    const r = buildMatchPersoner(persons, facts, concs, assertions, extIds);
    expect(r.find((x) => x.id === '1')!.sourceIds).toEqual([5, 7]);
    expect(r.find((x) => x.id === '2')!.sourceIds).toEqual([]);
  });

  test('person uden konkluderet dato → null-intervaller', () => {
    const p2 = buildMatchPersoner(persons, facts, concs, assertions, extIds).find((x) => x.id === '2')!;
    expect(p2.foedsel).toBe(null);
    expect(p2.doed).toBe(null);
  });

  test('staged normaliseres til boolean (§7.20 selektiv publicering)', () => {
    const r = buildMatchPersoner(persons, facts, concs, assertions, extIds);
    expect(r.find((x) => x.id === '1')!.staged).toBe(true);
    expect(r.find((x) => x.id === '2')!.staged).toBe(false);
  });

  test('fuldt navn, valgte titler og kilde-specifik bogreference beriger personen additivt', () => {
    const enrichedPersons = [
      { ...persons[0], visning_fuldt_navn: 'Ludvig Alexander Eduard Reventlow' },
    ];
    const enrichedFacts = [
      ...facts,
      { id: 14, subjekt_id: 1, faktatype: 'titel' },
      { id: 15, subjekt_id: 1, faktatype: 'titel' },
    ];
    const enrichedConcs = [
      ...concs,
      { target_id: 14, valgt_assertion_id: 140 },
      { target_id: 15, valgt_assertion_id: 150 },
    ];
    const enrichedAssertions = [
      ...assertions,
      { id: 140, date_min: null, date_max: null, vaerdi_tekst: 'Amtmand' },
      { id: 150, date_min: null, date_max: null, vaerdi_tekst: 'Oberst' },
    ];
    const enrichedExtIds = [{
      person_id: 1, source_id: 5, linje: 'III', nr: 58,
      slaegtled_lokal: 12, slaegtled_gennem: 12, kuld: 'II',
    }];
    const lineages = [{ source_id: 5, kode: 'III', navn: 'Holstenske linje' }];

    const p1 = buildMatchPersoner(
      enrichedPersons, enrichedFacts, enrichedConcs, enrichedAssertions, enrichedExtIds, lineages,
    )[0];

    expect(p1.navn).toBe('Ludvig Alexander Eduard');
    expect(p1.fuldtNavn).toBe('Ludvig Alexander Eduard Reventlow');
    expect(p1.titel).toBe('Amtmand · Oberst');
    expect(p1.bogReferencer).toEqual([{
      sourceId: 5,
      linje: 'III',
      nr: 58,
      slaegtledLokal: 12,
      slaegtledGennem: 12,
      kuld: 'II',
      grenNavn: 'Holstenske linje',
    }]);
  });

  // En linje kan være udenfor tværudgave-matchning, fordi den slet ikke findes i den
  // anden udgave (DAA 1939s fyenske Linje: 2018-20 udelod den bevidst). Signalet er en
  // eksplicit boolean på lineage-rækken — status-teksten må ALDRIG parses.
  test('personer i en linje udenfor matchning markeres, uden at røre de øvrige', () => {
    const persons = [
      { id: 1, visning_navn: 'Henrik Jensen', koen: 'mand' },
      { id: 2, visning_navn: 'Detlef', koen: 'mand' },
      { id: 3, visning_navn: 'Uden bogpost', koen: 'kvinde' },
    ];
    const extIds = [
      { person_id: 1, source_id: 3, linje: 'VI', nr: 514 },
      { person_id: 2, source_id: 3, linje: 'I', nr: 1 },
    ];
    const lineages = [
      { source_id: 3, kode: 'VI', navn: 'Den fyenske Linje', udenforMatchning: true },
      { source_id: 3, kode: 'I', navn: 'Den holstenske Linje' },
    ];

    const r = buildMatchPersoner(persons, [], [], [], extIds, lineages);
    const byId = new Map(r.map((p) => [p.id, p]));
    expect(byId.get('1')!.udenforMatchning).toBe(true);
    expect(byId.get('2')!.udenforMatchning).toBe(false);
    // Uden bogpost = ingen linje at være undtaget via → aldrig undtaget ved et uheld.
    expect(byId.get('3')!.udenforMatchning).toBe(false);
  });

  describe('slægter med stamtavle i kun én udgave', () => {
    const persons = [1, 2, 3, 4].map((id) => ({ id, visning_navn: `Prøve ${id}`, koen: 'mand' }));
    const extIds = [
      { person_id: 1, source_id: 1, linje: 'I', nr: 1 },
      { person_id: 2, source_id: 1, linje: 'S9', nr: 1 },
      { person_id: 3, source_id: 1, linje: 'S9', nr: 2 }, { person_id: 3, source_id: 3, linje: 'I', nr: 2 },
      { person_id: 4, source_id: 1, linje: null, nr: null },
    ];
    const lineages = (slaegtI1939: number | null) => [
      { source_id: 1, kode: 'I', navn: 'Nordre Linje', slaegt_id: 7 },
      { source_id: 3, kode: 'I', navn: 'Nordre Linje', slaegt_id: slaegtI1939 },
      { source_id: 1, kode: 'S9', navn: 'Månegran', slaegt_id: 8 },
      { source_id: 1, kode: null, navn: 'Månegran', slaegt_id: 8 },
    ];
    const udenfor = (l: ReturnType<typeof lineages>) =>
      buildMatchPersoner(persons, [], [], [], extIds, l).filter((p) => p.udenforMatchning).map((p) => p.id);

    test('holdes ude; en person, der også står i en slægt med begge udgaver, bliver', () => {
      expect(udenfor(lineages(7))).toEqual(['2']);
    });
    test('en post uden linje følger familien, når alle med linje er i slægten; ægtefællen uden post følger med', () => {
      const med = [...persons, { id: 5, visning_navn: 'Prøve 5', koen: 'kvinde' }];
      const p = buildMatchPersoner(med, [], [], [], extIds, lineages(7));
      const ude = (parentChild: { parent: string; child: string }[]) => {
        const unions = [{ id: 'f1', p1: '4', p2: '5', p2_name: null, year: null }] as unknown as Union[];
        const ud = udledKilderForAegtefaeller(afstemUdeholdte(p, { unions, parentChild: parentChild as unknown as ParentChild[] }), unions);
        return ud.filter((x) => x.udenforMatchning).map((x) => x.id);
      };
      expect(ude([{ parent: '2', child: '4' }])).toEqual(['2', '4', '5']);
      expect(ude([{ parent: '2', child: '4' }, { parent: '4', child: '1' }])).toEqual(['2']); // et barn i en slægt med begge udgaver
      expect(ude([])).toEqual(['2']);
    });
    describe('gift ind i en slægt', () => {
      const p = buildMatchPersoner([...persons, { id: 5, visning_navn: 'Prøve 5', koen: 'kvinde' }], [], [], [],
        [...extIds, { person_id: 5, source_id: 1, linje: 'S9', nr: 3 }], lineages(7));
      const udeMed = (par: [string, string][]) => afstemUdeholdte(p, {
        unions: par.map(([p1, p2], i) => ({ id: `f${i}`, p1, p2, p2_name: null, year: null })), parentChild: [],
      }).filter((x) => x.udenforMatchning).map((x) => x.id);
      test('med begge udgaver: personen kan matches, selv om hendes eget nummer er i en slægt med én', () => {
        expect(udeMed([['1', '2']])).toEqual(['5']);
        expect(udeMed([['5', '2'], ['3', '5']])).toEqual(['2']);
      });
      test('begge i slægten med én udgave: begge holdes ude', () => {
        expect(udeMed([['2', '5']])).toEqual(['2', '5']);
      });
      test('en undtagelse på selve linjen ophæves ikke af et ægteskab', () => {
        const omstridt = lineages(7).map((l) => (l.kode === 'S9' ? { ...l, udenforMatchning: true } : l));
        const ud = afstemUdeholdte(buildMatchPersoner(persons, [], [], [], extIds, omstridt),
          { unions: [{ id: 'f1', p1: '1', p2: '2', p2_name: null, year: null }], parentChild: [] });
        expect(ud.find((x) => x.id === '2')!.udenforMatchning).toBe(true);
      });
    });
    test('oversigten siger, hvor mange der er holdt ude pr. linje, og er tom, når ingen er', () => {
      const p = buildMatchPersoner([...persons, { id: 5, visning_navn: 'Prøve 5', koen: 'kvinde' }], [], [], [],
        [...extIds, { person_id: 5, source_id: 1, linje: 'S9', nr: 3 }], lineages(7));
      const parentChild = [{ parent: '2', child: '4' }] as unknown as ParentChild[];
      expect(udeholdtOversigt(afstemUdeholdte(p, { unions: [], parentChild })))
        .toBe('3 personer er holdt ude, fordi deres slægt kun har linjer i den ene udgave: Månegran (2), uden linje (1). Deres ægtefæller uden nummer er også holdt ude.');
      expect(udeholdtOversigt(p.map((x) => ({ ...x, slaegtUdenModpart: undefined })))).toBeNull();
    });
    test('en linje uden slægt holder ingen ude', () => {
      expect(udenfor(lineages(null))).toEqual([]);
    });
    test('kun én udgave i databasen: ingen holdes ude', () => {
      expect(udenfor(lineages(7).filter((l) => l.source_id === 1))).toEqual([]);
    });
  });

  test('udenforMatchning smitter ikke mellem udgaver med samme linjekode', () => {
    // 1939 VI er undtaget; en hypotetisk 2018-20 VI er det ikke. Slås der op på koden
    // alene i stedet for (source_id, kode), ville begge blive undtaget.
    const persons = [
      { id: 1, visning_navn: 'Fyensk', koen: 'mand' },
      { id: 2, visning_navn: 'Anden udgave', koen: 'mand' },
    ];
    const extIds = [
      { person_id: 1, source_id: 3, linje: 'VI', nr: 514 },
      { person_id: 2, source_id: 1, linje: 'VI', nr: 9 },
    ];
    const lineages = [
      { source_id: 3, kode: 'VI', navn: 'Den fyenske Linje', udenforMatchning: true },
      { source_id: 1, kode: 'VI', navn: 'En anden udgaves linje VI' },
    ];

    const byId = new Map(buildMatchPersoner(persons, [], [], [], extIds, lineages).map((p) => [p.id, p]));
    expect(byId.get('1')!.udenforMatchning).toBe(true);
    expect(byId.get('2')!.udenforMatchning).toBe(false);
  });

  test('fuldt visningsnavn ændrer ikke matcherens navn, score eller tier', () => {
    const detlevs = buildMatchPersoner(
      [
        {
          id: 1,
          visning_navn: 'Detlev',
          visning_fuldt_navn: 'Detlev Reventlow',
          koen: 'mand',
        },
        {
          id: 2,
          visning_navn: 'Detlev',
          visning_fuldt_navn: 'Detlev',
          koen: 'mand',
        },
      ],
      [
        { id: 20, subjekt_id: 1, faktatype: 'fødsel' },
        { id: 21, subjekt_id: 2, faktatype: 'fødsel' },
      ],
      [
        { target_id: 20, valgt_assertion_id: 200 },
        { target_id: 21, valgt_assertion_id: 210 },
      ],
      [
        { id: 200, date_min: '1660-01-01', date_max: '1660-12-31' },
        { id: 210, date_min: '1660-01-01', date_max: '1660-12-31' },
      ],
      [
        { person_id: 1, source_id: 3 },
        { person_id: 2, source_id: 7 },
      ],
    );

    expect(detlevs.map((p) => p.navn)).toEqual(['Detlev', 'Detlev']);
    expect(detlevs[0].fuldtNavn).toBe('Detlev Reventlow');

    const [pair] = matchUdgaver(
      [buildMatchFrame(detlevs[0])],
      [buildMatchFrame(detlevs[1])],
    );
    expect(pair.nameSim).toBe(1);
    expect(pair.score).toBeCloseTo(0.9);
    expect(pair.tier).toBe('auto');
  });
});

describe('parseIkkeSammeSomPar', () => {
  test('relation-rækker → afvisnings-par som strenge', () => {
    expect(parseIkkeSammeSomPar([{ subjekt_id: 3, objekt_id: 8 }])).toEqual([{ aId: '3', bId: '8' }]);
  });
});

// ---------------------------------------- udgave-tilhør for ægtefæller

describe('udledKilderForAegtefaeller', () => {
  const P = (id: string, sourceIds: number[]) => ({ id, sourceIds });
  const U = (id: string, p1: string, p2: string | null) =>
    ({ id, p1, p2, p2_name: null, year: null });

  it('giver ægtefællen uden bog-nummer samme udgave som sin partner', () => {
    const ud = udledKilderForAegtefaeller(
      [P('1', [3]), P('2', [])],
      [U('f1', '1', '2')],
    );
    expect(ud.find((p) => p.id === '2')!.sourceIds).toEqual([3]);
  });

  it('rører ikke personer der allerede har et bog-nummer', () => {
    const ud = udledKilderForAegtefaeller(
      [P('1', [3]), P('2', [1])],
      [U('f1', '1', '2')],
    );
    expect(ud.find((p) => p.id === '2')!.sourceIds).toEqual([1]);
  });

  it('udleder IKKE når partnerne peger på flere udgaver (bevarer disjunkthed)', () => {
    // Person 3 er partner i to familier — én i hver udgave. Tvetydigt.
    const ud = udledKilderForAegtefaeller(
      [P('1', [3]), P('2', [1]), P('3', [])],
      [U('f1', '1', '3'), U('f2', '2', '3')],
    );
    expect(ud.find((p) => p.id === '3')!.sourceIds).toEqual([]);
  });

  it('lader ægtefællen være når ingen i familien har bog-nummer', () => {
    const ud = udledKilderForAegtefaeller([P('1', []), P('2', [])], [U('f1', '1', '2')]);
    expect(ud.every((p) => p.sourceIds.length === 0)).toBe(true);
  });

  it('tåler unioner med kun én partner', () => {
    const ud = udledKilderForAegtefaeller([P('1', [3])], [U('f1', '1', null)]);
    expect(ud.find((p) => p.id === '1')!.sourceIds).toEqual([3]);
  });

  // Indgifte i en undtaget linje har intet eget bognummer og bliver derfor ikke fanget
  // af lineage-flaget — de skal arve undtagelsen fra deres partner, efter samme
  // "entydigt, ellers urørt"-regel som udgave-tilhøret.
  const PU = (id: string, sourceIds: number[], udenforMatchning: boolean) =>
    ({ id, sourceIds, udenforMatchning });

  it('lader indgifte uden bog-nummer arve undtagelsen fra deres partner', () => {
    const ud = udledKilderForAegtefaeller(
      [PU('1', [3], true), PU('2', [], false)],
      [U('f1', '1', '2')],
    );
    expect(ud.find((p) => p.id === '2')!.udenforMatchning).toBe(true);
  });

  it('undtager ikke en indgift der ogsaa er gift ind i en ikke-undtaget linje', () => {
    // Fail-open: at vise en kandidat for meget er en irritation, at skjule en ægte
    // kandidat er et datatab.
    const ud = udledKilderForAegtefaeller(
      [PU('1', [3], true), PU('2', [3], false), PU('3', [], false)],
      [U('f1', '1', '3'), U('f2', '2', '3')],
    );
    expect(ud.find((p) => p.id === '3')!.udenforMatchning).toBe(false);
  });

  it('roerer ikke en person der har sin egen bogpost', () => {
    // Har man eget bognummer, afgoer ens EGEN linje sagen — ikke ægtefællens.
    const ud = udledKilderForAegtefaeller(
      [PU('1', [3], true), PU('2', [1], false)],
      [U('f1', '1', '2')],
    );
    expect(ud.find((p) => p.id === '2')!.udenforMatchning).toBe(false);
  });
});

// ------------------------------------ evidens-normaliseret score (opt-in)

describe('evidensNormaliseret score', () => {
  const par = (o: Partial<ScoredPair> & { aId: string; bId: string }): ScoredPair => ({
    nameSim: 1, birthOverlap: false, deathOverlap: false, sexEq: false, uniqueBlock: true,
    birthKendt: false, deathKendt: false, koenKendt: false, ...o,
  });

  it('lader en datoløs person med identisk navn nå gennemsyn', () => {
    // Uden normalisering: 0,6·1 = 0,60 < 0,70 → tier none.
    const uden = assignTiers([par({ aId: 'a', bId: 'b' })]);
    expect(uden[0].tier).toBe('none');
    // Med: kun navnet kan vurderes, så nævneren er 0,6 → 1,00.
    const med = assignTiers([par({ aId: 'a', bId: 'b' })], { ...defaultCfg(), evidensNormaliseret: true });
    expect(med[0].tier).not.toBe('none');
  });

  it('straffer stadig et dårligt navn — normalisering løfter ikke uenighed', () => {
    const med = assignTiers(
      [par({ aId: 'a', bId: 'b', nameSim: 0.5 })],
      { ...defaultCfg(), evidensNormaliseret: true },
    );
    expect(med[0].tier).toBe('none');
  });

  it('tæller et kendt men IKKE-overlappende fødselsår imod parret', () => {
    const med = assignTiers(
      [par({ aId: 'a', bId: 'b', birthKendt: true, birthOverlap: false })],
      { ...defaultCfg(), evidensNormaliseret: true },
    );
    // nævner 0,6+0,2 = 0,8, tæller 0,6 → 0,75: gennemsyn, ikke stærk
    expect(med[0].tier).toBe('review');
  });

  it('gør ikke flertydige navnematch til stærke kandidater', () => {
    // Samme datoløse navn mod to forskellige B'er → margin 0 → aldrig auto.
    const med = assignTiers(
      [par({ aId: 'a', bId: 'b1' }), par({ aId: 'a', bId: 'b2' })],
      { ...defaultCfg(), evidensNormaliseret: true },
    );
    expect(med.filter((r) => r.tier === 'auto')).toHaveLength(0);
  });

  it('er slået fra som standard', () => {
    expect(defaultCfg().evidensNormaliseret).toBeFalsy();
  });
});

describe('evidensNormaliseret: navn alene giver aldrig "stærk"', () => {
  const par = (o: any): ScoredPair => ({
    nameSim: 1, birthOverlap: false, deathOverlap: false, sexEq: true, uniqueBlock: true,
    birthKendt: false, deathKendt: false, koenKendt: true, ...o,
  });
  const cfg = { ...defaultCfg(), evidensNormaliseret: true };

  it('kapper til gennemsyn når hverken fødsel eller død kan vurderes', () => {
    const r = assignTiers([par({ aId: 'a', bId: 'b' })], cfg);
    expect(r[0].tier).toBe('review');
  });

  it('tillader stærk når mindst ét årstal bekræfter', () => {
    const r = assignTiers([par({ aId: 'a', bId: 'b', birthKendt: true, birthOverlap: true })], cfg);
    expect(r[0].tier).toBe('auto');
  });

  it('rører ikke den umodificerede model', () => {
    const r = assignTiers([par({ aId: 'a', bId: 'b', birthKendt: true, birthOverlap: true })]);
    expect(r[0].tier).toBe('auto');
  });
});

describe('markerFoedtEfterAndreUdgaver — eksklusiv for den nyere udgave (projektejerens regel 2026-11-16)', () => {
  // Udgaveår pr. kilde: 1 = 2018-20 (2020), 3 = 1939.
  const aar = new Map<number, number | null>([[1, 2020], [3, 1939], [9, null]]);
  const P = (id: string, sourceIds: number[], foedt: string | null, max: string | null = foedt) =>
    ({ id, sourceIds, foedsel: foedt || max ? { date_min: foedt, date_max: max } : null });
  const find = (ps: { id: string; udenforMatchning?: boolean }[], id: string) => ps.find((p) => p.id === id)!;

  it('udelukker en person født efter den anden udgaves årstal', () => {
    const ud = markerFoedtEfterAndreUdgaver([P('a', [1], '1945-03-01'), P('b', [3], '1900-01-01')], aar);
    expect(find(ud, 'a').udenforMatchning).toBe(true);
  });

  it('beholder en person født i eller før den anden udgaves årstal', () => {
    const ud = markerFoedtEfterAndreUdgaver([P('a', [1], '1939-12-31'), P('b', [3], '1900-01-01')], aar);
    expect(find(ud, 'a').udenforMatchning).toBeFalsy();
  });

  it('udelukker aldrig personer i den ældste udgave', () => {
    const ud = markerFoedtEfterAndreUdgaver([P('a', [1], '1800-01-01'), P('b', [3], '1938-01-01')], aar);
    expect(find(ud, 'b').udenforMatchning).toBeFalsy();
  });

  it('udelukker ikke uden fødselsår eller med kun et senest-muligt år', () => {
    const ud = markerFoedtEfterAndreUdgaver(
      [P('a', [1], null), P('c', [1], null, '1950-01-01'), P('b', [3], '1900-01-01')], aar);
    expect(find(ud, 'a').udenforMatchning).toBeFalsy();
    expect(find(ud, 'c').udenforMatchning).toBeFalsy();
  });

  it('ser kun på udgaver der faktisk har personer og et årstal', () => {
    // Kun 2018-20 har personer → ingen anden udgave at sammenligne med → ingen udelukkelse.
    const ud = markerFoedtEfterAndreUdgaver([P('a', [1], '1990-01-01')], aar);
    expect(find(ud, 'a').udenforMatchning).toBeFalsy();
  });

  it('slår fra, når der er flere end to udgaver med personer (reglen gælder kun 1939 ↔ 2018-20)', () => {
    const aar3 = new Map<number, number | null>([[1, 2020], [3, 1939], [5, 1960]]);
    const ud = markerFoedtEfterAndreUdgaver(
      [P('a', [1], '1965-01-01'), P('b', [3], '1900-01-01'), P('c', [5], '1950-01-01')], aar3);
    expect(['a', 'b', 'c'].every((id) => !find(ud, id).udenforMatchning)).toBe(true);
  });

  it('bevarer en eksisterende undtagelse (fx den fynske linje)', () => {
    const ud = markerFoedtEfterAndreUdgaver(
      [{ ...P('b', [3], '1500-01-01'), udenforMatchning: true }, P('a', [1], '1800-01-01')], aar);
    expect(find(ud, 'b').udenforMatchning).toBe(true);
  });

  it('indgiftet ægtefælle uden bog-nr. arver udelukkelsen via udledKilderForAegtefaeller', () => {
    const U = (id: string, p1: string, p2: string | null) => ({ id, p1, p2, p2_name: null, year: null });
    const personer = [P('a', [1], '1950-01-01'), P('s', [], '1930-01-01'), P('b', [3], '1900-01-01')];
    const ud = udledKilderForAegtefaeller(markerFoedtEfterAndreUdgaver(personer, aar), [U('f', 'a', 's')]);
    expect(find(ud, 's').udenforMatchning).toBe(true);
  });

  it('indgiftet ægtefælle født efter den ældre udgave udelukkes på eget år (2. gennemløb efter arven)', () => {
    const U = (id: string, p1: string, p2: string | null) => ({ id, p1, p2, p2_name: null, year: null });
    const personer = [P('a', [1], '1935-01-01'), P('s', [], '1942-01-01'), P('b', [3], '1900-01-01')];
    const arvet = udledKilderForAegtefaeller(markerFoedtEfterAndreUdgaver(personer, aar), [U('f', 'a', 's')]);
    const ud = markerFoedtEfterAndreUdgaver(arvet, aar);
    expect(find(ud, 's').udenforMatchning).toBe(true);
    expect(find(ud, 'a').udenforMatchning).toBeFalsy();
  });

  it('ægtefælle med også en partner fra før 1940 bliver stående', () => {
    const U = (id: string, p1: string, p2: string | null) => ({ id, p1, p2, p2_name: null, year: null });
    const personer = [P('a', [1], '1950-01-01'), P('c', [1], '1920-01-01'), P('s', [], null), P('b', [3], '1900-01-01')];
    const ud = udledKilderForAegtefaeller(markerFoedtEfterAndreUdgaver(personer, aar), [U('f1', 'a', 's'), U('f2', 'c', 's')]);
    expect(find(ud, 's').udenforMatchning).toBeFalsy();
  });
});

// #476: redaktøren skal se bogens forbehold ved navnet, men matcheren regner fortsat på date_min/date_max.
describe('livsdatoens tekst på matchpersoner (#476)', () => {
  const persons = [{ id: 1, visning_navn: 'Prøve', koen: 'mand' }, { id: 2, visning_navn: 'Uden række', koen: null }];
  const facts = [{ id: 10, subjekt_id: 1, faktatype: 'fødsel' }, { id: 11, subjekt_id: 1, faktatype: 'død' }];
  const concs = [{ target_id: 10, valgt_assertion_id: 100 }, { target_id: 11, valgt_assertion_id: 110 }];
  const assertions = [
    { id: 100, date_min: '1501-01-01', date_max: '1501-12-31' },
    { id: 110, date_min: '1561-01-01', date_max: null },
  ];
  const tekster = [{ id: 1, visning_foedt: '* ca. 1501', visning_doed: '† efter 1561' }];

  test('teksten følger personen; en person uden række får null', () => {
    const [p1, p2] = buildMatchPersoner(persons, facts, concs, assertions, [], [], tekster);
    expect([p1.foedtTekst, p1.doedTekst]).toEqual(['* ca. 1501', '† efter 1561']);
    expect([p2.foedtTekst, p2.doedTekst]).toEqual([null, null]);
  });

  test('matcherens ramme er den samme med og uden tekst', () => {
    const ramme = (t?: typeof tekster) => buildMatchFrame(buildMatchPersoner(persons, facts, concs, assertions, [], [], t)[0]);
    expect(ramme(tekster)).toEqual(ramme());
    expect(ramme(tekster)).toMatchObject({ birthMin: 1501, birthMax: 1501, deathMin: 1561, deathMax: null });
  });

  const P = (foedtTekst: string | null, doedTekst: string | null, foedt: string | null = null, doed: string | null = null) => ({
    foedtTekst, doedTekst,
    foedsel: foedt ? { date_min: foedt, date_max: null } : null,
    doed: doed ? { date_min: doed, date_max: null } : null,
  });

  test('årstal vises med bogens forbehold', () => {
    expect(matchLivsdato(P('* ca. 1501', '† efter 1561', '1501-01-01', '1561-01-01'))).toBe('* ca. 1501 † efter 1561');
    expect(matchLivsdato(P('3. maj 1701', '† 9. juni 1761', '1701-05-03', '1761-06-09'))).toBe('* 1701 † 1761');
  });
  test('tekst uden date_min vises også', () => {
    expect(matchLivsdato(P(null, '† ung'))).toBe('† ung');
    expect(matchLivsdato(P('* 1701', '† før 1761', '1701-01-01'))).toBe('* 1701 † før 1761');
  });
  test('mangler teksten, bruges årstallet; uden datoer er den tom', () => {
    expect(matchLivsdato(P(null, null, '1701-01-01', '1761-01-01'))).toBe('* 1701 † 1761');
    expect(matchLivsdato(P(null, null))).toBe('');
  });
});
