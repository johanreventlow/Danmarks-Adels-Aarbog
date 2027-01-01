import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { rpcSvar } from '../../test/rpcSvar';
import {
  GemtUdenSvarFejl, UafklaretFejl, hentMinHandling, medNoegle, nyHandling,
} from '../handling';
import { submitChange, type Change } from '../redaktionWrite';
import { executeUdrens } from '../mediaUdrens';
import { executePurgeOprydning, executeSletHelt } from '../personPurge';
import { supabase } from '../../supabase';
import { performUpload } from '../mediaUpload';

vi.mock('../../supabase', () => ({
  supabase: { rpc: vi.fn(), auth: { onAuthStateChange: vi.fn() } },
}));
vi.mock('../mediaUpload', () => ({ performUpload: vi.fn() }));

const rpc = supabase.rpc as unknown as ReturnType<typeof vi.fn>;
const R = { dryRun: false, role: 'redaktion' };
const UAFKLARET = 'Vi fik intet svar, så vi ved ikke, om ændringen er gemt. Hent siden igen, og se efter, før du prøver igen.';
const GEMT = 'Ændringen er gemt, men svaret gik tabt. Hent siden igen, før du fortsætter, så den ikke bliver lavet to gange.';
const FORRIGE = 'Din forrige ændring blev gemt, selv om svaret gik tabt. Hent igen, og ret derfra.';
const LOGGET_UD = 'Du er logget ud. Ændringen er ikke gemt.';
const SE_EFTER = 'Du er logget ud. Se efter, om ændringen er gemt.';

// Modulet husker pr. nøgle og pr. mål på tværs af tests: hver test får sit eget mål.
let nr = 900001;
const konklusion = (id = String(nr++)): Change => ({ art: 'setKonklusion', subjektType: 'person', subjektId: id, assertionId: '900001' });
const OK = { data: null, error: null, status: 200 };
const TABT = { data: null, error: { message: 'TypeError: Failed to fetch', code: '' }, status: 0 };
const opslag = (antal: number) => ({ data: { saet: [], antal }, error: null, status: 200 });
const haenger = () => rpcSvar(new Promise<typeof OK>(() => {}));

/** Skrivekald tages fra `skriv` i rækkefølge; opslag fra `find`. */
function baner(skriv: unknown[], find: unknown[] = []) {
  const s = [...skriv];
  const f = [...find];
  rpc.mockImplementation((fn: string) => {
    if (fn === 'red_min_handling') {
      const svar = f.shift();
      return svar instanceof Promise ? svar : Promise.resolve(svar);
    }
    const svar = s.shift();
    return svar instanceof Promise ? svar : rpcSvar(svar);
  });
}
const kald = () => rpc.mock.calls.map((k) => k[0] as string);
const opslagAntal = () => kald().filter((fn) => fn === 'red_min_handling').length;
const headere = () => rpc.mock.results
  .map((r) => (r.value as { headere?: Record<string, string> }).headere?.['x-daa-handling'])
  .filter((v) => v !== undefined);

const variant = (tier: string) => ({
  tier, file: new Blob(), storagePath: `eksempel/${tier}.jpg`, mimeType: 'image/jpeg', byteSize: 1, bredde: 1, hoejde: 1,
});
const upload = (): Change => ({ art: 'uploadMedia', subjektType: 'person', subjektId: String(nr++), payload: {
  slags: 'portraet', titel: 'Eksempel', storagePath: 'eksempel/large.jpg', mimeType: 'image/jpeg', file: new Blob(),
  varianter: [variant('thumb'), variant('medium')],
} });

// Alle arter, der skrives i ét kald, delt efter om kalderen kan undvære svaret. Listerne skrives ud her (og udledes ikke af
// koden), så en art, der flyttes mellem grupperne, gør netop dens række rød. Flertrinsarter og personsletningen har egne tests.
type Raekke = [art: Change['art'], rpcNavn: string, felter: Record<string, unknown>];
const M = '900001';
const LINK = { familyId: M, personId: M, rolle: 'barn' };
const sted = (felter: Record<string, unknown>) => ({ subjektType: 'place', ...felter });
const KLARER_SIG_UDEN_SVAR: Raekke[] = [
  ['redigerOplysning', 'red_edit_oplysning', { assertionId: M, vaerdi: 'Eksempel' }],
  ['retLaesefejl', 'red_ret_ocr_paastand', { assertionId: M, payload: { forventet: {}, ny: {} } }],
  ['sletOplysning', 'red_slet_oplysning', { assertionId: M }],
  ['setKonklusion', 'red_set_konklusion', { assertionId: M }],
  ['setPrivat', 'red_set_privat', { payload: { privat: true } }],
  ['setLevende', 'red_set_levende', { payload: { levende: true } }],
  ['sletRelation', 'red_slet_relation', { relationId: M }],
  ['relation', 'red_relation', { payload: { objektType: 'family', objektId: 900001, rolle: 'eksempel' } }],
  ['setFamilieKonfidens', 'red_set_familie_konfidens', { ...LINK, konfidens: 'sikker' }],
  ['setFamilieType', 'red_set_familie_type', { familyId: M, payload: { type: 'ugift union' } }],
  ['sletFamilieLink', 'red_slet_familie_link', LINK],
  ['sletFamilie', 'red_slet_familie', { familyId: M }],
  ['redigerStory', 'red_rediger_story', { storyId: 900001, payload: { tekst: 'Eksempel' } }],
  ['setStoryStatus', 'red_set_story_status', { storyId: 900001, storyStatus: 'klar' }],
  ['setStoryKilder', 'red_set_story_kilder', { storyId: 900001, kilder: [] }],
  ['sletStory', 'red_slet_story', { storyId: 900001 }],
  ['saetEstate', 'red_saet_estate', { subjektType: 'estate', payload: { navn: 'Eksempelgård', slags: 'gård' } }],
  ['placerSted', 'red_placer_sted', sted({ placeId: M, lat: 55.5, lon: 10.5, sikkerhed: 'sikker' })],
  ['retSted', 'red_ret_sted', sted({ placeId: M, payload: { navn: 'Eksempelby', type: null, parentId: null } })],
  ['sletSted', 'red_slet_sted', sted({ placeId: M })],
  ['fjernSammeSom', 'red_fjern_samme_som', { relationId: M }],
  ['fjernIkkeSammeSom', 'red_fjern_ikke_samme_som', { relationId: M }],
  ['tilbagetraekFakta', 'red_tilbagetraek_fakta', { factId: M }],
  ['fortryd', 'red_fortryd_change_set', { payload: { changeSetId: M } }],
  ['tilfoejEmbede', 'red_tilfoej_embede', { payload: { organisationId: 900002, rolle: 'ridder', naevntSom: false, sourceId: 7, citat: 'opdigtet' } }],
  ['tilfoejNavneform', 'red_tilfoej_navneform', { subjektType: 'lineage', vaerdi: 'Prøveflet', kildeSourceId: 7 }],
  ['retEmbede', 'red_ret_embede', { relationId: M, payload: { rolle: 'ridder', naevntSom: true, forventet: {} } }],
  ['retEjerforhold', 'red_ret_ejerforhold', { relationId: M, payload: { rolle: 'ejer', periodeRaw: '' } }],
];
const SKAL_BRUGE_SVARET: Raekke[] = [
  ['opretPerson', 'red_opret_person', { payload: { navn: 'Eksempel' } }],
  ['opretKilde', 'red_opret_kilde', { subjektType: 'source', payload: { titel: 'Opdigtet bog' } }],
  ['opretVaaben', 'red_opret_vaaben', { subjektType: 'coat_of_arms', payload: { beskrivelse: 'En opdigtet stjerne' } }],
  ['opretEstate', 'red_opret_estate', { subjektType: 'estate', payload: { navn: 'Eksempelgård' } }],
  ['opretSted', 'red_opret_sted', sted({ payload: { navn: 'Eksempelby', type: null, parentId: null } })],
  ['opretStory', 'red_opret_story', { payload: { tekst: 'Eksempel' } }],
  ['opretUnion', 'red_opret_union', { payload: { partnerA: 900001, partnerB: 900002, type: 'aegteskab' } }],
  ['tilfoejBarn', 'red_tilfoej_barn', { payload: { familyId: 900001, barnId: 900002 } }],
  ['tilfoejPartner', 'red_tilfoej_partner', { payload: { familyId: 900001, personId: 900002 } }],
  ['flytBarn', 'red_flyt_barn', { ...LINK, tilFamilyId: '900002' }],
  ['tilfoejOplysning', 'red_tilfoej_oplysning', { factId: M, vaerdi: 'Eksempel' }],
  ['opretFakta', 'red_opret_fakta', { felt: 'titel', vaerdi: 'Eksempel' }],
  ['fakta', 'red_set_koen', { felt: 'koen', vaerdi: 'mand' }],
  ['markerForaeldreUkendt', 'red_upsert_fakta', { vaerdi: 'forælder ukendt' }],
  ['narrativ', 'red_upsert_narrativ', { vaerdi: 'Eksempel' }],
  ['hverv', 'red_relation', { payload: { objektType: 'family', objektId: 900001, rolle: 'eksempel' } }],
  ['gods', 'red_relation', { payload: { objektType: 'family', objektId: 900001, rolle: 'eksempel' } }],
  ['tilfoejRelation', 'red_tilfoej_relation', { payload: { objektType: 'family', objektId: 900001, rolle: 'eksempel' } }],
  ['sletMediaRelationUdenEvidens', 'red_slet_medierelation_uden_evidens', { relationId: M }],
  ['sletPerson', 'red_slet_person', {}],
  ['rensNavnILog', 'red_rens_navn_i_log', { payload: { steder: ['eksempel'] } }],
  ['sammeSom', 'red_samme_som', { payload: { aliasId: 900001, objektId: 900002 } }],
  ['ikkeSammeSom', 'red_ikke_samme_som', { payload: { aId: 900001, bId: 900002 } }],
  ['publicerPersoner', 'red_publicer_personer', { payload: { personIds: [900001] } }],
  ['publicerUdgave', 'red_publicer_udgave', { subjektType: 'source' }],
  ['foraeldrePaastand', 'red_tilfoej_foraeldre_paastand', { payload: { barnId: 900001, familyId: 900002 } }],
  ['vaelgForaeldre', 'red_vaelg_foraeldre', { payload: { assertionId: 900001 } }],
  ['sammenlaegEstate', 'red_sammenlaeg_estate', { subjektType: 'estate', payload: { tilId: 899999 } }],
  ['hoererUnder', 'red_hoerer_under', { subjektType: 'estate', payload: { gaardId: 900001, majoratId: 900002, sourceId: 7, citat: 'opdigtet' } }],
  ['tilfoejEjerforhold', 'red_tilfoej_ejerforhold', { subjektType: 'estate', payload: { personId: 900001, sourceId: 7, rolle: 'ejer', citat: 'opdigtet' } }],
  ['sammenlaegSted', 'red_sammenlaeg_sted', sted({ payload: { fraId: '900001', tilId: '900002', detalje: null, opslag: false } })],
  ['flytFaktaSted', 'red_flyt_fakta_sted', sted({ payload: { factIds: [M], tilId: '900002', navneform: null, detalje: null } })],
  ['retNavneformDetalje', 'red_ret_navneform_detalje', sted({ payload: { navneformId: M, detalje: null } })],
  ['placerGods', 'red_placer_gods', { subjektType: 'estate', estateId: M, lat: 55.5, lon: 10.5, sikkerhed: 'sikker' }],
  ['haendelseStatus', 'red_set_haendelse_status', { haendelseId: 900001, status: 'skjult' }],
  ['setFeedPin', 'red_set_feed_pin', { kortNoegle: 'eksempel:1', handling: 'pin' }],
  ['fjernFeedPin', 'red_fjern_feed_pin', { kortNoegle: 'eksempel:1' }],
  ['opdaterMedia', 'red_opdater_media', { mediaId: M, payload: { titel: 'Eksempel' } }],
  ['genopretMedia', 'red_genopret_media', { mediaId: M }],
  ['mediaRettigheder', 'red_set_media_rettigheder', { mediaId: M, payload: { status: 'ukendt' } }],
  ['mediaFakta', 'red_upsert_fakta', { mediaId: M, payload: { faktatype: 'datering', vaerdi: '1701' } }],
  ['tilknytMedia', 'red_relation', { mediaId: M, payload: { maalType: 'person', maalId: M } }],
  ['fjernMedia', 'red_fjern_media', { mediaId: M }],
  ['saetPortraet', 'red_saet_portraet', { personId: M, mediaId: M }],
  ['saetVaaben', 'red_saet_vaaben', { ejerType: 'lineage', ejerId: M, vaabenId: M }],
  ['saetVaabenmaerke', 'red_saet_vaabenmaerke', { vaabenId: M, mediaId: M }],
];
const aendring = (art: Change['art'], felter: Record<string, unknown>) =>
  ({ art, subjektType: 'person', subjektId: String(nr++), ...felter }) as Change;

beforeEach(() => { vi.resetAllMocks(); });
afterEach(() => { vi.useRealTimers(); });

describe('nøglen', () => {
  it('nyHandling giver en ny uuid, og medNoegle sætter headeren', () => {
    expect(nyHandling()).toMatch(/^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/);
    expect(nyHandling()).not.toBe(nyHandling());
    const svar = rpcSvar(OK);
    expect(medNoegle(svar, 'n-1')).toBe(svar);
    expect(svar.headere).toEqual({ 'x-daa-handling': 'n-1' });
  });

  it('hentMinHandling spørger red_min_handling med nøglen', async () => {
    rpc.mockReturnValue(Promise.resolve(opslag(2)));
    await expect(hentMinHandling('n-2')).resolves.toEqual({ saet: [], antal: 2 });
    expect(rpc).toHaveBeenCalledWith('red_min_handling', { p_noegle: 'n-2' });
  });

  it('noegle_sendes_paa_alle_trin', async () => {
    baner([{ data: 900001, error: null }, OK, OK, OK]);
    const res = await submitChange(upload(), R);
    expect(kald()).toEqual(['red_upload_media', 'red_registrer_media_variant', 'red_registrer_media_variant', 'red_bekraeft_media_upload']);
    expect(headere()).toEqual([res.noegle, res.noegle, res.noegle, res.noegle]);
  });

  it('given_noegle_genbruges', async () => {
    baner([OK, OK]);
    const a = await submitChange(konklusion(), { ...R, noegle: 'min-noegle' });
    const b = await submitChange(konklusion(), { ...R, noegle: 'min-noegle' });
    expect([a.noegle, b.noegle]).toEqual(['min-noegle', 'min-noegle']);
    expect(headere()).toEqual(['min-noegle', 'min-noegle']);
  });

  it('forslag får hverken header eller opslag', async () => {
    rpc.mockResolvedValue(TABT);
    await expect(submitChange(konklusion(), { dryRun: false, role: 'medlem' })).rejects.toThrow('Failed to fetch');
    expect(kald()).toEqual(['red_suggest']);
  });
});

describe('tabt svar', () => {
  it('intet_svar_men_gemt', async () => {
    vi.useFakeTimers();
    baner([haenger()], [opslag(1)]);
    const loefte = submitChange(konklusion(), R);
    await vi.advanceTimersByTimeAsync(29_999);
    expect(opslagAntal()).toBe(0);
    await vi.advanceTimersByTimeAsync(1);
    await expect(loefte).resolves.toMatchObject({ dryRun: false, direkte: true, svarTabt: true, result: undefined });
    expect(rpc).toHaveBeenLastCalledWith('red_min_handling', { p_noegle: (await loefte).noegle });
  });

  it('netvaerksfejl_med_tom_kode', async () => {
    baner([TABT], [opslag(1)]);
    await expect(submitChange(konklusion(), R)).resolves.toMatchObject({ svarTabt: true });
  });

  it.each([502, 503, 504, 520, 599])('gateway_%i_uden_kode', async (status) => {
    baner([{ data: null, error: { message: '<html>', code: '' }, status }], [opslag(1)]);
    await expect(submitChange(konklusion(), R)).resolves.toMatchObject({ svarTabt: true });
  });

  it.each([400, 500, 600, undefined])('status %s uden kode er ikke et tabt svar', async (status) => {
    baner([{ data: null, error: { message: 'nej', code: '' }, status }]);
    await expect(submitChange(konklusion(), R)).rejects.toThrow('nej');
    expect(opslagAntal()).toBe(0);
  });

  it('tabt_svar_paa_andet_kald_er_uafklaret', async () => {
    baner([OK, TABT], [opslag(1)]);
    const c = konklusion();
    await submitChange(c, { ...R, noegle: 'to-kald' });
    await expect(submitChange(c, { ...R, noegle: 'to-kald' })).rejects.toThrow(new UafklaretFejl(UAFKLARET));
  });

  it('opret_med_tabt_svar', async () => {
    baner([TABT], [opslag(1)]);
    const loefte = submitChange({ art: 'opretPerson', subjektType: 'person', subjektId: '', payload: { navn: 'Eksempel' } }, R);
    await expect(loefte).rejects.toBeInstanceOf(GemtUdenSvarFejl);
    await expect(loefte).rejects.toThrow(GEMT);
  });

  it('flytFaktaSted bruger svaret og meldes som gemt uden svar', async () => {
    baner([TABT], [opslag(1)]);
    await expect(submitChange({ art: 'flytFaktaSted', subjektType: 'place', subjektId: String(nr++),
      payload: { factIds: ['900001'], tilId: '900002', navneform: null, detalje: null } } as Change, R))
      .rejects.toBeInstanceOf(GemtUdenSvarFejl);
  });

  it.each(KLARER_SIG_UDEN_SVAR)('%s (%s): fundet i databasen er handlingen gemt, selv uden svar', async (art, rpcNavn, felter) => {
    baner([TABT], [opslag(1)]);
    await expect(submitChange(aendring(art, felter), R)).resolves.toMatchObject({ dryRun: false, direkte: true, svarTabt: true, result: undefined });
    expect(kald()).toEqual([rpcNavn, 'red_min_handling']);
  });

  it.each(SKAL_BRUGE_SVARET)('%s (%s): fundet i databasen meldes som gemt uden svar, for kalderen mangler svaret', async (art, rpcNavn, felter) => {
    baner([TABT], [opslag(1)]);
    const loefte = submitChange(aendring(art, felter), R);
    await expect(loefte).rejects.toBeInstanceOf(GemtUdenSvarFejl);
    await expect(loefte).rejects.toThrow(GEMT);
    expect(kald()).toEqual([rpcNavn, 'red_min_handling']);
  });

  it('opslag_haenger', async () => {
    vi.useFakeTimers();
    baner([TABT], [new Promise(() => {})]);
    const forventet = expect(submitChange(konklusion(), R)).rejects.toThrow(new UafklaretFejl(UAFKLARET));
    await vi.advanceTimersByTimeAsync(10_000);
    await forventet;
  });

  it('intet_svar_og_intet_fundet', async () => {
    baner([TABT], [opslag(0)]);
    const loefte = submitChange(konklusion(), R);
    await expect(loefte).rejects.toBeInstanceOf(UafklaretFejl);
    await expect(loefte).rejects.toThrow(UAFKLARET);
  });

  it('opslag_fejler', async () => {
    baner([TABT], [{ data: null, error: { message: 'boom' }, status: 500 }]);
    await expect(submitChange(konklusion(), R)).rejects.toThrow(new UafklaretFejl(UAFKLARET));
  });

  it('databasefejl_slaas_ikke_op', async () => {
    baner([{ data: null, error: { message: 'X_FEJL: nej', code: 'P0001', details: 'd', hint: 'h' }, status: 504 }]);
    await expect(submitChange(konklusion(), R)).rejects.toMatchObject({ message: 'X_FEJL: nej', code: 'P0001', details: 'd', hint: 'h' });
    expect(opslagAntal()).toBe(0);
  });

  it('flertrinsarter slås ikke op', async () => {
    baner([{ data: 900001, error: null }, OK, TABT, OK]);
    await expect(submitChange(upload(), R)).rejects.toBeInstanceOf(UafklaretFejl);
    baner([TABT]);
    await expect(submitChange({ art: 'udrensMedia', subjektType: 'media', subjektId: '900001', mediaId: '900001' }, R))
      .rejects.toBeInstanceOf(UafklaretFejl);
    expect(opslagAntal()).toBe(0);
  });

  // De øvrige flertrinsarter (upload og udrensning står ovenfor). Opslaget ville finde ét sæt, hvis det blev sendt.
  it.each<Raekke>([
    ['erstatMediaFil', 'red_erstat_media_fil', { subjektType: 'media', mediaId: M, payload: {
      file: new Blob(), storagePath: 'eksempel/ny.jpg', mimeType: 'image/jpeg', byteSize: 1, bredde: 1, hoejde: 1,
      sha256: 'a'.repeat(64), originalFilnavn: 'ny.jpg', varianter: [variant('thumb')] } }],
    ['narrativRecord', 'red_publicer_person_narrative_record', { payload: {
      action: 'publish', sourceId: 1, recordKey: 'X-1', expectedStateSha256: 'a'.repeat(64) } }],
    ['fortrydNarrativPublicering', 'red_fortryd_person_narrative_publication_event', { payload: {
      eventId: '00000000-0000-4000-8000-000000000001', expectedStateSha256: 'a'.repeat(64) } }],
  ])('%s (%s): et tabt svar er uafklaret, og handlingen slås ikke op', async (art, fn, felter) => {
    baner([TABT], [opslag(1)]);
    await expect(submitChange({ art, subjektType: 'person', subjektId: M, ...felter } as Change, R))
      .rejects.toBeInstanceOf(UafklaretFejl);
    expect(kald()).toEqual([fn]);
  });

  it('personsletningen sender den rå fejl videre', async () => {
    baner([TABT, TABT]);
    await expect(submitChange({ art: 'sletPersonHelt', subjektType: 'person', subjektId: '900001',
      payload: { previewSha256: 'a'.repeat(64) } }, R)).rejects.toThrow('TypeError: Failed to fetch');
    await expect(submitChange({ art: 'kvitterPersonPurgeFil', subjektType: 'storage', subjektId: '',
      payload: { bucket: 'media', sti: 'eksempel.jpg' } }, R)).rejects.toThrow('TypeError: Failed to fetch');
    expect(opslagAntal()).toBe(0);
  });
});

describe('PT409 efter et uafklaret forsøg', () => {
  const konflikt = { data: null, error: { message: 'STED_AENDRET_IMENS: nej', code: 'PT409' }, status: 409 };

  it('pt409_efter_uafklaret', async () => {
    baner([TABT, konflikt, konflikt], [opslag(0), opslag(1)]);
    const c = konklusion();
    await expect(submitChange(c, { ...R, noegle: 'gammel-409' })).rejects.toBeInstanceOf(UafklaretFejl);
    await expect(submitChange(c, R)).rejects.toThrow(FORRIGE);
    expect(rpc).toHaveBeenLastCalledWith('red_min_handling', { p_noegle: 'gammel-409' });
    // Husket nøgle er brugt: næste konflikt er en almindelig konflikt.
    await expect(submitChange(c, R)).rejects.toThrow('STED_AENDRET_IMENS: nej');
    expect(opslagAntal()).toBe(2);
  });

  it('placerSted slås op på stedet, og forklaringen er stadig en konflikt (PT409)', async () => {
    baner([TABT, konflikt], [opslag(0), opslag(1)]);
    const id = String(nr++);
    const c: Change = { art: 'placerSted', subjektType: 'place', subjektId: id, placeId: id, lat: 55.5, lon: 10.5, sikkerhed: 'sikker' };
    await expect(submitChange(c, { ...R, noegle: 'sted-409' })).rejects.toBeInstanceOf(UafklaretFejl);
    await expect(submitChange(c, R)).rejects.toMatchObject({ message: FORRIGE, code: 'PT409' });
    expect(rpc).toHaveBeenLastCalledWith('red_min_handling', { p_noegle: 'sted-409' });
  });

  it('uden fund, eller ved fejlet opslag, står den oprindelige fejl', async () => {
    baner([TABT, konflikt, konflikt], [opslag(0), opslag(0), { data: null, error: { message: 'boom' }, status: 500 }]);
    const c = konklusion();
    await expect(submitChange(c, R)).rejects.toBeInstanceOf(UafklaretFejl);
    await expect(submitChange(c, R)).rejects.toThrow('STED_AENDRET_IMENS: nej');
    await expect(submitChange(c, R)).rejects.toThrow('STED_AENDRET_IMENS: nej');
  });

  it('en skrivning, der findes efter tabt svar, glemmer også den gamle nøgle', async () => {
    baner([TABT, TABT, konflikt], [opslag(0), opslag(1)]);
    const c = konklusion();
    await expect(submitChange(c, R)).rejects.toBeInstanceOf(UafklaretFejl);
    await expect(submitChange(c, R)).resolves.toMatchObject({ svarTabt: true });
    await expect(submitChange(c, R)).rejects.toThrow('STED_AENDRET_IMENS: nej');
    expect(opslagAntal()).toBe(2);
  });

  it('en bekræftet skrivning på samme mål glemmer den gamle nøgle', async () => {
    baner([TABT, OK, konflikt], [opslag(0)]);
    const c = konklusion();
    await expect(submitChange(c, R)).rejects.toBeInstanceOf(UafklaretFejl);
    await submitChange(c, R);
    await expect(submitChange(c, R)).rejects.toThrow('STED_AENDRET_IMENS: nej');
    expect(opslagAntal()).toBe(1);
  });
});

describe('brugerskift', () => {
  it('brugerskift_midt_i_upload', async () => {
    let aktuel = true;
    vi.mocked(performUpload).mockImplementation(async () => { aktuel = false; });
    await expect(submitChange(upload(), { ...R, erAktuel: () => aktuel })).rejects.toThrow(LOGGET_UD);
    expect(rpc).not.toHaveBeenCalled();
  });

  it('skifter brugeren efter første RPC, registreres ingen varianter', async () => {
    let aktuel = true;
    rpc.mockImplementation(() => { aktuel = false; return rpcSvar({ data: 900001, error: null }); });
    await expect(submitChange(upload(), { ...R, erAktuel: () => aktuel })).rejects.toThrow(SE_EFTER);
    expect(kald()).toEqual(['red_upload_media']);
  });

  it('tabt svar efter brugerskift slås ikke op', async () => {
    let aktuel = true;
    rpc.mockImplementation(() => { aktuel = false; return rpcSvar(TABT); });
    await expect(submitChange(konklusion(), { ...R, erAktuel: () => aktuel })).rejects.toThrow(SE_EFTER);
    expect(kald()).toEqual(['red_set_konklusion']);
  });

  it('en delskrivning med samme nøgle efter et bekræftet kald siger, at der skal ses efter', async () => {
    baner([OK]);
    await submitChange(konklusion(), { ...R, noegle: 'delt' });
    await expect(submitChange(konklusion(), { ...R, noegle: 'delt', erAktuel: () => false })).rejects.toThrow(SE_EFTER);
  });

  it('personsletningen er sendt: et skift før oprydningen siger, at der skal ses efter', async () => {
    let aktuel = true;
    const deps = {
      submit: vi.fn(async () => { aktuel = false; return { dryRun: false }; }),
      listOutbox: vi.fn(), removeObjects: vi.fn(), objectAbsent: vi.fn(),
    };
    await expect(executeSletHelt({ personId: '900001', previewSha256: 'a'.repeat(64), ...R, erAktuel: () => aktuel }, deps))
      .rejects.toThrow(SE_EFTER);
    expect(deps.listOutbox).not.toHaveBeenCalled();
  });

  it('udrensning fjerner ingen filer efter et brugerskift', async () => {
    let aktuel = true;
    const removeObjects = vi.fn(async () => { aktuel = false; return { error: null }; });
    const submit = vi.fn(async () => ({ dryRun: false, result: { stier: [{ bucket: 'a', sti: '1' }, { bucket: 'b', sti: '2' }] } }));
    await expect(executeUdrens({ mediaId: '900001', ...R, erAktuel: () => aktuel }, { submit, removeObjects }))
      .rejects.toThrow(SE_EFTER);
    expect(removeObjects).toHaveBeenCalledTimes(1);
  });

  it.each(['listOutbox', 'removeObjects', 'objectAbsent', 'submit'] as const)(
    'oprydningen stopper, når brugeren skifter under %s', async (trin) => {
      let aktuel = true;
      const skift = <T,>(navn: string, svar: T) => vi.fn(async () => { if (navn === trin) aktuel = false; return svar; });
      const deps = {
        listOutbox: skift('listOutbox', [{ bucket: 'media', sti: '1' }, { bucket: 'media', sti: '2' }]),
        removeObjects: skift('removeObjects', { data: [], error: null }),
        objectAbsent: skift('objectAbsent', true),
        submit: skift('submit', { dryRun: false }),
      };
      await expect(executePurgeOprydning({ ...R, erAktuel: () => aktuel }, deps)).rejects.toThrow(trin === 'listOutbox' ? LOGGET_UD : SE_EFTER);
      const raekke = ['listOutbox', 'removeObjects', 'objectAbsent', 'submit'] as const;
      for (const senere of raekke.slice(raekke.indexOf(trin) + 1)) expect(deps[senere]).not.toHaveBeenCalled();
      if (trin === 'submit') expect(deps.submit).toHaveBeenCalledTimes(1);
    });
});

describe('sletning og øvetilstand', () => {
  // Hver slettearts egne id-felter. `v === undefined` er »mangler«.
  const P = { subjektType: 'person', subjektId: '900001' };
  const LINK = { art: 'sletFamilieLink', ...P, rolle: 'barn' };
  const ID_FELTER: [string, (v: string | undefined) => object][] = [
    ['sletOplysning', (v) => ({ art: 'sletOplysning', ...P, assertionId: v })],
    ['sletRelation', (v) => ({ art: 'sletRelation', ...P, relationId: v })],
    ['sletMediaRelationUdenEvidens', (v) => ({ art: 'sletMediaRelationUdenEvidens', ...P, relationId: v })],
    ['sletPerson', (v) => ({ art: 'sletPerson', subjektType: 'person', subjektId: v ?? '' })],
    ['sletFamilieLink familyId', (v) => ({ ...LINK, familyId: v, personId: '900002' })],
    ['sletFamilieLink personId', (v) => ({ ...LINK, familyId: '900002', personId: v })],
    ['sletFamilie', (v) => ({ art: 'sletFamilie', ...P, familyId: v })],
    // storyId er typet som tal; en tom eller manglende værdi prøves, som den er.
    ['sletStory', (v) => ({ art: 'sletStory', ...P, storyId: v ? Number(v) : v })],
    ['fjernMedia', (v) => ({ art: 'fjernMedia', ...P, mediaId: v })],
    ['fjernSammeSom', (v) => ({ art: 'fjernSammeSom', ...P, relationId: v })],
    ['fjernIkkeSammeSom', (v) => ({ art: 'fjernIkkeSammeSom', ...P, relationId: v })],
    ['tilbagetraekFakta', (v) => ({ art: 'tilbagetraekFakta', ...P, factId: v })],
    ['fortryd', (v) => ({ art: 'fortryd', ...P, payload: { changeSetId: v } })],
  ];
  const kaster = async (c: object) => {
    for (const role of ['redaktion', 'medlem']) {
      await expect(submitChange(c as Change, { dryRun: false, role })).rejects.toThrow('Ufuldstændig ændring');
    }
    expect(rpc).not.toHaveBeenCalled();
  };

  it.each(ID_FELTER)('slet_uden_gyldigt_id_kaster: %s', async (_navn, lav) => {
    for (const v of [undefined, '', 'x', '-1', '0', '1.5']) await kaster(lav(v));
  });

  // Nøglen er en tekst, ikke et tal: kun en tom eller manglende nøgle er ugyldig.
  it('slet_uden_gyldigt_id_kaster: fjernFeedPin', async () => {
    for (const kortNoegle of [undefined, '', '  ']) await kaster({ art: 'fjernFeedPin', ...P, kortNoegle });
  });

  it.each([
    { art: 'sletPerson', subjektType: 'person', subjektId: '-1' },
    { art: 'sletOplysning', subjektType: 'person', subjektId: '900001', assertionId: 'x' },
  ] as const)('$art med et ugyldigt id sendes ikke som NaN', async (c) => {
    await expect(submitChange(c, R)).rejects.toThrow('Ufuldstændig ændring');
    expect(rpc).not.toHaveBeenCalled();
  });

  it('oevetilstand_sender_intet', async () => {
    await expect(submitChange(upload(), { dryRun: true, role: 'redaktion' })).resolves.toMatchObject({ dryRun: true });
    expect(rpc).not.toHaveBeenCalled();
    expect(performUpload).not.toHaveBeenCalled();
  });
});

describe('pladsholderen for et navnløst gods', () => {
  it('sendes aldrig som navn', async () => {
    await expect(submitChange({ art: 'saetEstate', subjektType: 'estate', subjektId: '900001', payload: { navn: '(uden navn)', slags: 'gård' } }, R)).rejects.toThrow();
    expect(rpc).not.toHaveBeenCalled();
  });
});
