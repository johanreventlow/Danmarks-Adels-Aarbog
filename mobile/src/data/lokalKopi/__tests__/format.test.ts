import { buildLineage, slaegtsnavnePrSlaegt, type RawExtId, type RawLineageContext } from '@daa/core';
import { harPraesens, linjerMedSlaegt, slaegtslag } from '../../slaegter';
import type { LoadResult } from '../../load';
import {
  KOPI_FORMAT_VERSION,
  KOPI_MAKS_ALDER_MS,
  byggKopi,
  gyldigKopi,
  maaErstatte,
  type LokalKopi,
} from '../format';

const NU = 1_800_000_000_000;

const person = (id: string, name: string) => ({ id, name, born: 1700, died: 1760, years: '1700–1760', title: '', bio: '', privat: false });

function res(over: Partial<LoadResult> = {}): LoadResult {
  const base = {
    db: {
      persons: [person('p1', 'Alfa Testsen'), person('p2', 'Beta Testsen')],
      unions: [{ id: 'f1', p1: 'p1', p2: 'p2', p2_name: 'Beta Testsen', year: 1720 }],
      parentChild: [],
    },
    aux: {
      sourcesBy: {}, estatesBy: {}, officesBy: {}, mediaBy: {}, mediaById: {}, mediaByObjekt: {},
      ownersByEstate: {}, estateList: [], estateById: { g1: { id: 'g1' } }, kildeListe: [], orgListe: [],
      medieListe: [], medieKoeTaellere: {}, godsListe: [], vaabenListe: [{ id: 'v1', blasonering: '', note: '' }],
      vaaben: [], vaabenKoblinger: [], vaabenLinjer: [], slaegtIdBySlug: {},
    },
    rootId: 'p1', focusId: 'p1', relAId: 'p1', relBId: 'p2',
    canonicalIdById: { p1: 'p1', p2: 'p2' },
    mergedFrom: {},
    udgaveLag: {
      lineage: { byPerson: {}, list: [], navn: {} },
      sourcesBy: {}, linjeRaekkerBy: {}, udgaver: [], udgaveForPersonRaekke: {}, bogNrBy: {},
    },
    geo: { shouldNotBeCopied: true },
    loadGeo: async () => ({}),
    loadBios: async () => ({ bioBy: {}, komplet: true, hentede: ['p1', 'p2'] }),
    genCoordsByPerson: {},
    parentsUnknownByPerson: {},
    livsdatoBy: {},
    haendelserBy: { p1: [{ id: 'h1' }] },
    storieBy: { p1: [{ id: 's1' }] },
    feedPins: [],
    sessionsloes: true,
    raaPersonFlag: [
      { id: 'p1', levende: false, privat: false },
      { id: 'p2', levende: false, privat: false },
    ],
    degraderet: { haendelser: false, historier: false, livsdatoer: false, pins: false },
  };
  return { ...base, ...over } as unknown as LoadResult;
}

const bios = { bioBy: { p1: 'bio' }, komplet: true };

describe('byggKopi', () => {
  it('fastholder data- og aux-nøglerne i kopiformat version 4', () => {
    const k = byggKopi(res(), bios, null, NU)!;
    // Ændringer i nøglerne, og i felterne i det, der kopieres råt (fx LinjeRaekke), kræver en ny KOPI_FORMAT_VERSION.
    expect(KOPI_FORMAT_VERSION).toBe(4);
    expect(k.version).toBe(KOPI_FORMAT_VERSION);
    expect(Object.keys(k.data).sort()).toEqual([
      'aux', 'bioBy', 'canonicalIdById', 'db', 'feedPins', 'focusId', 'genCoordsByPerson', 'geo',
      'haendelserBy', 'livsdatoBy', 'mergedFrom', 'parentsUnknownByPerson', 'relAId', 'relBId',
      'rootId', 'storieBy', 'udgaveLag',
    ]);
    expect(Object.keys(k.data.aux).sort()).toEqual([
      'estateById', 'estateList', 'estatesBy', 'godsListe', 'kildeListe', 'mediaBy', 'mediaById',
      'mediaByObjekt', 'medieKoeTaellere', 'medieListe', 'officesBy', 'orgListe', 'ownersByEstate',
      'slaegtIdBySlug', 'slaegter', 'sourcesBy', 'vaaben', 'vaabenKoblinger', 'vaabenLinjer', 'vaabenListe',
    ]);
  });

  it('slægterne og linjernes slægt overlever kopien, så hver slægt stadig har sine egne sider', () => {
    const linjer = [
      { id: 11, source_id: 5, kode: 'I', navn: 'Den gamle linje', slaegt_id: 1, slaegtsnavn: 'Reventlow' },
      { id: 21, source_id: 6, kode: 'II', navn: 'Skovlinjen', slaegt_id: 2, slaegtsnavn: 'Ask' },
    ] as unknown as RawLineageContext[];
    const ext = [{ person_id: 'p1', source_id: 5, linje: 'I', nr: 1 }, { person_id: 'p2', source_id: 6, linje: 'II', nr: 1 }] as unknown as RawExtId[];
    const r = res();
    r.udgaveLag = { ...r.udgaveLag, lineage: buildLineage(ext, linjer), slaegtsnavne: slaegtsnavnePrSlaegt(linjer), navneformer: { 2: ['Asch'] }, presensSlaegter: ['1'] };
    r.aux = { ...r.aux, slaegter: [{ id: 1, slug: 'reventlow', navn: 'Reventlow', status: 'active' }, { id: 2, slug: 'ask', navn: 'Ask', status: 'historical' }] };
    const { data } = JSON.parse(JSON.stringify(byggKopi(r, bios, null, NU))) as LokalKopi;
    const { model, slaegter } = slaegtslag({ persons: [], byId: {}, ...data.udgaveLag } as never, data.aux, 'medlem');
    expect(model.navneformer).toEqual({ 2: ['Asch'] });
    expect(slaegter.map((s) => s.slug)).toEqual(['ask', 'reventlow']);
    expect(linjerMedSlaegt(model.lineage!.list, slaegter).map((l) => l.navn)).toEqual(['Ask · Skovlinjen', 'Reventlow · Den gamle linje']);
    expect(harPraesens(model, slaegter[0])).toBe(false);
  });

  it('medlemmer uden linje er med for dem, der er i kopien; en kopi fra før feltet kan stadig læses', () => {
    const r = res();
    r.udgaveLag = { ...r.udgaveLag, lineage: { ...r.udgaveLag.lineage, udenLinje: { p1: ['2'], p3: ['2'] } } }; // p3 er ikke i kopien
    expect(byggKopi(r, bios, null, NU)!.data.udgaveLag.lineage.udenLinje).toEqual({ p1: ['2'] });
    const gammel = JSON.parse(JSON.stringify(byggKopi(res(), bios, null, NU))) as LokalKopi;
    expect('udenLinje' in gammel.data.udgaveLag.lineage).toBe(false);
    expect(gyldigKopi(gammel, NU)).toBeTruthy();
  });

  it('bygger en gyldig kopi uden closures og fail-closed-felter', () => {
    const k = byggKopi(res(), bios, null, NU)!;
    expect(k).not.toBeNull();
    expect(k.version).toBe(KOPI_FORMAT_VERSION);
    expect(k.skrevet).toBe(NU);
    expect(k.antalPersoner).toBe(2);
    expect(k.fuldstaendig).toBe(true);
    const s = JSON.stringify(k);
    expect(s).not.toContain('raaPersonFlag');
    expect(s).not.toContain('degraderet');
    expect(s).not.toContain('shouldNotBeCopied');
    expect(k.data.geo).toBeNull();
  });

  it('nægter uden sessionsloes', () => {
    expect(byggKopi(res({ sessionsloes: false }), bios, null, NU)).toBeNull();
  });

  it.each([
    ['levende', { id: 'p2', levende: true, privat: false }],
    ['null-levende', { id: 'p2', levende: null, privat: false }],
    ['privat', { id: 'p2', levende: false, privat: true }],
  ])('nægter ved %s', (_n, flag) => {
    const r = res({ raaPersonFlag: [{ id: 'p1', levende: false, privat: false }, flag] });
    expect(byggKopi(r, bios, null, NU)).toBeNull();
  });

  it('null privat er ikke privat (som RLS person_offentlig)', () => {
    const r = res({ raaPersonFlag: [{ id: 'p1', levende: false, privat: false }, { id: 'p2', levende: false, privat: null }] });
    expect(byggKopi(r, bios, null, NU)).not.toBeNull();
  });

  it('nægter når en kopi-person mangler rå flag', () => {
    const r = res({ raaPersonFlag: [{ id: 'p1', levende: false, privat: false }] });
    expect(byggKopi(r, bios, null, NU)).toBeNull();
  });

  it('nægter når raaPersonFlag ikke er en liste', () => {
    expect(byggKopi(res({ raaPersonFlag: undefined as never }), bios, null, NU)).toBeNull();
  });

  it('en ikke-null geo havner filtreret i data.geo', () => {
    const pt = (personId: string | null, unionId: string | null) => ({ placeId: 'pl', navn: 'Sted', lat: 1, lon: 2, kind: 'fødsel', personId, estateId: null, unionId });
    const geo = {
      points: [pt('p1', null), pt('x9', null), pt(null, 'f1'), pt(null, 'f9')],
      byPerson: { p1: [pt('p1', null)], x9: [pt('x9', null)] },
      byEstate: {},
    } as never;
    const k = byggKopi(res(), bios, geo, NU)!;
    expect(k.data.geo!.points.map((p) => p.personId ?? p.unionId)).toEqual(['p1', 'f1']);
    expect(Object.keys(k.data.geo!.byPerson)).toEqual(['p1']);
  });

  it('pins til ukendte præfikser eller personer uden for kopien udelades', () => {
    const r = res({
      feedPins: [
        { kortNoegle: 'portrait:p1', handling: 'pin' },
        { kortNoegle: 'portrait:p9', handling: 'pin' },
        { kortNoegle: 'ukendt:p1', handling: 'pin' },
        { kortNoegle: 'slaegt:p1:p9', handling: 'skjul' },
        { kortNoegle: 'slaegt:p1:p2', handling: 'pin' },
        { kortNoegle: 'samle:personer', handling: 'skjul' },
        { kortNoegle: 'arkiv:h1', handling: 'pin' },
        { kortNoegle: 'arkiv:h9', handling: 'pin' },
        { kortNoegle: 'story:s1', handling: 'pin' },
        { kortNoegle: 'story:s9', handling: 'pin' },
        { kortNoegle: 'gods:g1', handling: 'pin' },
        { kortNoegle: 'gods:g9', handling: 'pin' },
        { kortNoegle: 'vaaben:v1', handling: 'pin' },
        { kortNoegle: 'vaaben:v9', handling: 'pin' },
        { kortNoegle: 'forbundet:f1', handling: 'pin' },
        { kortNoegle: 'forbundet:f9', handling: 'pin' },
      ],
    });
    const k = byggKopi(r, bios, null, NU)!;
    expect(k.data.feedPins.map((p) => p.kortNoegle)).toEqual([
      'portrait:p1', 'slaegt:p1:p2', 'samle:personer', 'arkiv:h1', 'story:s1', 'gods:g1', 'vaaben:v1', 'forbundet:f1',
    ]);
  });

  it('serialiseret kopi rummer hverken id eller navn (også p2_name) på en udelukket person', () => {
    const X = 'x9';
    const N = 'Xenia Udeladt';
    const pt = (personId: string | null, unionId: string | null) => ({ placeId: 'pl', navn: 'Sted', lat: 1, lon: 2, kind: 'fødsel', personId, estateId: null, unionId });
    const r = res({
      db: {
        persons: [person('p1', 'Alfa Testsen')],
        unions: [
          { id: 'f1', p1: 'p1', p2: X, p2_name: N, year: 1720 },
          { id: 'f2', p1: X, p2: null, p2_name: N, year: 1721 },
          { id: 'f3', p1: X, p2: 'p1', p2_name: 'Ypsilon Udeladt', year: 1722 },
        ],
        parentChild: [{ child: X, parent: 'p1', union: 'f1' }],
      },
      canonicalIdById: { p1: 'p1', [X]: X },
      mergedFrom: { [X]: [{ personId: X, linje: null, nr: null, nr_label: null }] },
      genCoordsByPerson: { [X]: [] },
      parentsUnknownByPerson: { [X]: { grad: 'g' } },
      haendelserBy: { p1: [{ id: 'h1' }], [X]: [{ id: 'h2' }] },
      storieBy: { [X]: [{ id: 's2' }] },
      livsdatoBy: { [X]: {} },
      feedPins: [{ kortNoegle: `portrait:${X}`, handling: 'pin' }],
      raaPersonFlag: [{ id: 'p1', levende: false, privat: false }],
      aux: {
        ...res().aux,
        sourcesBy: { [X]: [{ ref: 'r', work: 'w', personId: X }] },
        estatesBy: { [X]: [] },
        officesBy: { [X]: [] },
        mediaBy: { [X]: [] },
        ownersByEstate: { g1: [{ personId: X, period: '', periodeRaw: '', _y: 0 }, { personId: 'p1', period: '', periodeRaw: '', _y: 0 }] },
        estateList: [{ id: 'g1', navn: 'G', slags: 's', ownerCount: 2, ejerIds: [X, 'p1'] }],
        godsListe: [{ id: 'g1', navn: 'G', slags: 's', ownerCount: 2 }],
      },
      udgaveLag: {
        lineage: {
          byPerson: { [X]: ['L'] },
          list: [{ linje: 'L', count: 1, headId: X, navn: N }],
          navn: { L: N },
        },
        sourcesBy: { [X]: [{ ref: 'r', work: 'w' }] },
        linjeRaekkerBy: { [X]: [] },
        udgaver: [],
        udgaveForPersonRaekke: { [X]: 's1' },
        bogNrBy: { [X]: [] },
        foedenavne: { [X]: N },
        postMarkeringer: [{ fra: X, til: 'p1', rolle: 'henviser_til' }],
        koordinatForPersonRaekke: { [X]: { sourceId: 's1', nr: null, side: null, provenance: null } },
      },
    } as unknown as Partial<LoadResult>);
    const geo = { points: [pt(X, null), pt(null, 'f2')], byPerson: { [X]: [pt(X, null)] }, byEstate: {} } as never;
    const k = byggKopi(r, { bioBy: { p1: 'b', [X]: `${N} bio` }, komplet: true }, geo, NU)!;
    expect(k).not.toBeNull();
    const s = JSON.stringify(k);
    expect(s).not.toContain(X);
    expect(s).not.toContain('Xenia');
    expect(s).not.toContain('Ypsilon');
    // Swap-grenen: f3 beholdes med den bevarede person som p1.
    expect(k.data.db.unions.find((u) => u.id === 'f3')).toMatchObject({ p1: 'p1', p2: null, p2_name: null });
    expect(k.data.aux.estateList[0]).toMatchObject({ ejerIds: ['p1'], ownerCount: 1 });
    expect(k.data.aux.godsListe[0].ownerCount).toBe(1);
  });

  it('delvise bios → fuldstaendig false', () => {
    expect(byggKopi(res(), { bioBy: {}, komplet: false }, null, NU)!.fuldstaendig).toBe(false);
  });

  // #444 §3: ellers erstattede en indlæsning uden linjer, embeder eller våben en god kopi på telefonen.
  it('ufuldstændig indlæsning → fuldstaendig false, og en god kopi beholdes', () => {
    const god = byggKopi(res(), bios, null, NU)!;
    const mangelfuld = byggKopi(res({ ufuldstaendig: true }), bios, null, NU)!;
    expect(god.fuldstaendig).toBe(true);
    expect(mangelfuld.fuldstaendig).toBe(false);
    expect(maaErstatte(god, mangelfuld)).toBe(false);
    expect(maaErstatte(null, mangelfuld)).toBe(true); // hellere en mangelfuld kopi end ingen
  });

  it('degraderet hændelser → fuldstaendig false', () => {
    const r = res({ degraderet: { haendelser: true, historier: false, livsdatoer: false, pins: false } });
    expect(byggKopi(r, bios, null, NU)!.fuldstaendig).toBe(false);
  });
});

describe('maaErstatte', () => {
  const k = (fuldstaendig: boolean) => ({ fuldstaendig }) as LokalKopi;
  it('matrix', () => {
    expect(maaErstatte(null, k(false))).toBe(true);
    expect(maaErstatte(null, k(true))).toBe(true);
    expect(maaErstatte(k(false), k(false))).toBe(true);
    expect(maaErstatte(k(false), k(true))).toBe(true);
    expect(maaErstatte(k(true), k(true))).toBe(true);
    expect(maaErstatte(k(true), k(false))).toBe(false);
  });
});

describe('gyldigKopi', () => {
  const ok = () => byggKopi(res(), bios, null, NU)!;
  it('accepterer en rundtur', () => {
    expect(gyldigKopi(JSON.parse(JSON.stringify(ok())), NU + 1000)).not.toBeNull();
  });
  it('null ved forkert version', () => {
    expect(gyldigKopi({ ...ok(), version: 999 }, NU)).toBeNull();
  });
  it('null ved for gammel', () => {
    expect(gyldigKopi(ok(), NU + KOPI_MAKS_ALDER_MS + 1)).toBeNull();
  });
  it('null ved manglende data.db.persons', () => {
    const kk = ok() as unknown as { data: { db: object } };
    kk.data.db = {};
    expect(gyldigKopi(kk, NU)).toBeNull();
  });
  it.each([
    ['skrevet ikke endeligt', { skrevet: Number.NaN }],
    ['skrevet i fremtiden', { skrevet: NU + 1 }],
    ['skrevet ikke tal', { skrevet: '1' }],
    ['fuldstaendig ikke boolean', { fuldstaendig: 'ja' }],
    ['antalPersoner ikke tal', { antalPersoner: '2' }],
    ['data.db.unions ikke liste', { data: { ...ok().data, db: { ...ok().data.db, unions: {} } } }],
    ['data.db.parentChild ikke liste', { data: { ...ok().data, db: { ...ok().data.db, parentChild: null } } }],
    ['data.feedPins ikke liste', { data: { ...ok().data, feedPins: {} } }],
    ['data.aux ikke objekt', { data: { ...ok().data, aux: 'x' } }],
    ...['canonicalIdById', 'mergedFrom', 'parentsUnknownByPerson', 'haendelserBy', 'storieBy', 'livsdatoBy', 'bioBy', 'genCoordsByPerson', 'udgaveLag']
      .flatMap((f) => [
        [`data.${f} mangler`, { data: { ...ok().data, [f]: undefined } }],
        [`data.${f} ikke objekt`, { data: { ...ok().data, [f]: [] } }],
      ] as [string, object][]),
    ['data.geo mangler', { data: { ...ok().data, geo: undefined } }],
    ['data.geo ikke objekt', { data: { ...ok().data, geo: 'x' } }],
  ] as [string, object][])('null ved %s', (_n, over) => {
    expect(gyldigKopi({ ...ok(), ...over }, NU)).toBeNull();
  });
  it.each([[null], ['x'], [42], [undefined]])('null ved ikke-objekt %p', (v) => {
    expect(gyldigKopi(v, NU)).toBeNull();
  });
});
