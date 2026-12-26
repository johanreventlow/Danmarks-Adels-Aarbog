// @vitest-environment jsdom
// »Ret denne side« på læsernes personside (#552, etape 2d). Opdigtede data.
import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { buildModel, type AppPerson, type BioSourceVersionV2, type PublicPersonFactRow, type Udgave } from '@daa/core';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import type { PersonDetailData } from '../../../data/public';
import type { Model } from '../../../data/types';

const lag = vi.hoisted(() => ({ hentet: 0, fejl: false, datoer: {} as Record<string, string>, kilder: {} as Record<string, unknown>, steder: {} as Record<string, unknown> }));
vi.mock('../RetLag', async (orig) => {
  lag.hentet += 1;
  if (lag.fejl) throw new Error('Failed to fetch dynamically imported module');
  return orig();
});
vi.mock('../../../router', () => ({ navigate: vi.fn() }));
vi.mock('../../../supabase', () => ({ supabase: { rpc: vi.fn(), from: vi.fn(), auth: { onAuthStateChange: vi.fn() } } }));
vi.mock('../../../data/vielser', () => ({
  hentVielsesDatoer: vi.fn(async () => lag.datoer), hentVielsesSteder: vi.fn(async () => lag.steder), hentParKilder: vi.fn(async () => lag.kilder),
}));

const { PersonSide } = await import('../../PersonSide');
const { PersonFakta } = await import('../../PersonFakta');
const { sideHandling } = await import('../useRetTil');
const { SlaegterProvider } = await import('../../../data/useSlaegter');
const { FELT_FAKTATYPE } = await import('../../../data/redaktionWrite');

const D18: Udgave = { sourceId: '8', label: 'DAA 2018-20', aar: 2018 };
const D39: Udgave = { sourceId: '7', label: 'DAA 1939', aar: 1939 };
const P = '900001', GL = '900002';

let naeste = 900600;
// Som databasen: en dateret påstand har bogens dato i date_raw og grænserne i date_min/date_max.
const datoer = (v: string) => { const m = /^(\d{4})(?:–(\d{4}))?$/.exec(v); return { date_raw: m ? v : null, date_min: m ? `${m[1]}-01-01` : null, date_max: m ? `${m[2] ?? m[1]}-12-31` : null }; };
const row = (personId: string, faktatype: string, vaerdi: string, o: Partial<PublicPersonFactRow> = {}): PublicPersonFactRow => ({
  person_id: personId, fact_id: ++naeste, faktatype, conclusion_status: 'afklaret', assertion_id: ++naeste, chosen: true,
  vaerdi_tekst: vaerdi, ...datoer(vaerdi), date_qualifier: null, date_certainty: null,
  source_id: personId === GL ? 7 : 8, source_label: personId === GL ? 'DAA 1939' : 'DAA 2018-20', side: null,
  record_ref: null, record_label: null, citation_label: null, ...o,
});
const ROWS = [
  row(P, 'fødsel', '1702', { fact_id: 900501 }), row(GL, 'fødsel', '1702', { fact_id: 900502 }),
  row(P, 'død', '1747', { fact_id: 900503 }),
  row(GL, 'begravelse', 'Eksempelkirken', { fact_id: 900505 }),
  row(P, 'titel', 'kammerherre', { fact_id: 900508 }),
];
const bio = (sourceId: number, tekst: string): BioSourceVersionV2 => ({
  personId: sourceId === 8 ? 900001 : 900002, sourceId, sourceYear: sourceId === 8 ? 2018 : 1939, recordOrder: null,
  sourceRecordRef: `rec-${sourceId}`, recordRef: `rec-${sourceId}`, sourceLabel: sourceId === 8 ? 'DAA 2018-20' : 'DAA 1939', recordLabel: 'V-1',
  narrativeText: tekst, citationLabel: '', provenanceKind: 'source_record',
});

const person = (id: string, name: string, over: Partial<AppPerson> = {}): AppPerson =>
  ({ id, name, born: null, died: null, years: '', title: '', bio: '', privat: false, ...over });
const bygModel = (years = '* 1702 † 1747') => ({
  ...buildModel({
    persons: [person(P, 'Henrik Eksempel', { years, born: 1702, koen: 'mand' }), person('900003', 'Anna Eksempel'), person('900004', 'Karl Eksempel')],
    unions: [{ id: 'f900050', p1: P, p2: '900003', p2_name: null, year: 1720 }],
    parentChild: [{ child: '900004', parent: P, union: 'f900050' }],
  }),
  udgaver: [D18, D39], udgaveForPersonRaekke: { [P]: '8', [GL]: '7' },
  lineage: { byPerson: {}, list: [], navn: {} },
}) as unknown as Model;

const detalje = (rows = ROWS): PersonDetailData => ({
  bio: 'Kammerjunker.', bioVersions: [bio(8, 'Kammerjunker.'), bio(7, 'Junker.')],
  offices: [{ label: 'Amtmand, Eksempelamt', period: '1730–47', rolle: 'amtmand', relationIds: ['900021', '900022'] }],
  estates: [{ id: '900060', navn: 'Eksempelgård', personId: P, period: '1720–', relationIds: ['900023'] }],
  media: [{ id: 900070, slags: 'foto', titel: 'Eksempelbillede', url: 'https://example.test/a.jpg' } as never, { id: 900071, slags: 'foto', titel: 'Eksempelbillede 2', url: 'https://example.test/b.jpg' } as never],
  sources: [], facts: [], factsError: false,
  faktaInput: { rows, udgaver: [D39, D18], udgaveForPersonRaekke: { [P]: '8', [GL]: '7' }, fritekstKilde: {} },
});

type Props = { redaktion?: boolean; medlem?: boolean; model?: Model; detail?: PersonDetailData | null; meId?: string | null };
const side = ({ redaktion = true, medlem = false, model = bygModel(), detail = detalje(), meId = null }: Props = {}) => (
  <PersonSide model={model} focusId={P} detail={detail} detailError={null} onRetry={vi.fn()} onVisPerson={vi.fn()} meId={meId}
    onFindSlaegtskab={vi.fn()} onSlaegt={vi.fn()} loggetInd={redaktion || medlem} onLogin={vi.fn()} erBogmaerket={false} onToggleBogmaerke={vi.fn()}
    redaktionHref={redaktion ? `/redaktion/person/${P}` : undefined} />
);
const ro = () => act(async () => { await new Promise((r) => setTimeout(r, 20)); });
const kontakt = () => screen.queryByRole('button', { name: /Ret denne side|Kunne ikke hentes/ });
const taend = async () => {
  await act(async () => { fireEvent.click(kontakt()!); });
  // Filen oversættes første gang, den hentes: vent på knapperne, ikke på tid.
  if (kontakt()!.getAttribute('aria-pressed') === 'true') await waitFor(() => expect(screen.queryAllByRole('link', { name: /^Ret / }).length).toBeGreaterThan(0), { timeout: 5000 });
  await ro();
};
const retLinks = () => screen.queryAllByRole('link', { name: /^Ret / });
const href = (navn: string) => screen.getByRole('link', { name: navn }).getAttribute('href');
const vis = async (p: Props = {}) => { const r = render(side(p)); await ro(); return r; };
const telefon = () => vi.stubGlobal('matchMedia', (q: string) => ({ matches: q.includes('max-width'), addEventListener() {}, removeEventListener() {} }));

beforeEach(() => { window.sessionStorage.clear(); window.history.replaceState(null, '', `/person/${P}`); lag.fejl = false; lag.datoer = { '900050': '⚭ 1. maj 1720' }; lag.kilder = {}; lag.steder = {}; });
afterEach(() => { vi.unstubAllGlobals(); vi.restoreAllMocks(); });

const toFamilier = () => {
  const model = bygModel();
  const ix = (model as unknown as { indexes: { unionById: Record<string, object> } }).indexes;
  ix.unionById.f900051 = { id: 'f900051', p1: P, p2: '900003', p2_name: null, year: 1720 };
  lag.kilder = { '900050': { vielse: ['8'], skilsmisse: [] }, '900051': { vielse: ['7'], skilsmisse: [] } };
  return model;
};

// Står først: modulet må ikke være hentet af en anden test.
describe('hvem ser kontakten', () => {
  it.each([['gaest_intet', false], ['medlem_intet', true]])('%s: hverken kontakt, knap eller hentning af filen', async (_navn, medlem) => {
    window.sessionStorage.setItem('daa.ret-til', '1');
    await vis({ redaktion: false, medlem });
    expect(kontakt()).toBeNull();
    expect(retLinks()).toEqual([]);
    expect(lag.hentet).toBe(0);
  });
  it('kunne filen ikke hentes: kontakten kan slås fra igen, fejlen er en status, og »Prøv igen« husker udgaven', async () => {
    const genindlaes = vi.spyOn(sideHandling, 'genindlaes').mockImplementation(() => {});
    await vis();
    fireEvent.click(screen.getByRole('button', { name: 'DAA 1939' }));
    // Skærmlæsere annoncerer kun tekst, der sættes ind i et område, som allerede findes.
    const [status] = screen.getAllByRole('status').filter((e) => e.getAttribute('aria-live') === 'polite');
    lag.fejl = true;
    await act(async () => { fireEvent.click(kontakt()!); });
    const fejl = () => screen.queryByText('Kunne ikke hentes.');
    await waitFor(() => expect(fejl()).toBeTruthy());
    expect(fejl()!.closest('[role="status"]')).toBe(status);
    expect(screen.getByRole('heading', { level: 1 }).textContent).toBe('Henrik Eksempel');
    expect(retLinks()).toEqual([]);
    fireEvent.click(screen.getByRole('button', { name: 'Ret denne side' }));
    expect(kontakt()!.getAttribute('aria-pressed')).toBe('false');
    expect(fejl()).toBeNull();
    await act(async () => { fireEvent.click(kontakt()!); });
    await waitFor(() => expect(fejl()).toBeTruthy());
    fireEvent.click(within(fejl()!.closest<HTMLElement>('[role="status"]')!).getByRole('button', { name: 'Prøv igen' }));
    expect(genindlaes).toHaveBeenCalledTimes(1);
    expect(window.location.search).toBe('?udgave=7');
    expect(window.sessionStorage.getItem('daa.ret-til')).toBe('1');
    // Den nyeste besked vinder: et kopieret link skjules ikke af den ældre hentefejl.
    Object.defineProperty(navigator, 'clipboard', { value: { writeText: vi.fn(async () => {}) }, configurable: true, writable: true });
    await act(async () => { fireEvent.click(screen.getByRole('button', { name: 'Kopiér link' })); });
    expect(screen.getByText('Linket er kopieret.')).toBeTruthy();
    expect(fejl()).toBeNull();
    fireEvent.click(kontakt()!);
    await act(async () => { fireEvent.click(kontakt()!); });
    await waitFor(() => expect(fejl()).toBeTruthy());
    // Lykkes hentningen bagefter, står fejlen ikke ved siden af knapperne.
    lag.fejl = false;
    fireEvent.click(kontakt()!);
    await taend();
    expect(fejl()).toBeNull();
    expect(retLinks().length).toBeGreaterThan(0);
  });
});

describe('kontakten', () => {
  const udenRedaktion = (c: HTMLElement) => {
    const kopi = c.cloneNode(true) as HTMLElement;
    kopi.querySelectorAll('a, button').forEach((e) => { if (e.textContent === 'Åbn i redaktionen' || e.textContent === 'Ret denne side') e.remove(); });
    return kopi.innerHTML;
  };
  it('slaaet_fra_uaendret: redaktørens side er medlemmets bortset fra to knapper, og linjerne monteres ikke på ny', async () => {
    const m = await vis({ redaktion: false, medlem: true });
    const medlem = udenRedaktion(m.container);
    m.unmount();
    const r = await vis();
    const fra = r.container.innerHTML;
    const linje = screen.getByText('Amtmand, Eksempelamt');
    const liv = screen.getByText('Eksempelkirken', { exact: false });
    await taend();
    expect(screen.getByText('Amtmand, Eksempelamt')).toBe(linje);
    expect(screen.getByText('Eksempelkirken', { exact: false })).toBe(liv);
    await taend();
    expect(r.container.innerHTML).toBe(fra);
    expect(udenRedaktion(r.container)).toBe(medlem);
  });
  it('huskes_i_fanen', async () => {
    const r = await vis();
    await taend();
    r.unmount();
    await vis();
    expect(kontakt()!.getAttribute('aria-pressed')).toBe('true');
    expect(retLinks().length).toBeGreaterThan(0);
  });
  it('uden_lager: kontakten virker stadig', async () => {
    for (const m of ['getItem', 'setItem', 'removeItem'] as const) vi.spyOn(Storage.prototype, m).mockImplementation(() => { throw new Error('nej'); });
    await vis();
    await taend();
    expect(retLinks().length).toBeGreaterThan(0);
  });
  it('log_ud_slaar_fra', async () => {
    const r = await vis();
    await taend();
    r.rerender(side({ redaktion: false }));
    await ro();
    expect(retLinks()).toEqual([]);
    expect(window.sessionStorage.getItem('daa.ret-til')).toBeNull();
    r.rerender(side());
    await ro();
    expect(kontakt()!.getAttribute('aria-pressed')).toBe('false');
  });
});

describe('knapperne', () => {
  const taendt = async (p: Props = {}) => { const r = await vis(p); await taend(); return r; };

  it('hver_linje_har_ret', async () => {
    await taendt();
    expect(href('Ret Født')).toBe(`/redaktion/person/${P}/samlet?udgave=8&fakta=900501`);
    expect(href('Ret Død')).toBe(`/redaktion/person/${P}/samlet?udgave=8&fakta=900503`);
    expect(href('Ret Titel')).toBe(`/redaktion/person/${P}/samlet?udgave=8&fakta=900508`);
    expect(href('Ret Begravet, kun i DAA 1939')).toBe(`/redaktion/person/${P}/samlet?udgave=8&fakta=900505`);
    expect(href('Ret Amtmand, Eksempelamt, 1730–47')).toBe(`/redaktion/person/${P}/samlet?udgave=8&relation=900021,900022`);
    expect(href('Ret Eksempelgård')).toBe(`/redaktion/person/${P}/samlet?udgave=8&relation=900023`);
    expect(href('Ret vielsen med Anna Eksempel')).toBe('/redaktion/family/900050');
    expect(href('Ret biografien')).toBe(`/redaktion/person/${P}`);
    expect(href('Ret billederne')).toBe(`/redaktion/person/${P}`);
  });
  it('redaktionens oplysninger og dæmpede noter får hver sin »Ret« med egne fakta', async () => {
    const { default: RetKnap } = await import('../RetLag');
    const egen = (vaerdi: string, id: string) => ({ vaerdi, kilder: [], factIds: [id] });
    const linje = (o: object) => ({ noter: [], andre: [], ...o });
    let kald = 0;
    render(<PersonFakta error={false} renderRet={(sted, linjer) => <RetKnap key={kald++} plads={{ slags: 'sted', sted, linjer, foedt: false }} personId={P} udgave="8" />} visning={{
      linjer: [
        linje({ noegle: 'a', faktatype: 'begravelse', vaerdi: 'Eksempelkirken', factIds: ['900701'], redaktionens: [egen('Eksempelhaven', '900702')] }),
        linje({ noegle: 'b', faktatype: 'død', vaerdi: '1747', factIds: ['900703'], erRedaktionens: { kilder: [] }, redaktionens: [egen('1748', '900704')] }),
        linje({ noegle: 'c', faktatype: 'titel', vaerdi: 'kammerherre', factIds: ['900705'], ogsaaSom: [{ udgave: D39, frase: 'nævner', vaerdi: 'junker', fejl: false, factIds: ['900706'] }] }),
      ],
      kunI: [{ udgave: D39, faktatype: 'dåb', vaerdier: [], steder: [], factIds: [], redaktionens: [egen('Eksempeldåb', '900707')] }],
    } as never} />);
    for (const [fakta, navn] of [
      ['900701', 'Begravet'],
      ['900702', 'redaktionens oplysning: Begravet'], // under bogens linje
      ['900703', 'redaktionens oplysning: Død'], // linjen selv
      ['900704', 'redaktionens oplysning: Død, 1748'], // to med samme navn: værdien med
      ['900707', 'redaktionens oplysning: Døbt, kun i DAA 1939'], // »Kun i …«
      ['900706', 'noten om Titel i DAA 1939'],
    ]) expect(href(`Ret ${navn}`)).toBe(`/redaktion/person/${P}/samlet?udgave=8&fakta=${fakta}`);
  });
  it('et gods i begge udgaver sender kun den viste udgaves id’er, og et embede uden id’er fører til den gamle skærm', async () => {
    const d = detalje();
    d.estates = [...d.estates, { id: '900060', navn: 'Eksempelgård', personId: GL, period: '1720–', relationIds: ['900024'] }];
    d.offices = [{ label: 'Hofmester', period: '', rolle: 'hofmester' }];
    await taendt({ detail: d });
    expect(href('Ret Eksempelgård')).toBe(`/redaktion/person/${P}/samlet?udgave=8&relation=900023`);
    expect(href('Ret Hofmester')).toBe(`/redaktion/person/${P}`);
  });
  it('en slags uden felt fører til den gamle skærm', async () => {
    const { default: RetKnap, KENDTE_FAKTATYPER } = await import('../RetLag');
    render(<RetKnap plads={{ slags: 'fakta', ider: ['900510'], navn: 'kendetegn', faktatype: 'kendetegn' }} personId={P} udgave="8" />);
    expect(href('Ret kendetegn')).toBe(`/redaktion/person/${P}`);
    expect([...KENDTE_FAKTATYPER].sort()).toEqual(Object.values(FELT_FAKTATYPE).sort());
  });
  it('ingen_blindgyde: hver plads har sit mål, også med den ældre udgave valgt', async () => {
    const d = detalje();
    d.estates = [...d.estates, { id: '900061', navn: 'Ældregård', personId: GL, period: '', relationIds: ['900025'] }];
    d.offices = [...d.offices!, { label: 'Hofmester', period: '', rolle: 'hofmester' }];
    d.media = [{ id: '900070', personId: GL, primaer: true, slags: 'foto', titel: 'Portræt', url: 'https://example.test/a.jpg' } as never,
      { id: '900071', personId: GL, slags: 'foto', titel: 'Billede', url: 'https://example.test/b.jpg' } as never];
    d.faktaInput!.stedForFakta = { '900505': { faktatype: 'begravelse', stedId: 900063, navn: 'Eksempelkirken' } as never };
    await vis({ detail: d });
    await taend();
    fireEvent.click(screen.getByRole('button', { name: 'DAA 1939' }));
    await ro();
    const par = retLinks().map((l) => [l.getAttribute('aria-label'), l.getAttribute('href')]);
    const faktisk = Object.fromEntries(par);
    expect(Object.keys(faktisk)).toHaveLength(par.length); // to links med samme navn
    const samlet = (q: string) => `/redaktion/person/${P}/samlet?udgave=7&${q}`;
    expect(faktisk).toEqual({
      'Ret Født': samlet('fakta=900502'),
      'Ret Begravet': samlet('fakta=900505'),
      'Ret Død, kun i DAA 2018-20': samlet('fakta=900503'),
      'Ret Titel, kun i DAA 2018-20': samlet('fakta=900508'),
      'Ret Amtmand, Eksempelamt, 1730–47': samlet('relation=900021,900022'),
      'Ret Hofmester': `/redaktion/person/${P}`,
      'Ret Ældregård': samlet('relation=900025'),
      'Ret vielsen med Anna Eksempel': '/redaktion/family/900050',
      'Ret biografien': `/redaktion/person/${GL}`,
      'Ret billederne': `/redaktion/person/${GL}`,
      'Ret livsrejsen': `/redaktion/steder`,
    });
  });
  it('ingen_blindgyde på nyeste udgave: portræt og noter', async () => {
    // En markeret post (henvisning til hovedopslaget) giver den dæmpede note.
    const d = detalje([...ROWS, row('900005', 'titel', 'junker', { fact_id: 900509 })]);
    Object.assign(d.faktaInput!, { udgaveForPersonRaekke: { [P]: '8', [GL]: '7', '900005': '8' } });
    const model = Object.assign(bygModel(), { postMarkeringer: [{ fra: '900005', til: P, rolle: 'henviser_til' as const }] }) as Model;
    d.media = [{ id: '900070', personId: GL, primaer: true, slags: 'foto', titel: 'Portræt', url: 'https://example.test/a.jpg' } as never];
    await taendt({ detail: d, model });
    const par = retLinks().map((l) => [l.getAttribute('aria-label'), l.getAttribute('href')]);
    const faktisk = Object.fromEntries(par);
    expect(Object.keys(faktisk)).toHaveLength(par.length);
    expect(faktisk['Ret portrættet']).toBe(`/redaktion/person/${GL}`);
    expect(faktisk['Ret noten om Titel i DAA 2018-20']).toBe(`/redaktion/person/${P}/samlet?udgave=8&fakta=900509`);
  });
  it('biografi og billeder fører til den viste posts række', async () => {
    const d = detalje();
    d.media = [{ id: '900070', personId: P, slags: 'foto', titel: 'A', url: 'https://example.test/a.jpg' } as never,
      { id: '900071', personId: GL, slags: 'foto', titel: 'B', url: 'https://example.test/b.jpg' } as never];
    await taendt({ detail: d });
    expect(href('Ret biografien')).toBe(`/redaktion/person/${P}`);
    expect(href('Ret billederne, DAA 2018-20')).toBe(`/redaktion/person/${P}`);
    expect(href('Ret billederne, DAA 1939')).toBe(`/redaktion/person/${GL}`);
  });
  it('to familier for samme par: »Ret vielsen« åbner den, den viste dato kommer fra', async () => {
    const model = toFamilier();
    lag.datoer = { '900050': '⚭ 1720', '900051': '⚭ 1. maj 1720' };
    await taendt({ model });
    expect(href('Ret vielsen med Anna Eksempel')).toBe('/redaktion/family/900051');
    expect(screen.getAllByRole('link', { name: /Ret vielsen/ })).toHaveLength(1);
  });
  it('to familier uden dato: et link pr. familie med udgavens navn', async () => {
    const model = toFamilier();
    lag.datoer = {};
    await taendt({ model });
    expect(href('Ret vielsen med Anna Eksempel, DAA 2018-20')).toBe('/redaktion/family/900050');
    expect(href('Ret vielsen med Anna Eksempel, DAA 1939')).toBe('/redaktion/family/900051');
  });
  it('to noter fra samme udgave får værdien med i navnet', async () => {
    const { default: RetKnap } = await import('../RetLag');
    let navne = 0;
    const note = (vaerdi: string, id: string) => ({ udgave: D39, frase: 'nævner', vaerdi, fejl: false, factIds: [id] });
    render(<PersonFakta error={false} renderRet={(sted, linjer) => <RetKnap key={navne++} plads={{ slags: 'sted', sted, linjer, foedt: false }} personId={P} udgave="8" />} visning={{
      linjer: [{ noegle: 'c', faktatype: 'titel', vaerdi: 'kammerherre', factIds: ['900705'], noter: [], andre: [], ogsaaSom: [note('junker', '900706'), note('ridder', '900707')] }],
      kunI: [],
    } as never} />);
    expect(href('Ret noten om Titel i DAA 1939, junker')).toContain('fakta=900706');
    expect(href('Ret noten om Titel i DAA 1939, ridder')).toContain('fakta=900707');
  });
  it('en slags uden felt fører til faktummets egen række', async () => {
    const d = detalje([...ROWS, row(GL, 'kendetegn', 'rødt hår', { fact_id: 900510 })]);
    await taendt({ detail: d });
    expect(href('Ret Kendetegn, kun i DAA 1939')).toBe(`/redaktion/person/${GL}`);
  });
  it('telefon: portræt uden galleri siger »Rettes på computer«', async () => {
    telefon();
    const uden = detalje(); uden.media = [];
    const a = await taendt({ detail: uden });
    const antal = screen.getAllByText('Rettes på computer').length;
    a.unmount(); window.sessionStorage.clear();
    const med = detalje(); med.media = [med.media![0]];
    await taendt({ detail: med });
    expect(screen.getAllByText('Rettes på computer')).toHaveLength(antal + 1);
    // Ved miniaturen, ikke løst nede under siden.
    expect(screen.getByRole('button', { name: /^Vis portrættet af / }).parentElement!.textContent).toContain('Rettes på computer');
  });
  it('telefon_gammel_skaerm: den gamle skærm vises som »Rettes på computer«, formularerne har knapper på 44 px', async () => {
    telefon();
    await taendt();
    expect(screen.getAllByText('Rettes på computer').length).toBeGreaterThan(0);
    expect(screen.queryByRole('link', { name: 'Ret biografien' })).toBeNull();
    expect(screen.getByRole('link', { name: 'Ret Født' }).style.minHeight).toBe('44px');
  });
});

describe('hvor kommer det fra?', () => {
  const aabn = async (navn: string) => {
    const knap = screen.getByRole('button', { name: `Hvor kommer det fra? ${navn}` });
    await act(async () => { fireEvent.click(knap); });
    expect(knap.getAttribute('aria-expanded')).toBe('true');
    return within(document.getElementById(knap.getAttribute('aria-controls')!)!);
  };
  it('leveaar_viser_linjer', async () => {
    await vis(); await taend();
    const boks = await aabn('Leveår');
    expect(boks.getAllByRole('link').map((l) => l.textContent)).toEqual(['Født', 'Død']);
  });
  it('floruit_forklares: uden fødsel og død vises de daterede linjer', async () => {
    await vis({ model: bygModel('Nævnes 1340–1350'), detail: detalje([row(P, 'floruit', '1340–1350', { fact_id: 900530 }), row(P, 'titel', 'væbner', { fact_id: 900531 })]) });
    await taend();
    const boks = await aabn('Leveår');
    expect(boks.getByText('Årene er de første og sidste, personen er nævnt i.')).toBeTruthy();
    expect(boks.getAllByRole('link')).toHaveLength(1);
  });
  it('uden slægtskabslinje intet spørgsmål om slægtskab', async () => {
    await vis(); await taend();
    expect(screen.queryByRole('button', { name: 'Hvor kommer det fra? Slægtskab' })).toBeNull();
  });
  it('slaegtskab_forklares', async () => {
    await vis({ meId: '900004' });
    await taend();
    expect((await aabn('Slægtskab')).getByText('Beregnet ud fra familien nedenfor.')).toBeTruthy();
  });
  it('statuslinjen nævner kun de dele, der står i den, med links til dem', async () => {
    const r = await vis({ detail: detalje(ROWS.filter((x) => x.faktatype !== 'titel')) }); await taend();
    const boks = await aabn('Statuslinje');
    expect(boks.getByText('Sat sammen af embede.')).toBeTruthy();
    expect(boks.getByRole('link', { name: 'Amtmand, Eksempelamt' }).getAttribute('href')).toBe(`/redaktion/person/${P}/samlet?udgave=8&relation=900021,900022`);
    expect(boks.getAllByRole('link')).toHaveLength(1);
    r.unmount();
  });
  it('statuslinje fra en titellinje: »titel« med link til linjen', async () => {
    await vis(); await taend();
    const boks = await aabn('Statuslinje');
    expect(boks.getByText('Sat sammen af titel.')).toBeTruthy();
    expect(boks.getByRole('link', { name: 'Titel' }).getAttribute('href')).toBe(`/redaktion/person/${P}/samlet?udgave=8&fakta=900508`);
  });
  it('statuslinje med tre dele nævner netop dem', async () => {
    const model = bygModel() as unknown as { byId: Record<string, { koen?: string; title: string }>; foedenavne: Record<string, string> };
    Object.assign(model.byId[P], { koen: 'kvinde', title: 'komtesse' });
    Object.assign(model.byId['900003'], { koen: 'mand', title: 'greve' });
    model.foedenavne = { [P]: 'Eksempel', '900003': 'Prøve' };
    (model as { skilsmisser?: object }).skilsmisser = {};
    await vis({ model: model as unknown as Model }); await taend();
    expect(screen.getByText('Komtesse Eksempel, gift grevinde Prøve')).toBeTruthy();
    expect((await aabn('Statuslinje')).getByText('Sat sammen af titel, navn og ægteskab.')).toBeTruthy();
  });
  it.each([[true, 'navn'], [false, 'linje']])('anden slægt, linjen er kun slægten selv: %s → forklaringen siger »%s«', async (kunSlaegten, ord) => {
    const model = bygModel() as unknown as { byId: Record<string, { koen?: string; title: string }>; [k: string]: unknown };
    Object.assign(model.byId[P], { koen: 'kvinde', title: '' });
    Object.assign(model.byId['900003'], { koen: 'mand', title: 'greve' });
    const linje = 'slaegt:900002:lineage:900005';
    model.lineage = { byPerson: { '900003': [linje] }, list: [{ linje, count: 1, headId: '900003', navn: 'Prøveslægt', kunSlaegten }], navn: { [linje]: 'Prøveslægt' } };
    model.slaegtsnavne = { '900002': 'Prøveslægt' };
    model.skilsmisser = {};
    await vis({ model: model as unknown as Model, detail: detalje(ROWS.filter((x) => x.faktatype !== 'titel')) }); await taend();
    expect(screen.getByText('Gift grevinde Prøveslægt')).toBeTruthy();
    expect((await aabn('Statuslinje')).getByText(`Sat sammen af ${ord} og ægteskab.`)).toBeTruthy();
  });
  // Slutreview F1: årene og titlen ved navnet følger ikke udgavevælgeren, så linkene må heller ikke.
  const samlet = (years?: string) => Object.assign(bygModel(years), { canonicalIdById: { [GL]: P } }) as Model;
  const links = async (navn: string) => (await aabn(navn)).getAllByRole('link').map((l) => [l.textContent, l.getAttribute('href')]);
  const til = (udgave: string, fakta: string) => `/redaktion/person/${P}/samlet?udgave=${udgave}&fakta=${fakta}`;
  it('ældre udgave valgt og uenige fødselsår: leveårene peger på den post, årene kommer fra', async () => {
    await vis({ model: samlet('* 1702'), detail: detalje([row(P, 'fødsel', '1702', { fact_id: 900501 }), row(GL, 'fødsel', '1704', { fact_id: 900502 }), row(GL, 'død', '1747', { fact_id: 900541 })]) });
    await taend();
    fireEvent.click(screen.getByRole('button', { name: 'DAA 1939' }));
    await ro();
    expect(await links('Leveår')).toEqual([['Født, i DAA 2018-20', til('7', '900501')]]);
  });
  it('siger den kanoniske post intet om årene, peger linkene på den ældre', async () => {
    await vis({ model: samlet('† 1747'), detail: detalje([row(P, 'titel', 'kammerherre', { fact_id: 900508 }), row(GL, 'død', '1747', { fact_id: 900541 })]) });
    await taend();
    expect(await links('Leveår')).toEqual([['Død, i DAA 1939', til('8', '900541')]]);
  });
  // Slutfix 2: forklaringen regner på de samme data som databasens visning_foedt/visning_doed.
  it('en udateret død i nyeste udgave siger intet om årene: linket går til den daterede i 1939', async () => {
    await vis({ model: samlet('† 1747'), detail: detalje([row(P, 'død', 'i udlandet', { fact_id: 900503 }), row(GL, 'død', '1747', { fact_id: 900541 })]) });
    await taend();
    expect(await links('Leveår')).toEqual([['Død, i DAA 1939', til('8', '900541')]]);
  });
  it('en omstridt fødsel i nyeste udgave vises ikke ved navnet og får intet link', async () => {
    await vis({ model: samlet('* 1704'), detail: detalje([row(P, 'fødsel', '1702', { fact_id: 900501, conclusion_status: 'omstridt' }), row(GL, 'fødsel', '1704', { fact_id: 900502 })]) });
    await taend();
    expect(await links('Leveår')).toEqual([['Født, i DAA 1939', til('8', '900502')]]);
  });
  it('passer de udregnede år ikke med årene ved navnet, påstås intet', async () => {
    await vis({ model: samlet('* 1699 † 1747') });
    await taend();
    const boks = await aabn('Leveår');
    expect(boks.getByText('Årene står ikke på en linje på siden.')).toBeTruthy();
    expect(boks.queryAllByRole('link')).toHaveLength(0);
  });
  it('en omstridt eller tom titel giver intet titellink', async () => {
    const model = samlet() as unknown as { byId: Record<string, { title: string }> };
    model.byId[P].title = 'greve';
    await vis({ model: model as unknown as Model, detail: detalje([
      row(P, 'titel', 'greve', { fact_id: 900508, conclusion_status: 'omstridt' }),
      row(P, 'titel', 'greve', { fact_id: 900507, vaerdi_tekst: null }),
      row(GL, 'titel', 'greve', { fact_id: 900509 })]) });
    await taend();
    expect((await links('Statuslinje')).filter(([n]) => n!.startsWith('Titel'))).toEqual([['Titel, i DAA 1939', til('8', '900509')]]);
  });
  it('har faktummet også en henvisning i den valgte udgave, nævnes den anden ikke', async () => {
    const r = row(P, 'fødsel', '1702', { fact_id: 900501 });
    await vis({ model: bygModel('* 1702'), detail: detalje([{ ...r, source_id: 7, source_label: 'DAA 1939' }, r]) });
    await taend();
    expect((await links('Leveår')).map(([n]) => n)).toEqual(['Født']);
  });
  it('ældre udgave valgt: statuslinjens titellink peger på den post, titlen kommer fra', async () => {
    const model = samlet() as unknown as { byId: Record<string, { title: string }> };
    model.byId[P].title = 'greve';
    await vis({ model: model as unknown as Model, detail: detalje([row(P, 'titel', 'greve', { fact_id: 900508 }), row(GL, 'titel', 'baron', { fact_id: 900509 })]) });
    await taend();
    fireEvent.click(screen.getByRole('button', { name: 'DAA 1939' }));
    await ro();
    expect((await links('Statuslinje')).filter(([n]) => n!.startsWith('Titel'))).toEqual([['Titel, i DAA 2018-20', til('7', '900508')]]);
  });
  it('står vielsens sted i en anden familie end datoen: et link pr. familie', async () => {
    const model = toFamilier();
    lag.datoer = { '900050': '⚭ 1. maj 1720' };
    lag.steder = { '900051': { sted: { faktatype: 'vielse', stedId: 900063, navn: 'Eksempelkirken' }, kilder: ['7'] } };
    await vis({ model }); await taend();
    expect(screen.getAllByRole('link', { name: /Ret vielsen/ }).map((a) => a.getAttribute('href'))).toEqual(['/redaktion/family/900050', '/redaktion/family/900051']);
  });
  it('kontakten ser anderledes ud, når den er til, og ikke kun på farven', async () => {
    await vis();
    const fra = kontakt()!.textContent;
    await taend();
    expect(kontakt()!.textContent).not.toBe(fra);
    expect(screen.getByRole('button', { name: 'Ret denne side' }).getAttribute('aria-pressed')).toBe('true');
    expect(kontakt()!.style.border).toContain('solid');
  });
  it('et nyt valg i vælgeren følger med i adressens ?udgave=', async () => {
    window.history.replaceState(null, '', `/person/${P}?udgave=7`);
    await vis();
    fireEvent.click(screen.getByRole('button', { name: 'DAA 2018-20' }));
    expect(window.location.search).toBe('?udgave=8');
  });
  it('uden ?udgave= i adressen skrives intet', async () => {
    await vis();
    fireEvent.click(screen.getByRole('button', { name: 'DAA 1939' }));
    expect(window.location.search).toBe('');
  });
  it.each([['mens der hentes', 'Henter …', { detail: null }], ['efter fejl', 'Oplysningerne kunne ikke hentes.', { detail: { ...detalje(), faktaInput: null, factsError: true } }]])(
    'leveårene påstår intet %s', async (_n, tekst, p) => {
      await vis(p as Props); await taend();
      const boks = await aabn('Leveår');
      expect(boks.getByText(tekst)).toBeTruthy();
      expect(boks.queryByText(/Årene/)).toBeNull();
    });
});

// Flere slægter (#916): mærket på en slægt, der ikke er udgivet, og »Ret« står på samme side.
describe('flere slægter', () => {
  it('en person fra to slægter, hvoraf den ene ikke er udgivet: mærke, begge slægter og »Ret« på linjerne', async () => {
    const model = bygModel() as unknown as { lineage: object };
    model.lineage = { byPerson: { [P]: ['slaegt:900001:lineage:900005', 'slaegt:900002:lineage:900006'] }, list: [], navn: {} };
    const slaegter = [{ id: '900001', slug: 'reventlow', navn: 'Reventlow' }, { id: '900002', slug: 'proeve', navn: 'Prøveslægt', ikkeUdgivet: true }];
    render(<SlaegterProvider value={{ slaegter, klar: true, fejl: false, proevIgen: () => {} }}>{side({ model: model as unknown as Model })}</SlaegterProvider>);
    await ro(); await taend();
    expect(screen.getByText('Prøveslægt: ikke udgivet')).toBeTruthy();
    expect(screen.getByRole('link', { name: 'Til slægten Prøveslægt' })).toBeTruthy();
    expect(retLinks().length).toBeGreaterThan(0);
    fireEvent.click(screen.getByRole('button', { name: 'DAA 1939' }));
    await waitFor(() => expect(retLinks().some((l) => l.getAttribute('href')!.includes('udgave=7'))).toBe(true));
  });
});

describe('udgave_fra_adressen', () => {
  it('?udgave= vælger udgaven; »Ret« bærer den', async () => {
    window.history.replaceState(null, '', `/person/${P}?udgave=7`);
    await vis(); await taend();
    expect(screen.getByRole('button', { name: 'DAA 1939' }).getAttribute('aria-pressed')).toBe('true');
    expect(href('Ret Født')).toBe(`/redaktion/person/${P}/samlet?udgave=7&fakta=900502`);
  });
  it('kommer udgaverne først med et senere svar, vælges den da', async () => {
    window.history.replaceState(null, '', `/person/${P}?udgave=7`);
    const r = await vis({ detail: { ...detalje(), bioVersions: [], faktaInput: null } });
    r.rerender(side());
    await ro();
    expect(screen.getByRole('button', { name: 'DAA 1939' }).getAttribute('aria-pressed')).toBe('true');
  });
  it('en ukendt udgave ses der bort fra, og et senere valg bliver stående', async () => {
    window.history.replaceState(null, '', `/person/${P}?udgave=900077`);
    await vis();
    expect(screen.getByRole('button', { name: 'DAA 2018-20' }).getAttribute('aria-pressed')).toBe('true');
    fireEvent.click(screen.getByRole('button', { name: 'DAA 1939' }));
    await ro();
    expect(screen.getByRole('button', { name: 'DAA 1939' }).getAttribute('aria-pressed')).toBe('true');
  });
  it('ingen links til andre sider bærer udgaven', async () => {
    window.history.replaceState(null, '', `/person/${P}?udgave=7`);
    const r = await vis({ redaktion: false });
    for (const a of r.container.querySelectorAll('a')) expect(a.getAttribute('href')).not.toContain('udgave=');
  });
});
