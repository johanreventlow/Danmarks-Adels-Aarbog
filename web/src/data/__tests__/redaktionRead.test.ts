import { describe, it, expect } from 'vitest';
import {
  buildTidslinje,
  formatMedieAlder,
  fetchKandidatDetalje,
  joinEvidence,
  klassificerMedie,
  mapFamilieRows,
  mapHaendelser,
  mapMediaAnvendelse,
  mapMediaBibliotekRows,
  mapPersonMediaRows,
  mapUdrensPreview,
  mediaAnvendelseQuerySpecs,
  mediaBibliotekQuerySpecs,
  fetchMediaInterneFelter,
  flettInterneFelter,
  mapStories,
  mapGodsEjerforhold,
  storyPrefillFraPost,
} from '../redaktionRead';
import type { Model } from '../types';

describe('fetchKandidatDetalje', () => {
  it('komponerer de eksisterende lazy person-fetches til en samlet detalje', async () => {
    const evidence = { felter: {}, koen: 'mand' };
    const narrativer = [{ id: 1, sourceId: 3, sourceTitel: 'DAA', udgave: '1939', side: '12', tekst: 'Tekst', privat: false }];
    const familie = { somPartner: [], somBarn: [] };
    const relationer = [{ relationId: 7, art: 'gods' as const, objektType: 'estate', objektId: '9', navn: 'Frisenvold', rolle: 'ejer', periode: '1700' }];
    const loaders = {
      evidence: vi.fn().mockResolvedValue(evidence),
      narrativer: vi.fn().mockResolvedValue(narrativer),
      familie: vi.fn().mockResolvedValue(familie),
      relationer: vi.fn().mockResolvedValue(relationer),
    };

    await expect(fetchKandidatDetalje('42', loaders)).resolves.toEqual({
      evidence, narrativer, familie, relationer,
    });
    expect(loaders.evidence).toHaveBeenCalledWith('42');
    expect(loaders.narrativer).toHaveBeenCalledWith('person', 42);
    expect(loaders.familie).toHaveBeenCalledWith('42');
    expect(loaders.relationer).toHaveBeenCalledWith('42');
  });
});

describe('joinEvidence: uforanderlige kildepåstande (review trin B, 1d.1-02)', () => {
  it('markerer kun redaktørens egne (uforanderlig=false) som sletbare; NULL og manglende felt er uforanderlige', () => {
    const base = { target_id: 7, date_min: null, date_max: null, date_qualifier: null, date_raw: null };
    const ev = joinEvidence({
      facts: [{ id: 7, faktatype: 'titel' }],
      assertions: [
        { ...base, id: 1, vaerdi_tekst: 'importeret', uforanderlig: true },
        { ...base, id: 2, vaerdi_tekst: 'egen', uforanderlig: false },
        { ...base, id: 3, vaerdi_tekst: 'umarkeret', uforanderlig: null },
        { ...base, id: 4, vaerdi_tekst: 'uden felt' },
      ],
      conclusions: [{ target_id: 7, valgt_assertion_id: 1 }],
      citations: [],
      koen: null,
    });
    const opl = Object.values(ev.felter).flat()[0].oplysninger;
    expect(opl.map((o) => [o.assertionId, o.uforanderlig])).toEqual([[1, true], [2, false], [3, true], [4, true]]);
  });
});

// Review 37 R37B-5: en tilbagetrukken (eller forældet) konklusion er ikke længere konklusionen. Dens påstand skal
// vises som almindelig oplysning, så »Gør til konklusion« findes på den igen.
describe('joinEvidence: kun gældende konklusioner (R37B-5)', () => {
  const base = { target_id: 7, date_min: null, date_max: null, date_qualifier: null, date_raw: null, uforanderlig: true };
  const med = (status: string | undefined) => joinEvidence({
    facts: [{ id: 7, faktatype: 'titel' }],
    assertions: [{ ...base, id: 1, vaerdi_tekst: 'Greve' }],
    conclusions: [{ target_id: 7, valgt_assertion_id: 1, status }],
    citations: [],
    koen: null,
  });
  it.each(['afklaret', 'omstridt', undefined])('status %s → konklusion', (status) => {
    const felt = Object.values(med(status).felter).flat()[0];
    expect(felt.konklusionAssertionId).toBe(1);
    expect(felt.oplysninger[0].erKonklusion).toBe(true);
  });
  it.each(['tilbagetrukket', 'forældet'])('status %s → ingen konklusion', (status) => {
    const felt = Object.values(med(status).felter).flat()[0];
    expect(felt.konklusionAssertionId).toBeNull();
    expect(felt.oplysninger[0].erKonklusion).toBe(false);
  });
});

describe('joinEvidence: trykt side (#388)', () => {
  it('fører side_trykt med som sideTrykt; rå PDF-side bevares i side', () => {
    const ev = joinEvidence({
      facts: [{ id: 7, faktatype: 'titel' }],
      assertions: [{ id: 1, target_id: 7, vaerdi_tekst: 'Greve', date_min: null, date_max: null, date_qualifier: null, date_raw: null, uforanderlig: true }],
      conclusions: [{ target_id: 7, valgt_assertion_id: 1 }],
      citations: [
        { assertion_id: 1, source_id: 3, side: '544', side_trykt: '55', citat_tekst: null, citat_dato: null, source: { titel: 'Dansk Adels Aarbog – DAA 1939' } },
        { assertion_id: 1, source_id: 3, side: '9999', side_trykt: null, citat_tekst: null, citat_dato: null, source: { titel: 'Dansk Adels Aarbog – DAA 1939' } },
      ],
      koen: null,
    });
    const kilder = Object.values(ev.felter).flat()[0].oplysninger[0].kilder;
    expect(kilder[0]).toMatchObject({ side: '544', sideTrykt: '55' });
    expect(kilder[1].sideTrykt).toBeUndefined();
  });
});

describe('joinEvidence: ukendte slags oplysninger', () => {
  it('samler en ukendt slags i ukendte i stedet for at kassere den; forældre-slottene og kendte felter berøres ikke', () => {
    const a = (id: number, target: number, tekst: string | null, raw: string | null = null) => ({ id, target_id: target,
      vaerdi_tekst: tekst, date_min: null, date_max: null, date_qualifier: null, date_raw: raw, uforanderlig: true });
    const ev = joinEvidence({
      facts: [{ id: 7, faktatype: 'titel' }, { id: 8, faktatype: 'opdigtet_slags' }, { id: 9, faktatype: 'forældrefamilie' }, { id: 10, faktatype: 'forældre_ukendt' }],
      assertions: [a(1, 7, 'Greve'), a(2, 8, 'Opdigtet værdi', '1777'), a(3, 9, null), a(4, 10, null)],
      conclusions: [{ target_id: 8, valgt_assertion_id: 2 }],
      citations: [],
      koen: null,
    });
    expect(Object.keys(ev.felter)).toEqual(['titel']);
    expect(ev.ukendte).toHaveLength(1);
    expect(ev.ukendte?.[0]).toMatchObject({ felt: 'opdigtet_slags', faktatype: 'opdigtet_slags', factId: 8, konklusionAssertionId: 2 });
    expect(ev.ukendte?.[0].oplysninger[0]).toMatchObject({ vaerdiTekst: 'Opdigtet værdi', dateRaw: '1777', erKonklusion: true });
  });

  it('uden ukendte slags har resultatet intet ukendte-felt', () => {
    const ev = joinEvidence({ facts: [{ id: 7, faktatype: 'titel' }], assertions: [], conclusions: [], citations: [], koen: null });
    expect(ev).not.toHaveProperty('ukendte');
  });
});

describe('joinEvidence: sted på faktum (#775)', () => {
  it('fører sted_id og stedets navn med; faktum uden sted får null/null (også ukendte slags)', () => {
    const ev = joinEvidence({
      facts: [
        { id: 7, faktatype: 'fødsel', sted_id: 41, place: { navn: 'Opdigtby Kirke' } },
        { id: 8, faktatype: 'død' },
        { id: 9, faktatype: 'titel', sted_id: null, place: null },
        { id: 10, faktatype: 'opdigtet_slags', sted_id: 42, place: { navn: 'Fiktivgaard' } },
      ],
      assertions: [], conclusions: [], citations: [], koen: null,
    });
    const alle = Object.values(ev.felter).flat();
    const pr = (id: number) => alle.find((f) => f.factId === id);
    expect(pr(7)).toMatchObject({ stedId: 41, stedNavn: 'Opdigtby Kirke' });
    expect(pr(8)).toMatchObject({ stedId: null, stedNavn: null });
    expect(pr(9)).toMatchObject({ stedId: null, stedNavn: null });
    expect(ev.ukendte?.[0]).toMatchObject({ stedId: 42, stedNavn: 'Fiktivgaard' });
  });
});

describe('hændelses-tidslinje', () => {
  it('mapper også skjulte og fletter fact-kobling uden dublet, NULL sidst', () => {
    const hs = mapHaendelser([
      { id: 1, klausul: 'Tidlig', kategori: 'rejse', date_min: '1500-01-01', date_max: '1500-12-31', date_qualifier: null, date_raw: '1500', feed_status: 'skjult', narrative_id: 1, span_start: 0, span_laengde: 6, fact_id: null, relation_id: null, narrative: { side: '2', source: { id: 5, titel: 'DAA', udgave: null } } },
      { id: 2, klausul: 'Født her', kategori: 'familie', date_min: '1600-01-01', date_max: '1600-12-31', date_qualifier: null, date_raw: '1600', feed_status: 'interessant', narrative_id: 1, span_start: 8, span_laengde: 8, fact_id: 7, relation_id: null, narrative: null },
      { id: 3, klausul: 'Udateret', kategori: null, date_min: null, date_max: null, date_qualifier: null, date_raw: null, feed_status: 'kandidat', narrative_id: 1, span_start: null, span_laengde: null, fact_id: null, relation_id: null, narrative: null },
    ] as never);
    expect(hs[0]).toMatchObject({ feedStatus: 'skjult', sourceId: 5, sourceTitel: 'DAA', side: '2' });
    const evidence = { koen: null, felter: { foedt: [{ felt: 'foedt', faktatype: 'fødsel', factId: 7,
      konklusionAssertionId: 70, uenig: false, stedId: null, stedNavn: null, oplysninger: [{ assertionId: 70, vaerdi: '1600', erKonklusion: true,
        dato: { min: '1600-01-01', max: '1600-12-31', qualifier: null, raw: '1600' }, kilder: [] }] }] } };
    const out = buildTidslinje(hs, evidence);
    expect(out.map((p) => p.id)).toEqual(['h:1', 'f:7', 'h:3']);
    expect(out[1]).toMatchObject({ art: 'rygrad', klausul: 'Født her', factId: 7 });
  });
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

// Minimal model-stub: kun byId.{name,years} bruges af mapFamilieRows (navnAf/aarAf).
const model = {
  byId: {
    '2': { name: 'Anna von Brockdorff', years: '1650–1700' },
    '3': { name: 'Conrad', years: '* 1675' },
    '4': { name: 'Detlef', years: '† 1712' },
  },
} as unknown as Model;

describe('mapFamilieRows — år på partnere og børn', () => {
  const families = [{ id: 10, type: 'vielse' }];
  const members = [
    { family_id: 10, person_id: 1, rolle: 'partner', ordinal: null, konfidens: null },
    { family_id: 10, person_id: 2, rolle: 'partner', ordinal: null, konfidens: null },
    { family_id: 10, person_id: 3, rolle: 'barn', ordinal: 1, konfidens: 'sikker' },
    { family_id: 10, person_id: 4, rolle: 'barn', ordinal: 2, konfidens: null },
  ];

  it('partner får navn + aar fra model.byId[pid].years', () => {
    const fam = mapFamilieRows('1', families, members, model);
    expect(fam.somPartner).toHaveLength(1);
    expect(fam.somPartner[0].partnere).toEqual([
      { personId: '2', navn: 'Anna von Brockdorff', aar: '1650–1700', konfidens: null, ordinal: null },
    ]);
  });

  it('børn får aar (fødsels/dødsår) fra model, i visningsrækkefølge', () => {
    const fam = mapFamilieRows('1', families, members, model);
    expect(fam.somPartner[0].boern).toEqual([
      { personId: '3', navn: 'Conrad', aar: '* 1675', rolle: 'barn', konfidens: 'sikker', ordinal: 1 },
      { personId: '4', navn: 'Detlef', aar: '† 1712', rolle: 'barn', konfidens: null, ordinal: 2 },
    ]);
  });

  it('aar er tom streng når personen mangler i model (graceful)', () => {
    const fam = mapFamilieRows('1', families,
      [{ family_id: 10, person_id: 1, rolle: 'partner', ordinal: null, konfidens: null },
       { family_id: 10, person_id: 99, rolle: 'barn', ordinal: 1, konfidens: null }],
      model);
    expect(fam.somPartner[0].boern[0]).toMatchObject({ personId: '99', navn: '#99', aar: '' });
  });
});


describe('mapPersonMediaRows (mediehåndtering fase 1)', () => {
  const rich = {
    kunstner: 'Jens Juel', datering: 'ca. 1780', rettigheder_status: 'public_domain',
    mime_type: 'image/jpeg', byte_size: 1234, bredde: 800, hoejde: 1000, original_filnavn: 'portraet.jpg',
  };
  it('mapper alle filside-felter, url og relationId', () => {
    const rows = [{ id: 91, slags: 'foto', titel: 'Portræt', storage_path: 'redaktor/a.jpg',
                    upload_status: 'klar', maa_publiceres: true, created_at: '2026-07-20T08:00:00Z',
                    sha256: 'abc123', ...rich }];
    const signed = new Map([['redaktor/a.jpg', 'https://signed/a.jpg']]);
    const relByMediaId = new Map([['91', '501']]);
    expect(mapPersonMediaRows(rows, signed, relByMediaId)).toEqual([{
      id: '91', relationId: '501', slags: 'foto', titel: 'Portræt', storagePath: 'redaktor/a.jpg',
      kunstner: 'Jens Juel', datering: 'ca. 1780', rettighederStatus: 'public_domain',
      mimeType: 'image/jpeg', byteSize: 1234, bredde: 800, hoejde: 1000, originalFilnavn: 'portraet.jpg',
      uploadStatus: 'klar', maaPubliceres: true, createdAt: '2026-07-20T08:00:00Z',
      primaer: false, sha256: 'abc123', url: 'https://signed/a.jpg', thumbUrl: 'https://signed/a.jpg',
    }]);
  });
  it('manglende felter får fail-closed defaults', () => {
    const rows = [{ id: 92, slags: null, titel: null, kunstner: null, datering: null, storage_path: null,
      upload_status: null, maa_publiceres: null, rettigheder_status: null, mime_type: null,
      byte_size: null, bredde: null, hoejde: null, original_filnavn: null, created_at: null }];
    expect(mapPersonMediaRows(rows)).toEqual([{
      id: '92', relationId: '', slags: '', titel: null, storagePath: null, kunstner: null, datering: null,
      rettighederStatus: 'ukendt', mimeType: null, byteSize: null, bredde: null, hoejde: null,
      originalFilnavn: null, uploadStatus: 'kladde', maaPubliceres: false, createdAt: null,
      primaer: false, sha256: null,
      url: null, thumbUrl: null,
    }]);
  });
  it('thumb-variant bruges, og fjernet bevares til genopret', () => {
    const rows = [{ id: 93, slags: 'foto', titel: 'Fjernet', storage_path: 'large.jpg',
      upload_status: 'fjernet', maa_publiceres: true, ...rich }];
    const signed = new Map([['large.jpg', 'large-url'], ['thumb.jpg', 'thumb-url']]);
    const out = mapPersonMediaRows(rows, signed, new Map(), new Map([['93', 'thumb.jpg']]));
    expect(out[0]).toMatchObject({ id: '93', uploadStatus: 'fjernet', url: 'large-url', thumbUrl: 'thumb-url' });
  });
});

describe('klassificerMedie (mediehåndtering fase 2)', () => {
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

describe('mapMediaBibliotekRows', () => {
  const media = [
    { id: 91, slags: 'foto', titel: 'Portræt', kunstner: 'Jens Juel', datering: '1780',
      storage_path: 'large-91.jpg', upload_status: 'klar', maa_publiceres: false,
      rettigheder_status: 'ukendt', mime_type: 'image/jpeg', byte_size: 100, bredde: 80,
      hoejde: 100, original_filnavn: 'portraet.jpg', created_at: '2026-07-20T08:00:00Z' },
    { id: 92, slags: 'scanning', titel: 'Løs scanning', kunstner: null, datering: null,
      storage_path: null, upload_status: 'klar', maa_publiceres: true,
      rettigheder_status: 'public_domain', mime_type: null, byte_size: null, bredde: null,
      hoejde: null, original_filnavn: null, created_at: null },
  ];

  it('joiner begge relationsretninger og tæller unikke mål samt mentions', () => {
    const out = mapMediaBibliotekRows(
      media,
      [
        { subjekt_id: 501, objekt_id: 91 },
        { subjekt_id: 501, objekt_id: 91 },
      ],
      [{ subjekt_id: 91, objekt_type: 'estate', objekt_id: 601 }],
      [{ maal_id: 91 }, { maal_id: 92 }, { maal_id: 91 }],
      new Map([['large-91.jpg', 'large-url'], ['thumb-91.jpg', 'thumb-url']]),
      new Map([['91', 'thumb-91.jpg']]),
    );
    expect(out[0]).toMatchObject({
      id: '91', antalAfbildet: 2, antalMentions: 2, koeer: ['rettigheder'],
      createdAt: '2026-07-20T08:00:00Z', url: 'large-url', thumbUrl: 'thumb-url',
    });
    expect(out[0]).not.toHaveProperty('relationId');
    expect(out[1]).toMatchObject({ id: '92', antalAfbildet: 0, antalMentions: 1, koeer: [], createdAt: null });
  });

  it('giver media uden relationer eller mentions 0/0 og klassificerer dem som løse', () => {
    const out = mapMediaBibliotekRows([media[1]], [], [], []);
    expect(out[0]).toMatchObject({ antalAfbildet: 0, antalMentions: 0, koeer: ['loese'] });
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
    const out = mapMediaBibliotekRows(rows, [], [], []);
    const dubletIds = out.filter((m) => m.koeer.includes('dubletter')).map((m) => m.id);
    expect(dubletIds).toEqual(['1', '2', '3', '4', '5']);
    expect(out.find((m) => m.id === '7')?.koeer).toContain('strandede');
  });

  it('kræver et andet media-id, ikke blot to rækker med samme id', () => {
    const row = { slags: 'foto', titel: null, kunstner: null, datering: null, storage_path: null,
      maa_publiceres: true, rettigheder_status: 'public_domain', mime_type: 'image/jpeg',
      original_filnavn: null, created_at: null, id: 11, upload_status: 'klar',
      byte_size: 500, bredde: 50, hoejde: 60 };
    expect(mapMediaBibliotekRows([row, row], [], [], []).every((m) => !m.koeer.includes('dubletter'))).toBe(true);
  });

  it('bevarer max bigint media- og målid gennem de faktiske rå bibliotek-shapes', () => {
    const max = '9223372036854775807';
    const row = { slags: 'foto', titel: null, kunstner: null, datering: null, storage_path: null,
      maa_publiceres: true, rettigheder_status: 'public_domain', mime_type: 'image/jpeg',
      original_filnavn: null, created_at: null, id: max, upload_status: 'klar',
      byte_size: 500, bredde: 50, hoejde: 60 };
    expect(mapMediaBibliotekRows(
      [row], [{ subjekt_id: max, objekt_id: max }], [], [{ maal_id: max }],
    )[0]).toMatchObject({ id: max, antalAfbildet: 1, antalMentions: 1 });
  });
});

describe('mapMediaAnvendelse', () => {
  it('mapper begge relationsretninger og opløser mention via narrativets subjekt', () => {
    const out = mapMediaAnvendelse({
      personRelationer: [{ id: 501, subjekt_id: 42, kvalifikator: { primaer: true } }],
      objektRelationer: [{ id: 502, objekt_type: 'estate', objekt_id: 7 }],
      mentions: [{ kilde_type: 'narrative', kilde_id: 301 }],
      narrativer: [{ id: 301, subjekt_type: 'person', subjekt_id: 42 }],
      navneBySubjekt: new Map([['person:42', 'Conrad Reventlow'], ['estate:7', 'Brahetrolleborg']]),
    });
    expect(out).toEqual({
      afbildet: [
        { type: 'person', id: '42', navn: 'Conrad Reventlow', relationId: '501', primaer: true, maerke: false },
        { type: 'estate', id: '7', navn: 'Brahetrolleborg', relationId: '502', primaer: false, maerke: false },
      ],
      mentions: [{ kildeType: 'narrative', kildeId: '301', subjektNavn: 'Conrad Reventlow' }],
    });
  });

  it('falder lukket tilbage ved ukendt mention-kilde eller subjekt', () => {
    const out = mapMediaAnvendelse({
      personRelationer: [], objektRelationer: [],
      mentions: [{ kilde_type: 'note', kilde_id: 99 }, { kilde_type: 'narrative', kilde_id: 302 }],
      narrativer: [{ id: 302, subjekt_type: 'lineage', subjekt_id: 8 }],
      navneBySubjekt: new Map(),
    });
    expect(out.mentions).toEqual([
      { kildeType: 'note', kildeId: '99', subjektNavn: '(ukendt subjekt)' },
      { kildeType: 'narrative', kildeId: '302', subjektNavn: 'lineage #8' },
    ]);
  });

  it('bevarer max bigint for relation, mål, mention og narrativ-subjekt', () => {
    const max = '9223372036854775807';
    expect(mapMediaAnvendelse({
      personRelationer: [{ id: max, subjekt_id: max }],
      objektRelationer: [{ id: max, objekt_type: 'estate', objekt_id: max }],
      mentions: [{ kilde_type: 'narrative', kilde_id: max }],
      narrativer: [{ id: max, subjekt_type: 'person', subjekt_id: max }],
      navneBySubjekt: new Map([[`person:${max}`, 'Stor person'], [`estate:${max}`, 'Stort gods']]),
    })).toEqual({
      afbildet: [
        { type: 'person', id: max, navn: 'Stor person', relationId: max, primaer: false, maerke: false },
        { type: 'estate', id: max, navn: 'Stort gods', relationId: max, primaer: false, maerke: false },
      ],
      mentions: [{ kildeType: 'narrative', kildeId: max, subjektNavn: 'Stor person' }],
    });
  });
});

describe('interne mediefelter via red_media_interne_felter (R37S8-1)', () => {
  it('beder i bidder à højst 500 unikke id\'er og sender store bigint-id\'er som strenge', async () => {
    const ids: (number | string)[] = [...Array.from({ length: 1001 }, (_, i) => String(i + 1)), '7', '9223372036854775807'];
    const kald: (number | string)[][] = [];
    const felter = await fetchMediaInterneFelter(ids, async (bid) => {
      kald.push(bid);
      return { data: bid.map((id) => ({ id: String(id), original_filnavn: `f${id}.jpg`, sha256: String(id) === '7' ? 'a'.repeat(64) : null })), error: null };
    });
    expect(kald.map((b) => b.length)).toEqual([500, 500, 2]);
    expect(kald[0][0]).toBe(1);
    expect(kald[2]).toEqual([1001, '9223372036854775807']);
    expect(felter.get('7')).toEqual({ originalFilnavn: 'f7.jpg', sha256: 'a'.repeat(64) });
    expect(felter.get('9223372036854775807')).toEqual({ originalFilnavn: 'f9223372036854775807.jpg', sha256: null });
  });

  it('kalder ikke RPC\'en uden id\'er og kaster en RPC-fejl frem', async () => {
    const rpc = vi.fn();
    expect((await fetchMediaInterneFelter([], rpc)).size).toBe(0);
    expect(rpc).not.toHaveBeenCalled();
    await expect(fetchMediaInterneFelter([1], async () => ({ data: null, error: { message: 'permission denied for function red_media_interne_felter' } })))
      .rejects.toThrow('red_media_interne_felter: permission denied for function red_media_interne_felter');
  });

  it('et medlem (»Kun redaktion«) får listen uden de interne felter i stedet for en fejl', async () => {
    const felter = await fetchMediaInterneFelter([1, 2], async () => ({ data: null, error: { message: 'Kun redaktion' } }));
    expect(felter.size).toBe(0);
    expect(flettInterneFelter([{ id: 1 }], felter)).toEqual([{ id: 1, original_filnavn: null, sha256: null }]);
  });

  it('fletter felterne ind på id; et medie uden svar får null', () => {
    const rows = [{ id: '1', titel: 'a' }, { id: 2, titel: 'b' }];
    const felter = new Map([['1', { originalFilnavn: 'portraet.jpg', sha256: 'c'.repeat(64) }]]);
    expect(flettInterneFelter(rows, felter)).toEqual([
      { id: '1', titel: 'a', original_filnavn: 'portraet.jpg', sha256: 'c'.repeat(64) },
      { id: 2, titel: 'b', original_filnavn: null, sha256: null },
    ]);
  });
});

describe('merge-læsequeries caster bigint før JSON-dekodning', () => {
  it('biblioteksqueries caster media- og relationsmål; filtre er separate specs', () => {
    expect(mediaBibliotekQuerySpecs()).toEqual({
      media: { table: 'media', select: 'id::text,slags,titel,kunstner,datering,storage_path,upload_status,maa_publiceres,rettigheder_status,mime_type,byte_size,bredde,hoejde,created_at' },
      personRelationer: { table: 'relation', select: 'subjekt_id::text,objekt_id::text' },
      objektRelationer: { table: 'relation', select: 'subjekt_id::text,objekt_type,objekt_id::text' },
      mentions: { table: 'text_mention', select: 'maal_id::text' },
    });
  });

  it('anvendelsesqueries caster relation-, mål-, mention- og narrativ-id', () => {
    expect(mediaAnvendelseQuerySpecs()).toEqual({
      personRelationer: { table: 'relation', select: 'id::text,subjekt_id::text,kvalifikator' },
      objektRelationer: { table: 'relation', select: 'id::text,objekt_type,objekt_id::text,kvalifikator' },
      mentions: { table: 'text_mention', select: 'kilde_type,kilde_id::text' },
      narrativer: { table: 'narrative', select: 'id::text,subjekt_type,subjekt_id::text' },
    });
  });
});

describe('mapUdrensPreview (mediehåndtering fase 4)', () => {
  it('mapper den aktuelle preview-RPC-kontrakt til camelCase', () => {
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
    const out = mapGodsEjerforhold(rels, [], [], [], []);
    expect(out.map((o) => o.relationId)).toEqual(['1', '2', '3']);
    expect(out[1]).toEqual({ relationId: '2', personId: '11', rolle: 'forpagter', periode: '1811-1820', udgave: null,
      kanRettes: false, spaerretFordi: 'Ejerforholdet har ingen kilde. Fjern det, og tilføj det igen med kilde.' });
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
    expect(mapGodsEjerforhold(rels, asserts, cits, sources, [])[0].udgave).toBe('Opdigtet B, Udg. 1939, Udg. 2020');
  });

  it('uden assertion/citation → udgave null', () => {
    expect(mapGodsEjerforhold([rel(1, 10, 'ejer', '1800')], [], [], [], [])[0].udgave).toBeNull();
    expect(mapGodsEjerforhold([rel(1, 10, 'ejer', '1800')],
      [{ id: 100, target_type: 'relation', target_id: 1 }], [], [], [])[0].udgave).toBeNull();
  });

  it('sorterer på første årstal; uden årstal sidst; tie-break relationId', () => {
    const rels = [
      rel(5, 1, 'ejer', null), rel(4, 1, 'ejer', 'ukendt'), rel(3, 1, 'ejer', '1850-1860'),
      rel(2, 1, 'ejer', 'fra 1700'), rel(1, 1, 'ejer', '1850'),
    ];
    expect(mapGodsEjerforhold(rels, [], [], [], []).map((o) => o.relationId)).toEqual(['2', '1', '3', '4', '5']);
  });
});
