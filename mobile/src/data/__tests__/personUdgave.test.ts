// Personsidens udgavevisning (6e, batch 5) for den foldede person 446 (2018-20 V-148) = 1337 (1939 IV-3).
import { buildModel, type BioSourceVersionV2, type RawLineageContext } from '@daa/core';
import { byggPersonUdgave } from '../personUdgave';
import { byggUdgaveLag } from '../udgaveLag';
import type { Model, RawExtId, RawSource } from '../types';

const sources: RawSource[] = [
  { id: 1, slags: 'DAA-udgave', titel: 'Danmarks Adels Aarbog 1939', udgave: 'DAA 1939', aar: 1939, ekstern: null },
  { id: 2, slags: 'DAA-udgave', titel: 'Danmarks Adels Aarbog 2018-20', udgave: 'DAA 2018-20', aar: 2018, ekstern: null },
];
const lineageRows: RawLineageContext[] = [
  { id: 50, source_id: 2, kode: 'V', navn: 'Den grevelige Linje af 1673', slaegt_id: 1 },
];
const schemeRows = {
  schemes: [{ id: 10, slaegt_id: 1, source_id: 1, kind: 'stamtavle' }, { id: 20, slaegt_id: 1, source_id: 2, kind: 'stamtavle' }],
  entries: [
    { id: 101, scheme_id: 10, code: 'IV', label: 'IV. Den grevelige Linje af 1673' },
    { id: 201, scheme_id: 20, code: 'V', label: 'V. Den grevelige Linje af 1673' },
  ],
  mappings: [
    { entry_id: 101, lineage_id: 50, relation_kind: 'canonical' },
    { entry_id: 201, lineage_id: 50, relation_kind: 'canonical' },
  ],
};
const extIds: RawExtId[] = [
  { person_id: 446, source_id: 2, linje: 'V', nr: 148, provenance: 'placement', trykt_side: '512' },
  { person_id: 1337, source_id: 1, linje: 'IV', nr: 3, provenance: 'placement', trykt_side: '410' },
];
const db = {
  persons: [{ id: '446', name: 'A', born: 1900, died: null, years: '1900', title: '', bio: 'standard', privat: false }],
  unions: [], parentChild: [],
};
const model: Model = { ...buildModel(db), ...byggUdgaveLag({ extIds, sources, lineageRows, schemeRows }, { '1337': '446' }) };

const post = (sourceId: number, aar: number, tekst: string): BioSourceVersionV2 => ({
  recordRef: `r${sourceId}`, sourceLabel: `DAA ${aar}`, recordLabel: 'post', narrativeText: tekst, citationLabel: '',
  provenanceKind: 'source_record', sourceId, sourceYear: aar,
} as BioSourceVersionV2);
const basis = { bioVersions: null, valgtUdgaveId: null, fallbackBio: 'standard', fallbackKilder: [] };

test('standard: nyeste udgave — ét linjemærke og B6-noten om 1939', () => {
  const v = byggPersonUdgave(model, '446', { ...basis, bioVersions: [post(1, 1939, 'gammel'), post(2, 2018, 'ny')] });
  expect(v.vaelger.chips.map((c) => c.label)).toEqual(['DAA 2018-20', 'DAA 1939']);
  expect(v.valgtUdgave).toBe('2');
  expect(v.hovedLinjer).toEqual(['Den grevelige Linje af 1673']);
  expect(v.hovedLinjeIder).toEqual(['50']);
  expect(v.linjeNoter).toEqual(['✓ også i DAA 1939 (Den grevelige Linje af 1673)']);
  expect(v.bioText).toBe('ny');
  expect(v.tidligereUdgave).toBe(false);
});

test('skift til 1939: mærket, noten og biografien følger udgaven', () => {
  const bioVersions = [post(1, 1939, 'gammel'), post(2, 2018, 'ny')];
  const v = byggPersonUdgave(model, '446', { ...basis, bioVersions, valgtUdgaveId: '1' });
  expect(v.valgtUdgave).toBe('1');
  expect(v.hovedLinjer).toEqual(['Den grevelige Linje af 1673']);
  expect(v.hovedLinjeIder).toEqual(['50']);
  expect(v.linjeNoter).toEqual(['✓ også i DAA 2018-20 (Den grevelige Linje af 1673)']);
  expect(v.bioText).toBe('gammel');
  expect(v.tidligereUdgave).toBe(true);
});

test('før biografierne er hentet: vælgeren bygges af bogposterne, og hovedet viser stadig én linje', () => {
  const v = byggPersonUdgave(model, '446', basis);
  expect(v.vaelger.chips.map((c) => c.label)).toEqual(['DAA 2018-20', 'DAA 1939']);
  expect(v.hovedLinjer).toEqual(['Den grevelige Linje af 1673']);
  expect(v.bioText).toBe('standard');
  expect(v.bioManglerIUdgave).toBe(false);
});

test('mens biografierne hentes, står standardteksten kun under standardchippen', () => {
  const v = byggPersonUdgave(model, '446', { ...basis, valgtUdgaveId: '1' });
  expect(v.hovedLinjer).toEqual(['Den grevelige Linje af 1673']);
  expect(v.bioText).toBe('');
});

test('valget af 1939 overlever, at biografierne ankommer (udgave-chip → post-chip)', () => {
  const foer = byggPersonUdgave(model, '446', { ...basis, valgtUdgaveId: '1' });
  expect(foer.aktivChip?.art).toBe('udgave');
  const efter = byggPersonUdgave(model, '446', { ...basis, valgtUdgaveId: '1', bioVersions: [post(1, 1939, 'gammel'), post(2, 2018, 'ny')] });
  expect(efter.aktivChip?.art).toBe('post');
  expect(efter.valgtUdgave).toBe('1');
  expect(efter.bioText).toBe('gammel');
});

test('udgave uden biografi siger det, når en anden udgave har én', () => {
  const v = byggPersonUdgave(model, '446', { ...basis, bioVersions: [post(2, 2018, 'ny')], valgtUdgaveId: '1' });
  expect(v.bioText).toBe('');
  expect(v.bioManglerIUdgave).toBe(true);
});

test('Kilde i Aarbogen: linjens navn + trykt side, nyeste udgave først; ellers citations-faldback', () => {
  const v = byggPersonUdgave(model, '446', basis);
  expect(v.sources.map((s) => s.ref)).toEqual([
    'V. Den grevelige Linje af 1673, s. 512, nr. 148',
    'IV. Den grevelige Linje af 1673, s. 410, nr. 3',
  ]);
  const aegtefaelle = byggPersonUdgave(model, '999', { ...basis, fallbackKilder: [{ work: 'DAA 1939', ref: 's. 578' }] });
  expect(aegtefaelle.sources).toEqual([{ work: 'DAA 1939', ref: 's. 578' }]);
  expect(aegtefaelle.vaelger.form).toBe('ingen');
  expect(aegtefaelle.hovedLinjer).toEqual([]);
});

test('uden skemaer (offline-seed o.l.): linjenavnene fra lineage, ingen noter', () => {
  const seedModel: Model = { ...buildModel(db), lineage: { byPerson: { '446': ['I'] }, list: [], navn: { I: 'Den holstenske linje' } } };
  const v = byggPersonUdgave(seedModel, '446', basis);
  expect(v.hovedLinjer).toEqual(['Den holstenske linje']);
  expect(v.linjeNoter).toEqual([]);
});

// #541: omtalen i ægtefællens post (»Anna Lund«, uden koordinat) lægges ind under egen post (»Anna«), når slægtens navn
// (model.slaegtsnavn) gives med til faktavisningen. Opdigtede navne.
test('#541: omtale med slægtsnavnet lægges ind under egen post', () => {
  const r = (person_id: number, fact_id: number, vaerdi_tekst: string) => ({
    person_id, fact_id, faktatype: 'navn', conclusion_status: 'afklaret', assertion_id: fact_id, chosen: true, vaerdi_tekst,
    date_raw: null, date_min: null, date_max: null, date_qualifier: null, date_certainty: null, source_id: 2,
    source_label: 'DAA 2018-20', side: null, record_ref: null, record_label: null, citation_label: null,
  });
  const faktaInput = { rows: [r(446, 1, 'Anna'), r(900, 2, 'Anna Lund')], udgaver: model.udgaver ?? [],
    udgaveForPersonRaekke: { '446': '2' }, fritekstKilde: {} };
  const v = byggPersonUdgave({ ...model, slaegtsnavn: 'Lund' }, '446', { ...basis, faktaInput });
  expect(v.valgtUdgave).toBe('2');
  expect(v.faktaVisning?.linjer.filter((l) => l.faktatype === 'navn').map((l) => l.vaerdi)).toEqual(['Anna']);
});

// #541: modellens markeringer, koordinater og personens køn når byggUdgaveFakta (fejlpost: den rigtige posts fødsel får en
// dæmpet »formentlig fejl«-note fra fejlposten). Opdigtede navne, sider og år.
test('#541: en fejlposts afvigende fødselsår står som dæmpet note under den rigtiges linje', () => {
  const r = (person_id: number, fact_id: number, faktatype: string, date_raw: string, date_min: string | null) => ({
    person_id, fact_id, faktatype, conclusion_status: 'afklaret', assertion_id: fact_id, chosen: true, vaerdi_tekst: null,
    date_raw, date_min, date_max: date_min, date_qualifier: null, date_certainty: null, source_id: 1,
    source_label: 'DAA 1939', side: null, record_ref: null, record_label: null, citation_label: null,
  });
  const faktaInput = {
    rows: [r(701, 1, 'fødsel', '7. marts 1688', '1688-03-07'), r(700, 2, 'fødsel', '1699', null)],
    udgaver: model.udgaver ?? [],
    udgaveForPersonRaekke: { '700': '1', '701': '1' }, fritekstKilde: {},
  };
  const m: Model = {
    ...model,
    byId: { ...model.byId, '701': { ...model.byId['446'], id: '701', name: 'Sophie Rigtig', koen: 'kvinde' } },
    postMarkeringer: [{ fra: '700', til: '701', rolle: 'fejlpost_af' }],
    koordinatForPersonRaekke: {
      '700': { sourceId: '1', nr: null, side: '12', provenance: 'placement' },
      '701': { sourceId: '1', nr: null, side: '11', provenance: 'placement' },
    },
  };
  const v = byggPersonUdgave(m, '701', { ...basis, faktaInput });
  const foedsel = v.faktaVisning?.linjer.find((l) => l.faktatype === 'fødsel');
  expect(foedsel?.ogsaaSom).toEqual([expect.objectContaining({ frase: 'på s. 12', vaerdi: '1699', fejl: true })]);
  // uden markeringerne på modellen er der ingen note (modellen er kilden, ikke faktainputtet)
  const uden = byggPersonUdgave({ ...m, postMarkeringer: undefined }, '701', { ...basis, faktaInput });
  expect(uden.faktaVisning?.linjer.find((l) => l.faktatype === 'fødsel')?.ogsaaSom).toBeUndefined();
});

test('en linjegrundlægger vises kun i den linje, han er stamfar til', () => {
  const lag = byggUdgaveLag({
    sources, lineageRows,
    extIds: [
      { person_id: 1, source_id: 2, linje: 'III', nr: 58, slaegtled_lokal: 6, provenance: 'placement' },
      { person_id: 2, source_id: 2, linje: 'V', nr: 1, slaegtled_lokal: 1, provenance: 'placement' },
    ],
    schemeRows: {
      ...schemeRows,
      entries: [...schemeRows.entries, { id: 202, scheme_id: 20, code: 'III', label: 'III. Den gamle linje' }],
      mappings: [...schemeRows.mappings, { entry_id: 202, lineage_id: 40, relation_kind: 'canonical' }],
    },
  }, { '2': '1' });
  const v = byggPersonUdgave({ ...buildModel({ ...db, persons: [{ ...db.persons[0], id: '1' }] }), ...lag }, '1', basis);
  expect(v.hovedLinjer).toEqual(['Den grevelige Linje af 1673']);
  expect(v.hovedLinjeIder).toEqual(['50']);
});
