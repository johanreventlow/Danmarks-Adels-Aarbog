const rpcEvents: string[] = [];

jest.mock('../../lib/supabase', () => ({
  supabase: {
    rpc: jest.fn(async (fn: string) => {
      rpcEvents.push(fn);
      return { data: null, error: null };
    }),
  },
}));

import { buildPersonNarrativeRecordUpsertCall, buildRpcCall, describeCall, oversaetFejl, erFortrydKonflikt, FELT_FAKTATYPE, submitChange } from '../redaktionWrite';

beforeEach(() => { rpcEvents.length = 0; });

test('buildRpcCall — haendelseStatus', () => {
  expect(buildRpcCall({ art: 'haendelseStatus', subjektType: 'person', subjektId: '7',
    haendelseId: 91, status: 'interessant' })).toEqual({
      fn: 'red_set_haendelse_status', args: { p_haendelse_id: 91, p_status: 'interessant' },
    });
  expect(buildRpcCall({ art: 'haendelseStatus', subjektType: 'person', subjektId: '7', status: 'skjult' })).toBeNull();
});

describe('buildRpcCall — samme_som (identitets-links)', () => {
  it('sammeSom → red_samme_som(p_alias_id,p_objekt_id)', () => {
    const call = buildRpcCall({ art: 'sammeSom', subjektType: 'person', subjektId: '255',
      payload: { aliasId: '255', objektId: '392' } } as never);
    expect(call).toEqual({ fn: 'red_samme_som', args: { p_alias_id: 255, p_objekt_id: 392 } });
  });
  it('fjernSammeSom → red_fjern_samme_som(p_relation_id)', () => {
    const call = buildRpcCall({ art: 'fjernSammeSom', subjektType: 'person', subjektId: '392',
      relationId: '972' } as never);
    expect(call).toEqual({ fn: 'red_fjern_samme_som', args: { p_relation_id: 972 } });
  });
  it('sammeSom uden payload → null', () => {
    expect(buildRpcCall({ art: 'sammeSom', subjektType: 'person', subjektId: '255' } as never)).toBeNull();
  });
});

describe('buildRpcCall — narrativ (source-nøglet)', () => {
  it('sender p_source_id fra payload + p_side', () => {
    const call = buildRpcCall({ art: 'narrativ', subjektType: 'person', subjektId: '5',
      vaerdi: 'bio', payload: { privat: false, sourceId: 2, side: '12', narrativeRecordContractVersion: 1 } } as never);
    expect(call).toMatchObject({ fn: 'red_upsert_narrativ', args: { p_source_id: 2, p_side: '12', p_privat: false } });
  });
  it('sender p_source_id null (kildeløs række, som web) når payload mangler kilde — aldrig kilde 1', () => {
    const call = buildRpcCall({ art: 'narrativ', subjektType: 'person', subjektId: '5',
      vaerdi: 'bio', payload: { privat: true, narrativeRecordContractVersion: 1 } } as never);
    expect(call?.args).toMatchObject({ p_source_id: null, p_side: null, p_privat: true });
  });
  it('sender p_source_id null når editoren eksplicit har aktivSourceId = null', () => {
    const call = buildRpcCall({ art: 'narrativ', subjektType: 'person', subjektId: '5',
      vaerdi: 'bio', payload: { privat: false, sourceId: null, side: null, narrativeRecordContractVersion: 1 } } as never);
    expect(call?.args).toMatchObject({ p_source_id: null });
  });

  it('afviser personens gamle writer ved kontrakt v2, også når record-læsningen fejlede', () => {
    expect(buildRpcCall({ art: 'narrativ', subjektType: 'person', subjektId: '5', vaerdi: 'bio',
      payload: { privat: false, narrativeRecordContractVersion: 2 } } as never)).toBeNull();
  });

  it('afviser personens gamle writer uden en eksplicit v1-kapabilitet', () => {
    expect(buildRpcCall({ art: 'narrativ', subjektType: 'person', subjektId: '5',
      vaerdi: 'bio', payload: { privat: false } } as never)).toBeNull();
  });

  it('bevarer den generiske lineage-vej ved kontrakt v2', () => {
    expect(buildRpcCall({ art: 'narrativ', subjektType: 'lineage', subjektId: '5', vaerdi: 'bio',
      payload: { privat: false, narrativeRecordContractVersion: 2 } } as never)?.fn).toBe('red_upsert_narrativ');
  });
});

describe('buildPersonNarrativeRecordUpsertCall', () => {
  it('sender kun den sikre record-locator og forventet state-hash', () => {
    expect(buildPersonNarrativeRecordUpsertCall({ personId: '5', sourceId: 2, recordKey: 'R-17',
      tekst: 'bio', privat: true, expectedStateSha256: 'state-hash' })).toEqual({
      fn: 'red_upsert_person_narrative_record',
      args: { p_person_id: 5, p_source_id: 2, p_record_key: 'R-17', p_tekst: 'bio',
        p_privat: true, p_expected_state_sha256: 'state-hash' },
    });
  });

  it('afviser ufuldstændig record-locator eller hash fail-closed', () => {
    expect(buildPersonNarrativeRecordUpsertCall({ personId: '5', sourceId: 2, recordKey: '',
      tekst: 'bio', privat: false, expectedStateSha256: 'state-hash' })).toBeNull();
    expect(buildPersonNarrativeRecordUpsertCall({ personId: '5', sourceId: 2, recordKey: 'R-17',
      tekst: 'bio', privat: false, expectedStateSha256: '' })).toBeNull();
  });
});

describe('buildRpcCall', () => {
  it('mapper foedt → red_upsert_fakta m. faktatype fødsel', () => {
    const c = { art: 'fakta', subjektType: 'person', subjektId: '7', felt: 'foedt',
                vaerdi: '1671', kildeFritekst: 'DAA' } as const;
    expect(buildRpcCall(c)).toEqual({
      fn: 'red_upsert_fakta',
      args: { p_subjekt_type: 'person', p_subjekt_id: 7, p_faktatype: 'fødsel',
              p_vaerdi: '1671', p_date_raw: '1671', p_date_min: '1671-01-01', p_date_max: '1671-12-31',
              p_date_qualifier: null, p_kilde_fritekst: 'DAA' },
    });
  });
  it('koen → red_set_koen (ikke et fact)', () => {
    const c = { art: 'fakta', subjektType: 'person', subjektId: '7', felt: 'koen', vaerdi: 'mand' } as const;
    expect(buildRpcCall(c)).toEqual({ fn: 'red_set_koen', args: { p_person_id: 7, p_koen: 'mand' } });
  });
  it('navn → faktatype navn, intet date_raw', () => {
    const c = { art: 'fakta', subjektType: 'person', subjektId: '3', felt: 'navn', vaerdi: 'Conrad' } as const;
    expect(buildRpcCall(c)?.args.p_faktatype).toBe('navn');
    expect(buildRpcCall(c)?.args.p_date_raw).toBeUndefined();
  });
  it('FELT_FAKTATYPE har ikke koen (special-case)', () => {
    expect(FELT_FAKTATYPE.koen).toBeUndefined();
  });
  it.each([
    ['daab', 'dåb'], ['begravelse', 'begravelse'], ['floruit', 'floruit'], ['naturalisering', 'naturalisering'],
  ])('%s → red_upsert_fakta m. faktatype %s + p_date_raw', (felt, faktatype) => {
    const c = { art: 'fakta', subjektType: 'person', subjektId: '7', felt, vaerdi: '1680' } as const;
    expect(buildRpcCall(c)).toEqual({
      fn: 'red_upsert_fakta',
      // #564: grænser fra core's datoGraenserFor; floruit får kvalifikatoren 'floruit' (invariant 5).
      args: { p_subjekt_type: 'person', p_subjekt_id: 7, p_faktatype: faktatype, p_vaerdi: '1680', p_date_raw: '1680',
              p_date_min: '1680-01-01', p_date_max: '1680-12-31', p_date_qualifier: felt === 'floruit' ? 'floruit' : null },
    });
  });
});

describe('describeCall', () => {
  it('formatterer fn + pæn JSON', () => {
    const s = describeCall({ fn: 'red_set_koen', args: { p_person_id: 7, p_koen: 'mand' } });
    expect(s).toContain('rpc red_set_koen');
    expect(s).toContain('"p_koen": "mand"');
  });
});

test('redigerOplysning → red_edit_oplysning', () => {
  expect(buildRpcCall({ art: 'redigerOplysning', subjektType: 'person', subjektId: '1',
    assertionId: '100', vaerdi: 'Konrad', kildeFritekst: 'DAA 2018' }))
    .toEqual({ fn: 'red_edit_oplysning',
      args: { p_assertion_id: 100, p_vaerdi: 'Konrad', p_kilde_fritekst: 'DAA 2018' } });
});

test('setKonklusion → red_set_konklusion', () => {
  expect(buildRpcCall({ art: 'setKonklusion', subjektType: 'person', subjektId: '1', assertionId: '100' }))
    .toEqual({ fn: 'red_set_konklusion', args: { p_assertion_id: 100 } });
});

test('setPrivat → red_set_privat', () => {
  expect(buildRpcCall({ art: 'setPrivat', subjektType: 'person', subjektId: '1', payload: { privat: true } }))
    .toEqual({ fn: 'red_set_privat', args: { p_person_id: 1, p_privat: true } });
});

test('sletPerson → red_slet_person', () => {
  expect(buildRpcCall({ art: 'sletPerson', subjektType: 'person', subjektId: '1' }))
    .toEqual({ fn: 'red_slet_person', args: { p_person_id: 1 } });
});

test('oversaetFejl: fortryd af en fortrydelse → dansk (review 37 R37C2-1)', () => {
  expect(oversaetFejl('FORTRYD_AF_FORTRYDELSE')).toBe('En fortrydelse kan ikke selv fortrydes. Gentag i stedet den oprindelige ændring.');
});

test.each(['TypeError: Network request failed', 'TypeError: Failed to fetch'])('oversaetFejl: tabt forbindelse på dansk (%s)', (raa) => {
  expect(oversaetFejl(raa)).toBe('Vi fik intet svar, så vi ved ikke, om ændringen er gemt. Luk, vent et øjeblik, og se efter på siden, før du prøver igen.');
});

test('oversaetFejl: omvendt datointerval → dansk (review 37 D5)', () => {
  expect(oversaetFejl('DATO_INTERVAL_OMVENDT')).toBe('Datoerne er i forkert rækkefølge: den tidligste dato ligger efter den seneste.');
});

test('oversaetFejl: ukendt billedtype → dansk (vocab media_slags, spec 2026-11-25)', () => {
  expect(oversaetFejl('MEDIA_SLAGS_UKENDT: »tegning« er ikke en billedtype')).toBe('Ukendt billedtype — vælg portræt, våben, segl, medalje, gods eller dokument.');
});

test('oversaetFejl: ukendt kvalifikator og ugyldig billedretning → dansk (review 37 blok 3)', () => {
  expect(oversaetFejl('DATO_KVALIFIKATOR_UGYLDIG')).toMatch(/^Ukendt dato-kvalifikator/);
  expect(oversaetFejl('AFBILDET_RETNING_UGYLDIG: et billede kan kun afbilde en person, et gods, et våben, en linje, en familie eller et sted (fik media → fact, rolle «afbildet»)'))
    .toBe('Et billede kan kun afbilde en person, et gods, et våben, en linje, en familie eller et sted.');
});

// #397 »Fra #409«: Postgres' faste engelske tekster ved optaget eller langsom base.
const OPTAGET = 'En anden ændring var i gang samtidig. Prøv igen om lidt. Var du ved at gemme, så genindlæs først og se, hvad der kom med.';
const FOR_LANGSOM = 'Databasen var for længe om at svare. Prøv igen om lidt. Var du ved at gemme, så genindlæs først og se, hvad der kom med.';

test.each([
  ['deadlock detected', OPTAGET],
  ['canceling statement due to lock timeout', OPTAGET],
  ['could not obtain lock on row in relation "relation"', OPTAGET],
  ['canceling statement due to statement timeout', FOR_LANGSOM],
  // mediaDedup og redaktionRead sætter en dansk forklaring og kolon foran Postgres' tekst.
  ['Kunne ikke kontrollere mediebiblioteket: canceling statement due to statement timeout', FOR_LANGSOM],
  ['red_media_interne_felter: canceling statement due to lock timeout', OPTAGET],
])('oversaetFejl: %s → dansk (#397)', (raa, dansk) => {
  expect(oversaetFejl(raa)).toBe(dansk);
});

test.each([
  ['duplicate key value violates unique constraint "x"', 'Findes allerede.'],
  ['FEJL: change_set 12 er allerede fortrudt', 'Denne ændring er allerede fortrudt.'],
  ['PLACE_7B_LAAST: sted 1 er låst', 'Begivenheden er skrevet af en import, der stadig kan fortrydes. Prøv igen senere.'],
])('oversaetFejl: eksisterende oversættelse af %s er uændret (#397)', (raa, dansk) => {
  expect(oversaetFejl(raa)).toBe(dansk);
});

test.each([
  // schema.sql (40001): databasens egen danske samtidighedstekst vises, som den er.
  'faktaenes steder skiftede under kaldet; prøv igen',
  'canceling statement due to user request',
  'noget helt ukendt',
])('oversaetFejl: %s returneres råt (#397)', (raa) => {
  expect(oversaetFejl(raa)).toBe(raa);
});

test('oversaetFejl: rolle-gating → dansk', () => {
  expect(oversaetFejl('Kun redaktion')).toBe('Kræver redaktør-rettigheder.');
});

test('sletOplysning → red_slet_oplysning', () => {
  expect(buildRpcCall({ art: 'sletOplysning', subjektType: 'person', subjektId: '1', assertionId: '100' }))
    .toEqual({ fn: 'red_slet_oplysning', args: { p_assertion_id: 100 } });
});

test('redigerOplysning med dato-felt → inkluderer p_date_raw', () => {
  expect(buildRpcCall({ art: 'redigerOplysning', subjektType: 'person', subjektId: '1',
    assertionId: '100', felt: 'foedt', vaerdi: 'ca. 1644' }))
    .toEqual({ fn: 'red_edit_oplysning', args: { p_assertion_id: 100, p_vaerdi: 'ca. 1644', p_date_raw: 'ca. 1644',
      p_date_min: '1644-01-01', p_date_max: '1644-12-31', p_date_qualifier: 'about' } });
});

test('sletOplysning uden assertionId → null', () => {
  expect(buildRpcCall({ art: 'sletOplysning', subjektType: 'person', subjektId: '1' }))
    .toBeNull();
});

// FJERN "forældre ukendt"-markering (review 26 HIGH 2): tilbagetræk fakta-slottets konklusion via
// red_tilbagetraek_fakta — IKKE red_slet_oplysning (som genopliver markeringen efter Markér→Opdatér→Fjern).
test('tilbagetraekFakta → red_tilbagetraek_fakta m. fact-id', () => {
  expect(buildRpcCall({ art: 'tilbagetraekFakta', subjektType: 'person', subjektId: '210', factId: '55' }))
    .toEqual({ fn: 'red_tilbagetraek_fakta', args: { p_fact_id: 55 } });
});

test('tilbagetraekFakta uden factId → null', () => {
  expect(buildRpcCall({ art: 'tilbagetraekFakta', subjektType: 'person', subjektId: '210' }))
    .toBeNull();
});

test('tilbagetraekFakta med ugyldigt (tomt/ikke-numerisk) factId → null (NaN-guard, review 27)', () => {
  expect(buildRpcCall({ art: 'tilbagetraekFakta', subjektType: 'person', subjektId: '210', factId: '' })).toBeNull();
  expect(buildRpcCall({ art: 'tilbagetraekFakta', subjektType: 'person', subjektId: '210', factId: 'x' })).toBeNull();
});

// Operation A: tilføj oplysning til eksisterende fact (fact-målrettet).
test('tilfoejOplysning → red_tilfoej_oplysning m. fact_id', () => {
  expect(buildRpcCall({ art: 'tilfoejOplysning', subjektType: 'person', subjektId: '1',
    factId: '607', felt: 'titel', vaerdi: 'kammerherre', kildeFritekst: 'DAA' }))
    .toEqual({ fn: 'red_tilfoej_oplysning',
      args: { p_fact_id: 607, p_vaerdi: 'kammerherre', p_kilde_fritekst: 'DAA' } });
});

test('tilfoejOplysning uden factId → null', () => {
  expect(buildRpcCall({ art: 'tilfoejOplysning', subjektType: 'person', subjektId: '1', vaerdi: 'x' }))
    .toBeNull();
});

test('tilfoejOplysning dato-felt → inkluderer p_date_raw', () => {
  expect(buildRpcCall({ art: 'tilfoejOplysning', subjektType: 'person', subjektId: '1',
    factId: '11', felt: 'foedt', vaerdi: 'ca. 1644' }))
    .toEqual({ fn: 'red_tilfoej_oplysning', args: { p_fact_id: 11, p_vaerdi: 'ca. 1644', p_date_raw: 'ca. 1644',
      p_date_min: '1644-01-01', p_date_max: '1644-12-31', p_date_qualifier: 'about' } });
});

test('dato læseren ikke forstår (»s.å.«) → kun p_date_raw, ingen grænser (#564)', () => {
  expect(buildRpcCall({ art: 'redigerOplysning', subjektType: 'person', subjektId: '1',
    assertionId: '100', felt: 'daab', vaerdi: 's.å.' }))
    .toEqual({ fn: 'red_edit_oplysning', args: { p_assertion_id: 100, p_vaerdi: 's.å.', p_date_raw: 's.å.' } });
});

// Operation B: opret nyt distinkt fact (fx ny titel).
test('opretFakta → red_opret_fakta m. faktatype', () => {
  expect(buildRpcCall({ art: 'opretFakta', subjektType: 'person', subjektId: '1',
    felt: 'titel', vaerdi: 'greve', kildeFritekst: 'DAA' }))
    .toEqual({ fn: 'red_opret_fakta',
      args: { p_subjekt_type: 'person', p_subjekt_id: 1, p_faktatype: 'titel', p_vaerdi: 'greve', p_kilde_fritekst: 'DAA' } });
});

test('opretFakta med felt overhoved mapper til red_opret_fakta med faktatype overhoved', () => {
  expect(buildRpcCall({ art: 'opretFakta', subjektType: 'person', subjektId: '1',
    felt: 'overhoved', vaerdi: 'II linje, 1. gren' }))
    .toEqual({ fn: 'red_opret_fakta',
      args: { p_subjekt_type: 'person', p_subjekt_id: 1, p_faktatype: 'overhoved',
        p_vaerdi: 'II linje, 1. gren' } });
});

test('sletRelation → red_slet_relation', () => {
  expect(buildRpcCall({ art: 'sletRelation', subjektType: 'person', subjektId: '1', relationId: '100' }))
    .toEqual({ fn: 'red_slet_relation', args: { p_relation_id: 100 } });
});

test('tilfoejRelation → red_tilfoej_relation fra payload (organisation)', () => {
  expect(buildRpcCall({ art: 'tilfoejRelation', subjektType: 'person', subjektId: '7',
    payload: { objektType: 'organisation', objektId: '5', rolle: 'medlem', periodeRaw: '1700' } }))
    .toEqual({ fn: 'red_tilfoej_relation',
      args: { p_subjekt_id: 7, p_objekt_type: 'organisation', p_objekt_id: 5, p_rolle: 'medlem', p_periode_raw: '1700' } });
});

test.each(['tilfoejRelation', 'gods', 'relation', 'hverv'] as const)('%s med objektType estate afvises (#749)', (art) => {
  expect(buildRpcCall({ art, subjektType: 'person', subjektId: '7',
    payload: { objektType: 'estate', objektId: '3', rolle: 'ejer', periodeRaw: null } })).toBeNull();
});

test('hverv med organisation er uændret (#749)', () => {
  expect(buildRpcCall({ art: 'hverv', subjektType: 'person', subjektId: '7',
    payload: { objektType: 'organisation', objektId: '3', rolle: 'medlem', periodeRaw: null } }))
    .toMatchObject({ fn: 'red_relation' });
});

describe('tilfoejEjerforhold (#749)', () => {
  const payload = { personId: '7', rolle: 'medejer', periodeRaw: ' 1750-1790 ', sourceId: 3, sideTrykt: ' 55 ', citat: ' ejer af gården ' };
  const ch = (subjektId: string, p: Record<string, unknown>) =>
    ({ art: 'tilfoejEjerforhold', subjektType: 'estate', subjektId, payload: p }) as never;
  test('bygger red_tilfoej_ejerforhold med trimmede felter', () => {
    expect(buildRpcCall(ch('12', payload))).toEqual({ fn: 'red_tilfoej_ejerforhold', args: {
      p_person_id: 7, p_estate_id: 12, p_rolle: 'medejer', p_periode_raw: '1750-1790', p_source_id: 3,
      p_side_trykt: '55', p_citat: 'ejer af gården' } });
  });
  test('tom periode og side → null', () => {
    expect(buildRpcCall(ch('12', { ...payload, periodeRaw: ' ', sideTrykt: '' }))?.args)
      .toMatchObject({ p_periode_raw: null, p_side_trykt: null });
  });
  test('tomt citat, id, kilde eller rolle → null', () => {
    expect(buildRpcCall(ch('12', { ...payload, citat: '  ' }))).toBeNull();
    expect(buildRpcCall(ch('12', { ...payload, personId: '' }))).toBeNull();
    expect(buildRpcCall(ch('', payload))).toBeNull();
    expect(buildRpcCall(ch('12', { ...payload, sourceId: null }))).toBeNull();
    expect(buildRpcCall(ch('12', { ...payload, rolle: '' }))).toBeNull();
  });
  test('oversaetFejl bruger godsFejlTekst', () => {
    expect(oversaetFejl('EJERFORHOLD_CITAT_TOMT: bogens ordlyd mangler')).toBe('Bogens ordlyd mangler.');
  });
  test('oversaetFejl: bogens udsagn og ændret-imens, fuld PostgREST-besked (#552)', () => {
    expect(oversaetFejl('RELATION_BOGENS_UDSAGN: Bogens udsagn slettes ikke. Er det læst forkert, rettes det.'))
      .toBe('Bogens udsagn slettes ikke. Er det læst forkert, rettes det.');
    expect(oversaetFejl('STED_AENDRET_IMENS: stedet er ændret af en anden, siden du åbnede det'))
      .toBe('Stedet er ændret af en anden, siden du åbnede det.');
    expect(oversaetFejl('GODS_AENDRET_IMENS: godset er ændret af en anden, siden du åbnede det'))
      .toBe('Godset er ændret af en anden, siden du åbnede det.');
  });
});

test('sletRelation uden relationId → null', () => {
  expect(buildRpcCall({ art: 'sletRelation', subjektType: 'person', subjektId: '1' })).toBeNull();
});

// --- Task 5: familie-cases ---
test('opretUnion → red_opret_union', () => {
  expect(buildRpcCall({ art: 'opretUnion', subjektType: 'person', subjektId: '7',
    payload: { partnerA: '7', partnerB: '1', type: 'vielse', ordinal: 1 } }))
    .toEqual({ fn: 'red_opret_union', args: { p_partner_a: 7, p_partner_b: 1, p_type: 'vielse', p_ordinal: 1 } });
});
test('tilfoejBarn → red_tilfoej_barn', () => {
  expect(buildRpcCall({ art: 'tilfoejBarn', subjektType: 'person', subjektId: '7',
    payload: { familyId: '10', barnId: '3', rolle: 'barn', konfidens: 'sikker' } }))
    .toEqual({ fn: 'red_tilfoej_barn', args: { p_family_id: 10, p_barn_id: 3, p_rolle: 'barn', p_konfidens: 'sikker' } });
});
test('setFamilieKonfidens → red_set_familie_konfidens (NULL ryd)', () => {
  expect(buildRpcCall({ art: 'setFamilieKonfidens', subjektType: 'person', subjektId: '7',
    familyId: '10', personId: '1', rolle: 'partner', konfidens: null }))
    .toEqual({ fn: 'red_set_familie_konfidens', args: { p_family_id: 10, p_person_id: 1, p_rolle: 'partner', p_konfidens: null } });
});
test('sletFamilieLink → red_slet_familie_link', () => {
  expect(buildRpcCall({ art: 'sletFamilieLink', subjektType: 'person', subjektId: '7',
    familyId: '10', personId: '3', rolle: 'barn' }))
    .toEqual({ fn: 'red_slet_familie_link', args: { p_family_id: 10, p_person_id: 3, p_rolle: 'barn' } });
});
test('opretUnion uden påkrævet payload → null', () => {
  expect(buildRpcCall({ art: 'opretUnion', subjektType: 'person', subjektId: '7', payload: { partnerA: '7' } as never })).toBeNull();
});

// --- brugerfund 2026-07-02: søskende-rækkefølge + flyt barn mellem forhold ---
test('setFamilieOrdinal → red_set_familie_ordinal', () => {
  expect(buildRpcCall({ art: 'setFamilieOrdinal', subjektType: 'person', subjektId: '7',
    familyId: '10', personId: '3', rolle: 'barn', ordinal: 5 }))
    .toEqual({ fn: 'red_set_familie_ordinal', args: { p_family_id: 10, p_person_id: 3, p_rolle: 'barn', p_ordinal: 5 } });
});
test('setFamilieOrdinal uden ordinal → null', () => {
  expect(buildRpcCall({ art: 'setFamilieOrdinal', subjektType: 'person', subjektId: '7',
    familyId: '10', personId: '3', rolle: 'barn' })).toBeNull();
});
test('setFamilieType → red_set_familie_type; uden type → null', () => {
  const c = { art: 'setFamilieType', subjektType: 'person', subjektId: '7', familyId: '10' } as const;
  expect(buildRpcCall({ ...c, payload: { type: 'ugift union' } })).toEqual({ fn: 'red_set_familie_type', args: { p_family_id: 10, p_type: 'ugift union' } });
  expect(buildRpcCall(c)).toBeNull();
});
test('flytBarn → red_flyt_barn', () => {
  expect(buildRpcCall({ art: 'flytBarn', subjektType: 'person', subjektId: '7',
    familyId: '10', tilFamilyId: '20', personId: '3', rolle: 'barn' }))
    .toEqual({ fn: 'red_flyt_barn', args: { p_fra_family_id: 10, p_til_family_id: 20, p_barn_id: 3, p_rolle: 'barn' } });
});
test('flytBarn uden tilFamilyId → null', () => {
  expect(buildRpcCall({ art: 'flytBarn', subjektType: 'person', subjektId: '7',
    familyId: '10', personId: '3', rolle: 'barn' })).toBeNull();
});

describe('buildRpcCall opret-arter', () => {
  it('opretPerson → red_opret_person, kun udfyldte args, ingen p_privat', () => {
    const c = { art: 'opretPerson', subjektType: 'person', subjektId: '',
      payload: { navn: 'Conrad', koen: 'mand', levende: false,
                 foedtRaw: '1700', doedRaw: '', titelRaw: 'greve' } } as const;
    expect(buildRpcCall(c)).toEqual({ fn: 'red_opret_person', args: {
      p_navn: 'Conrad', p_koen: 'mand', p_levende: false,
      p_foedt_raw: '1700', p_foedt_date_min: '1700-01-01', p_foedt_date_max: '1700-12-31',
      p_foedt_date_qualifier: null, p_titel_raw: 'greve' } });   // doedRaw='' udeladt; p_privat fjernet
  });
  it('opretPerson uden navn → null', () => {
    expect(buildRpcCall({ art: 'opretPerson', subjektType: 'person', subjektId: '',
      payload: { navn: '' } } as const)).toBeNull();
  });
  it('opretEstate → red_opret_estate', () => {
    expect(buildRpcCall({ art: 'opretEstate', subjektType: 'estate', subjektId: '',
      payload: { navn: 'Brahetrolleborg', slags: 'gård' } } as const))
      .toEqual({ fn: 'red_opret_estate', args: { p_navn: 'Brahetrolleborg', p_slags: 'gård' } });
  });
  it('opretKilde → red_opret_kilde', () => {
    expect(buildRpcCall({ art: 'opretKilde', subjektType: 'source', subjektId: '',
      payload: { titel: 'DAA 2018-20', slags: 'DAA-udgave', ekstern: false } } as const))
      .toEqual({ fn: 'red_opret_kilde', args: { p_titel: 'DAA 2018-20', p_slags: 'DAA-udgave', p_udgave: null, p_ekstern: false, p_aar: null } });
  });
  it('opretKilde sender p_aar (som web)', () => {
    expect(buildRpcCall({ art: 'opretKilde', subjektType: 'source', subjektId: '',
      payload: { titel: 'DAA 1939', udgave: '1939', aar: 1939 } } as never))
      .toEqual({ fn: 'red_opret_kilde', args: { p_titel: 'DAA 1939', p_slags: null, p_udgave: '1939', p_ekstern: false, p_aar: 1939 } });
  });
  it('opretKilde: tom udgave/slags fra OpretSheet sendes som null, ikke tom tekst', () => {
    expect(buildRpcCall({ art: 'opretKilde', subjektType: 'source', subjektId: '',
      payload: { titel: 'Kirkebog', slags: '', udgave: '', ekstern: true } } as never))
      .toEqual({ fn: 'red_opret_kilde', args: { p_titel: 'Kirkebog', p_slags: null, p_udgave: null, p_ekstern: true, p_aar: null } });
  });
  it('opretOrganisation → red_opret_organisation', () => {
    expect(buildRpcCall({ art: 'opretOrganisation', subjektType: 'organisation', subjektId: '',
      payload: { navn: 'Livgarden', slags: 'regiment' } } as const))
      .toEqual({ fn: 'red_opret_organisation', args: { p_navn: 'Livgarden', p_slags: 'regiment' } });
  });
});

describe('buildRpcCall — uploadMedia (mediehåndtering Slice 0g)', () => {
  it('portræt (afbildetPersonId) → red_upload_media med p_afbildet_person_id', () => {
    const c = { art: 'uploadMedia', subjektType: 'person', subjektId: '42',
      payload: { afbildetPersonId: '42', slags: 'foto', titel: 'Portræt', maaPubliceres: true,
        localUri: 'file:///x.jpg', storagePath: 'redaktor/x.jpg', mimeType: 'image/jpeg',
        byteSize: 1234, bredde: 100, hoejde: 120, originalFilnavn: 'x.jpg' } } as const;
    expect(buildRpcCall(c)).toEqual({ fn: 'red_upload_media', args: {
      p_slags: 'foto', p_titel: 'Portræt', p_storage_path: 'redaktor/x.jpg', p_mime: 'image/jpeg',
      p_kunstner: null, p_datering: null, p_byte_size: 1234, p_bredde: 100, p_hoejde: 120, p_original_filnavn: 'x.jpg',
      p_rettigheder_status: 'ukendt', p_maa_publiceres: true, p_sha256: null, p_afbildet_person_id: 42 } });
  });
  it('objekt-foto (objektType/objektId) → red_upload_media med p_objekt_type/p_objekt_id, ingen p_afbildet_person_id', () => {
    const c = { art: 'uploadMedia', subjektType: 'estate', subjektId: '7',
      payload: { objektType: 'estate', objektId: '7', slags: 'foto', titel: 'Godset', maaPubliceres: false,
        localUri: 'file:///y.jpg', storagePath: 'redaktor/y.jpg', mimeType: 'image/jpeg' } } as const;
    const call = buildRpcCall(c);
    expect(call?.fn).toBe('red_upload_media');
    expect(call?.args.p_objekt_type).toBe('estate');
    expect(call?.args.p_objekt_id).toBe(7);
    expect(call?.args.p_afbildet_person_id).toBeUndefined();
  });
  it('mangler titel → null (p_titel har intet DEFAULT i RPC-signaturen)', () => {
    expect(buildRpcCall({ art: 'uploadMedia', subjektType: 'person', subjektId: '42',
      payload: { afbildetPersonId: '42', slags: 'foto', titel: '',
        storagePath: 'redaktor/x.jpg', mimeType: 'image/jpeg' } } as const)).toBeNull();
  });

  it('sender sha256 til red_upload_media og bruger null for gamle payloads', () => {
    const base = { art: 'uploadMedia', subjektType: 'person', subjektId: '42',
      payload: { afbildetPersonId: '42', slags: 'foto', titel: 'Portræt',
        storagePath: 'redaktor/ab/abc-large.jpg', mimeType: 'image/jpeg' } } as const;
    expect(buildRpcCall({ ...base, payload: { ...base.payload, sha256: 'abc123' } })?.args.p_sha256)
      .toBe('abc123');
    expect(buildRpcCall(base)?.args.p_sha256).toBeNull();
  });
});

describe('buildRpcCall — fjernMedia (mediehåndtering Slice 0h)', () => {
  it('fjernMedia → red_fjern_media med p_media_id', () => {
    const c = { art: 'fjernMedia', subjektType: 'person', subjektId: '42', mediaId: '91' } as const;
    expect(buildRpcCall(c)).toEqual({ fn: 'red_fjern_media', args: { p_media_id: 91 } });
  });
  it('mangler mediaId → null', () => {
    expect(buildRpcCall({ art: 'fjernMedia', subjektType: 'person', subjektId: '42' } as const)).toBeNull();
  });
});

test('fortryd → red_fortryd_change_set m. force', () => {
  const c = { art: 'fortryd', subjektType: 'person', subjektId: '7',
              payload: { changeSetId: 12, force: true } } as const;
  expect(buildRpcCall(c)).toEqual({
    fn: 'red_fortryd_change_set', args: { p_change_set_id: 12, p_force: true },
  });
});

test('fortryd uden force-flag → p_force=false', () => {
  const c = { art: 'fortryd', subjektType: 'person', subjektId: '7',
              payload: { changeSetId: 12 } } as const;
  expect(buildRpcCall(c)).toEqual({
    fn: 'red_fortryd_change_set', args: { p_change_set_id: 12, p_force: false },
  });
});

test('fortryd uden changeSetId → null', () => {
  const c = { art: 'fortryd', subjektType: 'person', subjektId: '7', payload: {} } as const;
  expect(buildRpcCall(c)).toBeNull();
});

test('oversaetFejl: allerede fortrudt → dansk (review10 H2, defensiv fallback)', () => {
  expect(oversaetFejl('FEJL: change_set 12 er allerede fortrudt')).toBe('Denne ændring er allerede fortrudt.');
});

test('oversaetFejl: mediededup bruger web-kontraktens præcise tekster før generisk unique', () => {
  expect(oversaetFejl('medie med samme indhold findes allerede (sha256=abc, media_id=91)'))
    .toBe("Billedet findes allerede i biblioteket — brug 'Tilknyt eksisterende' i stedet.");
  expect(oversaetFejl('Mediet er allerede tilknyttet dette subjekt'))
    .toBe('Mediet er allerede tilknyttet dette subjekt.');
});

test('oversaetFejl: en renset ændring (#783)', () => {
  expect(oversaetFejl('FORTRYD_RENSET')).toBe('Kan ikke fortrydes: en tekst i ændringen er fjernet fra loggen.');
  expect(erFortrydKonflikt('FORTRYD_RENSET')).toBe(false);
});

test('erFortrydKonflikt: matcher en statisk kopi af DB-RAISE-teksten (red_fortryd_change_set B9)', () => {
  // Fastlåser regex-adfærden mod et hardkodet eksempel — IKKE en levende kobling til
  // schema.sql/db-migrations.sql. Drifter den faktiske RAISE-tekst, fanger denne test det ikke;
  // hold matchen manuelt i sync (altitude-fund cycle 10).
  expect(erFortrydKonflikt("FEJL: nyere ændring rører fact/{\"id\":1} — afvist (brug force)")).toBe(true);
  expect(erFortrydKonflikt('FEJL: change_set 12 er allerede fortrudt')).toBe(false);
});

describe('buildRpcCall — forældrefamilie (Problem 2)', () => {
  it('foraeldrePaastand → red_tilfoej_foraeldre_paastand med alle valgfrie args', () => {
    expect(buildRpcCall({ art: 'foraeldrePaastand', subjektType: 'person', subjektId: '50',
      payload: { barnId: 50, familyId: 12, sourceId: 3, side: 's.490', citat: 'udg. citat' } })).toEqual({
      fn: 'red_tilfoej_foraeldre_paastand', args: { p_barn_id: 50, p_family_id: 12, p_source_id: 3, p_side: 's.490', p_citat: 'udg. citat' } });
  });
  it('foraeldrePaastand minimal → kun p_barn_id/p_family_id', () => {
    expect(buildRpcCall({ art: 'foraeldrePaastand', subjektType: 'person', subjektId: '50',
      payload: { barnId: 50, familyId: 12 } })).toEqual({ fn: 'red_tilfoej_foraeldre_paastand', args: { p_barn_id: 50, p_family_id: 12 } });
  });
  it('vaelgForaeldre → red_vaelg_foraeldre(p_assertion_id, p_konfidens)', () => {
    expect(buildRpcCall({ art: 'vaelgForaeldre', subjektType: 'person', subjektId: '50',
      payload: { assertionId: 88, konfidens: 'sikker' } })).toEqual({ fn: 'red_vaelg_foraeldre', args: { p_assertion_id: 88, p_konfidens: 'sikker' } });
  });
  it('vaelgForaeldre uden assertion → null', () => {
    expect(buildRpcCall({ art: 'vaelgForaeldre', subjektType: 'person', subjektId: '50', payload: {} } as never)).toBeNull();
  });
});

describe('buildRpcCall — filside fase 1', () => {
  it('opdaterMedia sender kun tilstedeværende felter', () => {
    expect(buildRpcCall({ art: 'opdaterMedia', subjektType: 'media', subjektId: '91', mediaId: '91',
      payload: { titel: '', datering: '1701' } } as never)).toEqual({
      fn: 'red_opdater_media', args: { p_media_id: 91, p_titel: '', p_datering: '1701' },
    });
  });
  it('genopretMedia og mediaRettigheder bygger de nye RPC-kald', () => {
    expect(buildRpcCall({ art: 'genopretMedia', subjektType: 'media', subjektId: '91', mediaId: '91' } as never))
      .toEqual({ fn: 'red_genopret_media', args: { p_media_id: 91 } });
    expect(buildRpcCall({ art: 'mediaRettigheder', subjektType: 'media', subjektId: '91', mediaId: '91',
      payload: { status: 'tilladelse_givet', maaPubliceres: true, gengivelsestilladelse: 'Mail 19/7' } } as never))
      .toEqual({ fn: 'red_set_media_rettigheder', args: {
        p_media_id: 91, p_status: 'tilladelse_givet', p_maa_publiceres: true,
        p_gengivelsestilladelse: 'Mail 19/7',
      } });
  });
  it('uploadMedia fører kunstner/datering/status igennem', () => {
    const call = buildRpcCall({ art: 'uploadMedia', subjektType: 'person', subjektId: '42', payload: {
      afbildetPersonId: 42, slags: 'maleri', titel: 'Portræt', storagePath: 'x.jpg', mimeType: 'image/jpeg',
      kunstner: 'Jens Juel', datering: 'ca. 1780', rettighederStatus: 'public_domain',
    } } as never);
    expect(call?.args).toMatchObject({ p_kunstner: 'Jens Juel', p_datering: 'ca. 1780', p_rettigheder_status: 'public_domain' });
  });
  it('nye domænefejl oversættes', () => {
    expect(oversaetFejl('Kan kun genoprette et fjernet medie')).toContain('kun genoprettes');
    expect(oversaetFejl('Slags kan ikke ryddes')).toBe('Slags kan ikke ryddes.');
  });
});

describe('buildRpcCall — tilknytMedia fase 2', () => {
  it('person står på subjekt-siden af GDPR-hensyn', () => {
    expect(buildRpcCall({ art: 'tilknytMedia', subjektType: 'media', subjektId: '91', mediaId: '91',
      payload: { maalType: 'person', maalId: '7' } } as never)).toEqual({
      fn: 'red_relation', args: {
        p_subjekt_type: 'person', p_subjekt_id: 7, p_objekt_type: 'media', p_objekt_id: 91,
        p_rolle: 'afbildet', p_periode_raw: null,
      },
    });
  });

  it.each(['estate', 'coat_of_arms', 'lineage'] as const)('media står på subjekt-siden for %s', (maalType) => {
    expect(buildRpcCall({ art: 'tilknytMedia', subjektType: 'media', subjektId: '91', mediaId: '91',
      payload: { maalType, maalId: '8' } } as never)).toEqual({
      fn: 'red_relation', args: {
        p_subjekt_type: 'media', p_subjekt_id: 91, p_objekt_type: maalType, p_objekt_id: 8,
        p_rolle: 'afbildet', p_periode_raw: null,
      },
    });
  });

  it('afviser manglende/ugyldige ider og ukendt måltype fail-closed', () => {
    const baseChange = { art: 'tilknytMedia', subjektType: 'media', subjektId: '91', mediaId: '91',
      payload: { maalType: 'person', maalId: '7' } };
    expect(buildRpcCall({ ...baseChange, mediaId: '' } as never)).toBeNull();
    expect(buildRpcCall({ ...baseChange, payload: { ...baseChange.payload, maalId: '' } } as never)).toBeNull();
    expect(buildRpcCall({ ...baseChange, payload: { ...baseChange.payload, maalId: '0' } } as never)).toBeNull();
    expect(buildRpcCall({ ...baseChange, payload: { ...baseChange.payload, maalId: '-1' } } as never)).toBeNull();
    expect(buildRpcCall({ ...baseChange, payload: { ...baseChange.payload, maalId: '9223372036854775808' } } as never)).toBeNull();
    expect(buildRpcCall({ ...baseChange, payload: { ...baseChange.payload, maalType: 'organisation' } } as never)).toBeNull();
  });

  it('bevarer gyldige BIGINT-id-er over JavaScripts sikre heltalsgrænse som strenge', () => {
    expect(buildRpcCall({ art: 'tilknytMedia', subjektType: 'media', subjektId: '91',
      mediaId: '9223372036854775807', payload: { maalType: 'person', maalId: '9007199254740992' } } as never))
      .toMatchObject({ args: { p_subjekt_id: '9007199254740992', p_objekt_id: '9223372036854775807' } });
  });

  it('oversætter red_relation-person-guarden', () => {
    expect(oversaetFejl('afbildet skal gå person→media (person kan ikke stå på objekt-siden — GDPR-gating)'))
      .toBe('En person skal stå på subjekt-siden ved billedtilknytning.');
  });
});

describe('fase 4: erstatMediaFil', () => {
  const base = {
    art: 'erstatMediaFil', subjektType: 'media', subjektId: '7', mediaId: '7',
    payload: {
      localUri: 'file:///large.jpg', storagePath: 'redaktor/ab/s-large.jpg', mimeType: 'image/jpeg',
      byteSize: 3, bredde: 2, hoejde: 1, sha256: 'abc123', originalFilnavn: 'ny.jpg',
      varianter: [{
        tier: 'thumb', uri: 'file:///thumb.jpg', storagePath: 'redaktor/ab/s-thumb.jpg',
        mimeType: 'image/jpeg', byteSize: 1, bredde: 1, hoejde: 1,
      }],
    },
  } as const;

  it('bygger red_erstat_media_fil med metadata-varianter (ALDRIG URI-referencer i args)', () => {
    const call = buildRpcCall(base as never)!;
    expect(call.fn).toBe('red_erstat_media_fil');
    expect(call.args.p_media_id).toBe(7);
    expect(call.args.p_sha256).toBe('abc123');
    expect(call.args.p_varianter).toEqual([{
      tier: 'thumb', storage_path: 'redaktor/ab/s-thumb.jpg', mime: 'image/jpeg',
      byte_size: 1, bredde: 1, hoejde: 1,
    }]);
    expect(JSON.stringify(call.args)).not.toContain('file:///');
  });

  it('afviser manglende mediaId/sha256/sti', () => {
    expect(buildRpcCall({ ...base, mediaId: undefined } as never)).toBeNull();
    expect(buildRpcCall({ ...base, payload: { ...base.payload, sha256: undefined } } as never)).toBeNull();
    expect(buildRpcCall({ ...base, payload: { ...base.payload, storagePath: undefined } } as never)).toBeNull();
  });

  it('dry-run uploader INTET og udfører intet RPC', async () => {
    const performUpload = jest.fn();
    const res = await submitChange(base as never, { dryRun: true }, { performUpload });
    expect(res.dryRun).toBe(true);
    expect(performUpload).not.toHaveBeenCalled();
    expect(rpcEvents).toEqual([]);
  });
});

describe('fase 4: udrensMedia', () => {
  const change = {
    art: 'udrensMedia', subjektType: 'media', subjektId: '9', mediaId: '9',
  } as const;

  it('bygger red_udrens_media', () => {
    expect(buildRpcCall(change as never)).toEqual({ fn: 'red_udrens_media', args: { p_media_id: 9 } });
    expect(buildRpcCall({ ...change, mediaId: undefined } as never)).toBeNull();
  });

  it('dry-run uploader INTET og udfører intet RPC', async () => {
    const performUpload = jest.fn();
    const res = await submitChange(change as never, { dryRun: true }, { performUpload });
    expect(res.dryRun).toBe(true);
    expect(performUpload).not.toHaveBeenCalled();
    expect(rpcEvents).toEqual([]);
  });
});

describe('fase 4: saetPortraet', () => {
  const change = {
    art: 'saetPortraet', subjektType: 'person', subjektId: '5', personId: '5', mediaId: '7',
  } as const;

  it('bygger red_saet_portraet med og uden media (NULL = ryd)', () => {
    expect(buildRpcCall(change as never))
      .toEqual({ fn: 'red_saet_portraet', args: { p_person_id: 5, p_media_id: 7 } });
    expect(buildRpcCall({ ...change, mediaId: undefined } as never))
      .toEqual({ fn: 'red_saet_portraet', args: { p_person_id: 5, p_media_id: null } });
    expect(buildRpcCall({ ...change, subjektId: '', personId: undefined } as never)).toBeNull();
  });

  it('dry-run uploader INTET og udfører intet RPC', async () => {
    const performUpload = jest.fn();
    const res = await submitChange(change as never, { dryRun: true }, { performUpload });
    expect(res.dryRun).toBe(true);
    expect(performUpload).not.toHaveBeenCalled();
    expect(rpcEvents).toEqual([]);
  });
});

describe('fase 4: oversaetFejl', () => {
  it.each([
    ['Kan kun erstatte filen på et klart medie', /kun erstattes på et klart medie/i],
    ['Filen er identisk med den nuværende', /identisk/i],
    ['Kan kun udrense et fjernet medie', /papirkurven/i],
    ['Mediet har tilknytninger og kan ikke udrenses — fjern dem først', /tilknytninger/i],
    ['Mediet er nævnt i narrativer og kan ikke udrenses — redigér omtalerne ud først', /narrativer/i],
    ['Mediet er ikke tilknyttet personen — tilknyt først', /tilknyt/i],
    ['Mediet har rettighedsdokumentation (fakta) og kan ikke udrenses — fjern den først',
      'Mediet har rettighedsdokumentation — fjern den, før det udrenses.'],
    ['Mediet er subjekt for en story og kan ikke udrenses — flyt eller slet storyen først',
      'Mediet bruges som subjekt for en story — flyt eller slet storyen, før det udrenses.'],
    ['Mediet har et tilknyttet narrativ og kan ikke udrenses — slet narrativet først',
      'Mediet har et tilknyttet narrativ — slet narrativet, før det udrenses.'],
    ['Mediet har noter og kan ikke udrenses — fjern dem først',
      'Mediet har noter — fjern dem, før det udrenses.'],
    ['Mediet har forslag i kø og kan ikke udrenses — afvis eller godkend dem først',
      'Mediet har forslag i kø — afvis eller godkend dem, før det udrenses.'],
    ['Mediet kunne ikke udrenses — tilstanden ændrede sig undervejs, prøv igen',
      'Mediet kunne ikke udrenses, fordi tilstanden ændrede sig undervejs — prøv igen.'],
    ['Media 42 findes ikke', /allerede slettet af en anden redaktør/i],
    ['Storage-sti er påkrævet', /storage-sti/i],
    ['sha256 er påkrævet', /sha256/i],
  ])('oversætter %s', (raa, forvent) => {
    expect(oversaetFejl(raa)).toMatch(forvent);
  });
});

describe('buildRpcCall — story/feed_pin (fase 3)', () => {
  it('opretStory → red_opret_story med payload-felter', () => {
    expect(buildRpcCall({ art: 'opretStory', subjektType: 'person', subjektId: '7',
      payload: { tekst: 'En minihistorie.', titel: 'Slaget', haendelseId: 91, dateRaw: '1671' } }))
      .toEqual({ fn: 'red_opret_story', args: {
        p_subjekt_type: 'person', p_subjekt_id: 7, p_tekst: 'En minihistorie.',
        p_titel: 'Slaget', p_haendelse_id: 91, p_fact_id: null, p_relation_id: null,
        p_historical_event_id: null, p_date_min: null, p_date_max: null,
        p_date_qualifier: null, p_date_raw: '1671', p_privat: false,
      } });
    expect(buildRpcCall({ art: 'opretStory', subjektType: 'person', subjektId: '7',
      payload: { tekst: '   ' } })).toBeNull();
  });

  it('redigerStory → red_rediger_story; kræver storyId + tekst', () => {
    expect(buildRpcCall({ art: 'redigerStory', subjektType: 'person', subjektId: '7',
      storyId: 3, payload: { tekst: 'Omskrevet.', privat: true } }))
      .toMatchObject({ fn: 'red_rediger_story',
        args: { p_story_id: 3, p_tekst: 'Omskrevet.', p_privat: true } });
    expect(buildRpcCall({ art: 'redigerStory', subjektType: 'person', subjektId: '7',
      payload: { tekst: 'x' } })).toBeNull();
  });

  it('setStoryStatus validerer mod de fire koder', () => {
    expect(buildRpcCall({ art: 'setStoryStatus', subjektType: 'person', subjektId: '7',
      storyId: 3, storyStatus: 'publiceret' }))
      .toEqual({ fn: 'red_set_story_status', args: { p_story_id: 3, p_status: 'publiceret' } });
    expect(buildRpcCall({ art: 'setStoryStatus', subjektType: 'person', subjektId: '7',
      storyId: 3, storyStatus: 'udgivet' as never })).toBeNull();
  });

  it('sletStory / setStoryKilder / setFeedPin / fjernFeedPin', () => {
    expect(buildRpcCall({ art: 'sletStory', subjektType: 'person', subjektId: '7', storyId: 3 }))
      .toEqual({ fn: 'red_slet_story', args: { p_story_id: 3 } });
    expect(buildRpcCall({ art: 'setStoryKilder', subjektType: 'person', subjektId: '7',
      storyId: 3, kilder: [{ sourceId: 2, side: '112' }, { sourceId: 5 }] }))
      .toEqual({ fn: 'red_set_story_kilder', args: { p_story_id: 3,
        p_kilder: [{ source_id: 2, side: '112' }, { source_id: 5, side: null }] } });
    expect(buildRpcCall({ art: 'setStoryKilder', subjektType: 'person', subjektId: '7',
      storyId: 3 })).toBeNull();
    expect(buildRpcCall({ art: 'setFeedPin', subjektType: 'person', subjektId: '7',
      kortNoegle: 'portrait:12', handling: 'pin' }))
      .toEqual({ fn: 'red_set_feed_pin', args: { p_kort_noegle: 'portrait:12', p_handling: 'pin' } });
    expect(buildRpcCall({ art: 'setFeedPin', subjektType: 'person', subjektId: '7',
      kortNoegle: '  ', handling: 'pin' })).toBeNull();
    expect(buildRpcCall({ art: 'fjernFeedPin', subjektType: 'person', subjektId: '7',
      kortNoegle: 'portrait:12' }))
      .toEqual({ fn: 'red_fjern_feed_pin', args: { p_kort_noegle: 'portrait:12' } });
  });
});

describe('review 37 M10: id-parsing og fejlkode (paritet med web)', () => {
  it('sletRelation afviser ugyldigt/for stort id, accepterer bigint som streng', () => {
    const base = { art: 'sletRelation', subjektType: 'person', subjektId: '1' } as const;
    expect(buildRpcCall({ ...base, relationId: '0' } as never)).toBeNull();
    expect(buildRpcCall({ ...base, relationId: '12abc' } as never)).toBeNull();
    expect(buildRpcCall({ ...base, relationId: '' } as never)).toBeNull();
    expect(buildRpcCall({ ...base, relationId: '9223372036854775808' } as never)).toBeNull();
    expect(buildRpcCall({ ...base, relationId: '9223372036854775807' } as never))
      .toEqual({ fn: 'red_slet_relation', args: { p_relation_id: '9223372036854775807' } });
  });

  it('fjernMedia afviser ugyldigt id', () => {
    const base = { art: 'fjernMedia', subjektType: 'media', subjektId: '9' } as const;
    expect(buildRpcCall({ ...base, mediaId: '9' } as never)).toEqual({ fn: 'red_fjern_media', args: { p_media_id: 9 } });
    expect(buildRpcCall({ ...base, mediaId: '-3' } as never)).toBeNull();
    expect(buildRpcCall({ ...base, mediaId: 'x' } as never)).toBeNull();
    expect(buildRpcCall({ ...base } as never)).toBeNull();
  });

  it('submitChange bevarer error.code på RPC-fejl', async () => {
    // eslint-disable-next-line @typescript-eslint/no-require-imports
    const { supabase } = require('../../lib/supabase') as { supabase: { rpc: jest.Mock } };
    supabase.rpc.mockReturnValueOnce(Object.assign(Promise.resolve({ data: null, error: { message: 'nej', code: '42501' } }), { setHeader() { return this; } }));
    await expect(submitChange({ art: 'sletRelation', subjektType: 'person', subjektId: '1', relationId: '5' } as never,
      { dryRun: false })).rejects.toMatchObject({ message: 'nej', code: '42501' });
  });
});

// #558: dekoration, dødsårsag, klosterindgang, tilnavn og adling (spejl af web). Tekst og dato er to ting: teksten går i
// p_vaerdi, en valgfri dato i p_date_raw med grænser fra core's datoGraenserFor. Teksten sendes aldrig som p_date_raw.
describe('buildRpcCall — #558 de fem ekstra oplysningstyper', () => {
  const { datoGraenserFor } = jest.requireActual('@daa/core');
  const g = datoGraenserFor('1801', 'dekoration');
  const grGraenser = { p_date_raw: '1801', p_date_min: g.min, p_date_max: g.max, p_date_qualifier: g.qualifier };

  it('FELT_FAKTATYPE kender de fem', () => {
    expect(g).not.toBeNull();
    expect(FELT_FAKTATYPE).toMatchObject({
      dekoration: 'dekoration', doedsaarsag: 'dødsårsag', klosterindgang: 'klosterindgang', tilnavn: 'tilnavn', adling: 'adling',
    });
  });

  it('dekoration bruger red_opret_fakta (aldrig upsert), tekst i p_vaerdi, dato med grænser', () => {
    expect(buildRpcCall({ art: 'opretFakta', subjektType: 'person', subjektId: '7', felt: 'dekoration',
      vaerdi: 'Elefantordenen (opdigtet)', payload: { dateRaw: '1801' }, kildeFritekst: 'kilde' })).toEqual({
      fn: 'red_opret_fakta', args: { p_subjekt_type: 'person', p_subjekt_id: 7, p_faktatype: 'dekoration',
        p_vaerdi: 'Elefantordenen (opdigtet)', ...grGraenser, p_kilde_fritekst: 'kilde' },
    });
  });

  it('uden dato sendes ingen p_date_*', () => {
    const c = buildRpcCall({ art: 'opretFakta', subjektType: 'person', subjektId: '7', felt: 'dekoration',
      vaerdi: 'Opdigtet orden', payload: { dateRaw: '  ' } });
    expect(c!.args).toEqual({ p_subjekt_type: 'person', p_subjekt_id: 7, p_faktatype: 'dekoration', p_vaerdi: 'Opdigtet orden' });
    expect(Object.keys(c!.args).some((k) => k.startsWith('p_date'))).toBe(false);
  });

  it.each([['doedsaarsag', 'dødsårsag'], ['klosterindgang', 'klosterindgang'], ['adling', 'adling']])(
    '%s: red_upsert_fakta med tekst + dato adskilt', (felt, faktatype) => {
      expect(buildRpcCall({ art: 'fakta', subjektType: 'person', subjektId: '7', felt,
        vaerdi: 'Opdigtet tekst', payload: { dateRaw: '1801' } })).toEqual({
        fn: 'red_upsert_fakta', args: { p_subjekt_type: 'person', p_subjekt_id: 7, p_faktatype: faktatype,
          p_vaerdi: 'Opdigtet tekst', ...grGraenser },
      });
    });

  it('tilnavn har ingen dato, selv om en payload-dato følger med', () => {
    expect(buildRpcCall({ art: 'fakta', subjektType: 'person', subjektId: '7', felt: 'tilnavn',
      vaerdi: 'den Lange', payload: { dateRaw: '1801' } })).toEqual({
      fn: 'red_upsert_fakta', args: { p_subjekt_type: 'person', p_subjekt_id: 7, p_faktatype: 'tilnavn', p_vaerdi: 'den Lange' },
    });
  });

  it('tilføj til eksisterende fact: tekst i p_vaerdi, dato med grænser', () => {
    expect(buildRpcCall({ art: 'tilfoejOplysning', subjektType: 'person', subjektId: '7', factId: '55', felt: 'dekoration',
      vaerdi: 'Opdigtet orden', payload: { dateRaw: '1801' } })).toEqual({
      fn: 'red_tilfoej_oplysning', args: { p_fact_id: 55, p_vaerdi: 'Opdigtet orden', ...grGraenser },
    });
  });

  it('redigér: kun tekst ændres, den uændrede dato sendes med (tabes ikke)', () => {
    expect(buildRpcCall({ art: 'redigerOplysning', subjektType: 'person', subjektId: '7', assertionId: '9', felt: 'adling',
      vaerdi: 'Ny tekst', payload: { dateRaw: '1801' } })).toEqual({
      fn: 'red_edit_oplysning', args: { p_assertion_id: 9, p_vaerdi: 'Ny tekst', ...grGraenser },
    });
  });

  it('redigér med tomt datofelt sender ingen dato (databasen beholder den gamle)', () => {
    const c = buildRpcCall({ art: 'redigerOplysning', subjektType: 'person', subjektId: '7', assertionId: '9', felt: 'adling',
      vaerdi: 'Ny tekst', payload: { dateRaw: '' } });
    expect(c).toEqual({ fn: 'red_edit_oplysning', args: { p_assertion_id: 9, p_vaerdi: 'Ny tekst' } });
  });

  it('teksten bliver aldrig til p_date_raw, heller ikke for et felt uden datoformular', () => {
    const c = buildRpcCall({ art: 'redigerOplysning', subjektType: 'person', subjektId: '7', assertionId: '9', felt: 'doedsaarsag',
      vaerdi: 'Opdigtet sygdom' });
    expect(c!.args).toEqual({ p_assertion_id: 9, p_vaerdi: 'Opdigtet sygdom' });
  });

  it('en dato, læseren ikke forstår, sendes uden grænser', () => {
    const c = buildRpcCall({ art: 'opretFakta', subjektType: 'person', subjektId: '7', felt: 'adling',
      vaerdi: 'Opdigtet', payload: { dateRaw: 's.å.' } });
    expect(c!.args.p_date_raw).toBe('s.å.');
    expect(c!.args.p_date_min).toBeUndefined();
  });
});

describe('buildRpcCall — flytFaktaSted (#775)', () => {
  it('bygger red_flyt_fakta_sted med literal args', () => {
    expect(buildRpcCall({ art: 'flytFaktaSted', subjektType: 'place', subjektId: '202',
      payload: { factIds: ['90311'], tilId: '202', navneform: 'Kapellet', detalje: null } } as never)).toEqual({
      fn: 'red_flyt_fakta_sted',
      args: { p_fact_ids: [90311], p_til: 202, p_navneform: 'Kapellet', p_detalje: null },
    });
  });
  it('ugyldigt id, tom liste eller over 200 fakta → null', () => {
    const base = { art: 'flytFaktaSted', subjektType: 'place', subjektId: '202' };
    expect(buildRpcCall({ ...base, payload: { factIds: ['x'], tilId: '202', navneform: null, detalje: null } } as never)).toBeNull();
    expect(buildRpcCall({ ...base, payload: { factIds: [], tilId: '202', navneform: null, detalje: null } } as never)).toBeNull();
    expect(buildRpcCall({ ...base, payload: { factIds: ['1'], tilId: '0', navneform: null, detalje: null } } as never)).toBeNull();
    expect(buildRpcCall({ ...base, payload: { factIds: Array.from({ length: 201 }, (_, i) => String(i + 1)), tilId: '2', navneform: null, detalje: null } } as never)).toBeNull();
  });
  it('PLACE-fejl oversættes til dansk', () => {
    expect(oversaetFejl('PLACE_7B_LAAST: noget')).toMatch(/import/);
    expect(oversaetFejl('PLACE_RELATIV: x')).toMatch(/relativ henvisning/);
  });
  it('PLACE_DETALJE_KONFLIKT og PLACE_DETALJE_UDENFOR_ORDLYD oversættes som på web', () => {
    expect(oversaetFejl('PLACE_DETALJE_KONFLIKT: x')).toBe('Detaljen kan ikke forenes med en eksisterende navneform.');
    expect(oversaetFejl('PLACE_DETALJE_UDENFOR_ORDLYD: x')).toBe('Detaljen skal stå i navneformen. Vælg et udsnit af ordlyden.');
  });
});

describe('buildRpcCall — tilfoejEmbede (#552)', () => {
  const payload = { organisationId: '900002', rolle: ' formand ', periodeRaw: ' ', naevntSom: false,
    sourceId: 900003, sideTrykt: '', citat: ' Formand for rådet. ' };
  const byg = (p: Record<string, unknown>) => buildRpcCall({ art: 'tilfoejEmbede', subjektType: 'person', subjektId: '900001', payload: p });

  it('sender alle otte argumenter; tom periode og side bliver null', () => {
    expect(byg(payload)).toEqual({ fn: 'red_tilfoej_embede', args: { p_person_id: 900001, p_organisation_id: 900002,
      p_rolle: 'formand', p_periode_raw: null, p_naevnt_som: false, p_source_id: 900003, p_side_trykt: null,
      p_citat: 'Formand for rådet.' } });
    expect(byg({ ...payload, periodeRaw: '1900-1910', naevntSom: true, sideTrykt: '12' })?.args)
      .toMatchObject({ p_periode_raw: '1900-1910', p_naevnt_som: true, p_side_trykt: '12' });
  });
  it('uden organisation, rolle, kilde eller ordlyd bygges intet kald', () => {
    for (const felt of ['organisationId', 'rolle', 'sourceId', 'citat']) expect(byg({ ...payload, [felt]: '' })).toBeNull();
  });
});
