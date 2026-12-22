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
