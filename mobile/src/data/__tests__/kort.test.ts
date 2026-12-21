import { buildModel, samlKortSteder, type AppPerson, type GeoPoint, type Union } from '@daa/core';
import { buildAux } from '../buildAux';
import { passerTilKortPeriode } from '../kortFiltre';
import {
  afstandTekst, iNaerheden, kompas, kortSteder, stedetsIndhold, stedetsIndholdFraPunkter, livsrejseBegivenheder, stederIUdsnit, stedsnoegle,
  type KortSted, type StedGruppe,
} from '../kort';

const person = (id: string, name: string, born: number | null): AppPerson => ({
  id, name, born, died: null, koen: null, years: '', title: '', bio: '', privat: false,
});
const modelMed = (unions: Union[] = []) => buildModel({
  persons: [person('1', 'Ada Prøvesen', 1700), person('2', 'Bo Prøvesen', 1720),
    person('3', 'Cia Prøvesen', 1740), person('4', 'Dan Prøvesen', 1760), person('5', 'Eva Prøvesen', null)],
  unions, parentChild: [],
});
const model = modelMed();
const punkt = (patch: Partial<GeoPoint> = {}): GeoPoint => ({
  placeId: '10', navn: 'Prøveby', lat: 55, lon: 10, kind: 'fødsel', personId: '1',
  estateId: null, unionId: null, year: 1700, stedType: 'by', omtrentlig: false, laantFra: null,
  aar: [], aarUfuldstaendig: false,
  ...patch,
});
const spaend = (fra: number, til = fra) => ({ fra, til, omtrentlig: false, relationId: null });
const proeveSted = { placeId: '10', navn: 'Prøveby', detalje: null };
const gods = punkt({ kind: 'estate', navn: 'Prøvegård', personId: null, estateId: '20', year: null });
const vielse = punkt({ kind: 'vielse', personId: null, unionId: 'f1', year: null });
const skjultPartner = modelMed([{ id: 'f1', p1: '1', p2: 'skjult', p2_name: 'Skjult Prøvesen', year: null }]);
const tomAux = buildAux({ sources: [], relations: [], estates: [], orgs: [], media: [] });
const kortsted = (lat: number, lon: number, antal = 1): KortSted => ({
  noegle: stedsnoegle({ lat, lon }), lat, lon, navn: 'Prøveby', slags: 'sted', antal, personer: antal, godser: 0, omtrentlig: 'ingen', daempet: false,
  egenskaber: {} as KortSted['egenskaber'],
});

describe('stedsnoegle', () => {
  test('afrunder til fem decimaler og bruger punktum', () => {
    expect(stedsnoegle({ lat: 55.123456, lon: 10 })).toBe('55.12346,10.00000');
  });
});

const grupper = (points: GeoPoint[], periode?: { fra: number; til: number }) =>
  kortSteder(samlKortSteder(points, { periode: periode ?? null }), true);

describe('kortSteder', () => {
  test('samler gods og fødsel på samme sted, tæller personer og godser og vælger godsets navn', () => {
    const [sted] = grupper([punkt({ lat: 55.000001 }), gods]);
    expect(sted).toMatchObject({
      noegle: '55.00000,10.00000', lon: 10, navn: 'Prøvegård', slags: 'gods', antal: 2,
      personer: 1, godser: 1, omtrentlig: 'ingen', daempet: false,
    });
    expect(sted.egenskaber).toMatchObject({ art: 'samlet', variant: 'fuld', visTal: true });
  });

  test('samme person fra to udgaver på samme sted giver antal 1', () => {
    const [sted] = grupper([punkt({ placeId: '10' }), punkt({ placeId: '11', navn: 'Andetby', year: 1701 })]);
    expect(sted.antal).toBe(1);
  });

  test('en vielse giver to personer og ingen godser', () => {
    const [sted] = grupper([punkt({ kind: 'vielse', personId: null, unionId: 'f1', partnere: ['1', '2'], year: null })]);
    expect(sted).toMatchObject({ personer: 2, godser: 0, antal: 2 });
  });

  test('personer + godser er stedets antal', () => {
    const [sted] = grupper([punkt(), punkt({ personId: '2' }), gods, { ...gods, estateId: '21' }]);
    expect(sted.personer + sted.godser).toBe(sted.antal);
    expect(sted).toMatchObject({ personer: 2, godser: 2, antal: 4 });
  });

  test('skelner mellem kun omtrentlige punkter og en blanding', () => {
    const kirke = punkt({ placeId: '11', navn: 'Prøvekirke', omtrentlig: true });
    expect(grupper([kirke])[0].omtrentlig).toBe('alle');
    expect(grupper([punkt({ personId: '2' }), kirke])[0].omtrentlig).toBe('nogle');
  });

  test('grå steder (uden for perioden, uden årstal) er dæmpede', () => {
    const valgt = { fra: 1700, til: 1750 };
    const udateret = punkt({ year: null });
    expect(grupper([udateret], valgt)).toMatchObject([{ daempet: true }]);
    expect(grupper([udateret], valgt)[0].egenskaber).toMatchObject({ graa: true, variant: 'graa' });
    expect(grupper([punkt({ aar: [{ fra: 1710, til: 1712, omtrentlig: false, relationId: null }] })], valgt)[0].daempet).toBe(false);
  });

  test('fokus uden tal giver visTal false', () => {
    expect(kortSteder(samlKortSteder([punkt()]), false)[0].egenskaber.visTal).toBe(false);
  });
});

describe('stedetsIndholdFraPunkter med navn', () => {
  test('navn er overskriften, og det andet navn står i ogsaa uden dublet', () => {
    const hyppig = punkt({ placeId: '11', navn: 'Hyppigby' });
    const punkter = [hyppig, { ...hyppig, personId: '2' }, punkt({ navn: 'Sjældenby' })];
    const indhold = stedetsIndholdFraPunkter(punkter, model, tomAux, null, 'Sjældenby')!;
    expect(indhold.overskrift).toBe('Sjældenby');
    expect(indhold.ogsaa).toEqual(['Hyppigby']);
  });
});

describe('kompas', () => {
  test('bruger otte sektorer med nord centreret om 0°', () => {
    expect(kompas({ lat: 55, lon: 10 }, { lat: 56, lon: 10 })).toBe('N');
    expect(kompas({ lat: 55, lon: 10 }, { lat: 54.9, lon: 9.9 })).toBe('SV');
  });
});

describe('afstandTekst', () => {
  test.each([[2.43, 20, '2,4 km'], [0.35, 20, '350 m'], [4.7, 3000, 'ca. 5 km']])(
    'formaterer %s km med nøjagtighed %s m', (km, noejagtighedM, tekst) => {
      expect(afstandTekst(km, noejagtighedM)).toBe(tekst);
    },
  );
});

describe('iNaerheden', () => {
  const her = { lat: 55, lon: 10, noejagtighedM: 20 };

  test('udelader steder uden for 50 km, også når ingen er tættere på', () => {
    expect(iNaerheden([kortsted(55.54, 10)], her)).toEqual([]);
  });

  test('viser de 20 nærmeste steder først', () => {
    const steder = Array.from({ length: 25 }, (_, i) => kortsted(55 + (i + 1) / 100, 10));
    const naer = iNaerheden([...steder].reverse(), her);
    expect(naer.map(({ sted }) => sted)).toEqual(steder.slice(0, 20));
    expect(naer[0].retning).toBe('N');
  });

  test('skjuler retningen ved nøjagtighed dårligere end 1 km', () => {
    expect(iNaerheden([kortsted(55.04, 10)], { ...her, noejagtighedM: 1001 })[0].retning).toBeNull();
  });
});

describe('stederIUdsnit', () => {
  test('viser de 20 steder i udsnittet med højest antal og melder om flere', () => {
    const steder = Array.from({ length: 25 }, (_, i) => kortsted(55, 10 + i / 100, i + 1));
    expect(stederIUdsnit([...steder, kortsted(56, 10, 99)], [10, 55, 11, 55.5])).toEqual({
      steder: steder.slice(5).reverse(), flere: true,
    });
  });

  test('finder et sted i en forskudt verdenskopi af udsnittet', () => {
    const sted = kortsted(55, 10);
    expect(stederIUdsnit([sted, kortsted(55, 20)], [369, 54, 372, 57])).toEqual({ steder: [sted], flere: false });
  });

  test('finder steder på begge sider af datolinjen', () => {
    const steder = [kortsted(0, 179), kortsted(0, -179)];
    expect(stederIUdsnit([...steder, kortsted(0, 0)], [170, -10, -170, 10])).toEqual({ steder, flere: false });
  });
});

describe('stedetsIndhold', () => {
  const noegle = '55.00000,10.00000';

  test('bygger ejerrækken på kanonisk gods-id og tæller synlige ejere én gang', () => {
    const periode = (personId: string, periodeRaw: string) => ({ personId, periodeRaw, period: periodeRaw, _y: 0 });
    const aux = {
      ...tomAux,
      estateById: {
        '20': { id: '21', navn: gods.navn, stedId: gods.placeId, slags: '', art: null, hoererUnder: [], omfattede: [] },
      },
      ownersByEstate: {
        '21': [periode('1', '1702–1710'), periode('1', '1712–1720'), periode('2', '1720–1730'),
          periode('3', '1730–1740'), periode('4', '1740–1750'), periode('skjult', '1750–1760')],
      },
    };
    expect(stedetsIndhold(noegle, [punkt(), gods], model, aux)).toMatchObject({
      overskrift: 'Prøvegård', ogsaa: ['Prøveby'], antalPersoner: 1,
      grupper: [
        { art: 'gods', estateId: '21', ejerTekst: '4 ejere i Aarbogen', ejere: { raekker: [
          { personId: '1', periode: '1702–1710' }, { personId: '1', periode: '1712–1720' },
          { personId: '2' }, { personId: '3' }, { personId: '4' },
        ] } },
        { art: 'sted', placeId: '10' },
      ],
    });
  });

  test('samler begivenheder pr. person og bruger fødselsår til sortering af dåb uden år', () => {
    const indhold = stedetsIndhold(noegle, [
      punkt({ kind: 'begravelse', personId: '5', year: null }),
      punkt({ kind: 'død', personId: '2', year: 1770 }), punkt({ kind: 'fødsel', personId: '2', year: 1720 }),
      punkt({ kind: 'dåb', year: null }),
    ], model, tomAux);
    expect(indhold?.begivenheder.map(({ personId, begivenheder }) => [personId, begivenheder])).toEqual([
      ['1', [{ kind: 'dåb', aar: null, etiket: null, sted: proeveSted }]],
      ['2', [{ kind: 'fødsel', aar: 1720, etiket: null, sted: proeveSted },
        { kind: 'død', aar: 1770, etiket: null, sted: proeveSted },]],
      ['5', [{ kind: 'begravelse', aar: null, etiket: null, sted: proeveSted }]],
    ]);
  });

  test.each([
    [[1800, 1800], [1800]],
    [[1801, 1800, 1800], [1800, 1801]],
  ])('samler ens fødselsår %j og bevarer uenighed mellem udgaver', (aar, visteAar) => {
    const indhold = stedetsIndhold(noegle, aar.map((year) => punkt({ year })), model, tomAux);
    expect(indhold?.antalPersoner).toBe(1);
    expect(indhold?.begivenheder).toEqual([{
      personId: '1', navn: 'Ada Prøvesen',
      begivenheder: visteAar.map((aar) => ({ kind: 'fødsel', aar, etiket: null, sted: proeveSted })),
    }]);
  });

  test('samler vielser med samme partnersæt, også når udgaverne bytter om på partnerne', () => {
    const modelMedVielser = modelMed([
      { id: 'f1', p1: '1', p2: '2', p2_name: null, year: null },
      { id: 'f2', p1: '2', p2: '1', p2_name: null, year: null },
      { id: 'f3', p1: '1', p2: '3', p2_name: null, year: null },
    ]);
    const punkter = [vielse, { ...vielse, unionId: 'f2' }, { ...vielse, unionId: 'f3' }];
    const indhold = stedetsIndhold(noegle, punkter, modelMedVielser, tomAux);
    expect(indhold?.antalPersoner).toBe(3);
    expect(indhold?.begivenheder.map(({ personId, begivenheder }) => [
      personId, begivenheder.map(({ partnere }) => partnere?.map(({ id }) => id)),
    ])).toEqual([['1', [['2'], ['3']]], ['2', [['1']]], ['3', [['1']]]]);
  });

  test('vielse med skjult partner viser kun den synlige persons linje', () => {
    const indhold = stedetsIndhold(noegle, [vielse], skjultPartner, tomAux);
    expect(indhold?.antalPersoner).toBe(1);
    expect(indhold?.begivenheder).toMatchObject([
      { personId: '1', navn: 'Ada Prøvesen', begivenheder: [{ kind: 'vielse', aar: null, etiket: null }] },
    ]);
    expect(indhold?.begivenheder[0].begivenheder[0].partnere ?? []).toEqual([]);
  });

  test('beholder vielser med forskellige skjulte partnere uden at vise partnerne', () => {
    const medSkjultePartnere = modelMed([
      { id: 'f1', p1: '1', p2: 'skjult1', p2_name: null, year: null },
      { id: 'f2', p1: '1', p2: 'skjult1', p2_name: null, year: null },
      { id: 'f3', p1: '1', p2: 'skjult2', p2_name: null, year: null },
    ]);
    const punkter = [vielse, { ...vielse, unionId: 'f2' }, { ...vielse, unionId: 'f3' }];
    const indhold = stedetsIndhold(noegle, punkter, medSkjultePartnere, tomAux);
    expect(indhold?.antalPersoner).toBe(1);
    expect(indhold?.begivenheder).toEqual([{
      personId: '1', navn: 'Ada Prøvesen',
      begivenheder: [
        { kind: 'vielse', aar: null, etiket: null, partnere: [], sted: proeveSted },
        { kind: 'vielse', aar: null, etiket: null, partnere: [], sted: proeveSted },
      ],
    }]);
  });

  test('viser begge synlige partnere med links til hinanden', () => {
    const toPartnere = modelMed([{ id: 'f1', p1: '1', p2: '2', p2_name: null, year: null }]);
    const indhold = stedetsIndhold(noegle, [vielse], toPartnere, tomAux);
    expect(indhold?.begivenheder).toMatchObject([
      { personId: '1', begivenheder: [{ partnere: [{ id: '2', navn: 'Bo Prøvesen' }] }] },
      { personId: '2', begivenheder: [{ partnere: [{ id: '1', navn: 'Ada Prøvesen' }] }] },
    ]);
  });

  describe('vielser (ét ægtepar = én række)', () => {
    const toVielser = modelMed([
      { id: 'f1', p1: '2', p2: '1', p2_name: null, year: null },
      { id: 'f2', p1: '1', p2: '2', p2_name: null, year: null },
      { id: 'f3', p1: '1', p2: '3', p2_name: null, year: null },
    ]);

    test('samme par med to unionId er én række, navne alfabetisk, år-spænd og præciseringer fra begge', () => {
      const punkter = [
        { ...vielse, year: 1783, aar: [spaend(1783)], detalje: 'i slotskapellet' },
        { ...vielse, unionId: 'f2', year: 1790, aar: [spaend(1790)] },
      ];
      const indhold = stedetsIndhold(noegle, punkter, toVielser, tomAux);
      expect(indhold?.vielser).toEqual([{
        noegle: 'u:1,2', partnere: [{ id: '1', navn: 'Ada Prøvesen' }, { id: '2', navn: 'Bo Prøvesen' }],
        fra: 1783, til: 1790, steder: ['Prøveby (i slotskapellet)'], etiket: null,
      }]);
    });

    test('V2: spændet kommer fra aar (ikke year), og kun punkter efter periodefilteret tæller (som web)', () => {
      const f1 = { ...vielse, year: 1783, aar: [spaend(1782, 1784)], detalje: 'i kirken' };
      const f2 = { ...vielse, unionId: 'f2', year: 1790, aar: [spaend(1790)], detalje: 'på slottet' };
      const alle = stedetsIndhold(noegle, [f1, f2], toVielser, tomAux);
      expect(alle?.vielser).toMatchObject([{ fra: 1782, til: 1790, steder: ['Prøveby (i kirken)', 'Prøveby (på slottet)'] }]);
      const periode = { fra: 1780, til: 1785 };
      const efterFilter = [f1, f2].filter((p) => passerTilKortPeriode(p, { periode, visUdenAar: true }));
      const indhold = stedetsIndhold(noegle, efterFilter, toVielser, tomAux, periode);
      expect(indhold?.vielser).toMatchObject([{ fra: 1782, til: 1784, steder: ['Prøveby (i kirken)'] }]);
    });

    test('V3: to vielser med skjulte ægtefæller giver ingen vielsesrække (personlinjen har begge, uden navne)', () => {
      const medSkjulte = modelMed([
        { id: 'f1', p1: '1', p2: 'skjult1', p2_name: null, year: null },
        { id: 'f2', p1: '1', p2: 'skjult2', p2_name: null, year: null },
      ]);
      const indhold = stedetsIndhold(noegle, [{ ...vielse, aar: [spaend(1783)] }, { ...vielse, unionId: 'f2', aar: [spaend(1790)] }], medSkjulte, tomAux);
      expect(indhold?.vielser).toEqual([]);
      expect(indhold?.begivenheder[0].begivenheder).toHaveLength(2);
    });

    test('forskellige par er hver sin række', () => {
      const indhold = stedetsIndhold(noegle, [{ ...vielse, aar: [spaend(1783)] }, { ...vielse, unionId: 'f3', aar: [spaend(1790)] }], toVielser, tomAux);
      expect(indhold?.vielser.map(({ noegle: n }) => n)).toEqual(['u:1,2', 'u:1,3']);
    });

    test('en skjult partner giver ingen vielsesrække (personlinjen står som før)', () => {
      const indhold = stedetsIndhold(noegle, [vielse], skjultPartner, tomAux);
      expect(indhold?.vielser).toEqual([]);
      expect(indhold?.begivenheder[0].begivenheder[0]).toMatchObject({ kind: 'vielse', partnere: [] });
    });

    test('begivenhedLinjer er uændret af vielsesrækkerne: begge personers linjer har stadig vielsen med partner', () => {
      const indhold = stedetsIndhold(noegle, [{ ...vielse, year: 1783 }], toVielser, tomAux);
      // Rækkefølgen er unionens (p1 = 2, p2 = 1), som før.
      expect(indhold?.begivenheder).toMatchObject([
        { personId: '2', begivenheder: [{ kind: 'vielse', aar: 1783, partnere: [{ id: '1', navn: 'Ada Prøvesen' }] }] },
        { personId: '1', begivenheder: [{ kind: 'vielse', aar: 1783, partnere: [{ id: '2', navn: 'Bo Prøvesen' }] }] },
      ]);
      expect(indhold?.antalPersoner).toBe(2);
    });

    test('livsrejse-alerten læser fortsat vielsen med partner (uændret)', () => {
      const v = { ...vielse, year: 1783, detalje: 'i slotskapellet' };
      expect(livsrejseBegivenheder(v, [v], '1', toVielser, tomAux)).toMatchObject([
        { kind: 'vielse', aar: 1783, partnere: [{ id: '2', navn: 'Bo Prøvesen' }] },
      ]);
    });
  });

  test('viser usikkerhed pr. gruppe og samler de øvrige stednavne', () => {
    const laant = punkt({ placeId: '11', navn: 'Prøvekirke', omtrentlig: true, laantFra: 'Sogn X' });
    const usikkert = punkt({ placeId: '12', navn: 'Prøvelund', omtrentlig: true });
    expect(stedetsIndhold(noegle, [punkt(), laant, usikkert], model, tomAux)).toMatchObject({
      omtrentlig: 'nogle', ogsaa: ['Prøvekirke', 'Prøvelund'], grupper: [
        { navn: 'Prøveby', omtrentligTekst: null },
        { navn: 'Prøvekirke', omtrentligTekst: 'Omtrentlig placering — ved Sogn X' },
        { navn: 'Prøvelund', omtrentligTekst: 'Omtrentlig placering' },
      ],
    });
  });

  test('returnerer null for en ukendt nøgle', () => {
    expect(stedetsIndhold('0.00000,0.00000', [punkt()], model, tomAux)).toBeNull();
  });
});

const valgtPeriode = { fra: 1700, til: 1750 };
const omtrentligPeriode = { fra: 1710, til: 1712, omtrentlig: true, relationId: null };

test('stedets etiketter følger begivenhedens spænd og ejerens relation', () => {
  const ejer = (relationId: string, periodeRaw: string) => ({ relationId, personId: '1', periodeRaw, period: periodeRaw, _y: 0 });
  const aux = { ...tomAux, ownersByEstate: { '20': [ejer('r1', '1710–1712'), ejer('r2', '†')] } };
  const punkter = [
    punkt({ kind: 'dåb', aar: [omtrentligPeriode] }), punkt({ kind: 'død' }),
    { ...gods, aar: [{ ...omtrentligPeriode, relationId: 'r1' }], aarUfuldstaendig: true },
  ];
  const indhold = stedetsIndhold(stedsnoegle(gods), punkter, model, aux, valgtPeriode);
  expect(indhold?.begivenheder[0].begivenheder.map((b) => b.etiket)).toEqual(['periode omtrentlig', 'uden årstal']);
  expect(indhold?.grupper[0]).toMatchObject({ ejere: { raekker: [
    { periode: '1710–1712', etiket: 'periode omtrentlig' }, { periode: '†', etiket: 'uden årstal' },
  ] } });
});

test('stedarket bruger ejerens relation fra et sammenlagt gods, med og uden periode', () => {
  const tidligere = {
    id: '20', navn: 'Prøvegård', stedId: gods.placeId, slags: '', art: null, hoererUnder: [], omfattede: [],
  };
  const aux = {
    ...tomAux, estateById: { tidligere },
    ownersByEstate: { tidligere: [{ personId: '1', relationId: 'r1', period: '', periodeRaw: '', _y: 0 }] },
  };
  const punkter = [{ ...gods, aar: [{ ...omtrentligPeriode, relationId: 'r1' }] }];
  expect(stedetsIndhold(stedsnoegle(gods), punkter, model, aux, valgtPeriode)?.grupper[0]).toMatchObject({
    ejere: { raekker: [{ personId: '1', etiket: 'periode omtrentlig' }] },
  });
  // Ejerlisten skifter ikke, når perioden fjernes: ejeren står der stadig, blot uden etiket.
  expect(stedetsIndhold(stedsnoegle(gods), punkter, model, aux)?.grupper[0]).toMatchObject({
    ejere: { raekker: [{ personId: '1', etiket: null }] },
  });
});

test('en skjult udateret ejerrække, der gør godset synligt, giver ejeren »periode omtrentlig«', () => {
  const ejer = (relationId: string, periodeRaw: string) => ({ relationId, personId: '1', periodeRaw, period: periodeRaw, _y: 0 });
  const aux = { ...tomAux, ownersByEstate: { [gods.estateId!]: [ejer('r1', ''), ejer('r2', '1720-1730')] } };
  const punkter = [{ ...gods, aar: [
    { fra: 1680, til: 1750, omtrentlig: true, relationId: 'r1' },
    { fra: 1720, til: 1730, omtrentlig: false, relationId: 'r2' },
  ] }];
  const raekker = (stedetsIndhold(stedsnoegle(gods), punkter, model, aux, { fra: 1690, til: 1700 })?.grupper[0] as
    Extract<StedGruppe, { art: 'gods' }>).ejere.raekker;
  expect(raekker.length).toBeGreaterThan(0);
  for (const r of raekker) expect(r.etiket).toBe('periode omtrentlig');
});

test('ens begivenheder viser den bedst belagte etiket i perioden', () => {
  const udenAar = punkt({ kind: 'dåb', year: null });
  const medAar = { ...udenAar, aar: [omtrentligPeriode] };
  expect(stedetsIndhold(stedsnoegle(gods), [udenAar, medAar], model, tomAux, valgtPeriode)?.begivenheder[0].begivenheder)
    .toMatchObject([{ kind: 'dåb', etiket: 'periode omtrentlig' }]);
});

test.each([
  [null, '  ', 1],
  ['koret', 'koret', 1],
  ['koret', 'Gravkapellet', 2],
] as const)('samler to udgavers vielser med detaljer %p og %p til %i linjer', (første, anden, antal) => {
  const udgaver = modelMed([
    { id: 'f1', p1: '1', p2: '2', p2_name: null, year: null },
    { id: 'f2', p1: '2', p2: '1', p2_name: null, year: null },
  ]);
  const kirke = { ...vielse, navn: 'Testrup Kirke' };
  const punkter = [
    { ...kirke, factId: '41', detalje: første },
    { ...kirke, unionId: 'f2', factId: '42', detalje: anden },
  ];
  const indhold = stedetsIndhold(stedsnoegle(kirke), punkter, udgaver, tomAux);
  expect(indhold?.begivenheder.map(({ begivenheder }) => begivenheder.length)).toEqual([antal, antal]);
  expect(indhold?.grupper).toMatchObject([{ placeId: kirke.placeId, navn: 'Testrup Kirke' }]);
});

test('samler ens linjer uden detalje fra forskellige steder på samme koordinat', () => {
  const foedsel = punkt({ kind: 'fødsel', year: 1700, navn: 'Testrup Sogn' });
  const kirke = { ...foedsel, placeId: 'kirke', navn: 'Testrup Kirke', laantFra: foedsel.navn };
  const indhold = stedetsIndhold(stedsnoegle(foedsel), [foedsel, kirke], model, tomAux);
  expect(indhold?.begivenheder[0].begivenheder).toHaveLength(1);
});

describe('livsrejseBegivenheder (alerten ved tryk på livsrejsens segl)', () => {
  const foedsel = punkt({ kind: 'fødsel', placeId: '10', navn: 'Testrup Kirke', laantFra: 'Testrup Sogn', omtrentlig: true });
  const doed = punkt({ kind: 'død', placeId: '20', navn: 'Testrup Sogn', year: 1760, detalje: 'Gravkapellet' });

  test('tryk på ét placeId viser begivenhederne fra alle placeId på samme koordinat', () => {
    const begivenheder = livsrejseBegivenheder(foedsel, [foedsel, doed], '1', model, tomAux)!;
    expect(begivenheder).toHaveLength(2);
    expect(begivenheder.map((b) => b.sted.placeId).sort()).toEqual(['10', '20']);
  });

  test('alerten åbner, når kun det ikke-trykkede punkt har detalje', () => {
    expect(livsrejseBegivenheder(foedsel, [foedsel, doed], '1', model, tomAux)).not.toBeNull();
  });

  test('ingen detalje nogen steder: ingen alert', () => {
    expect(livsrejseBegivenheder(foedsel, [foedsel, { ...doed, detalje: null }], '1', model, tomAux)).toBeNull();
  });
});

describe('kortSteder skyggeM', () => {
  const samling = (): ReturnType<typeof samlKortSteder> => {
    const s = samlKortSteder([punkt()]);
    return { ...s, steder: s.steder.map((x) => ({ ...x, skyggeM: 2000 })),
      graa: [{ ...s.steder[0], skyggeM: 3000 }] };
  };
  test('vist sted arver skyggeM, gråt sted får null', () => {
    const [vist, graa] = kortSteder(samling(), true);
    expect(vist.skyggeM).toBe(2000);
    expect(graa.daempet).toBe(true);
    expect(graa.skyggeM).toBeNull();
  });
  test('sted uden skyggeM får null', () => {
    expect(kortSteder(samlKortSteder([punkt()]), true)[0].skyggeM).toBeNull();
  });
});
