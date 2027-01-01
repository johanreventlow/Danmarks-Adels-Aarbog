// @vitest-environment jsdom
// #883: bogens tekst i »Slet helt«. Alle navne og tekster er opdigtede.
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, expect, it, vi } from 'vitest';
import { SletHeltDialog } from '../SletHeltDialog';
import type { BogFund, BogKontrol, BogUddrag, Bogtekst, KildetekstPreview, PostUdenProfil, PurgePreview, UdenProfil } from '../../data/personPurge';
import { GemtUdenSvarFejl, UafklaretFejl } from '../../data/handling';
vi.mock('../../supabase', () => ({ supabase: { rpc: vi.fn() } }));
afterEach(cleanup);

const bog = (o: Partial<Bogtekst> = {}): Bogtekst => ({ lister: [{ source_id: 5, egne_poster: 1, andres_poster: 2 }], kontrol: [], bliver: [],
  aabne_importer: [], aabne_koersler: [], plan_sha256: 'c'.repeat(64), ...o });
const preview = (b?: Bogtekst, o: Partial<PurgePreview> = {}): PurgePreview => ({
  person_id: 1791, navn: 'Zaxaria Malurthøj', sha256: 'a'.repeat(64), steder: {}, familier_slettes: [], familier_bevares: [], blokeringer: [],
  advarsler: [], til_kontrol: [], levende_bruger: false, ...(b ? { bogtekst: b } : {}), ...o });
const linje = (o: Partial<BogKontrol> = {}): BogKontrol => ({ grund: 'navn_staar_stadig', source_id: 5, side: '12', source_record_id: 'post-1',
  tabel: 'private.source_observation', pk: { id: 'obs-1' }, kolonne: 'verbatim_text', steder: [{ fra: 4, til: 12 }], kan_daekkes: true, ...o });
const uddrag = async (fund: BogFund[]): Promise<BogUddrag[]> => fund.map((f) => f.fra == null
  ? { ...f, foer: '', sted: 'hele teksten om Zaxaria', efter: '', afkortet: false }
  : { ...f, foer: 'Søn: ', sted: 'Zaxaria', efter: ', kusk.', afkortet: false });
const daekPreview = (o: Partial<KildetekstPreview> = {}): KildetekstPreview => ({ ...bog({ lister: [{ source_id: 5, egne_poster: 0, andres_poster: 1 }] }), sha256: 'd'.repeat(64), ...o });

function setup(forhaand: PurgePreview | PurgePreview[] = preview(bog()), ekstra: Record<string, unknown> = {}) {
  const alle = Array.isArray(forhaand) ? forhaand : [forhaand];
  const loadPreview = vi.fn().mockResolvedValue(alle[alle.length - 1]);
  for (const p of alle.slice(0, -1)) loadPreview.mockResolvedValueOnce(p);
  const props = { personId: '1791', navn: 'Zaxaria', dryRun: false, loadPreview,
    loadNavnILog: vi.fn().mockResolvedValue({ soegt: true, navne: ['Zaxaria'], antal: 0, fund: [] }),
    execute: vi.fn().mockResolvedValue({ kind: 'completed' }), daek: vi.fn().mockResolvedValue({ dryRun: false }),
    loadKildetekstPreview: vi.fn().mockResolvedValue(daekPreview()), loadUddrag: vi.fn(uddrag), loadUdenProfil: vi.fn().mockResolvedValue([]),
    kildeNavn: (id: number | string) => (String(id) === '5' ? 'DAA 1901' : `Kilde ${id}`), onDeleted: vi.fn(), onClose: vi.fn(), ...ekstra };
  render(<SletHeltDialog {...props} />);
  return props;
}
const sletKnap = () => screen.getByRole('button', { name: 'Slet helt (kan ikke fortrydes)' }) as HTMLButtonElement;
const skrivId = async () => fireEvent.change(await screen.findByLabelText('Personens id'), { target: { value: '1791' } });
const radio = (navn: string | RegExp) => screen.getByRole('radio', { name: navn }) as HTMLInputElement;
const radioer = () => screen.queryAllByRole('radio').map((r) => r.closest('label')!.textContent!.trim());
const vis = async (nr = 1) => {
  fireEvent.click(await screen.findByRole('button', { name: `Vis teksten i linje ${nr}` }));
  await waitFor(() => expect((screen.getAllByRole('radio')[0]!.closest('fieldset') as HTMLFieldSetElement).disabled).toBe(false));
};
const seDaekning = () => fireEvent.click(screen.getByRole('button', { name: 'Se hvad der dækkes i linje 1' }));
const bekraeft = async () => {
  const gruppe = await screen.findByRole('group', { name: 'Bekræft dækningen' });
  const knap = within(gruppe).getByRole('button', { name: 'Ja, dæk teksten' }) as HTMLButtonElement;
  await waitFor(() => expect(within(gruppe).queryByText(/Henter forhåndsvisning/)).toBeNull());
  return { gruppe, knap };
};
it('en post, der hører til en anden profil, siger det, også uden et sted at dække', async () => {
  setup(preview(bog({ kontrol: [linje({ grund: 'anden_profil', tabel: undefined, pk: undefined, kolonne: undefined, steder: undefined, kan_daekkes: false })] })));
  expect(await screen.findByText(/hører til en anden profil/)).toBeTruthy();
  // Bogen er godkendt til sletning; det er profilen, der er en anden.
  expect(screen.queryByText(/Teksten er ikke fra en bog, der er godkendt til sletning/)).toBeNull();
  expect(radioer()).toEqual([]);
  await skrivId(); expect(sletKnap().disabled).toBe(true);
  fireEvent.click(screen.getByRole('checkbox', { name: 'Jeg har set, at teksten bliver stående i linje 1' }));
  expect(sletKnap().disabled).toBe(false);
});
it.each([[1, /Én udgivet import kan ikke længere fortrydes/], [3, /3 udgivne importer kan ikke længere fortrydes/]])('siger før sletningen, at %i importer ikke kan fortrydes bagefter', async (antal, tekst) => {
  setup(preview(bog({ importer_lukkes: antal })));
  expect(await screen.findByText(tekst)).toBeTruthy();
});
it.each([[0], [undefined]])('siger intet om importer, når tallet er %s', async (antal) => {
  setup(preview(bog({ importer_lukkes: antal })));
  await screen.findByRole('heading', { name: 'Bogens tekst' });
  expect(screen.queryByText(/kan ikke længere fortrydes/)).toBeNull();
});
it('siger det også, når kun bogens tekst dækkes', async () => {
  setup(preview(bog({ kontrol: [linje()] })), { loadKildetekstPreview: vi.fn().mockResolvedValue(daekPreview({ importer_lukkes: 2 })) });
  await vis(); fireEvent.click(radio('Dæk stedet')); seDaekning();
  const { gruppe } = await bekraeft();
  expect(within(gruppe).getByText(/2 udgivne importer kan ikke længere fortrydes/)).toBeTruthy();
});
it('en grund, siden ikke kender, vises som en sætning og ikke som en kode', async () => {
  setup(preview(bog({ kontrol: [linje({ grund: 'helt_ny_grund' })] })));
  expect(await screen.findByText(/Siden kender ikke grunden/)).toBeTruthy();
  expect(document.body.textContent).not.toContain('helt_ny_grund');
});
const IKKE_FUNDET = 'Søgningen finder ikke stavefejl, kælenavne, navne skrevet sammen med et andet ord og navne delt på andre måder end med bindestreg eller linjeskift. Den søger kun i bøger, der er godkendt til sletning af tekst, så andre bøger, også citater fra dem, kan stadig nævne personen.';

it('uden feltet bogtekst er der intet om bogens tekst, og sletningen kræver kun id', async () => {
  setup(preview()); await skrivId();
  expect(screen.queryByText(/bogens tekst/i)).toBeNull(); expect(screen.queryByText(IKKE_FUNDET)).toBeNull();
  expect(sletKnap().disabled).toBe(false);
});
it('viser antal poster pr. bog, hvad der bliver stående, og at resten ikke kan findes igen', async () => {
  setup(preview(bog({ bliver: [{ source_id: 9, poster: 1 }] })));
  await screen.findByText('Bogens tekst dækkes i 3 poster');
  expect(screen.getByText(/1 af personens egne og 2 af andres/)).toBeTruthy();
  expect(screen.getByText('DAA 1901: 1 egen, 2 andres')).toBeTruthy();
  expect(screen.getByText('Teksten i Kilde 9 bliver stående')).toBeTruthy();
  expect(screen.getByText('Det, der står tilbage i bogens tekst, kan ikke findes igen, når profilen er slettet.')).toBeTruthy();
  // Også med en tom kontrolliste står der, hvad søgningen ikke finder.
  expect(screen.getByText(IKKE_FUNDET)).toBeTruthy();
});
it.each([
  ['navn_staar_stadig', {}, ['Lad den stå', 'Dæk stedet', 'Dæk hele posten, også det om andre']],
  ['omtale_uden_klausul', {}, ['Lad den stå', 'Dæk stedet', 'Dæk hele posten, også det om andre']],
  ['rettet_uden_binding', { steder: undefined }, ['Lad den stå', 'Dæk hele posten, også det om andre']],
  ['ligner_ikke_bundet', { tabel: 'private.source_record_occurrence', source_record_id: undefined }, ['Lad den stå', 'Dæk stedet']],
  ['ubundet_person', { persona_id: 'pers-1' }, ['Lad den stå', 'Dæk teksten om den ubundne person']],
  ['tidligere_koblet', { persona_id: 'pers-1' }, ['Lad den stå', 'Dæk teksten om personen']],
  // Personens stykke i en andens post: også et stykke, redaktøren selv markerer, eller hele posten, selv om databasen ikke kender et sted.
  ['stykke_i_andens_post', {}, ['Lad den stå', 'Dæk stedet', 'Dæk det stykke, jeg markerer', 'Dæk hele posten, også det om andre']],
  ['stykke_i_andens_post', { steder: undefined }, ['Lad den stå', 'Dæk det stykke, jeg markerer', 'Dæk hele posten, også det om andre']],
  ['anden_laesning', { steder: undefined }, ['Lad den stå', 'Dæk det stykke, jeg markerer', 'Dæk hele posten, også det om andre']],
  ['bygger_paa_stykket', { tabel: 'private.interpretation', kolonne: 'value', source_record_id: undefined, steder: [] }, ['Lad den stå', 'Dæk hele feltet']],
  // En andens persona kan ikke vælges, og hendes post kan ikke dækkes hel herfra; det enkelte sted med personens navn kan.
  ['anden_profil', {}, ['Lad den stå', 'Dæk stedet']],
  ['anden_profil', { steder: undefined }, ['Lad den stå']],
  ['overskrift', {}, ['Lad den stå', 'Dæk hele feltet']],
  ['overskrift_kopi', { tabel: 'public.lineage', steder: undefined }, ['Lad den stå', 'Dæk hele feltet']],
  ['biografi_aendret', { tabel: 'public.narrative' }, ['Lad den stå', 'Dæk stedet', 'Dæk hele feltet']],
  ['biografi_uden_binding', { tabel: 'public.narrative', steder: [{ fra: 1, til: 2 }, { fra: 5, til: 9 }] }, ['Lad den stå', 'Dæk sted 1 af 2', 'Dæk sted 2 af 2', 'Dæk hele feltet']],
  ['haendelse_uden_position', { tabel: 'public.haendelse' }, ['Lad den stå', 'Dæk stedet', 'Dæk hele feltet']],
  ['aeldre_udgave', { tabel: 'public.change_event', pk: { tabel: 'narrative', id: 3 }, steder: undefined }, ['Lad den stå', 'Dæk hele feltet']],
  ['andens_note', {}, ['Lad den stå', 'Dæk stedet', 'Dæk hele feltet']],
  ['anden_oplysning', { steder: [] }, ['Lad den stå', 'Dæk hele feltet']],
] as const)('%s giver netop sine valg', async (grund, o, valg) => {
  setup(preview(bog({ kontrol: [linje({ grund, ...o } as Partial<BogKontrol>)] })));
  await screen.findByRole('radio', { name: 'Lad den stå' });
  expect(radioer()).toEqual(valg);
});
it.each([
  ['fri_tekst', { tabel: 'public.note', kolonne: 'indhold', source_id: undefined }, /rettes, hvor de er skrevet/],
  ['navn_for_almindeligt', { antal: 14, tabel: undefined }, /14 steder.*ikke set efter/],
  ['intet_navn', { source_id: undefined, tabel: undefined }, /intet navn at søge efter/],
  ['navn_ikke_soegt', { antal: 2, source_id: undefined, tabel: undefined }, /ikke søgt på forbogstaver og romertal i navnet \(2\)/],
] as const)('%s er kun oplysning og skal ikke besvares', async (grund, o, tekst) => {
  setup(preview(bog({ kontrol: [{ ...linje({ source_record_id: undefined, kan_daekkes: false }), grund, ...o } as BogKontrol] })));
  await screen.findByText(tekst); expect(screen.queryByRole('radio')).toBeNull();
  await skrivId(); expect(sletKnap().disabled).toBe(false);
});
it('en biografi uden kilde kan kun vises og har et link til den', async () => {
  setup(preview(bog({ kontrol: [{ grund: 'biografi_uden_binding', tabel: 'public.narrative', pk: { id: 8 }, kolonne: 'tekst', steder: [{ fra: 0, til: 7 }], kan_daekkes: false }] })));
  await screen.findByText(/har ingen kilde og kan ikke dækkes her/);
  expect(screen.queryByRole('radio')).toBeNull();
  expect(screen.getByRole('link', { name: 'Åbn biografien' }).getAttribute('href')).toBe('/redaktion/narrative/8');
  expect(screen.getByRole('button', { name: 'Vis teksten i linje 1' })).toBeTruthy();
});
const GAMMEL: BogKontrol = { grund: 'aeldre_udgave', tabel: 'public.change_event', pk: { tabel: 'narrative', id: 3 }, kolonne: 'tekst', antal: 2, kan_daekkes: false };
const SET = /^Jeg har set, at teksten bliver stående i linje \d+$/;
const setFelt = () => screen.getByRole('checkbox', { name: 'Jeg har set, at teksten bliver stående i linje 1' }) as HTMLInputElement;
it('en ældre udgave af en biografi uden kilde har ingen valg, men skal ses og krydses af, før der kan slettes', async () => {
  const p = setup(preview(bog({ kontrol: [GAMMEL] })));
  await screen.findByText('En ældre udgave af en biografi uden kilde kan nævne personen. Den ligger kun i ændringsloggen og kan ikke dækkes her, heller ikke ved at rette biografien. En fortrydelse kan bringe teksten tilbage.');
  expect(screen.queryByText(/Ret den, hvor den er skrevet/)).toBeNull();
  expect(screen.queryByRole('radio')).toBeNull();
  // Den gamle udgave kan høre til en slettet biografi, så der er intet link at følge.
  expect(screen.queryByRole('link', { name: 'Åbn biografien' })).toBeNull();
  await skrivId(); expect(sletKnap().disabled).toBe(true);
  expect(screen.getByText('1 linje på kontrollisten mangler et svar, før du kan slette.')).toBeTruthy();
  // Krydset kan først sættes, når teksten er vist.
  expect(setFelt().disabled).toBe(true);
  fireEvent.click(screen.getByRole('button', { name: 'Vis teksten i linje 1' }));
  await waitFor(() => expect(setFelt().disabled).toBe(false));
  fireEvent.click(setFelt()); expect(sletKnap().disabled).toBe(false);
  fireEvent.click(setFelt()); expect(sletKnap().disabled).toBe(true);
  expect(p.daek).not.toHaveBeenCalled(); expect(p.loadKildetekstPreview).not.toHaveBeenCalled();
});
it('krydset huskes for en uændret linje efter en dækning, men ikke for en ændret', async () => {
  const kontrol = (antal: number) => [linje(), GAMMEL, { ...GAMMEL, pk: { tabel: 'narrative', id: 4 }, antal }];
  setup([preview(bog({ kontrol: kontrol(2) })), preview(bog({ kontrol: kontrol(3).slice(1) }), { sha256: 'b'.repeat(64) })]);
  fireEvent.click(await screen.findByRole('button', { name: 'Vis teksten i de næste 3 linjer' }));
  await waitFor(() => expect(screen.getAllByRole('checkbox', { name: SET }).every((c) => !(c as HTMLInputElement).disabled)).toBe(true));
  for (const c of screen.getAllByRole('checkbox', { name: SET })) fireEvent.click(c);
  fireEvent.click(radio('Dæk stedet')); seDaekning(); fireEvent.click((await bekraeft()).knap);
  await screen.findByText('1 linje på kontrollisten mangler et svar, før du kan slette.');
  expect((screen.getAllByRole('checkbox', { name: SET }) as HTMLInputElement[]).map((c) => c.checked)).toEqual([true, false]);
});
it('den nuværende biografi uden kilde kræver hverken svar eller kryds', async () => {
  setup(preview(bog({ kontrol: [{ grund: 'biografi_uden_binding', tabel: 'public.narrative', pk: { id: 8 }, kolonne: 'tekst', kan_daekkes: false }] })));
  await screen.findByText('Biografien har ingen kilde og kan ikke dækkes her. Ret den, hvor den er skrevet.');
  expect(screen.queryByRole('checkbox', { name: SET })).toBeNull();
  await skrivId(); expect(sletKnap().disabled).toBe(false);
});
const IKKE_GODKENDT = /Teksten er ikke fra en bog, der er godkendt til sletning, og kan ikke dækkes her\./;
const logLinje = (tabel: string, o: Partial<BogKontrol> = {}) => linje({ grund: 'aeldre_udgave', tabel: 'public.change_event', pk: { tabel, id: 3 },
  kolonne: tabel === 'haendelse' ? 'klausul' : 'vaerdi_tekst', steder: undefined, source_record_id: undefined, side: undefined, ...o });
it.each(['haendelse', 'assertion', 'note', 'narrative'])('en loglinje fra %s, der kan dækkes, har valgene, også uden kilde', async (tabel) => {
  setup(preview(bog({ kontrol: [logLinje(tabel, { source_id: undefined, kan_daekkes: true })] })));
  await screen.findByRole('radio', { name: 'Lad den stå' });
  expect(radioer()).toEqual(['Lad den stå', 'Dæk hele feltet']);
  expect(screen.queryByRole('checkbox', { name: SET })).toBeNull();
});
it.each([
  ['en hændelse i ændringsloggen', logLinje('haendelse', { kan_daekkes: false })],
  ['en påstands loglinje', logLinje('assertion', { kan_daekkes: false, source_id: undefined })],
  ['et ændringssæts beskrivelse', linje({ grund: 'anden_oplysning', tabel: 'public.change_set', kolonne: 'summary', source_id: undefined, kan_daekkes: false })],
  ['en ubundet person, der ikke kan dækkes', linje({ grund: 'ubundet_person', persona_id: 'pers-1', kan_daekkes: false })],
])('%s har ingen dækvalg, men skal krydses af', async (_navn, l) => {
  setup(preview(bog({ kontrol: [l] })));
  await screen.findByText(IKKE_GODKENDT);
  expect(screen.queryByRole('radio')).toBeNull();
  expect(screen.queryByText(/biografi uden kilde|Biografien har ingen kilde/)).toBeNull();
  await skrivId(); expect(sletKnap().disabled).toBe(true);
  expect(screen.getByText('1 linje på kontrollisten mangler et svar, før du kan slette.')).toBeTruthy();
  fireEvent.click(screen.getByRole('button', { name: 'Vis teksten i linje 1' }));
  await waitFor(() => expect(setFelt().disabled).toBe(false));
  fireEvent.click(setFelt()); expect(sletKnap().disabled).toBe(false);
});
const UVENTET = 'Databasen svarer ikke, som siden forventer. Profilen kan ikke slettes, før det er rettet.';
it.each([
  ['feltet mangler', linje({ kan_daekkes: undefined })],
  ['feltet er null', linje({ kan_daekkes: null as unknown as boolean })],
  ['feltet er en tekst', linje({ kan_daekkes: 'false' as unknown as boolean })],
  ['en biografi uden kilde mangler feltet', logLinje('narrative', { source_id: undefined, kan_daekkes: undefined })],
])('%s: hverken valg eller kryds, og der kan ikke slettes', async (_navn, l) => {
  const p = setup(preview(bog({ kontrol: [l] })));
  await screen.findByText(UVENTET);
  expect(screen.queryByRole('radio')).toBeNull();
  expect(screen.queryByRole('checkbox', { name: SET })).toBeNull();
  expect(screen.queryByText(IKKE_GODKENDT)).toBeNull();
  expect(screen.queryByText(/mangler et svar/)).toBeNull();
  await skrivId(); expect(sletKnap().disabled).toBe(true);
  fireEvent.click(sletKnap()); expect(p.execute).not.toHaveBeenCalled();
});
it('en linje, der kun er oplysning, må gerne mangle feltet', async () => {
  setup(preview(bog({ kontrol: [{ grund: 'intet_navn' }] })));
  await screen.findByText(/intet navn at søge efter/);
  expect(screen.queryByText(UVENTET)).toBeNull();
  await skrivId(); expect(sletKnap().disabled).toBe(false);
});
it('en ældre udgave, der ikke kan dækkes, siger stadig, at en fortrydelse kan bringe teksten tilbage', async () => {
  setup(preview(bog({ kontrol: [logLinje('haendelse', { kan_daekkes: false })] })));
  await screen.findByText(/En fortrydelse kan bringe teksten tilbage/);
});
it('aeldre_udgave siger, at en fortrydelse kan bringe teksten tilbage', async () => {
  setup(preview(bog({ kontrol: [linje({ grund: 'aeldre_udgave' })] })));
  await screen.findByText(/En fortrydelse kan bringe teksten tilbage, hvis den ikke dækkes/);
});
it('linjen har bog og side; uddraget hentes på forespørgsel med stedet fremhævet, og først da kan der vælges', async () => {
  const p = setup(preview(bog({ kontrol: [linje()] })));
  await screen.findByText('1. DAA 1901, side 12');
  expect((radio('Lad den stå').closest('fieldset') as HTMLFieldSetElement).disabled).toBe(true);
  expect(p.loadUddrag).not.toHaveBeenCalled();
  await vis();
  expect(screen.getByText('Zaxaria').tagName).toBe('MARK');
  expect(p.loadUddrag).toHaveBeenCalledWith([{ tabel: 'private.source_observation', pk: { id: 'obs-1' }, kolonne: 'verbatim_text', fra: 4, til: 12 }]);
});
it('uddrag hentes i portioner à højst 50 steder', async () => {
  const kontrol = Array.from({ length: 60 }, (_, i) => linje({ pk: { id: `obs-${i}` } }));
  const p = setup(preview(bog({ kontrol })));
  fireEvent.click(await screen.findByRole('button', { name: 'Vis teksten i de næste 50 linjer' }));
  fireEvent.click(await screen.findByRole('button', { name: 'Vis teksten i de næste 10 linjer' }));
  await waitFor(() => expect(screen.getAllByText('Zaxaria', { selector: 'mark' })).toHaveLength(60));
  expect(p.loadUddrag.mock.calls.map(([f]) => f.length)).toEqual([50, 10]);
});
it('en linje, der ikke kan vises, spærrer hverken for de andre eller for sit eget valg', async () => {
  const load = vi.fn(async (fund: BogFund[]) => {
    if (fund.some((f) => f.pk.id === 'obs-2')) throw { code: 'P0001', message: 'BOGTEKST_IKKE_SLETBAR' };
    return uddrag(fund);
  });
  setup(preview(bog({ kontrol: [linje(), linje({ pk: { id: 'obs-2' } })] })), { loadUddrag: load });
  fireEvent.click(await screen.findByRole('button', { name: 'Vis teksten i de næste 2 linjer' }));
  await screen.findByText('Teksten kan ikke vises her.');
  expect(screen.getByText('Zaxaria', { selector: 'mark' })).toBeTruthy();
  for (const r of screen.getAllByRole('radio', { name: 'Lad den stå' })) expect((r.closest('fieldset') as HTMLFieldSetElement).disabled).toBe(false);
});
it('en afbrudt forbindelse under opslaget låser ikke valgene op', async () => {
  setup(preview(bog({ kontrol: [linje()] })), { loadUddrag: vi.fn().mockRejectedValue({ message: 'TypeError: Failed to fetch' }) });
  fireEvent.click(await screen.findByRole('button', { name: 'Vis teksten i linje 1' }));
  await screen.findByText('Teksten kunne ikke hentes. Prøv igen.');
  expect((radio('Lad den stå').closest('fieldset') as HTMLFieldSetElement).disabled).toBe(true);
});
it('svarer databasen med en fejl, kan linjen lades stå uset, men ikke dækkes', async () => {
  setup(preview(bog({ kontrol: [linje()] })), { loadUddrag: vi.fn().mockRejectedValue({ code: '57014', message: 'canceling statement due to statement timeout' }) });
  fireEvent.click(await screen.findByRole('button', { name: 'Vis teksten i linje 1' }));
  await screen.findByText('Teksten kunne ikke hentes og er ikke set. Prøv igen, eller lad den stå.');
  expect(radio('Dæk stedet').disabled).toBe(true);
  fireEvent.click(radio('Lad den stå'));
  await skrivId(); expect(sletKnap().disabled).toBe(false);
});
it('dækkes der ingen hele poster, loves der ikke, at kun feltet rammes', async () => {
  setup(preview(bog({ kontrol: [linje({ grund: 'andens_note' })] })), { loadKildetekstPreview: vi.fn().mockResolvedValue(daekPreview({ lister: [] })) });
  await vis(); fireEvent.click(radio('Dæk hele feltet')); seDaekning();
  const { gruppe } = await bekraeft();
  expect(within(gruppe).getByText('Det valgte dækkes, også i de kopier af teksten, databasen kender. Ingen hele poster.')).toBeTruthy();
});
it('går svaret tabt, efter at teksten er dækket, siges det, og listen hentes igen', async () => {
  const p = setup(preview(bog({ kontrol: [linje()] })), { daek: vi.fn().mockRejectedValue(new GemtUdenSvarFejl('x')) });
  await vis(); fireEvent.click(radio('Dæk stedet')); seDaekning(); fireEvent.click((await bekraeft()).knap);
  await screen.findByText('Teksten er dækket, men svaret gik tabt. Listen hentes igen.');
  await waitFor(() => expect(p.loadPreview).toHaveBeenCalledTimes(2));
});
it('alle linjer med valg skal besvares, før der kan slettes; »Lad den stå« gemmes ikke', async () => {
  const p = setup(preview(bog({ kontrol: [linje()] })));
  await skrivId(); expect(sletKnap().disabled).toBe(true);
  expect(screen.getByText('1 linje på kontrollisten mangler et svar, før du kan slette.')).toBeTruthy();
  await vis(); fireEvent.click(radio('Dæk stedet')); expect(sletKnap().disabled).toBe(true);
  fireEvent.click(radio('Lad den stå')); expect(sletKnap().disabled).toBe(false);
  expect(p.daek).not.toHaveBeenCalled(); expect(p.loadKildetekstPreview).not.toHaveBeenCalled();
});
it.each([
  ['Dæk stedet', { personaer: [], helePoster: [], fund: [{ tabel: 'private.source_observation', pk: { id: 'obs-1' }, kolonne: 'verbatim_text', fra: 4, til: 12 }] }],
  ['Dæk hele posten, også det om andre', { personaer: [], helePoster: ['post-1'], fund: [] }],
])('%s: forhåndsvisning, egen bekræftelse, dækning med dens sum og ny forhåndsvisning', async (navn, valg) => {
  const foer = preview(bog({ kontrol: [linje()] }));
  const p = setup([foer, preview(bog(), { sha256: 'b'.repeat(64) })]);
  await vis(); fireEvent.click(radio(navn)); seDaekning();
  const { gruppe, knap } = await bekraeft();
  expect(p.loadKildetekstPreview).toHaveBeenCalledWith('1791', valg);
  expect(within(gruppe).getByText('Det kan ikke fortrydes, heller ikke hvis profilen alligevel ikke slettes.')).toBeTruthy();
  expect(within(gruppe).getByText('DAA 1901: teksten dækkes i 1 post')).toBeTruthy();
  expect(document.activeElement).toBe(gruppe);
  expect(p.daek).not.toHaveBeenCalled();
  fireEvent.click(knap); fireEvent.click(knap);
  await screen.findByText('Teksten er dækket. Profilen er ikke slettet endnu.');
  await waitFor(() => expect(p.loadPreview).toHaveBeenCalledTimes(2));
  expect(p.daek).toHaveBeenCalledTimes(1);
  expect(p.daek).toHaveBeenCalledWith({ personId: '1791', ...valg, previewSha256: 'd'.repeat(64), dryRun: false });
  await screen.findByText('Søgningen fandt ingen steder at se efter.');
  expect(document.activeElement?.textContent).toBe('Kontrolliste for bogens tekst');
  await skrivId(); fireEvent.click(sletKnap());
  await screen.findByText('Profilen er slettet.');
  expect(p.execute).toHaveBeenCalledWith(expect.objectContaining({ previewSha256: 'b'.repeat(64) }));
});
it('den ubundne person dækkes med sit kildeperson-id', async () => {
  const p = setup(preview(bog({ kontrol: [linje({ grund: 'ubundet_person', persona_id: 'pers-1' })] })));
  await vis(); fireEvent.click(radio('Dæk teksten om den ubundne person')); seDaekning(); await bekraeft();
  expect(p.loadKildetekstPreview).toHaveBeenCalledWith('1791', { personaer: ['pers-1'], helePoster: [], fund: [] });
});
it('»Annullér« skriver intet og giver fokus tilbage til knappen', async () => {
  const p = setup(preview(bog({ kontrol: [linje()] })));
  await vis(); fireEvent.click(radio('Dæk stedet')); seDaekning();
  const { gruppe } = await bekraeft();
  fireEvent.click(within(gruppe).getByRole('button', { name: 'Annullér' }));
  expect(screen.queryByRole('group', { name: 'Bekræft dækningen' })).toBeNull();
  expect(document.activeElement).toBe(screen.getByRole('button', { name: 'Se hvad der dækkes i linje 1' }));
  expect(p.daek).not.toHaveBeenCalled();
});
it('besvarede linjer, der står uændret efter en dækning, skal ikke besvares igen; ændrede skal', async () => {
  const uaendret = linje({ grund: 'andens_note', pk: { id: 'note-1' } });
  const toSteder = linje({ pk: { id: 'obs-2' }, steder: [{ fra: 1, til: 3 }, { fra: 8, til: 9 }] });
  setup([preview(bog({ kontrol: [toSteder, uaendret] })), preview(bog({ kontrol: [{ ...toSteder, steder: [{ fra: 8, til: 9 }] }, uaendret] }))]);
  fireEvent.click(await screen.findByRole('button', { name: 'Vis teksten i de næste 2 linjer' }));
  await screen.findAllByRole('blockquote');
  fireEvent.click(screen.getAllByRole('radio', { name: 'Lad den stå' })[1]!);
  fireEvent.click(radio('Dæk sted 1 af 2')); seDaekning();
  fireEvent.click((await bekraeft()).knap);
  await waitFor(() => expect(screen.queryByRole('radio', { name: 'Dæk sted 1 af 2' })).toBeNull());
  await screen.findByText('1 linje på kontrollisten mangler et svar, før du kan slette.');
  expect((screen.getAllByRole('radio', { name: 'Lad den stå' })[1] as HTMLInputElement).checked).toBe(true);
});
it.each(['BOGTEKST_PREVIEW_AENDRET', 'BOGTEKST_FUND_UKENDT'])('%s ved dækningen: prøv igen, og forhåndsvisningen hentes på ny', async (kode) => {
  const p = setup(preview(bog({ kontrol: [linje()] })), { daek: vi.fn().mockRejectedValue({ code: 'P0001', message: kode }) });
  await vis(); fireEvent.click(radio('Dæk stedet')); seDaekning(); fireEvent.click((await bekraeft()).knap);
  // Stedet kan være dækket af en tidligere dækning, hvis svar gik tabt. Derfor loves der ikke, at intet er ændret.
  await screen.findByText(kode === 'BOGTEKST_FUND_UKENDT' ? 'Stedet står ikke længere på listen. Det kan allerede være dækket. Se listen igen.'
    : 'Noget ændrede sig undervejs, så intet er ændret. Prøv igen.');
  await waitFor(() => expect(p.loadPreview).toHaveBeenCalledTimes(2));
});
it('de former af pk, databasen sender, vises og sendes uændret tilbage; et uddrag har fra og til som null', async () => {
  const former = [{ id: 'obs-1' }, { id: 3, tabel: 'narrative' }, { fortrydelse_id: 'f-1', pk: { id: 4 }, tabel: 'note' },
    { card_id: 'k-1', seq: 2 }, { control_run_id: 'r-1', seq: 7 }];
  const load = vi.fn(async (fund: BogFund[]): Promise<BogUddrag[]> => fund.map((f) => ({ ...f, fra: null, til: null, foer: '',
    sted: `tekst til ${Object.keys(f.pk).join(' ')}`, efter: '', afkortet: false }) as unknown as BogUddrag));
  const p = setup(preview(bog({ kontrol: former.map((pk) => linje({ grund: 'anden_oplysning', pk, steder: undefined })) })), { loadUddrag: load });
  fireEvent.click(await screen.findByRole('button', { name: 'Vis teksten i de næste 5 linjer' }));
  for (const pk of former) await screen.findByText(`tekst til ${Object.keys(pk).join(' ')}`);
  expect(load.mock.calls[0]![0].map((f) => f.pk)).toEqual(former);
  expect(document.querySelector('mark')).toBeNull();
  const felter = screen.getAllByRole('radio', { name: 'Dæk hele feltet' });
  for (const [i, pk] of former.entries()) {
    fireEvent.click(felter[i]!);
    fireEvent.click(screen.getByRole('button', { name: `Se hvad der dækkes i linje ${i + 1}` }));
    const { gruppe } = await bekraeft();
    expect(p.loadKildetekstPreview).toHaveBeenLastCalledWith('1791', { personaer: [], helePoster: [], fund: [{ tabel: 'private.source_observation', pk, kolonne: 'verbatim_text' }] });
    fireEvent.click(within(gruppe).getByRole('button', { name: 'Annullér' }));
  }
});
it('tabt svar under en dækning: status hentes igen, og der sendes ikke to gange', async () => {
  const p = setup(preview(bog({ kontrol: [linje()] })), { daek: vi.fn().mockRejectedValue(new UafklaretFejl('x')) });
  await vis(); fireEvent.click(radio('Dæk stedet')); seDaekning(); fireEvent.click((await bekraeft()).knap);
  await screen.findByText('Vi fik intet svar, så vi ved ikke, om teksten blev dækket. Listen hentes igen og viser, hvad der står nu.');
  await waitFor(() => expect(p.loadPreview).toHaveBeenCalledTimes(2));
  expect(p.daek).toHaveBeenCalledTimes(1);
});
it('øvetilstand dækker intet og siger det', async () => {
  const p = setup(preview(bog({ kontrol: [linje()] })), { dryRun: true, daek: vi.fn().mockResolvedValue({ dryRun: true }) });
  await vis(); fireEvent.click(radio('Dæk stedet')); seDaekning(); fireEvent.click((await bekraeft()).knap);
  await screen.findByText('Øvetilstand: ingen tekst er dækket.');
  expect(p.loadPreview).toHaveBeenCalledTimes(1);
});
it('en åben import blokerer sletningen og dækningen', async () => {
  setup(preview(bog({ kontrol: [linje()], aabne_importer: ['imp'] }), { blokeringer: [{ art: 'bogtekst_import_aaben' }] }),
    { loadKildetekstPreview: vi.fn().mockResolvedValue(daekPreview({ aabne_importer: ['imp'] })) });
  await vis(); fireEvent.click(radio('Lad den stå'));
  await skrivId(); expect(sletKnap().disabled).toBe(true);
  expect(screen.getAllByText(/Fortryd eller udgiv importen først/).length).toBeGreaterThan(1);
  fireEvent.click(radio('Dæk stedet')); seDaekning();
  expect((await bekraeft()).knap.disabled).toBe(true);
});
it('fejl i dækningens forhåndsvisning siger ikke, at noget er sendt', async () => {
  const p = setup(preview(bog({ kontrol: [linje()] })), { loadKildetekstPreview: vi.fn().mockRejectedValue({ message: 'TypeError: Failed to fetch' }) });
  await vis(); fireEvent.click(radio('Dæk stedet')); seDaekning();
  await screen.findByText('Forbindelsen blev afbrudt, før svaret kom. Intet er ændret. Prøv igen.');
  expect(p.daek).not.toHaveBeenCalled();
});
it('BOGTEKST_PREVIEW_AENDRET fra selve sletningen: prøv igen med ny forhåndsvisning', async () => {
  const p = setup(preview(bog()), { execute: vi.fn().mockRejectedValue({ code: 'P0001', message: 'BOGTEKST_PREVIEW_AENDRET' }) });
  await skrivId(); fireEvent.click(sletKnap());
  await screen.findByText('Noget ændrede sig undervejs, så intet er ændret. Prøv igen.');
  await waitFor(() => expect(p.loadPreview).toHaveBeenCalledTimes(2));
});
it('mens forhåndsvisningen hentes efter en dækning, bliver den viste stående, og intet kan vælges eller slettes', async () => {
  const p = setup(preview(bog({ kontrol: [linje()] })));
  await vis(); fireEvent.click(radio('Dæk stedet')); seDaekning();
  const { knap } = await bekraeft();
  p.loadPreview.mockReturnValue(new Promise<PurgePreview>(() => {}));
  fireEvent.click(knap);
  await screen.findByText('Henter forhåndsvisning…');
  expect(screen.getByRole('heading', { name: 'Bogens tekst' })).toBeTruthy();
  expect((radio('Lad den stå').closest('fieldset') as HTMLFieldSetElement).disabled).toBe(true);
  expect(sletKnap().disabled).toBe(true);
});

it.each([
  ['tidligere_koblet', /Personen har før været koblet til denne post/],
  ['stykke_i_andens_post', /Personens eget stykke står også i en andens post/],
  ['bygger_paa_stykket', /bygger helt eller delvis på det stykke af teksten, der dækkes/],
  ['anden_laesning', /Siden i bogen er læst to gange.*den anden er ikke sammenlignet/],
])('%s har sin egen sætning og vises ikke som en kode', async (grund, tekst) => {
  setup(preview(bog({ kontrol: [linje({ grund })] })));
  expect(await screen.findByText(tekst)).toBeTruthy();
  expect(screen.queryByText(/Siden kender ikke grunden/)).toBeNull();
  expect(document.body.textContent).not.toContain(grund);
});
it('den tidligere koblede dækkes med sit kildeperson-id', async () => {
  const p = setup(preview(bog({ kontrol: [linje({ grund: 'tidligere_koblet', persona_id: 'pers-7' })] })));
  await vis(); fireEvent.click(radio('Dæk teksten om personen')); seDaekning(); await bekraeft();
  expect(p.loadKildetekstPreview).toHaveBeenCalledWith('1791', { personaer: ['pers-7'], helePoster: [], fund: [] });
});

// Opgave 12u: en andens post læses hel, og redaktøren kan selv markere det, der handler om personen.
const TEKST = 'Søn 𝒵 Zaxaria, kusk.\nGift med Xylo.';
const heltFelt = async (fund: BogFund[]): Promise<BogUddrag[]> => fund.map((f) => ({ ...f, foer: '', sted: TEKST, efter: '', afkortet: false }));
const DAEK_MARKERET = 'Dæk det stykke, jeg markerer';
const marker = (fra: number, til: number) => {
  const felt = screen.getByRole('textbox', { name: /^Markér det, der handler om personen/ }) as HTMLTextAreaElement;
  felt.setSelectionRange(fra, til); fireEvent.select(felt);
};
it('hele teksten i en andens post vises med stederne fremhævet, og et markeret stykke sendes i databasens tegnpladser', async () => {
  const p = setup(preview(bog({ kontrol: [linje({ grund: 'stykke_i_andens_post', steder: [{ fra: 6, til: 13 }] })] })), { loadUddrag: vi.fn(heltFelt) });
  await vis();
  expect(p.loadUddrag).toHaveBeenCalledWith([{ tabel: 'private.source_observation', pk: { id: 'obs-1' }, kolonne: 'verbatim_text', fra: 0, til: 99_999_999 }]);
  expect(screen.getByText('Zaxaria').tagName).toBe('MARK');
  expect(document.querySelector('blockquote')!.textContent).toBe(TEKST);
  expect(radio('Dæk stedet: »Zaxaria«')).toBeTruthy();
  fireEvent.click(radio(DAEK_MARKERET));
  // Uden en markering er der intet at se en forhåndsvisning af.
  expect((screen.getByRole('button', { name: 'Se hvad der dækkes i linje 1' }) as HTMLButtonElement).disabled).toBe(true);
  // Tegnet foran navnet fylder to pladser i browseren og én i databasen.
  const fra = TEKST.indexOf('Zaxaria'); marker(fra, fra + 'Zaxaria, kusk.'.length);
  expect(screen.getByText('Dette dækkes: »Zaxaria, kusk.«')).toBeTruthy();
  seDaekning(); await bekraeft();
  expect(p.loadKildetekstPreview).toHaveBeenCalledWith('1791', { personaer: [], helePoster: [], fund: [{ tabel: 'private.source_observation', pk: { id: 'obs-1' }, kolonne: 'verbatim_text', fra: 6, til: 20 }] });
});
it('en andens post uden et kendt sted kan dækkes hel', async () => {
  const p = setup(preview(bog({ kontrol: [linje({ grund: 'anden_laesning', steder: undefined })] })), { loadUddrag: vi.fn(heltFelt) });
  await vis(); fireEvent.click(radio('Dæk hele posten, også det om andre')); seDaekning(); await bekraeft();
  expect(p.loadKildetekstPreview).toHaveBeenCalledWith('1791', { personaer: [], helePoster: ['post-1'], fund: [] });
});
it('rummer teksten vognretur, kan der ikke markeres, for pladserne ville være forkerte', async () => {
  setup(preview(bog({ kontrol: [linje({ grund: 'stykke_i_andens_post', steder: undefined })] })),
    { loadUddrag: vi.fn(async (fund: BogFund[]) => fund.map((f) => ({ ...f, foer: '', sted: 'a\r\nb', efter: '', afkortet: false }))) });
  await vis();
  expect(radioer()).toEqual(['Lad den stå', 'Dæk hele posten, også det om andre']);
});

// Opgave 12u: det, databasen kræver et svar på, før den dækker.
const kraev = (tegn: string, o: Partial<BogKontrol> = {}) => ({ ...linje({ grund: 'stykke_i_andens_post', source_record_id: `post-${tegn}`, pk: { id: `obs-${tegn}` }, ...o }), noegle: tegn.repeat(64) });
const iDaekningen = async () => { const { gruppe, knap } = await bekraeft(); return { gruppe, knap, d: within(gruppe) }; };
it('bekræftelsen viser det, der bliver stående, og kræver et svar på hver linje, som sendes med', async () => {
  const p = setup(preview(bog({ kontrol: [linje()] })), { loadUddrag: vi.fn(heltFelt),
    loadKildetekstPreview: vi.fn().mockResolvedValue(daekPreview({ skal_besvares: [kraev('1'), kraev('2', { grund: 'bygger_paa_stykket', tabel: 'private.interpretation', kolonne: 'value', steder: undefined })] })) });
  await vis(); fireEvent.click(radio('Dæk stedet')); seDaekning();
  const { knap, d } = await iDaekningen();
  expect(d.getByText('2 steder dækkes ikke og skal have et svar nu.')).toBeTruthy();
  expect(d.getByText(/Personens eget stykke står også i en andens post/)).toBeTruthy();
  expect(d.getByText(/bygger helt eller delvis på det stykke af teksten, der dækkes/)).toBeTruthy();
  expect(knap.disabled).toBe(true);
  // Uset kan der ikke svares.
  expect((d.getAllByRole('radio', { name: 'Lad den stå' })[0]!.closest('fieldset') as HTMLFieldSetElement).disabled).toBe(true);
  fireEvent.click(d.getByRole('button', { name: 'Vis teksten i de næste 2 linjer' }));
  await waitFor(() => expect((d.getAllByRole('radio', { name: 'Lad den stå' })[0]!.closest('fieldset') as HTMLFieldSetElement).disabled).toBe(false));
  fireEvent.click(d.getAllByRole('radio', { name: 'Lad den stå' })[0]!);
  expect(d.getByText('1 sted mangler et svar, før teksten kan dækkes.')).toBeTruthy(); expect(knap.disabled).toBe(true);
  fireEvent.click(d.getAllByRole('radio', { name: 'Lad den stå' })[1]!); expect(knap.disabled).toBe(false);
  // Vælges en dækning i stedet, er linjen ikke besvaret, før den er lagt til.
  fireEvent.click(d.getByRole('radio', { name: 'Dæk hele feltet' })); expect(knap.disabled).toBe(true);
  fireEvent.click(d.getAllByRole('radio', { name: 'Lad den stå' })[1]!);
  fireEvent.click(knap);
  await screen.findByText('Teksten er dækket. Profilen er ikke slettet endnu.');
  expect(p.daek).toHaveBeenCalledWith({ personId: '1791', personaer: [], helePoster: [], previewSha256: 'd'.repeat(64), dryRun: false,
    fund: [{ tabel: 'private.source_observation', pk: { id: 'obs-1' }, kolonne: 'verbatim_text', fra: 4, til: 12 }, { staar: '1'.repeat(64) }, { staar: '2'.repeat(64) }] });
});
it('»Dæk også det« lægges til det samme valg med en ny forhåndsvisning, og de andre svar huskes', async () => {
  const foerste = daekPreview({ skal_besvares: [kraev('1'), kraev('2')] });
  const p = setup(preview(bog({ kontrol: [linje({ grund: 'ubundet_person', persona_id: 'pers-1' })] })), { loadUddrag: vi.fn(heltFelt),
    loadKildetekstPreview: vi.fn().mockResolvedValueOnce(foerste).mockResolvedValue(daekPreview({ sha256: 'e'.repeat(64), skal_besvares: [kraev('2')] })) });
  await vis(); fireEvent.click(radio('Dæk teksten om den ubundne person')); seDaekning();
  const { d } = await iDaekningen();
  fireEvent.click(d.getByRole('button', { name: 'Vis teksten i de næste 2 linjer' }));
  await waitFor(() => expect((d.getAllByRole('radio', { name: 'Lad den stå' })[0]!.closest('fieldset') as HTMLFieldSetElement).disabled).toBe(false));
  fireEvent.click(d.getAllByRole('radio', { name: 'Lad den stå' })[1]!);
  fireEvent.click(d.getAllByRole('radio', { name: 'Dæk hele posten, også det om andre' })[0]!);
  fireEvent.click(d.getByRole('button', { name: 'Dæk også det i dækningens linje 1' }));
  expect(p.loadKildetekstPreview).toHaveBeenLastCalledWith('1791', { personaer: ['pers-1'], helePoster: ['post-1'], fund: [] });
  await waitFor(() => expect(d.getAllByRole('radio', { name: 'Lad den stå' })).toHaveLength(1));
  expect((d.getByRole('radio', { name: 'Lad den stå' }) as HTMLInputElement).checked).toBe(true);
  expect(document.activeElement).toBe(screen.getByRole('group', { name: 'Bekræft dækningen' }));
  fireEvent.click(d.getByRole('button', { name: 'Ja, dæk teksten' }));
  await waitFor(() => expect(p.daek).toHaveBeenCalledWith({ personId: '1791', personaer: ['pers-1'], helePoster: ['post-1'], fund: [{ staar: '2'.repeat(64) }], previewSha256: 'e'.repeat(64), dryRun: false }));
});
it.each([
  ['en biografi uden kilde', kraev('3', { grund: 'biografi_uden_binding', tabel: 'public.narrative', source_id: undefined, kan_daekkes: false }), 'Jeg har set, at teksten bliver stående i dækningens linje 1'],
  ['en ren oplysning', { grund: 'navn_for_almindeligt', source_id: 5, antal: 4, noegle: '4'.repeat(64) }, 'Jeg har set det i dækningens linje 1'],
])('%s, databasen kræver svar på, har et kryds, også hvor kontrollisten ikke har det', async (_navn, l, kryds) => {
  setup(preview(bog({ kontrol: [linje()] })), { loadKildetekstPreview: vi.fn().mockResolvedValue(daekPreview({ skal_besvares: [l] })) });
  await vis(); fireEvent.click(radio('Dæk stedet')); seDaekning();
  const { knap, d } = await iDaekningen(); expect(knap.disabled).toBe(true);
  const visKnap = d.queryByRole('button', { name: 'Vis teksten i dækningens linje 1' });
  if (visKnap) fireEvent.click(visKnap);
  await waitFor(() => expect((d.getByRole('checkbox', { name: kryds }) as HTMLInputElement).disabled).toBe(false));
  fireEvent.click(d.getByRole('checkbox', { name: kryds })); expect(knap.disabled).toBe(false);
});
it('et svar i dækningen gælder også linjen, hvis den står uændret på kontrollisten bagefter', async () => {
  const { noegle: _noegle, ...ny } = kraev('1');
  setup([preview(bog({ kontrol: [linje()] })), preview(bog({ kontrol: [ny] }), { sha256: 'b'.repeat(64) })], { loadUddrag: vi.fn(heltFelt),
    loadKildetekstPreview: vi.fn().mockResolvedValue(daekPreview({ skal_besvares: [kraev('1')] })) });
  await vis(); fireEvent.click(radio('Dæk stedet')); seDaekning();
  const { knap, d } = await iDaekningen();
  fireEvent.click(d.getByRole('button', { name: 'Vis teksten i dækningens linje 1' }));
  await waitFor(() => expect((d.getByRole('radio', { name: 'Lad den stå' }).closest('fieldset') as HTMLFieldSetElement).disabled).toBe(false));
  fireEvent.click(d.getByRole('radio', { name: 'Lad den stå' })); fireEvent.click(knap);
  await screen.findByRole('radio', { name: DAEK_MARKERET });
  expect(screen.queryByText(/mangler et svar/)).toBeNull();
});
// Er intet dækket, er heller intet besvaret: linjen, der står på kontrollisten i forvejen, mangler stadig sit svar.
it.each([
  ['databasen afviser dækningen', { daek: vi.fn().mockRejectedValue({ code: 'P0001', message: 'BOGTEKST_LINJE_TABT' }) }, /ville være forsvundet uden et svar, så intet er ændret/],
  ['øvetilstand', { dryRun: true, daek: vi.fn().mockResolvedValue({ dryRun: true }) }, /Øvetilstand: ingen tekst er dækket/],
] as const)('%s: svarene i dækningen huskes ikke', async (_navn, ekstra, besked) => {
  const { noegle: _noegle, ...samme } = kraev('1');
  setup(preview(bog({ kontrol: [linje(), samme] })), { loadUddrag: vi.fn(heltFelt), loadKildetekstPreview: vi.fn().mockResolvedValue(daekPreview({ skal_besvares: [kraev('1')] })), ...ekstra });
  await vis(); fireEvent.click(screen.getAllByRole('radio', { name: 'Dæk stedet' })[0]!); seDaekning();
  const { knap, d } = await iDaekningen();
  fireEvent.click(d.getByRole('button', { name: 'Vis teksten i dækningens linje 1' }));
  await waitFor(() => expect((d.getByRole('radio', { name: 'Lad den stå' }).closest('fieldset') as HTMLFieldSetElement).disabled).toBe(false));
  fireEvent.click(d.getByRole('radio', { name: 'Lad den stå' })); fireEvent.click(knap);
  await screen.findByText(besked);
  expect(screen.getByText('2 linjer på kontrollisten mangler et svar, før du kan slette.')).toBeTruthy();
});
it('svarer databasen, at et svar mangler, hentes listen igen', async () => {
  const p = setup(preview(bog({ kontrol: [linje()] })), { daek: vi.fn().mockRejectedValue({ code: 'P0001', message: 'BOGTEKST_MANGLER_SVAR' }) });
  await vis(); fireEvent.click(radio('Dæk stedet')); seDaekning(); fireEvent.click((await bekraeft()).knap);
  await screen.findByText(/Et sted i bogens tekst mangler et svar, så intet er ændret/);
  await waitFor(() => expect(p.loadPreview).toHaveBeenCalledTimes(2));
});

// Opgave 12d og 12u: poster i de mærkede bøger, som ingen profil er koblet til. Antallet er med i forhåndsvisningen; posterne hentes for sig.
const fri = (nr: number, o: Partial<PostUdenProfil> = {}): PostUdenProfil => ({ source_id: 5, source_record_id: `post-${nr}`, persona_id: `pers-${nr}`, side: String(nr),
  tabel: 'private.source_observation', pk: { id: `obs-${nr}` }, ...o });
const mange = (n: number, fra = 1) => Array.from({ length: n }, (_, i) => fri(i + fra));
const frie = (antal: number, sum = '5'.repeat(64)): UdenProfil => ({ antal, lister: [{ source_id: 5, antal }], sum });
const friTekst = async (fund: BogFund[]): Promise<BogUddrag[]> => fund.map((f) => ({ ...f, foer: '', sted: `Opdigtet tekst om ${String(f.pk.id)}.`, efter: '', afkortet: false }));
const stilling = () => screen.getByRole('checkbox', { name: 'Jeg har taget stilling til posterne uden profil' }) as HTMLInputElement;
const klik = async (n: string | RegExp) => fireEvent.click(await screen.findByRole('button', { name: n }));
const aabn = async () => { await klik('Åbn posterne uden profil'); await screen.findByRole('searchbox'); };
const setupFrie = (poster: PostUdenProfil[], ekstra: Record<string, unknown> = {}) =>
  setup(preview(bog(), { poster_uden_profil: frie(poster.length) }), { loadUddrag: vi.fn(friTekst), loadUdenProfil: vi.fn().mockResolvedValue(poster), ...ekstra });

it('antal og bog står i dialogen, og krydset, der kræves før sletningen, kan først sættes, når alle posterne er vist', async () => {
  const p = setupFrie(mange(2));
  expect(await screen.findByRole('heading', { name: 'Poster uden profil (2)' })).toBeTruthy();
  expect(screen.getByText('DAA 1901: 2 poster')).toBeTruthy();
  expect(p.loadUdenProfil).not.toHaveBeenCalled();
  await skrivId(); expect(sletKnap().disabled).toBe(true);
  expect(screen.getByText('Tag stilling til posterne uden profil, før du kan slette.')).toBeTruthy();
  expect(stilling().disabled).toBe(true); expect(screen.getByText('Åbn listen, og vis teksten i alle posterne, før du sætter krydset.')).toBeTruthy();
  await aabn();
  expect(p.loadUdenProfil).toHaveBeenCalledWith('1791', '5'.repeat(64), 0);
  await waitFor(() => expect(stilling().disabled).toBe(false));
  fireEvent.click(stilling()); expect(sletKnap().disabled).toBe(false);
  fireEvent.click(stilling()); expect(sletKnap().disabled).toBe(true);
});
it('er der ingen poster uden profil, er dialogen som før', async () => {
  setup(preview(bog())); await skrivId();
  expect(screen.queryByText(/uden profil/)).toBeNull(); expect(sletKnap().disabled).toBe(false);
});
it('teksterne hentes hele og 50 ad gangen, og der kan søges i dem', async () => {
  const p = setupFrie(mange(60));
  await aabn(); expect(screen.getByText('Du har set teksten i 50 af 60 poster. Krydset kan sættes, når du har set dem alle.')).toBeTruthy(); expect(stilling().disabled).toBe(true);
  await klik('Vis teksten i de næste 10 poster');
  await screen.findByRole('searchbox', { name: 'Søg i de 60 viste tekster' }); expect(stilling().disabled).toBe(false);
  expect(p.loadUddrag.mock.calls.map((c) => (c[0] as BogFund[]).length)).toEqual([50, 10]);
  expect(p.loadUddrag.mock.calls[0]![0][0]).toEqual({ tabel: 'private.source_observation', pk: { id: 'obs-1' }, kolonne: 'verbatim_text', fra: 0, til: 99_999_999 });
  fireEvent.change(screen.getByRole('searchbox'), { target: { value: 'OM OBS-57' } });
  expect(screen.getByText('Opdigtet tekst om obs-57.')).toBeTruthy(); expect(screen.queryByText('Opdigtet tekst om obs-5.')).toBeNull();
  // Den fundne post beholder sit nummer og vælger sig selv. Søgningen er låst, så posten ikke kan forsvinde, mens bekræftelsen er åben.
  await klik('Post 57 handler om personen: se hvad der dækkes');
  expect((screen.getByRole('searchbox') as HTMLInputElement).disabled).toBe(true);
  await bekraeft();
  expect(p.loadKildetekstPreview).toHaveBeenCalledWith('1791', { personaer: ['pers-57'], helePoster: [], fund: [] });
  fireEvent.click(screen.getByRole('button', { name: 'Annullér' }));
  expect((screen.getByRole('searchbox') as HTMLInputElement).disabled).toBe(false);
});
it('en lang liste siger øverst, at den hentes i portioner, og resten kan hentes', async () => {
  const p = setup(preview(bog(), { poster_uden_profil: frie(2003) }), { loadUddrag: vi.fn(friTekst),
    loadUdenProfil: vi.fn().mockResolvedValueOnce(mange(3)).mockResolvedValueOnce(mange(60, 4)) });
  await screen.findByText('Listen er lang og hentes 2.000 poster ad gangen.');
  await aabn(); expect(screen.getByText(/3 af 2\.003 er hentet\./)).toBeTruthy();
  await klik('Hent de næste 2.000 poster');
  await screen.findByText('Opdigtet tekst om obs-53.');
  expect(p.loadUdenProfil.mock.calls.map((c) => c[2])).toEqual([0, 3]);
  expect(screen.getByText('Du har set teksten i 53 af 2.003 poster. Krydset kan sættes, når du har set dem alle.')).toBeTruthy(); expect(stilling().disabled).toBe(true);
});
it('en post helt uden person vælges som post; en, der kun er nævnt, siger det', async () => {
  const p = setupFrie([fri(1, { persona_id: undefined }), fri(2, { naevnt: true })]);
  await aabn(); await screen.findByText('Opdigtet tekst om obs-1.');
  expect(within(screen.getByRole('listitem', { name: 'Post 1 uden profil' })).queryByText(/kun nævnt i posten/)).toBeNull();
  expect(within(screen.getByRole('listitem', { name: 'Post 2 uden profil' })).getByText(/kun nævnt i posten/)).toBeTruthy();
  await klik('Post 1 handler om personen: se hvad der dækkes'); await bekraeft();
  expect(p.loadKildetekstPreview).toHaveBeenCalledWith('1791', { personaer: [], helePoster: ['post-1'], fund: [] });
  fireEvent.click(screen.getByRole('button', { name: 'Annullér' }));
  expect(p.daek).not.toHaveBeenCalled();
  expect(document.activeElement).toBe(screen.getByRole('button', { name: 'Post 1 handler om personen: se hvad der dækkes' }));
});
it('en post uden profil: det, der bliver stående hos en anden, skal besvares i den samme dækning', async () => {
  const p = setupFrie(mange(1), { loadKildetekstPreview: vi.fn().mockResolvedValue(daekPreview({ skal_besvares: [kraev('1')] })) });
  await aabn(); await klik('Post 1 handler om personen: se hvad der dækkes');
  const { knap, d } = await iDaekningen(); expect(knap.disabled).toBe(true);
  fireEvent.click(d.getByRole('button', { name: 'Vis teksten i dækningens linje 1' }));
  await waitFor(() => expect((d.getByRole('radio', { name: 'Lad den stå' }).closest('fieldset') as HTMLFieldSetElement).disabled).toBe(false));
  fireEvent.click(d.getByRole('radio', { name: 'Lad den stå' })); fireEvent.click(knap);
  await waitFor(() => expect(p.daek).toHaveBeenCalledWith(expect.objectContaining({ personaer: ['pers-1'], fund: [{ staar: '1'.repeat(64) }] })));
});
it('er databasens sum en anden efter en dækning, skal der åbnes og tages stilling igen', async () => {
  setup([preview(bog(), { poster_uden_profil: frie(2) }), preview(bog(), { sha256: 'b'.repeat(64), poster_uden_profil: frie(1, '6'.repeat(64)) })],
    { loadUddrag: vi.fn(friTekst), loadUdenProfil: vi.fn().mockResolvedValue(mange(2)) });
  await aabn(); await waitFor(() => expect(stilling().disabled).toBe(false)); fireEvent.click(stilling());
  await klik('Post 1 handler om personen: se hvad der dækkes');
  fireEvent.click((await bekraeft()).knap);
  await screen.findByRole('heading', { name: 'Poster uden profil (1)' });
  expect(stilling().checked).toBe(false); expect(stilling().disabled).toBe(true);
  await skrivId(); expect(sletKnap().disabled).toBe(true);
});
it('er listen ændret siden forhåndsvisningen, hentes forhåndsvisningen igen', async () => {
  const p = setupFrie(mange(1), { loadUdenProfil: vi.fn().mockRejectedValue({ code: 'P0001', message: 'BOGTEKST_PREVIEW_AENDRET' }) });
  await klik('Åbn posterne uden profil');
  await screen.findByText('Noget ændrede sig undervejs, så intet er ændret. Prøv igen.');
  await waitFor(() => expect(p.loadPreview).toHaveBeenCalledTimes(2));
});
it('kan listen eller teksterne ikke hentes, siges det, krydset er låst, og der kan prøves igen', async () => {
  setupFrie(mange(1), { loadUdenProfil: vi.fn().mockRejectedValueOnce(new Error('net')).mockResolvedValue(mange(1)), loadUddrag: vi.fn(friTekst).mockRejectedValueOnce(new Error('net')) });
  await klik('Åbn posterne uden profil'); await screen.findByText('Teksten kunne ikke hentes. Prøv igen.');
  await klik('Åbn posterne uden profil'); await screen.findByRole('button', { name: 'Vis teksten i den næste post' });
  await screen.findByText('Teksten kunne ikke hentes. Prøv igen.'); expect(stilling().disabled).toBe(true);
  await klik('Vis teksten i den næste post'); await screen.findByText('Opdigtet tekst om obs-1.');
  expect(screen.queryByText('Teksten kunne ikke hentes. Prøv igen.')).toBeNull(); expect(stilling().disabled).toBe(false);
});
it('»Vis alle« henter resten i portioner, og det hentede bliver stående ved en fejl', async () => {
  const loadUddrag = vi.fn(friTekst).mockImplementationOnce(friTekst).mockImplementationOnce(friTekst).mockRejectedValueOnce(new Error('net'));
  setupFrie(mange(170), { loadUddrag });
  await aabn(); await klik('Vis alle 120');
  await screen.findByText('Teksten kunne ikke hentes. Prøv igen.');
  expect(screen.getByText('Opdigtet tekst om obs-100.')).toBeTruthy(); expect(screen.queryByText('Opdigtet tekst om obs-101.')).toBeNull();
  await klik('Vis alle 70');
  await screen.findByText('Opdigtet tekst om obs-170.');
  expect(loadUddrag.mock.calls.map((c) => c[0].length)).toEqual([50, 50, 50, 50, 20]);
  expect(screen.queryByRole('button', { name: /^Vis alle|^Vis teksten i de næste/ })).toBeNull();
});
