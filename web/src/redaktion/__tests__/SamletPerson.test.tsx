// @vitest-environment jsdom
// Personen samlet på én side (#552): hvad redaktøren ser. Opdigtede data.
import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { beforeEach, describe, expect, test, vi } from 'vitest';
import type { AppModel } from '../../data/types';

const mocks = vi.hoisted(() => ({ hentSamlet: vi.fn(), hentPersonStatus: vi.fn(), historik: [] as string[] }));
vi.mock('../../supabase', () => ({ supabase: { rpc: vi.fn(), from: vi.fn(), auth: { onAuthStateChange: vi.fn() } } }));
vi.mock('../samletData', async (orig) => ({ ...(await orig<typeof import('../samletData')>()), hentSamlet: mocks.hentSamlet, hentPersonStatus: mocks.hentPersonStatus }));
vi.mock('../../components/HistorikPanel', () => ({ HistorikPanel: ({ id }: { id: string }) => <div data-testid="historikpanel">{id}</div> }));

import { SamletPerson, type SamletKontrakt } from '../SamletPerson';
import { GAMMEL, GRUPPE, NY, U1939, detalje, model, raekke, redaktoerens, relation, samlet, udskudt } from './fixtur';

const status = (over: Record<string, unknown> = {}) => GRUPPE.ids.map((id) => ({ id, navn: null, levende: false, privat: false, upubliceret: false, ...over }));
const kontrakt = (over: Partial<SamletKontrakt> = {}): SamletKontrakt => ({
  dryRun: false, sources: [], kildelisteFejl: false, revision: 0, gem: vi.fn(), gemOcrFelt: vi.fn(), suppler: vi.fn(),
  forladSikkert: (v) => v(), fortryd: vi.fn(), ...over,
});
const vis = (o: { id?: string; m?: AppModel | null; k?: SamletKontrakt; fejl?: string | null; igen?: () => void } = {}) => {
  const side = (k: SamletKontrakt) => <SamletPerson id={o.id ?? NY} model={o.m === undefined ? model() : o.m} modelFejl={o.fejl ?? null}
    onProevIgen={o.igen ?? (() => {})} kontrakt={k} historikRaekke={null} onGammel={gammel} />;
  const r = render(side(o.k ?? kontrakt()));
  return { ...r, nyKontrakt: (k: SamletKontrakt) => r.rerender(side(k)) };
};
const gammel = vi.fn();
const sektion = (navn: string) => within(screen.getByRole('region', { name: navn }));
const linje = (navn: string) => within(sektion('Liv').getAllByRole('listitem').find((li) => li.textContent!.startsWith(navn))!);

beforeEach(() => {
  vi.clearAllMocks();
  mocks.hentPersonStatus.mockResolvedValue(status());
  mocks.hentSamlet.mockResolvedValue(samlet([]));
});

describe('hvem siden viser', () => {
  test('ukendt_id: siden siger det og linker til den gamle visning', () => {
    vis({ id: '900999' });
    expect(screen.getByRole('alert').textContent).toContain('findes ikke');
    expect(screen.getByRole('link', { name: 'Åbn den gamle visning' }).getAttribute('href')).toBe('/redaktion/person/900999');
    expect(mocks.hentSamlet).not.toHaveBeenCalled();
  });
  test('uafklaret_gruppe: siden siger det og viser rækken alene', async () => {
    vis({ id: '900003', m: model({ sammeSomKarantaene: ['900003', '900004'] }) });
    expect((await screen.findByRole('note', { name: 'Uafklaret sammenkædning' })).textContent).toContain('kan ikke samles');
    expect(mocks.hentSamlet.mock.calls[0][1]).toEqual({ ids: ['900003'], nyesteId: '900003', uafklaret: true });
    expect(screen.getByRole('link', { name: 'Åbn den gamle visning' })).toBeTruthy();
  });
  test('mens slægten hentes, og når den ikke kan hentes, er siden aldrig tom', () => {
    const igen = vi.fn();
    const { unmount } = vis({ m: null });
    expect(screen.getByRole('status').textContent).toContain('Henter');
    unmount();
    vis({ m: null, fejl: 'afbrudt', igen });
    fireEvent.click(screen.getByRole('button', { name: 'Prøv igen' }));
    expect(igen).toHaveBeenCalled();
  });
  test('levende_note: levende, privat og ikke-publiceret står øverst, og redaktøren får at vide, at gæster ikke ser siden', async () => {
    mocks.hentPersonStatus.mockResolvedValue(status({ levende: true, privat: true, upubliceret: true }));
    vis();
    await screen.findByText('Levende');
    expect(screen.getByText('Privat')).toBeTruthy();
    expect(screen.getByText('Ikke publiceret')).toBeTruthy();
    expect(screen.getByText('Du ser siden som redaktør. Gæster ser den ikke.')).toBeTruthy();
    expect(screen.getByRole('link', { name: /Vis som læser/ }).getAttribute('href')).toBe(`/person/${NY}`);
  });
  test('en afdød og offentlig person har ingen note; er kun den ene udgaves række ikke publiceret, står udgaven der', async () => {
    mocks.hentPersonStatus.mockResolvedValue(status().map((s) => ({ ...s, upubliceret: s.id === GAMMEL })));
    vis();
    await screen.findByText('Ikke publiceret: DAA 1939');
    expect(screen.queryByText(/Gæster ser den ikke/)).toBeNull();
  });
  test('navn og leveår følger det sidst hentede', async () => {
    mocks.hentPersonStatus.mockResolvedValue(status({ navn: 'Henrik Nyeksempel' }));
    mocks.hentSamlet.mockResolvedValue(samlet([], { livsraekker: [{ id: NY, foedt: '1702', doed: '1747', floruit: null }, { id: GAMMEL, foedt: null, doed: null, floruit: null }] }));
    vis();
    expect((await screen.findByRole('heading', { level: 1 })).textContent).toBe('Henrik Nyeksempel');
    expect(screen.getByText(/1702.*1747/)).toBeTruthy();
  });
});

describe('liv', () => {
  test('en_udgave_intet_skift', async () => {
    mocks.hentSamlet.mockResolvedValue(samlet([raekke('900003', 'fødsel', '1702')], {
      livsraekker: [{ id: '900003', foedt: '1702', doed: null, floruit: null }] }));
    vis({ id: '900003' });
    await waitFor(() => expect(linje('Født').getByText('1702')).toBeTruthy());
    expect(screen.queryByRole('group', { name: 'Udgave' })).toBeNull();
  });
  test('kun_i_maerke: samlet viser det, kun den ældre har; en enkelt udgave viser sit eget uden mærket', async () => {
    mocks.hentSamlet.mockResolvedValue(samlet([raekke(NY, 'fødsel', '1702'), raekke(GAMMEL, 'fødsel', '1702'), raekke(NY, 'død', '1747'),
      raekke(GAMMEL, 'død', '1741'), raekke(GAMMEL, 'begravelse', 'Eksempelkirken')]));
    vis();
    await waitFor(() => expect(linje('Begravet').getByText('Kun i DAA 1939')).toBeTruthy());
    expect(linje('Født').getByText('Begge udgaver')).toBeTruthy();
    expect(linje('Død').getByText('Udgaverne er uenige. DAA 1939 skriver: 1741')).toBeTruthy();
    const skift = within(screen.getByRole('group', { name: 'Udgave' }));
    expect(skift.getAllByRole('button').map((b) => b.textContent)).toEqual(['Samlet', 'DAA 2018-20', 'DAA 1939']);
    fireEvent.click(skift.getByRole('button', { name: 'DAA 2018-20' }));
    expect(screen.queryByText('Eksempelkirken')).toBeNull();
    fireEvent.click(skift.getByRole('button', { name: 'DAA 1939' }));
    expect(linje('Død').getByText('1741')).toBeTruthy();
    expect(linje('Begravet').queryByText(/Kun i/)).toBeNull();
  });
  test('redaktionens valgte oplysning er mærket, bogens ord står under, og siden påstår ikke, at læserne ser den', async () => {
    const f = raekke(NY, 'død', '1747');
    const egen = raekke(NY, 'død', '1748', { fact_id: f.fact_id, ...redaktoerens });
    mocks.hentSamlet.mockResolvedValue(samlet([{ ...f, chosen: false }, egen], { egne: new Set([String(egen.assertion_id)]) }));
    vis();
    await waitFor(() => expect(linje('Død').getByText('1748')).toBeTruthy());
    expect(linje('Død').getByText('Redaktionens oplysning')).toBeTruthy();
    expect(linje('Død').getByText('DAA 2018-20 skriver: 1747')).toBeTruthy();
    expect(linje('Død').getByText('I faktalisten ser læserne: 1747')).toBeTruthy();
    expect(linje('Død').queryByText('Vises ikke for læserne')).toBeNull();
  });
  test('redaktionens oplysning, som ingen linje hos læseren viser, er mærket »Vises ikke for læserne«', async () => {
    const egen = raekke(GAMMEL, 'død', '1748', redaktoerens);
    mocks.hentSamlet.mockResolvedValue(samlet([raekke(NY, 'fødsel', '1702'), raekke(GAMMEL, 'fødsel', '1702'), egen], { egne: new Set([String(egen.assertion_id)]) }));
    vis();
    await waitFor(() => expect(linje('Død').getByText('Vises ikke for læserne')).toBeTruthy());
    expect(linje('Død').getByText('Redaktionens oplysning')).toBeTruthy();
  });
  test('redaktionens oplysning på en anden udgaves række står ved den udgave', async () => {
    const f = raekke(GAMMEL, 'død', '1741');
    const egen = raekke(GAMMEL, 'død', '1742', { fact_id: f.fact_id, ...redaktoerens });
    mocks.hentSamlet.mockResolvedValue(samlet([raekke(NY, 'død', '1747'), { ...f, chosen: false }, egen], { egne: new Set([String(egen.assertion_id)]) }));
    vis();
    await waitFor(() => expect(linje('Død').getByText('Redaktionens oplysning (DAA 1939): 1742')).toBeTruthy());
    expect(linje('Død').getByText('1747')).toBeTruthy();
  });
  test('en omstridt linje og en linje uden valg siger det og linker til den gamle visning', async () => {
    const a = raekke(NY, 'død', '1747', { conclusion_status: 'omstridt', chosen: false });
    mocks.hentSamlet.mockResolvedValue(samlet([a, raekke(NY, 'død', '1749', { fact_id: a.fact_id, conclusion_status: 'omstridt', chosen: false })]));
    vis();
    await waitFor(() => expect(linje('Død').getByText('Omstridt')).toBeTruthy());
    expect(linje('Død').getByText(/1747/)).toBeTruthy();
    expect(linje('Død').getByText(/1749/)).toBeTruthy();
    expect(linje('Død').getByRole('link', { name: 'Se den i den gamle visning' }).getAttribute('href')).toBe(`/redaktion/person/${NY}`);
  });
  test('uden_evidens: siden siger det, og intet kan rettes', async () => {
    mocks.hentSamlet.mockResolvedValue(samlet([raekke(NY, 'fødsel', '1702')], { evidens: null }));
    vis();
    expect((await screen.findByText(/Redaktionens egne oplysninger kunne ikke hentes/)).closest('[role=alert]')).toBeTruthy();
    expect(screen.queryByRole('button', { name: /^Ret/ })).toBeNull();
  });
  test('kunne fakta ikke hentes, siger siden det i stedet for at ligne en person uden oplysninger', async () => {
    mocks.hentSamlet.mockResolvedValue(samlet([], { detail: detalje([], { factsError: true, faktaInput: null }) }));
    vis();
    expect(await screen.findByText('Fakta kunne ikke hentes.')).toBeTruthy();
  });
});

describe('embeder, godser, familie og bøgernes ord', () => {
  test('gods_ikke_for_laesere: alle ejerforhold fra alle udgaver, ét gods pr. linje', async () => {
    mocks.hentSamlet.mockResolvedValue(samlet([raekke(NY, 'fødsel', '1702'), raekke(GAMMEL, 'fødsel', '1702')], { relationer: [
      relation(900401, NY, { periode: '(1730-47)' }), relation(900402, GAMMEL, { rolle: 'forpagter' }),
      relation(900403, NY, { objektId: '900051', navn: 'Eksempellen', ikkeGods: true })] }));
    vis();
    await screen.findByText('Eksempelgård');
    const [gaard, len] = sektion('Godser').getAllByRole('listitem');
    expect(within(gaard).getByText(/ejer, 1730-47/)).toBeTruthy();
    expect(within(gaard).getAllByText('Vises ikke for læserne')).toHaveLength(1);
    expect(within(gaard).getByText('DAA 1939')).toBeTruthy();
    expect(within(len).getByText('Vises ikke for læserne')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'DAA 2018-20' }));
    expect(sektion('Godser').queryByText(/forpagter/)).toBeNull();
  });
  test('embeder_uden_ret: embeder og historiske begivenheder uden »Ret«, med link til den gamle visning', async () => {
    mocks.hentSamlet.mockResolvedValue(samlet([], { relationer: [
      relation(900401, NY, { art: 'hverv', objektType: 'organisation', objektId: '900060', navn: 'Eksempelamt', rolle: 'amtmand', periode: '1730–47' }),
      relation(900402, NY, { art: 'event', objektType: 'historical_event', objektId: '900070', navn: 'Begivenhed #900070', rolle: 'deltager' })] }));
    vis();
    await screen.findByText('amtmand · Eksempelamt');
    const s = sektion('Embeder');
    expect(s.getByText('Historisk begivenhed · deltager')).toBeTruthy();
    expect(s.queryByText(/900070/)).toBeNull();
    expect(s.queryByRole('button')).toBeNull();
    expect(s.getByRole('link', { name: 'Tilføj eller ret embeder i den gamle visning' }).getAttribute('href')).toBe(`/redaktion/person/${NY}`);
  });
  test('familien linker til de andres samlede sider og viser usikkerhed', async () => {
    const m = model({}, { unions: [{ id: 'f1', p1: '900003', p2: '900004', p2_name: null, year: null }],
      parentChild: [{ child: NY, parent: '900003', union: 'f1', konfidens: 'formodet' }, { child: NY, parent: '900004', union: 'f1', konfidens: 'sikker' }] });
    vis({ m });
    const l = await screen.findByRole('link', { name: 'Karl Eksempel' });
    expect(l.getAttribute('href')).toBe('/redaktion/person/900003/samlet');
    expect(sektion('Familie').getByText(/formodet/)).toBeTruthy();
  });
  test('bøgernes egne ord står med udgavens navn, og en kladde er mærket', async () => {
    const v = (sourceId: number, sourceLabel: string, narrativeText: string, over = {}) => ({ sourceId, sourceLabel, narrativeText, recordRef: `e:${sourceId}`,
      recordLabel: '', citationLabel: '', provenanceKind: 'source_record' as const, ...over });
    mocks.hentSamlet.mockResolvedValue(samlet([], { detail: detalje([], { bioVersions: [v(8, 'DAA 2018-20', 'Ny eksempeltekst.', { kunRedaktion: true }), v(7, U1939.label, 'Gammel eksempeltekst.')] as never }) }));
    vis();
    const s = await screen.findByRole('region', { name: 'Bøgernes egne ord' });
    expect(within(s).getByText('Ny eksempeltekst.')).toBeTruthy();
    expect(within(s).getByText(/Ikke udgivet/)).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'DAA 1939' }));
    expect(within(s).queryByText('Ny eksempeltekst.')).toBeNull();
    expect(within(s).getByText('Gammel eksempeltekst.')).toBeTruthy();
  });
  test('historikken har ét panel pr. række med udgavens navn', async () => {
    vis();
    await waitFor(() => expect(screen.getAllByTestId('historikpanel').map((p) => p.textContent)).toEqual([NY, GAMMEL]));
    expect(sektion('Historik').getAllByRole('heading', { level: 3 }).map((h) => h.textContent)).toEqual(['DAA 2018-20', 'DAA 1939']);
  });
});

describe('genhentning', () => {
  test('efter en skrivning hentes personen igen, og alt skiftes på én gang; det gamle står imens', async () => {
    mocks.hentSamlet.mockResolvedValue(samlet([raekke(NY, 'død', '1747')]));
    const k = kontrakt();
    const { nyKontrakt } = vis({ k });
    await waitFor(() => expect(linje('Død').getByText('1747')).toBeTruthy());
    const data = udskudt();
    mocks.hentSamlet.mockReturnValue(data.loefte);
    mocks.hentPersonStatus.mockResolvedValue(status({ navn: 'Henrik Nyeksempel' }));
    nyKontrakt({ ...k, revision: 1 });
    await act(async () => {});
    expect(linje('Død').getByText('1747')).toBeTruthy();
    expect(screen.queryByText('Henrik Nyeksempel')).toBeNull();
    await act(async () => { data.loes(samlet([raekke(NY, 'død', '1748')])); });
    expect(linje('Død').getByText('1748')).toBeTruthy();
    expect(screen.getByText('Henrik Nyeksempel')).toBeTruthy();
  });
  test('fejler genhentningen, står det gamle med en besked, og der kan prøves igen', async () => {
    mocks.hentSamlet.mockResolvedValueOnce(samlet([raekke(NY, 'død', '1747')])).mockRejectedValueOnce(new Error('afbrudt'))
      .mockResolvedValueOnce(samlet([raekke(NY, 'død', '1748')]));
    const k = kontrakt();
    const { nyKontrakt } = vis({ k });
    await waitFor(() => expect(linje('Død').getByText('1747')).toBeTruthy());
    nyKontrakt({ ...k, revision: 1 });
    await screen.findByText(/kan være forældet/);
    expect(linje('Død').getByText('1747')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Hent igen' }));
    await waitFor(() => expect(linje('Død').getByText('1748')).toBeTruthy());
    expect(screen.queryByText(/kan være forældet/)).toBeNull();
  });
  test('fejler den første hentning, er der en besked og »Prøv igen«', async () => {
    mocks.hentSamlet.mockRejectedValueOnce(new Error('afbrudt'));
    vis();
    fireEvent.click(await screen.findByRole('button', { name: 'Prøv igen' }));
    expect(await screen.findByRole('region', { name: 'Liv' })).toBeTruthy();
  });
});

test('en dæmpet linje står med læserens ord for en omtale, bogen nok har forkert, ikke som en almindelig værdi', async () => {
  const koordinat = { sourceId: '8', side: null, provenance: 'placement' } as const;
  const udgaveForPersonRaekke = { [NY]: '8', [GAMMEL]: '8' }; // to poster i samme udgave, den ene henviser til den anden
  const detail = detalje([raekke(NY, 'navn', 'Henrik'), raekke(GAMMEL, 'navn', 'Henrik', { source_id: 8, source_label: 'DAA 2018-20' }),
    raekke(GAMMEL, 'titel', 'kammerjunker', { source_id: 8, source_label: 'DAA 2018-20' })]);
  mocks.hentSamlet.mockResolvedValue(samlet([], { detail: { ...detail, faktaInput: { ...detail.faktaInput!, udgaveForPersonRaekke } } }));
  vis({ m: model({
    udgaveForPersonRaekke, postMarkeringer: [{ fra: GAMMEL, til: NY, rolle: 'henviser_til' }],
    koordinatForPersonRaekke: { [NY]: { ...koordinat, nr: 'I-1' }, [GAMMEL]: { ...koordinat, nr: 'II-14' } } as never,
  }) });
  await waitFor(() => expect(linje('Titel').getByText(/II-14.*kammerjunker/)).toBeTruthy());
  expect(linje('Titel').queryByText('kammerjunker')).toBeNull();
});
