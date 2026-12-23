const mockRpc = jest.fn();
jest.mock('../../lib/supabase', () => ({ supabase: { rpc: (...args: unknown[]) => mockRpc(...args) } }));

import { buildTidslinje, fetchNarrativeEditorState, joinEvidence, mapHaendelser, mapKonfliktRow, mapNarrativeRecordRows, mapNarrativer, mapRelationRow, mapStories, mapUdrensPreview, selectMobileNarrativeRecord, storyPrefillFraPost } from '../redaktionRead';
import { mapRedPerson, mapSammeSomLinks } from '../redaktionRead';
import { getAll } from '@daa/core';

// getAll flyttet til @daa/core (single source, se packages/core/src/getAll.ts) — mockes her via
// jest.mock (ikke jest.spyOn) fordi re-exports/wildcard-exports kompileres til non-configurable
// getters, som jest.spyOn ikke kan redefinere.
jest.mock('@daa/core', () => ({
  ...jest.requireActual('@daa/core'),
  getAll: jest.fn(),
}));

describe('mapSammeSomLinks — klassificér retning', () => {
  it('personen som subjekt = alias, som objekt = kanonisk', () => {
    const rows = [
      { id: 972, subjekt_id: 255, objekt_id: 392 }, // 255 er alias for 392
      { id: 5, subjekt_id: 40, objekt_id: 255 }, // 40 er alias for 255 → 255 er kanonisk her
    ];
    expect(mapSammeSomLinks('255', rows)).toEqual([
      { relationId: '972', retning: 'alias', modpartId: '392' },
      { relationId: '5', retning: 'kanonisk', modpartId: '40' },
    ]);
  });
});
import { fetchRedaktionPersoner } from '../redaktionRead';

jest.mock('../../lib/supabase', () => ({ supabase: {
  from: () => ({ select: () => ({}) }),
  rpc: (...args: unknown[]) => mockRpc(...args),
} }));

const FACTS = [
  { id: 10, subjekt_type: 'person', subjekt_id: 1, faktatype: 'navn' },
  { id: 11, subjekt_type: 'person', subjekt_id: 1, faktatype: 'fødsel' },
];
const ASSERTS = [
  { id: 100, target_type: 'fact', target_id: 10, vaerdi_tekst: 'Conrad', date_min: null, date_max: null, date_qualifier: null, date_raw: null },
  { id: 101, target_type: 'fact', target_id: 10, vaerdi_tekst: 'Konrad', date_min: null, date_max: null, date_qualifier: null, date_raw: null },
  { id: 102, target_type: 'fact', target_id: 11, vaerdi_tekst: null, date_min: '1644-01-01', date_max: '1644-12-31', date_qualifier: 'about', date_raw: 'ca. 1644' },
];
const CONCS = [{ target_type: 'fact', target_id: 10, valgt_assertion_id: 100 }];
const CITS = [
  { assertion_id: 100, source_id: 5, side: 's. 12', citat_tekst: 'Conrad', citat_dato: null, source: { titel: 'DAA 2018' } },
];

test('mapKonfliktRow oversætter faktatype → UI-felt + bærer fact_id', () => {
  expect(mapKonfliktRow({ person_id: 7, faktatype: 'navn', antal_vaerdier: 2, fact_id: 42 }))
    .toEqual({ personId: '7', felt: 'navn', antalVaerdier: 2, factId: 42 });
});

// Review 37 R37B-5 (spejl af web): en tilbagetrukken eller forældet konklusion udpeger ikke længere sin påstand.
test.each([['tilbagetrukket', null, false], ['forældet', null, false], ['afklaret', 1, true], [undefined, 1, true]] as const)(
  'joinEvidence: konklusion med status %s', (status, forventetId, erKonklusion) => {
    const ev = joinEvidence({
      facts: [{ id: 7, faktatype: 'titel' }],
      assertions: [{ id: 1, target_id: 7, vaerdi_tekst: 'Greve', date_min: null, date_max: null, date_qualifier: null, date_raw: null }],
      conclusions: [{ target_id: 7, valgt_assertion_id: 1, status }],
      citations: [], koen: null,
    });
    const felt = Object.values(ev.felter).flat()[0];
    expect(felt.konklusionAssertionId).toBe(forventetId);
    expect(felt.oplysninger[0].erKonklusion).toBe(erKonklusion);
  });

test('joinEvidence samler felter (liste pr. felt), markerer konklusion + uenig pr. fact', () => {
  const ev = joinEvidence({ facts: FACTS, assertions: ASSERTS, conclusions: CONCS, citations: CITS, koen: 'M' });
  expect(ev.koen).toBe('M');
  // navn-felt = liste m. ét fact; det fact har to oplysninger m. forskellig værdi → uenig.
  expect(ev.felter.navn).toHaveLength(1);
  expect(ev.felter.navn[0].uenig).toBe(true); // Conrad ≠ Konrad (samme fact)
  expect(ev.felter.navn[0].konklusionAssertionId).toBe(100);
  expect(ev.felter.navn[0].oplysninger.find((o) => o.assertionId === 100)?.erKonklusion).toBe(true);
  expect(ev.felter.navn[0].oplysninger.find((o) => o.assertionId === 100)?.kilder[0].sourceTitel).toBe('DAA 2018');
  expect(ev.felter.foedt[0].uenig).toBe(false); // kun én oplysning
  expect(ev.felter.foedt[0].oplysninger[0].dato?.raw).toBe('ca. 1644');
});

test('joinEvidence: tom-værdi-assertion giver IKKE falsk uenig (cycle 03 H1)', () => {
  // Ét fact med én rigtig værdi + én tom oplysning (null vaerdi_tekst + null date_raw).
  const facts = [{ id: 30, subjekt_type: 'person', subjekt_id: 3, faktatype: 'titel' }];
  const asserts = [
    { id: 300, target_type: 'fact', target_id: 30, vaerdi_tekst: 'kammerherre', date_min: null, date_max: null, date_qualifier: null, date_raw: null },
    { id: 301, target_type: 'fact', target_id: 30, vaerdi_tekst: null, date_min: null, date_max: null, date_qualifier: null, date_raw: null },
  ];
  const ev = joinEvidence({ facts, assertions: asserts, conclusions: [], citations: [], koen: null });
  expect(ev.felter.titel[0].uenig).toBe(false); // tom værdi tæller ikke som konkurrerende
  // To FORSKELLIGE non-tomme værdier på samme fact = ægte uenig.
  const asserts2 = [
    { id: 302, target_type: 'fact', target_id: 30, vaerdi_tekst: 'kammerherre', date_min: null, date_max: null, date_qualifier: null, date_raw: null },
    { id: 303, target_type: 'fact', target_id: 30, vaerdi_tekst: 'greve', date_min: null, date_max: null, date_qualifier: null, date_raw: null },
  ];
  const ev2 = joinEvidence({ facts, assertions: asserts2, conclusions: [], citations: [], koen: null });
  expect(ev2.felter.titel[0].uenig).toBe(true);
});

test('joinEvidence: flere facts af samme type = liste, hver uenig=false (fact-kardinalitet)', () => {
  // To separate titel-facts (fx "kammerherre" + "greve") — legitime distinkte facts, IKKE konflikt.
  const facts = [
    { id: 20, subjekt_type: 'person', subjekt_id: 2, faktatype: 'titel' },
    { id: 21, subjekt_type: 'person', subjekt_id: 2, faktatype: 'titel' },
  ];
  const asserts = [
    { id: 200, target_type: 'fact', target_id: 20, vaerdi_tekst: 'kammerherre', date_min: null, date_max: null, date_qualifier: null, date_raw: null },
    { id: 201, target_type: 'fact', target_id: 21, vaerdi_tekst: 'greve', date_min: null, date_max: null, date_qualifier: null, date_raw: null },
  ];
  const ev = joinEvidence({ facts, assertions: asserts, conclusions: [], citations: [], koen: null });
  expect(ev.felter.titel).toHaveLength(2); // begge titler vises
  expect(ev.felter.titel.map((f) => f.oplysninger[0].vaerdi)).toEqual(['kammerherre', 'greve']);
  expect(ev.felter.titel.every((f) => f.uenig === false)).toBe(true); // ingen falsk konflikt
});

test('mapRedPerson: born fra visning_foedt, IKKE dødsår (cycle 2A M1)', () => {
  // Kun dødsår — born skal være null, ikke 1708.
  expect(mapRedPerson({ id: 5, visning_navn: 'Conrad', visning_efternavn: null, visning_foedt: null, visning_doed: '1708', levende: false, privat: false }).born)
    .toBeNull();
  expect(mapRedPerson({ id: 6, visning_navn: 'Anne', visning_efternavn: null, visning_foedt: '1680', visning_doed: '1740', levende: false, privat: false }).born)
    .toBe(1680);
});

test('mapRedPerson: navn-fallback + bools', () => {
  const r = mapRedPerson({ id: 7, visning_navn: null, visning_efternavn: null, visning_foedt: null, visning_doed: null, levende: true, privat: null });
  expect(r).toEqual({ id: '7', navn: '(uden navn)', aar: '', born: null, levende: true, privat: false, efternavnAfledt: false });
});

test('mapRedPerson: efternavnAfledt afspejler visning_efternavn (udledt-slægtsnavn)', () => {
  const r = mapRedPerson({ id: 8, visning_navn: 'Conrad', visning_efternavn: 'Reventlow', visning_foedt: null, visning_doed: null, levende: false, privat: false });
  expect(r.navn).toBe('Conrad');       // rå visning_navn, IKKE overskrevet
  expect(r.efternavnAfledt).toBe(true);
});

test('mapNarrativer: rækker med source-join, ordnet efter source_id så id', () => {
  const rows = [
    { id: 7, source_id: 2, side: null, tekst: 'B', privat: false, source: { titel: 'DAA 1982', udgave: 'DAA 1982-84' } },
    { id: 3, source_id: 1, side: '10', tekst: 'A', privat: true, source: { titel: 'DAA 2018', udgave: 'DAA 2018-20' } },
  ];
  const out = mapNarrativer(rows as never);
  expect(out.map((n) => n.id)).toEqual([3, 7]);
  expect(out[0]).toMatchObject({ sourceId: 1, udgave: 'DAA 2018-20', side: '10', privat: true, tekst: 'A' });
  expect(out[1]).toMatchObject({ sourceId: 2, udgave: 'DAA 1982-84', side: null, privat: false });
});

test('mapNarrativer: håndterer manglende source-join (null)', () => {
  const out = mapNarrativer([{ id: 1, source_id: null, side: null, tekst: 'x', privat: null, source: null }] as never);
  expect(out[0]).toMatchObject({ sourceId: null, sourceTitel: null, udgave: null, privat: false });
});

describe('person-narrative-record-kontrakt til mobil', () => {
  const aktiv = {
    person_id: 7, source_id: 2, source_year: 1939, source_label: 'DAA 1939',
    provenance_kind: 'source_record', record_key: 'R-17', source_record_ref: 'public-ref',
    legacy_publication_ref: null, record_order: 17, record_label: 'Post 17', citation_label: 's. 17',
    narrative_id: 8, narrative_text: 'Autoritativ tekst', narrative_private: false, narrative_side: '17',
    publication_status: 'draft', text_editable: true, allowed_actions: ['save_draft'],
    withdrawn_history: [], latest_event_version: 3, published_text_sha256: null,
    eligibility_status: 'editable', blocking_reason: null, state_sha256: 'state-hash',
  };

  it('vælger kun præcis én aktiv, eksplicit redigerbar record', () => {
    const selected = selectMobileNarrativeRecord(mapNarrativeRecordRows([aktiv] as never));
    expect(selected).toMatchObject({ kind: 'editable', recordKey: 'R-17', stateSha256: 'state-hash' });
  });

  it.each([
    ['ingen record', []],
    ['flere records', [aktiv, { ...aktiv, record_key: 'R-18', source_record_ref: 'public-ref-2' }]],
    ['stale record', [{ ...aktiv, publication_status: 'stale_published', text_editable: false, allowed_actions: ['revalidate'] }]],
    ['legacy-only', [{ ...aktiv, provenance_kind: 'grandfathered_legacy', record_key: null, source_record_ref: null, legacy_publication_ref: 'legacy-ref', text_editable: false, allowed_actions: [] }]],
    ['withdrawn history', [{ ...aktiv, publication_status: 'withdrawn', text_editable: false, allowed_actions: ['create_draft'] }]],
    ['blocked record', [{ ...aktiv, publication_status: 'blocked', text_editable: false, allowed_actions: [], blocking_reason: 'NARRATIVE_RECORD_IDENTITY_REQUIRED' }]],
  ])('gør %s read-only uden at vælge en første record', (_name, rows) => {
    expect(selectMobileNarrativeRecord(mapNarrativeRecordRows(rows as never))).toMatchObject({ kind: 'readonly' });
  });

  it('bevarer hver tekst og label i en flertydig read-only recordliste', () => {
    const state = selectMobileNarrativeRecord(mapNarrativeRecordRows([
      aktiv, { ...aktiv, record_key: 'R-18', source_record_ref: 'public-ref-2', record_label: 'Post 18', narrative_text: 'Anden tekst' },
    ] as never));
    expect(state).toMatchObject({ kind: 'readonly', records: [
      { label: 'Post 17', tekst: 'Autoritativ tekst' }, { label: 'Post 18', tekst: 'Anden tekst' },
    ] });
  });

  it('falder ved v2-læsefejl synligt tilbage til read-only uden at læse den gamle narrativvej', async () => {
    mockRpc.mockReset()
      .mockResolvedValueOnce({ data: 2, error: null })
      .mockResolvedValueOnce({ data: null, error: { message: 'offline' } });

    await expect(fetchNarrativeEditorState('person', 7)).resolves.toMatchObject({ kind: 'readonly' });
    expect(mockRpc.mock.calls.map(([name]) => name)).toEqual([
      'narrative_record_contract_version', 'red_person_narrative_records',
    ]);
  });

  it.each([0, -1, 3])('behandler kontraktversion %s som read-only i stedet for legacy', async (version) => {
    mockRpc.mockReset().mockResolvedValueOnce({ data: version, error: null });

    await expect(fetchNarrativeEditorState('person', 7)).resolves.toMatchObject({ kind: 'readonly' });
    expect(mockRpc.mock.calls.map(([name]) => name)).toEqual(['narrative_record_contract_version']);
  });
});

test('mapHaendelser medtager skjulte og mapper null/source-felter', () => {
  const out = mapHaendelser([{ id: 9, klausul: 'I 1580 rejste han.', kategori: null,
    date_min: '1580-01-01', date_max: '1580-12-31', date_qualifier: 'about', date_raw: 'ca. 1580',
    feed_status: 'skjult', narrative_id: 4, span_start: null, span_laengde: null,
    fact_id: null, relation_id: 8, narrative: { side: '12', source: { id: 5, titel: null, udgave: 'DAA 1939' } } }] as never);
  expect(out[0]).toMatchObject({ id: 9, feedStatus: 'skjult', narrativeId: 4,
    sourceId: 5, sourceTitel: 'DAA 1939', side: '12', factId: null, relationId: 8,
    dato: { min: '1580-01-01', raw: 'ca. 1580' } });
});

describe('stories i redaktionen (fase 3)', () => {
  it('mapStories medtager alle statusser, NULL-felter og sorterer kilder på link-id', () => {
    const rows = [
      { id: 9, titel: 'Klar', tekst: 'Tekst', date_min: '1671-01-01', date_max: '1671-12-31',
        date_qualifier: 'about', date_raw: 'ca. 1671', status: 'klar', publiceret_dato: null,
        privat: false, haendelse_id: 12, fact_id: null, relation_id: null, historical_event_id: null,
        story_kilde: [
          { id: 7, source_id: 5, side: null, source: { titel: null, udgave: 'DAA 1939' } },
          { id: 3, source_id: 2, side: '112', source: { titel: 'DAA', udgave: null } },
        ] },
      { id: 10, titel: null, tekst: 'Arkiveret', date_min: null, date_max: null,
        date_qualifier: null, date_raw: null, status: 'arkiveret', publiceret_dato: null,
        privat: null, haendelse_id: null, fact_id: null, relation_id: null,
        historical_event_id: null, story_kilde: null },
    ];
    const out = mapStories(rows as never);
    expect(out.map((s) => s.status)).toEqual(['klar', 'arkiveret']);
    expect(out[0]).toMatchObject({ id: 9, haendelseId: 12,
      dato: { min: '1671-01-01', raw: 'ca. 1671' },
      kilder: [{ sourceId: 2, side: '112', sourceTitel: 'DAA' },
        { sourceId: 5, side: null, sourceTitel: 'DAA 1939' }] });
    expect(out[1]).toMatchObject({ titel: null, privat: false, haendelseId: null, kilder: [] });
  });

  it('storyPrefillFraPost kopierer klausul, dato, hændelsesanker og kilde med side', () => {
    expect(storyPrefillFraPost({ art: 'haendelse', id: 'h:12', haendelseId: 12,
      klausul: 'Han drog til Norge.', kategori: 'rejse',
      dato: { min: '1671-01-01', max: '1671-12-31', qualifier: 'about', raw: 'ca. 1671' },
      sourceId: 2, side: '112' })).toEqual({
        tekst: 'Han drog til Norge.', haendelseId: 12,
        dateMin: '1671-01-01', dateMax: '1671-12-31',
        dateQualifier: 'about', dateRaw: 'ca. 1671', kilder: [{ sourceId: 2, side: '112' }],
      });
  });

  it('storyPrefillFraPost uden sourceId giver tom kildeliste', () => {
    expect(storyPrefillFraPost({ art: 'rygrad', id: 'f:3', factId: 3,
      klausul: 'Født 1671', kategori: 'fødsel',
      dato: { min: null, max: null, qualifier: null, raw: '1671' } }).kilder).toEqual([]);
  });
});

test('buildTidslinje fletter fact-kobling, sorterer NULL sidst og undgår dublet', () => {
  const hs = mapHaendelser([
    { id: 1, klausul: 'Tidlig', kategori: 'rejse', date_min: '1500-01-01', date_max: '1500-12-31', date_qualifier: null, date_raw: '1500', feed_status: 'kandidat', narrative_id: 1, span_start: 0, span_laengde: 6, fact_id: null, relation_id: null, narrative: null },
    { id: 2, klausul: 'Født her', kategori: 'familie', date_min: '1600-01-01', date_max: '1600-12-31', date_qualifier: null, date_raw: '1600', feed_status: 'interessant', narrative_id: 1, span_start: 8, span_laengde: 8, fact_id: 7, relation_id: null, narrative: null },
    { id: 3, klausul: 'Udateret', kategori: null, date_min: null, date_max: null, date_qualifier: null, date_raw: null, feed_status: 'kandidat', narrative_id: 1, span_start: null, span_laengde: null, fact_id: null, relation_id: null, narrative: null },
  ] as never);
  const evidence = { koen: null, felter: { foedt: [{ felt: 'foedt', faktatype: 'fødsel', factId: 7,
    konklusionAssertionId: 70, uenig: false, stedId: null, stedNavn: null, oplysninger: [{ assertionId: 70, vaerdi: '1600', erKonklusion: true,
      dato: { min: '1600-01-01', max: '1600-12-31', qualifier: null, raw: '1600' }, kilder: [] }] }] } };
  const out = buildTidslinje(hs, evidence);
  expect(out.map((p) => p.id)).toEqual(['h:1', 'f:7', 'h:3']);
  expect(out[1]).toMatchObject({ art: 'rygrad', klausul: 'Født her', factId: 7 });
  expect(out.filter((p) => p.id === 'h:2')).toHaveLength(0);
});

const AUX = { orgListe: [{ id: '1', navn: 'Hæren', slags: '' }], godsListe: [{ id: '5', navn: 'Brahetrolleborg', slags: '', ownerCount: 1 }] } as never;

test('mapRelationRow: art + navn-opslag fra aux', () => {
  const rows = [
    { id: 100, objekt_type: 'organisation', objekt_id: 1, rolle: 'oberst', periode_raw: '1700–1710' },
    { id: 101, objekt_type: 'estate', objekt_id: 5, rolle: 'ejer', periode_raw: null },
    { id: 102, objekt_type: 'historical_event', objekt_id: 9, rolle: 'deltager', periode_raw: null },
  ];
  expect(mapRelationRow(rows as never, AUX)).toEqual([
    { relationId: 100, art: 'hverv', objektType: 'organisation', objektId: '1', navn: 'Hæren', rolle: 'oberst', periode: '1700–1710' },
    { relationId: 101, art: 'gods', objektType: 'estate', objektId: '5', navn: 'Brahetrolleborg', rolle: 'ejer', periode: '' },
    { relationId: 102, art: 'event', objektType: 'historical_event', objektId: '9', navn: 'Begivenhed #9', rolle: 'deltager', periode: '' },
  ]);
});

test('mapRelationRow: ukendt objekt-id → fallback-navn', () => {
  expect(mapRelationRow([{ id: 1, objekt_type: 'estate', objekt_id: 99, rolle: null, periode_raw: null }] as never, AUX)[0].navn)
    .toBe('#99');
});

// --- mapFamilieRows ---

import { mapFamilieRows } from '../redaktionRead';

const MODEL = { byId: {
  '1': { name: 'Far', years: '1620–1680' }, '2': { name: 'Mor', years: '1625–1690' },
  '3': { name: 'Barn A', years: '* 1650' }, '7': { name: 'Fokus' },
} } as never;

test('mapFamilieRows: union m. partnere+børn, og person som barn', () => {
  const families = [{ id: 10, type: 'vielse' }, { id: 20, type: 'vielse' }];
  const members = [
    // family 10: fokus(7) + far(1) partnere, barn A(3)
    { family_id: 10, person_id: 7, rolle: 'partner', ordinal: 1, konfidens: null },
    { family_id: 10, person_id: 1, rolle: 'partner', ordinal: 1, konfidens: 'sikker' },
    { family_id: 10, person_id: 3, rolle: 'barn', ordinal: null, konfidens: null },
    // family 20: fokus(7) er barn af far(1)+mor(2)
    { family_id: 20, person_id: 1, rolle: 'partner', ordinal: null, konfidens: null },
    { family_id: 20, person_id: 2, rolle: 'partner', ordinal: null, konfidens: null },
    { family_id: 20, person_id: 7, rolle: 'barn', ordinal: null, konfidens: 'formodet' },
  ];
  const r = mapFamilieRows('7', families as never, members as never, MODEL);
  expect(r.somPartner).toEqual([{ familyId: '10', type: 'vielse',
    partnere: [{ personId: '1', navn: 'Far', aar: '1620–1680', konfidens: 'sikker', ordinal: 1 }],
    boern: [{ personId: '3', navn: 'Barn A', aar: '* 1650', rolle: 'barn', konfidens: null, ordinal: null }] }]);
  expect(r.somBarn).toEqual([{ familyId: '20', rolle: 'barn', konfidens: 'formodet',
    foraeldre: [{ personId: '1', navn: 'Far' }, { personId: '2', navn: 'Mor' }] }]);
});

test('mapFamilieRows: boern bærer ordinal videre (søskende-rækkefølge, brugerfund 2026-07-02)', () => {
  const members = [
    { family_id: 10, person_id: 7, rolle: 'partner', ordinal: null, konfidens: null },
    { family_id: 10, person_id: 3, rolle: 'barn', ordinal: 2, konfidens: null },
    { family_id: 10, person_id: 4, rolle: 'barn', ordinal: 1, konfidens: null },
  ];
  const r = mapFamilieRows('7', [{ id: 10, type: 'vielse' }] as never, members as never, MODEL);
  expect(r.somPartner[0].boern.map((b) => [b.personId, b.ordinal])).toEqual([['3', 2], ['4', 1]]);
});

// --- nudgeOrdinal (søskende-rækkefølge, brugerfund 2026-07-02) ---
import { nudgeOrdinal } from '../redaktionRead';

test('nudgeOrdinal: op flytter til lige under naboens eksplicitte ordinal', () => {
  const boern = [{ ordinal: 1 }, { ordinal: 2 }, { ordinal: 3 }];
  expect(nudgeOrdinal(boern, 2, 'op')).toBe(1); // naboen (index 1) har ordinal=2 -> 2-1=1
});

test('nudgeOrdinal: ned flytter til lige over naboens eksplicitte ordinal', () => {
  const boern = [{ ordinal: 1 }, { ordinal: 2 }, { ordinal: 3 }];
  expect(nudgeOrdinal(boern, 0, 'ned')).toBe(3); // naboen (index 1) har ordinal=2 -> 2+1=3
});

test('nudgeOrdinal: bruger index-baseret fallback (i+1)*10 når ordinal er NULL', () => {
  const boern = [{ ordinal: null }, { ordinal: null }, { ordinal: null }];
  // Flyt index 2 op: naboen (index 1) har ingen ordinal -> effektiv (1+1)*10=20 -> 19
  expect(nudgeOrdinal(boern, 2, 'op')).toBe(19);
});

test('nudgeOrdinal: kan ikke flytte det første barn op', () => {
  const boern = [{ ordinal: 1 }, { ordinal: 2 }];
  expect(nudgeOrdinal(boern, 0, 'op')).toBeNull();
});

test('nudgeOrdinal: kan ikke flytte det sidste barn ned', () => {
  const boern = [{ ordinal: 1 }, { ordinal: 2 }];
  expect(nudgeOrdinal(boern, 1, 'ned')).toBeNull();
});

test('mapFamilieRows: ukendt person → #id-fallback', () => {
  const r = mapFamilieRows('7', [{ id: 10, type: 'vielse' }] as never,
    [{ family_id: 10, person_id: 7, rolle: 'partner', ordinal: null, konfidens: null },
     { family_id: 10, person_id: 99, rolle: 'barn', ordinal: null, konfidens: null }] as never, MODEL);
  expect(r.somPartner[0].boern[0].navn).toBe('#99');
});

test('mapFamilieRows: fokus-barn under to roller i samme familie → begge i somBarn (cycle 07 H2)', () => {
  // Person 7 er både 'barn' og 'adopteret_barn' i familie 30 (PK tillader det). Begge links skal
  // vises, så begge kan redigeres/afkobles — find-first ville have skjult det ene.
  const members = [
    { family_id: 30, person_id: 1, rolle: 'partner', ordinal: null, konfidens: null },
    { family_id: 30, person_id: 7, rolle: 'barn', ordinal: null, konfidens: 'sikker' },
    { family_id: 30, person_id: 7, rolle: 'adopteret_barn', ordinal: null, konfidens: 'formodet' },
  ];
  const r = mapFamilieRows('7', [{ id: 30, type: 'vielse' }] as never, members as never, MODEL);
  expect(r.somBarn.map((b) => b.rolle).sort()).toEqual(['adopteret_barn', 'barn']);
  expect(r.somBarn.find((b) => b.rolle === 'adopteret_barn')?.konfidens).toBe('formodet');
});

test('mapFamilieRows: fokus-person ekskluderet fra egen unions boern (data-fejl-guard)', () => {
  // Person 7 fejlagtigt både partner OG barn i familie 40 → må IKKE fremstå som sit eget barn.
  const members = [
    { family_id: 40, person_id: 7, rolle: 'partner', ordinal: null, konfidens: null },
    { family_id: 40, person_id: 2, rolle: 'partner', ordinal: null, konfidens: null },
    { family_id: 40, person_id: 7, rolle: 'barn', ordinal: null, konfidens: null },
    { family_id: 40, person_id: 3, rolle: 'barn', ordinal: null, konfidens: null },
  ];
  const r = mapFamilieRows('7', [{ id: 40, type: 'vielse' }] as never, members as never, MODEL);
  expect(r.somPartner[0].boern.map((b) => b.personId)).toEqual(['3']); // 7 ekskluderet
  expect(r.somBarn).toHaveLength(1); // 7's egen barn-rolle dukker op i somBarn (uafhængigt)
});

test('fetchRedaktionPersoner samler alle sider (ingen trunkering)', async () => {
  const page1 = Array.from({ length: 1000 }, (_, i) => ({ id: i + 1, visning_navn: `P${i}`, visning_foedt: '1700', visning_doed: null, levende: false, privat: false }));
  const page2 = [{ id: 1001, visning_navn: 'Sidste', visning_foedt: '1800', visning_doed: null, levende: false, privat: false }];
  (getAll as jest.Mock).mockResolvedValue([...page1, ...page2]);
  const res = await fetchRedaktionPersoner();
  expect(res).toHaveLength(1001);
  expect(res[1000].navn).toBe('Sidste');
  (getAll as jest.Mock).mockReset();
});

import { mapHistRow } from '../redaktionRead';

describe('mapHistRow', () => {
  it('mapper change_set-række til HistPost (ingen revertedIds → reverteret=false)', () => {
    const r = { id: 12, actor_navn: 'Johan', created_at: '2026-06-30T10:00:00Z',
                summary: 'Rettede dødsdato', reverterer_id: null } as any;
    expect(mapHistRow(r)).toMatchObject({ id: '12', hvem: 'Johan', resume: 'Rettede dødsdato', reverteret: false });
  });
  // review10 H2: reverterer_id peger FRA fortrydelsen TIL den fortrudte — så status
  // afhænger af om rækkens EGET id er i revertedIds (samlet fra hele listen), IKKE af
  // rækkens eget reverterer_id-felt (det felt betyder "dette sæt fortrød X", ikke
  // "dette sæt blev fortrudt").
  it('rækkens id er i revertedIds → reverteret=true (den ORIGINALE, fortrudte handling)', () => {
    const original = { id: 12, actor_navn: 'Johan', created_at: '2026-06-30T10:00:00Z',
                        summary: 'Original handling', reverterer_id: null } as any;
    expect(mapHistRow(original, new Set([12]))).toMatchObject({ reverteret: true });
  });
  it('rækken er selv en fortrydelse (reverterer_id sat) → reverteret afhænger IKKE af eget felt', () => {
    const reversal = { id: 13, actor_navn: 'Johan', created_at: '2026-06-30T10:00:00Z',
                        summary: 'Fortrød noget', reverterer_id: 12 } as any;
    // reversal-rækken selv er ikke i revertedIds (ingen har fortrudt DEN) → false,
    // selvom dens eget reverterer_id-felt er sat (den gamle, forkerte logik ville sige true).
    expect(mapHistRow(reversal, new Set([12]))).toMatchObject({ reverteret: false });
  });
  it('manglende actor_navn/summary → fallback', () => {
    const r = { id: 14, actor_navn: null, created_at: '2026-06-30T10:00:00Z',
                summary: null, reverterer_id: null } as any;
    expect(mapHistRow(r)).toMatchObject({ hvem: 'ukendt', resume: '(uden beskrivelse)' });
  });
  // Review 37 R37C2-1 (spejler web): en fortrydelse har ingen events og kan ikke selv fortrydes; skærmen skjuler knappen.
  it('renset_at → renset=true; mangler kolonnen, er sættet ikke renset (#783)', () => {
    const base = { actor_navn: 'Johan', created_at: '2026-06-30T10:00:00Z', summary: 'x' };
    expect(mapHistRow({ ...base, id: 14, operation: 'red_set_fakta', reverterer_id: null, renset_at: '2026-01-01T00:00:00Z' } as any).renset).toBe(true);
    expect(mapHistRow({ ...base, id: 15, operation: 'red_set_fakta', reverterer_id: null } as any).renset).toBe(false);
  });
  it('operation=fortryd → erFortryd=true; almindelig ændring → false', () => {
    const base = { actor_navn: 'Johan', created_at: '2026-06-30T10:00:00Z', summary: 'x' };
    expect(mapHistRow({ ...base, id: 13, operation: 'fortryd', reverterer_id: 12 } as any).erFortryd).toBe(true);
    expect(mapHistRow({ ...base, id: 12, operation: 'red_set_fakta', reverterer_id: null } as any).erFortryd).toBe(false);
  });
});

import { mapDoedLinkRow } from '../redaktionRead';

describe('mapDoedLinkRow', () => {
  it('mapper text_mention-række til DoedLink', () => {
    const r = { kilde_type: 'narrative', kilde_id: 3, maal_type: 'person', maal_id: 999 } as any;
    expect(mapDoedLinkRow(r)).toEqual({ kilde: 'narrative#3', maalType: 'person', maalId: '999' });
  });
});

import { mapPersonMediaRows } from '../redaktionRead';


describe('mapPersonMediaRows (mediehåndtering fase 1)', () => {
  const rich = {
    kunstner: 'Jens Juel', datering: 'ca. 1780', rettigheder_status: 'public_domain',
    mime_type: 'image/jpeg', byte_size: 1234, bredde: 800, hoejde: 1000, original_filnavn: 'portraet.jpg',
  };
  it('mapper alle filside-felter og relationId', () => {
    const rows = [{ id: 91, slags: 'foto', titel: 'Portræt', storage_path: 'redaktor/a.jpg',
      upload_status: 'klar', maa_publiceres: true, created_at: '2026-07-20T08:00:00Z', ...rich }];
    expect(mapPersonMediaRows(rows, new Map([['91', '501']]))).toEqual([{
      id: '91', relationId: '501', slags: 'foto', titel: 'Portræt', storagePath: 'redaktor/a.jpg',
      kunstner: 'Jens Juel', datering: 'ca. 1780', rettighederStatus: 'public_domain',
      mimeType: 'image/jpeg', byteSize: 1234, bredde: 800, hoejde: 1000, originalFilnavn: 'portraet.jpg',
      uploadStatus: 'klar', maaPubliceres: true, createdAt: '2026-07-20T08:00:00Z', thumbStoragePath: null,
      primaer: false,
    }]);
  });
  it('manglende felter får fail-closed defaults', () => {
    const rows = [{ id: 92, slags: null, titel: null, kunstner: null, datering: null, storage_path: null,
      upload_status: null, maa_publiceres: null, rettigheder_status: null, mime_type: null,
      byte_size: null, bredde: null, hoejde: null, original_filnavn: null, created_at: null }];
    expect(mapPersonMediaRows(rows)).toEqual([{
      id: '92', relationId: '', slags: '', titel: null, storagePath: null, kunstner: null, datering: null,
      rettighederStatus: 'ukendt', mimeType: null, byteSize: null, bredde: null, hoejde: null,
      originalFilnavn: null, uploadStatus: 'kladde', maaPubliceres: false, createdAt: null, thumbStoragePath: null,
      primaer: false,
    }]);
  });
  it('thumb udfyldes, og fjernet bevares til genopret', () => {
    const rows = [{ id: 93, slags: 'foto', titel: 'Fjernet', storage_path: 'large.jpg',
      upload_status: 'fjernet', maa_publiceres: true, ...rich }];
    const out = mapPersonMediaRows(rows, new Map(), new Map([['93', 'thumb.jpg']]));
    expect(out[0]).toMatchObject({ id: '93', uploadStatus: 'fjernet', thumbStoragePath: 'thumb.jpg' });
  });
});

import {
  fetchMediaInterneFelter,
  flettInterneFelter,
  formatMedieAlder,
  klassificerMedie,
  mapMediaAnvendelse,
  mapMediaBibliotekRows,
} from '../redaktionRead';

describe('interne mediefelter via red_media_interne_felter (R37S8-1)', () => {
  it('beder i bidder à højst 500 unikke id\'er og sender store bigint-id\'er som strenge', async () => {
    const ids: (number | string)[] = [...Array.from({ length: 1001 }, (_, i) => i + 1), 7, '9223372036854775807'];
    const kald: (number | string)[][] = [];
    const felter = await fetchMediaInterneFelter(ids, async (bid) => {
      kald.push(bid);
      return { data: bid.map((id) => ({ id: String(id), original_filnavn: `f${id}.jpg`, sha256: null })), error: null };
    });
    expect(kald.map((b) => b.length)).toEqual([500, 500, 2]);
    expect(kald[2]).toEqual([1001, '9223372036854775807']);
    expect(felter.get('7')).toEqual({ originalFilnavn: 'f7.jpg' });
    expect(felter.get('9223372036854775807')).toEqual({ originalFilnavn: 'f9223372036854775807.jpg' });
  });

  it('kalder ikke RPC\'en uden id\'er og kaster en RPC-fejl frem', async () => {
    const rpc = jest.fn();
    expect((await fetchMediaInterneFelter([], rpc)).size).toBe(0);
    expect(rpc).not.toHaveBeenCalled();
    await expect(fetchMediaInterneFelter([1], async () => ({ data: null, error: { message: 'permission denied for function red_media_interne_felter' } })))
      .rejects.toThrow('red_media_interne_felter: permission denied for function red_media_interne_felter');
  });

  it('et medlem (»Kun redaktion«) får listen uden de interne felter i stedet for en fejl', async () => {
    const felter = await fetchMediaInterneFelter([1, 2], async () => ({ data: null, error: { message: 'Kun redaktion' } }));
    expect(felter.size).toBe(0);
    expect(flettInterneFelter([{ id: 1 }], felter)).toEqual([{ id: 1, original_filnavn: null }]);
  });

  it('fletter original_filnavn ind på id; et medie uden svar får null', () => {
    expect(flettInterneFelter([{ id: 91 }, { id: 92 }], new Map([['91', { originalFilnavn: 'a.jpg' }]])))
      .toEqual([{ id: 91, original_filnavn: 'a.jpg' }, { id: 92, original_filnavn: null }]);
  });
});

describe('mediebibliotek fase 2', () => {
  describe('klassificerMedie', () => {
    const uploadStatuses = ['klar', 'kladde', 'fejlet', 'fjernet'] as const;
    const rettighederStatuses = ['ukendt', 'licenseret'] as const;
    for (const uploadStatus of uploadStatuses) {
      for (const rettighederStatus of rettighederStatuses) {
        for (const maaPubliceres of [false, true]) {
          for (const antalAfbildet of [0, 1]) {
            for (const antalMentions of [0, 1]) {
              it(`${uploadStatus}/${rettighederStatus}/public=${maaPubliceres}/afbildet=${antalAfbildet}/mentions=${antalMentions}`, () => {
                const expected = [];
                if (uploadStatus === 'klar' && (rettighederStatus === 'ukendt' || !maaPubliceres)) expected.push('rettigheder');
                if (uploadStatus === 'klar' && antalAfbildet === 0 && antalMentions === 0) expected.push('loese');
                if (uploadStatus === 'kladde' || uploadStatus === 'fejlet') expected.push('strandede');
                if (uploadStatus === 'fjernet') expected.push('papirkurv');
                expect(klassificerMedie({ uploadStatus, rettighederStatus, maaPubliceres }, antalAfbildet, antalMentions, false))
                  .toEqual(expected);
              });
            }
          }
        }
      }
    }

    it('tillader flere køer samtidig', () => {
      expect(klassificerMedie({ uploadStatus: 'klar', rettighederStatus: 'ukendt', maaPubliceres: false }, 0, 0, false))
        .toEqual(['rettigheder', 'loese']);
    });

    it('tilføjer dubletter kun for klar og bevarer multi-kø', () => {
      expect(klassificerMedie(
        { uploadStatus: 'klar', rettighederStatus: 'ukendt', maaPubliceres: false }, 1, 0, true,
      )).toEqual(['rettigheder', 'dubletter']);
      expect(klassificerMedie(
        { uploadStatus: 'kladde', rettighederStatus: 'ukendt', maaPubliceres: false }, 0, 0, true,
      )).toEqual(['strandede']);
      expect(klassificerMedie(
        { uploadStatus: 'fjernet', rettighederStatus: 'ukendt', maaPubliceres: false }, 0, 0, true,
      )).toEqual(['papirkurv']);
    });
  });

  describe('formatMedieAlder', () => {
    const nu = new Date('2026-07-20T12:00:00.000Z');

    it.each([
      [null, 'ukendt alder'],
      ['', 'ukendt alder'],
      ['ikke-en-dato', 'ukendt alder'],
      ['2026-07-20T12:01:00.000Z', 'ukendt alder'],
      ['2026-07-20T11:00:01.000Z', 'under 1 time — muligvis i gang'],
      ['2026-07-20T11:00:00.000Z', '1 time'],
      ['2026-07-20T10:00:00.000Z', '2 timer'],
      ['2026-07-19T12:00:00.000Z', '1 dag'],
      ['2026-07-14T12:00:00.000Z', '6 dage'],
      ['2026-07-13T12:00:00.000Z', '1 uge'],
      ['2026-06-22T12:00:00.000Z', '4 uger'],
      ['2026-06-20T12:00:00.000Z', '1 måned'],
      ['2026-05-21T12:00:00.000Z', '2 måneder'],
    ])('formatterer %s deterministisk som %s', (createdAt, forventet) => {
      expect(formatMedieAlder(createdAt, nu)).toBe(forventet);
    });
  });

  it('joiner tællinger og thumb på alle media, også uden anvendelser', () => {
    const media = [
      { id: 91, slags: 'foto', titel: 'Brugt', kunstner: null, datering: null, storage_path: 'a.jpg',
        upload_status: 'klar', maa_publiceres: true, rettigheder_status: 'public_domain', mime_type: 'image/jpeg',
        byte_size: 1, bredde: 10, hoejde: 20, original_filnavn: 'a.jpg', created_at: '2026-07-20T08:00:00Z' },
      { id: 92, slags: 'foto', titel: 'Løst', kunstner: null, datering: null, storage_path: 'b.jpg',
        upload_status: 'klar', maa_publiceres: true, rettigheder_status: 'public_domain', mime_type: 'image/jpeg',
        byte_size: 2, bredde: 10, hoejde: 20, original_filnavn: 'b.jpg', created_at: null },
    ];
    const relationer = [
      { subjekt_type: 'person', subjekt_id: 7, objekt_type: 'media', objekt_id: 91, rolle: 'afbildet' },
      { subjekt_type: 'media', subjekt_id: 91, objekt_type: 'estate', objekt_id: 3, rolle: 'afbildet' },
    ];
    const mentions = [
      { kilde_type: 'narrative', kilde_id: 4, maal_type: 'media', maal_id: 91 },
      { kilde_type: 'note', kilde_id: 5, maal_type: 'media', maal_id: 91 },
    ];
    const out = mapMediaBibliotekRows(media, relationer, mentions, new Map([['91', 'thumb/a.jpg']]));
    // R37B-3: familie- og stedbilleder tæller med som afbildninger.
    const medFamilieOgSted = mapMediaBibliotekRows(media, [
      { subjekt_type: 'media', subjekt_id: 92, objekt_type: 'family', objekt_id: 5, rolle: 'afbildet' },
      { subjekt_type: 'media', subjekt_id: 92, objekt_type: 'place', objekt_id: 6, rolle: 'afbildet' },
      { subjekt_type: 'media', subjekt_id: 92, objekt_type: 'organisation', objekt_id: 7, rolle: 'afbildet' },
    ], []);
    expect(medFamilieOgSted[1]).toMatchObject({ id: '92', antalAfbildet: 2 });
    expect(medFamilieOgSted[1].koeer).not.toContain('loese');
    expect(out[0]).toMatchObject({ id: '91', antalAfbildet: 2, antalMentions: 2,
      koeer: [], createdAt: '2026-07-20T08:00:00Z', thumbStoragePath: 'thumb/a.jpg' });
    expect(out[0]).not.toHaveProperty('relationId');
    expect(out[1]).toMatchObject({ id: '92', antalAfbildet: 0, antalMentions: 0, koeer: ['loese'],
      createdAt: null, thumbStoragePath: null });
  });

  it('finder kun andre klare medier med samme komplette 3-feltsnøgle som mulige dubletter', () => {
    const basis = { slags: 'foto', titel: null, kunstner: null, datering: null, storage_path: null,
      maa_publiceres: true, rettigheder_status: 'public_domain', mime_type: 'image/jpeg',
      original_filnavn: null, created_at: null };
    const rows = [
      { ...basis, id: 1, upload_status: 'klar', byte_size: 100, bredde: 10, hoejde: 20 },
      { ...basis, id: 2, upload_status: 'klar', byte_size: 100, bredde: 10, hoejde: 20, mime_type: 'image/png' },
      { ...basis, id: 3, upload_status: 'klar', byte_size: 100, bredde: 10, hoejde: 20 },
      { ...basis, id: 4, upload_status: 'klar', byte_size: 200, bredde: 10, hoejde: 20 },
      { ...basis, id: 5, upload_status: 'klar', byte_size: 200, bredde: 10, hoejde: 20 },
      { ...basis, id: 6, upload_status: 'klar', byte_size: null, bredde: 10, hoejde: 20 },
      { ...basis, id: 12, upload_status: 'klar', byte_size: null, bredde: 10, hoejde: 20 },
      { ...basis, id: 13, upload_status: 'klar', byte_size: 500, bredde: null, hoejde: 20 },
      { ...basis, id: 14, upload_status: 'klar', byte_size: 500, bredde: null, hoejde: 20 },
      { ...basis, id: 15, upload_status: 'klar', byte_size: 600, bredde: 10, hoejde: null },
      { ...basis, id: 16, upload_status: 'klar', byte_size: 600, bredde: 10, hoejde: null },
      { ...basis, id: 7, upload_status: 'kladde', byte_size: 300, bredde: 30, hoejde: 40 },
      { ...basis, id: 8, upload_status: 'klar', byte_size: 300, bredde: 30, hoejde: 40 },
      { ...basis, id: 9, upload_status: 'fjernet', byte_size: 400, bredde: 40, hoejde: 50 },
      { ...basis, id: 10, upload_status: 'klar', byte_size: 400, bredde: 40, hoejde: 50 },
    ];
    const out = mapMediaBibliotekRows(rows, [], []);
    const dubletIds = out.filter((m) => m.koeer.includes('dubletter')).map((m) => m.id);
    expect(dubletIds).toEqual(['1', '2', '3', '4', '5']);
    expect(out.find((m) => m.id === '7')?.koeer).toContain('strandede');
  });

  it('kræver et andet media-id, ikke blot to rækker med samme id', () => {
    const row = { slags: 'foto', titel: null, kunstner: null, datering: null, storage_path: null,
      maa_publiceres: true, rettigheder_status: 'public_domain', mime_type: 'image/jpeg',
      original_filnavn: null, created_at: null, id: 11, upload_status: 'klar',
      byte_size: 500, bredde: 50, hoejde: 60 };
    expect(mapMediaBibliotekRows([row, row], [], []).every((m) => !m.koeer.includes('dubletter'))).toBe(true);
  });

  it('opløser afbildet-retninger og narrativets subjektNavn', () => {
    const out = mapMediaAnvendelse(
      '91',
      [
        { id: 501, subjekt_type: 'person', subjekt_id: 7, objekt_type: 'media', objekt_id: 91, rolle: 'afbildet', kvalifikator: { primaer: true } },
        { id: 502, subjekt_type: 'media', subjekt_id: 91, objekt_type: 'estate', objekt_id: 3, rolle: 'afbildet' },
      ],
      [{ kilde_type: 'narrative', kilde_id: 40, maal_type: 'media', maal_id: 91 }],
      [{ id: 40, subjekt_type: 'lineage', subjekt_id: 8 }],
      new Map([
        ['person:7', 'Anna Reventlow'],
        ['estate:3', 'Pederstrup'],
        ['lineage:8', 'Den grevelige linje'],
      ]),
    );
    expect(out).toEqual({
      afbildet: [
        { type: 'person', id: '7', navn: 'Anna Reventlow', relationId: '501', primaer: true },
        { type: 'estate', id: '3', navn: 'Pederstrup', relationId: '502', primaer: false },
      ],
      mentions: [{ kildeType: 'narrative', kildeId: '40', subjektNavn: 'Den grevelige linje' }],
    });
  });

  it('falder lukket tilbage ved ukendt mention-kilde eller subjekt', () => {
    const out = mapMediaAnvendelse(
      '91',
      [],
      [
        { kilde_type: 'note', kilde_id: 99, maal_type: 'media', maal_id: 91 },
        { kilde_type: 'narrative', kilde_id: 302, maal_type: 'media', maal_id: 91 },
      ],
      [{ id: 302, subjekt_type: 'lineage', subjekt_id: 8 }],
      new Map(),
    );
    expect(out.mentions).toEqual([
      { kildeType: 'note', kildeId: '99', subjektNavn: '(ukendt subjekt)' },
      { kildeType: 'narrative', kildeId: '302', subjektNavn: 'lineage #8' },
    ]);
  });
});

describe('mapUdrensPreview (mediehåndtering fase 4)', () => {
  it('mapper alle felter i den aktuelle preview-RPC-kontrakt til camelCase', () => {
    expect(mapUdrensPreview({
      upload_status: 'fjernet', kan_udrenses: false,
      blokeringer: ['1 tilknytning skal fjernes først'],
      antal_tilknytninger: 1, antal_mentions: 2, antal_fakta: 3, antal_stories: 4,
      antal_narrativer: 5, antal_noter: 6, antal_forslag: 7,
      tilknytninger: [{ relation_id: 11, retning: 'ud', modpart_type: 'person', modpart_id: 42 }],
      mentions: [{ kilde_type: 'narrative', kilde_id: 21 }],
      fakta: [31], stories: [41], narrativer: [51], noter: [61], forslag: [71],
      stier: [{ bucket: 'media', sti: 'redaktor/a.jpg', kilde: 'media' }],
    })).toEqual({
      uploadStatus: 'fjernet', kanUdrenses: false,
      blokeringer: ['1 tilknytning skal fjernes først'],
      antalTilknytninger: 1, antalMentions: 2, antalFakta: 3, antalStories: 4,
      antalNarrativer: 5, antalNoter: 6, antalForslag: 7,
      tilknytninger: [{ relationId: '11', retning: 'ud', modpartType: 'person', modpartId: '42' }],
      mentions: [{ kildeType: 'narrative', kildeId: '21' }],
      fakta: ['31'], stories: ['41'], narrativer: ['51'], noter: ['61'], forslag: ['71'],
      stier: [{ bucket: 'media', sti: 'redaktor/a.jpg', kilde: 'media' }],
    });
  });

  it('giver fail-closed scalarer og tomme lister ved tomt input', () => {
    expect(mapUdrensPreview(null)).toEqual({
      uploadStatus: '', kanUdrenses: false, blokeringer: [],
      antalTilknytninger: 0, antalMentions: 0, antalFakta: 0, antalStories: 0,
      antalNarrativer: 0, antalNoter: 0, antalForslag: 0,
      tilknytninger: [], mentions: [], fakta: [], stories: [], narrativer: [], noter: [], forslag: [], stier: [],
    });
  });
});

// #558: de fem oplysningstyper kasseres ikke længere af evidens-læsningen.
test('joinEvidence: dekoration, dødsårsag, klosterindgang, tilnavn og adling kommer med som felter', () => {
  const typer = ['dekoration', 'dødsårsag', 'klosterindgang', 'tilnavn', 'adling'];
  const facts = typer.map((faktatype, i) => ({ id: 300 + i, faktatype }));
  const assertions = facts.map((f, i) => ({ id: 3000 + i, target_id: f.id, vaerdi_tekst: 'Opdigtet ' + i,
    date_min: i === 0 ? '1801-01-01' : null, date_max: i === 0 ? '1801-12-31' : null, date_qualifier: null, date_raw: i === 0 ? '1801' : null }));
  const ev = joinEvidence({ facts, assertions, conclusions: [{ target_id: 300, valgt_assertion_id: 3000 }], citations: [], koen: null });
  expect(Object.keys(ev.felter).sort()).toEqual(['adling', 'dekoration', 'doedsaarsag', 'klosterindgang', 'tilnavn']);
  expect(ev.felter.dekoration[0].oplysninger[0]).toMatchObject({ vaerdi: 'Opdigtet 0', erKonklusion: true, dato: { raw: '1801' } });
  expect(ev.felter.doedsaarsag[0].faktatype).toBe('dødsårsag');
});

import { mapGodsEjerforhold } from '../redaktionRead';

describe('mapGodsEjerforhold (#749)', () => {
  const rel = (id: number, person: number, rolle: string, periode: string | null, extra: Record<string, unknown> = {}) =>
    ({ id, subjekt_type: 'person', subjekt_id: person, objekt_type: 'estate', objekt_id: 9, rolle, periode_raw: periode, ...extra });

  it('tager kun person→estate med ejerrolle; forpagter og lejer med', () => {
    const rels = [
      rel(1, 10, 'ejer', '1800-1810'),
      rel(2, 11, 'forpagter', '1811-1820'),
      rel(3, 12, 'lejer', '1821-'),
      rel(4, 13, 'hører_under', '1800'),
      rel(5, 14, 'medlem', '1800'),
      rel(6, 15, 'ejer', '1800', { subjekt_type: 'organisation' }),
      rel(7, 16, 'ejer', '1800', { objekt_type: 'place' }),
    ];
    const out = mapGodsEjerforhold(rels, [], [], []);
    expect(out.map((o) => o.relationId)).toEqual(['1', '2', '3']);
    expect(out[1]).toEqual({ relationId: '2', personId: '11', rolle: 'forpagter', periode: '1811-1820', udgave: null });
  });

  it('udgave via assertion → citation → source, distinkte, sorteret efter aar', () => {
    const rels = [rel(1, 10, 'ejer', '1800')];
    const asserts = [{ id: 100, target_type: 'relation', target_id: 1 }];
    const cits = [
      { assertion_id: 100, source_id: 3 }, { assertion_id: 100, source_id: 1 },
      { assertion_id: 100, source_id: 2 }, { assertion_id: 100, source_id: 4 },
    ];
    const sources = [
      { id: 1, titel: 'Opdigtet A', udgave: 'Udg. 1939', aar: 1939 },
      { id: 2, titel: 'Opdigtet B', udgave: null, aar: 1900 },
      { id: 3, titel: 'Opdigtet C', udgave: 'Udg. 1939', aar: 1939 },
      { id: 4, titel: 'Opdigtet D', udgave: 'Udg. 2020', aar: 2020 },
    ];
    expect(mapGodsEjerforhold(rels, asserts, cits, sources)[0].udgave).toBe('Opdigtet B, Udg. 1939, Udg. 2020');
  });

  it('uden assertion/citation → udgave null', () => {
    expect(mapGodsEjerforhold([rel(1, 10, 'ejer', '1800')], [], [], [])[0].udgave).toBeNull();
    expect(mapGodsEjerforhold([rel(1, 10, 'ejer', '1800')],
      [{ id: 100, target_type: 'relation', target_id: 1 }], [], [])[0].udgave).toBeNull();
  });

  it('sorterer på første årstal; uden årstal sidst; tie-break relationId', () => {
    const rels = [
      rel(5, 1, 'ejer', null), rel(4, 1, 'ejer', 'ukendt'), rel(3, 1, 'ejer', '1850-1860'),
      rel(2, 1, 'ejer', 'fra 1700'), rel(1, 1, 'ejer', '1850'),
    ];
    expect(mapGodsEjerforhold(rels, [], [], []).map((o) => o.relationId)).toEqual(['2', '1', '3', '4', '5']);
  });
});

test('joinEvidence: fører sted_id og stednavn med; faktum uden sted får null/null (#775)', () => {
  const ev = joinEvidence({
    facts: [
      { id: 7, faktatype: 'fødsel', sted_id: 41, place: { navn: 'Opdigtby Kirke' } },
      { id: 8, faktatype: 'død' },
      { id: 9, faktatype: 'begravelse', sted_id: 42, place: [{ navn: 'Fiktivgaard Kapel' }] },
    ],
    assertions: [], conclusions: [], citations: [], koen: null,
  });
  const alle = Object.values(ev.felter).flat();
  const pr = (id: number) => alle.find((f) => f.factId === id);
  expect(pr(7)).toMatchObject({ stedId: 41, stedNavn: 'Opdigtby Kirke' });
  expect(pr(8)).toMatchObject({ stedId: null, stedNavn: null });
  expect(pr(9)).toMatchObject({ stedId: 42, stedNavn: 'Fiktivgaard Kapel' });
});
