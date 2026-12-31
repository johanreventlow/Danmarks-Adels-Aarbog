// @vitest-environment jsdom
// Personen samlet på én side (#552): hvad redaktøren ser. Opdigtede data.
import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, test, vi } from 'vitest';
import type { PublicPersonFactRow } from '@daa/core';
import type { FeltEvidens, Kilde } from '../../data/redaktionRead';
import type { AppModel } from '../../data/types';

const mocks = vi.hoisted(() => ({ hentSamlet: vi.fn(), hentPersonStatus: vi.fn(), historik: [] as string[] }));
vi.mock('../../supabase', () => ({ supabase: { rpc: vi.fn(), from: vi.fn(), auth: { onAuthStateChange: vi.fn() } } }));
vi.mock('../samletData', async (orig) => ({ ...(await orig<typeof import('../samletData')>()), hentSamlet: mocks.hentSamlet, hentPersonStatus: mocks.hentPersonStatus }));
vi.mock('../../components/HistorikPanel', () => ({ HistorikPanel: ({ id }: { id: string }) => <div data-testid="historikpanel">{id}</div> }));

import { SamletPerson, type SamletKontrakt } from '../SamletPerson';
import { GAMMEL, GRUPPE, NY, U1939, detalje, model, raekke, redaktoerens, relation, samlet, udskudt } from './fixtur';

const status = (over: Record<string, unknown> = {}) => GRUPPE.ids.map((id) => ({ id, navn: null, levende: false, privat: false, upubliceret: false, ...over }));
const kontrakt = (over: Partial<SamletKontrakt> = {}): SamletKontrakt => ({
  dryRun: false, sources: [], kildelisteFejl: false, revision: 0, gem: vi.fn(), gemOcrFelt: vi.fn(),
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
    expect(screen.queryByText(/^Skjult for gæster/)).toBeNull();
    expect(screen.getByText('Du ser siden som redaktør. Gæster ser den ikke.')).toBeTruthy();
    expect(screen.getByRole('link', { name: /Vis som læser/ }).getAttribute('href')).toBe(`/person/${NY}`);
  });
  test('nyligt_doed: databasen skjuler personen uden et andet mærke (#909)', async () => {
    mocks.hentPersonStatus.mockResolvedValue(status({ skjult: true }));
    vis();
    await screen.findByText('Skjult for gæster, fordi personen er død inden for ti år eller kan være det');
    expect(screen.getByText('Du ser siden som redaktør. Gæster ser den ikke.')).toBeTruthy();
  });
  test('en afdød og offentlig person har ingen note; er kun den ene udgaves række ikke publiceret, står udgaven der', async () => {
    mocks.hentPersonStatus.mockResolvedValue(status().map((s) => ({ ...s, upubliceret: s.id === GAMMEL })));
    vis();
    await screen.findByText('Ikke publiceret: DAA 1939');
    expect(screen.queryByText(/Gæster ser den ikke/)).toBeNull();
  });
  test.each([
    ['almindeligt: den nyeste række, uden note', {}, NY, null],
    ['kun den ældre er ikke publiceret: stadig den nyeste', { [GAMMEL]: { upubliceret: true } }, NY, null],
    ['kun den nyeste er ikke publiceret: den ældre, med note', { [NY]: { upubliceret: true } }, GAMMEL, 'Gæster ser personen uden DAA 2018-20, som ikke er publiceret.'],
    ['helt skjult person: den nyeste, uden note', { [NY]: { levende: true } }, NY, null],
  ] as [string, Record<string, object>, string, string | null][])('»Vis som læser«, %s', async (_navn, over, maal, note) => {
    mocks.hentPersonStatus.mockResolvedValue(status().map((s) => ({ ...s, ...over[s.id] })));
    vis();
    await screen.findByRole('region', { name: 'Liv' });
    expect(screen.getByRole('link', { name: /Vis som læser/ }).getAttribute('href')).toBe(`/person/${maal}`);
    expect(screen.queryByText(/^Gæster ser personen uden/)?.textContent ?? null).toBe(note);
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
  test('redaktionens valgte oplysning er mærket, og bogens ord står ved siden af; læserne ser begge, så der er intet at tilføje', async () => {
    const f = raekke(NY, 'død', '1747');
    const egen = raekke(NY, 'død', '1748', { fact_id: f.fact_id, ...redaktoerens });
    mocks.hentSamlet.mockResolvedValue(samlet([{ ...f, chosen: false }, egen], { egne: new Set([String(egen.assertion_id)]) }));
    vis();
    await waitFor(() => expect(linje('Død').getByText('1748')).toBeTruthy());
    expect(linje('Død').getByText('Redaktionens oplysning')).toBeTruthy();
    expect(linje('Død').getByText('DAA 2018-20 skriver: 1747')).toBeTruthy();
    expect(linje('Død').queryByText(/[Ll]æserne/)).toBeNull();
  });
  test('et navn følger navnereglerne: siden siger, at læserne ser bogens', async () => {
    const f = raekke(NY, 'tilnavn', 'den lange');
    const egen = raekke(NY, 'tilnavn', 'den korte', { fact_id: f.fact_id, ...redaktoerens });
    mocks.hentSamlet.mockResolvedValue(samlet([{ ...f, chosen: false }, egen], { egne: new Set([String(egen.assertion_id)]) }));
    vis();
    await waitFor(() => expect(sektion('Liv').getByText('Læserne ser på siden: den lange')).toBeTruthy());
  });
  test('kunne kilderne ikke hentes, loves hverken, at læserne ser den, eller at de ikke gør', async () => {
    const f = raekke(NY, 'død', '1747');
    const egen = raekke(NY, 'død', '1748', { fact_id: f.fact_id, ...redaktoerens });
    const vurderet = raekke(NY, 'titel', 'kammerherre', { udgavens_ord: false }); // dens kilde er registreret
    const rows = [{ ...f, chosen: false }, egen, vurderet];
    const d = detalje(rows);
    mocks.hentSamlet.mockResolvedValue(samlet(rows, { egne: new Set([egen, vurderet].map((x) => String(x.assertion_id))),
      detail: { ...d, faktaInput: { ...d.faktaInput!, egneUdenKilde: new Set(), kildeopslagFejlet: true } } }));
    vis();
    await waitFor(() => expect(linje('Død').getByText('Det kan ikke ses her, hvad læserne ser')).toBeTruthy());
    expect(linje('Død').queryByText('Vises ikke for læserne')).toBeNull();
    expect(linje('Titel').queryByText(/læserne/i)).toBeNull();
  });
  // Redaktionens 1748 på den nyeste række; `hjemme` = den nyeste bogs egen død (null = den har ingen), DAA 1939 skriver 1748.
  test.each([['skriver noget andet', '1747', 'Også i DAA 1939'], ['har ingen', null, null], ['skriver det samme', '1748', 'Begge udgaver']] as [string, string | null, string | null][])(
    '»Begge udgaver« kun, når begge bøger siger det samme som linjen: den nyeste bog %s', async (_navn, hjemme, forventet) => {
      const egen = raekke(NY, 'død', '1748', { fact_id: 900501, ...redaktoerens });
      const bogens = hjemme === null ? [] : [raekke(NY, 'død', hjemme, { fact_id: 900501, chosen: false })];
      mocks.hentSamlet.mockResolvedValue(samlet([raekke(NY, 'navn', 'Henrik'), ...bogens, egen, raekke(GAMMEL, 'død', '1748')], { egne: new Set([String(egen.assertion_id)]) }));
      vis();
      await waitFor(() => expect(linje('Død').getByText('1748')).toBeTruthy());
      expect(linje('Død').queryByText(/^(Begge udgaver|Også i .*)$/)?.textContent ?? null).toBe(forventet);
    });
  // Redaktørens død på en række, hvis bog ingen død har. `doed` er leveårene, som databasen viser dem.
  const egenDoed = (personId: string, doed: Record<string, string>, over: Parameters<typeof raekke>[3] = {}) => {
    const egen = raekke(personId, 'død', '1748', { ...redaktoerens, date_raw: '1748', ...over });
    mocks.hentSamlet.mockResolvedValue(samlet([raekke(NY, 'navn', 'Henrik'), raekke(GAMMEL, 'navn', 'Henrik'), egen], { egne: new Set([String(egen.assertion_id)]),
      livsraekker: GRUPPE.ids.map((id) => ({ id, foedt: null, doed: doed[id] ?? null, floruit: null })) }));
  };
  // Redaktøren har skrevet den som en anden bogs egne ord: den er ikke redaktionens og ses kun i rækkens egen udgave.
  const andenBogs = { source_id: 8, source_label: 'DAA 2018-20' } as const;
  const linjenavne = () => sektion('Liv').getAllByRole('listitem').map((li) => li.textContent!);
  test('A: redaktionens oplysning på den nyeste række står ikke under en anden udgave og er ikke mærket skjult', async () => {
    egenDoed(NY, { [NY]: '1748' });
    vis();
    await waitFor(() => expect(linje('Død').getByText('Redaktionens oplysning')).toBeTruthy());
    expect(screen.queryByText('Vises ikke for læserne')).toBeNull();
    fireEvent.click(screen.getByRole('button', { name: 'DAA 1939' }));
    expect(linjenavne().some((t) => t.startsWith('Navn'))).toBe(true);
    expect(linjenavne().some((t) => t.startsWith('Død'))).toBe(false);
  });
  test('B: står redaktionens oplysning kun på den ældre række, ser læserne den alligevel', async () => {
    egenDoed(GAMMEL, { [GAMMEL]: '1748' });
    vis();
    await waitFor(() => expect(linje('Død').getByText('Redaktionens oplysning')).toBeTruthy());
    expect(linje('Død').queryByText(/[Ll]æserne/)).toBeNull();
    fireEvent.click(screen.getByRole('button', { name: 'DAA 2018-20' })); // den enkelte udgave viser kun det, der kan rettes dér
    expect(linjenavne().some((t) => t.startsWith('Død'))).toBe(false);
  });
  test('en anden bogs egne ord på den ældre række: siden siger, hvor læserne ser den', async () => {
    egenDoed(GAMMEL, { [GAMMEL]: '1748' }, andenBogs);
    vis();
    await waitFor(() => expect(linje('Død').getByText('Læserne ser den i leveårene og på siden, når de vælger DAA 1939')).toBeTruthy());
    expect(screen.queryByText('Vises ikke for læserne')).toBeNull();
  });
  test('viser leveårene en anden rækkes død, siger siden kun, at den ses under udgaven', async () => {
    egenDoed(GAMMEL, { [NY]: '1747', [GAMMEL]: '1748' }, andenBogs);
    vis();
    await waitFor(() => expect(linje('Død').getByText('Læserne ser den kun, når de vælger DAA 1939')).toBeTruthy());
    expect(linje('Død').queryByText(/i leveårene/)).toBeNull();
  });
  test('en titel på den ældre række ses ved navnet øverst, når den nyeste ingen har', async () => {
    const egen = raekke(GAMMEL, 'titel', 'amtmand', andenBogs);
    const visMed = (rows: ReturnType<typeof raekke>[]) => mocks.hentSamlet.mockResolvedValue(samlet([raekke(NY, 'navn', 'Henrik'), raekke(GAMMEL, 'navn', 'Henrik'), egen, ...rows],
      { egne: new Set([String(egen.assertion_id)]) }));
    visMed([]);
    const { unmount } = vis();
    await waitFor(() => expect(linje('Titel').getByText(/^Læserne ser den ved navnet øverst/)).toBeTruthy());
    unmount();
    visMed([raekke(NY, 'titel', 'kammerherre')]);
    vis();
    await waitFor(() => expect(sektion('Liv').getByText('kammerherre')).toBeTruthy());
    expect(sektion('Liv').queryByText(/ved navnet øverst/)).toBeNull();
  });
  test('årene »Nævnes …« kan bygge på en anden dateret oplysning', async () => {
    const egen = raekke(GAMMEL, 'begravelse', '1748', { ...andenBogs, date_raw: '1748', date_min: '1748-01-01', date_max: '1748-12-31' });
    mocks.hentSamlet.mockResolvedValue(samlet([raekke(NY, 'navn', 'Henrik'), raekke(GAMMEL, 'navn', 'Henrik'), egen], { egne: new Set([String(egen.assertion_id)]),
      livsraekker: [{ id: NY, foedt: null, doed: null, floruit: null }, { id: GAMMEL, foedt: null, doed: null, floruit: '1748' }] }));
    vis();
    await waitFor(() => expect(linje('Begravet').getByText('Læserne ser den på siden, når de vælger DAA 1939, og måske i leveårene')).toBeTruthy());
  });
  const upubliceret = (...ids: string[]) => mocks.hentPersonStatus.mockResolvedValue(status().map((s) => ({ ...s, upubliceret: ids.includes(s.id) })));
  test('står oplysningen på en række, gæster ikke ser, siger siden ikke, at læserne ser den', async () => {
    upubliceret(GAMMEL);
    egenDoed(GAMMEL, { [GAMMEL]: '1748' });
    vis();
    await waitFor(() => expect(linje('Død').getByText('Vises ikke for læserne')).toBeTruthy());
    expect(screen.queryByText(/[Ll]æserne ser/)).toBeNull();
  });
  test.each([['levende', { levende: true }], ['privat', { privat: true }], ['ikke publiceret', { upubliceret: true }], ['uoplyst, om den lever', { levende: null }]])(
    'er hele personen skjult for gæster (%s), står kun det rå mærke', async (_navn, over) => {
      mocks.hentPersonStatus.mockResolvedValue(status(over));
      const f = raekke(NY, 'død', '1747');
      const egen = raekke(NY, 'død', '1748', { fact_id: f.fact_id, ...redaktoerens });
      mocks.hentSamlet.mockResolvedValue(samlet([{ ...f, chosen: false }, egen], { egne: new Set([String(egen.assertion_id)]) }));
      vis();
      await waitFor(() => expect(linje('Død').getByText('Vises ikke for læserne')).toBeTruthy());
      expect(screen.queryByText(/læserne ser/i)).toBeNull();
      expect(linje('Død').getByText('DAA 2018-20 skriver: 1747')).toBeTruthy();
    });
  test('hvad læserne ser, regnes uden de rækker, gæster ikke ser', async () => {
    const f = raekke(GAMMEL, 'død', '1741');
    const egen = raekke(GAMMEL, 'død', '1742', { fact_id: f.fact_id, ...redaktoerens });
    mocks.hentSamlet.mockResolvedValue(samlet([raekke(NY, 'navn', 'Henrik'), { ...f, chosen: false }, egen], { egne: new Set([String(egen.assertion_id)]) }));
    upubliceret(GAMMEL);
    const { unmount } = vis();
    await waitFor(() => expect(linje('Død').getByText('Vises ikke for læserne')).toBeTruthy());
    expect(screen.queryByText(/Læserne ser på siden/)).toBeNull();
    unmount();
    upubliceret(NY); // så er 1939 den udgave, læserne åbner på
    vis();
    await waitFor(() => expect(linje('Død').getByText('Redaktionens oplysning')).toBeTruthy());
    expect(screen.queryByText('Vises ikke for læserne')).toBeNull();
    expect(screen.queryByText(/Gæster ser den ikke/)).toBeNull();
  });
  // Tre udgaver: 900005 er den ældste.
  const AELDST = '900005', U1910 = { sourceId: '6', label: 'DAA 1910', aar: 1910 };
  const treUdgaver = (faktatype: string, vaerdi: string, over: Parameters<typeof raekke>[3] = {}, ekstra: ReturnType<typeof raekke>[] = []) => {
    const egne = [GAMMEL, AELDST].map((id) => raekke(id, faktatype, vaerdi, { ...andenBogs, ...over }));
    const rows = [raekke(NY, 'navn', 'Henrik'), raekke(GAMMEL, 'navn', 'Henrik'), raekke(AELDST, 'navn', 'Henrik', { source_id: 6, source_label: 'DAA 1910' }), ...egne, ...ekstra];
    const ids = [NY, GAMMEL, AELDST];
    const forRaekke = { [NY]: '8', [GAMMEL]: '7', [AELDST]: '6' };
    const m = model({ canonicalIdById: { [NY]: NY, [GAMMEL]: NY, [AELDST]: NY }, udgaver: [...model().udgaver!, U1910], udgaveForPersonRaekke: forRaekke });
    m.byId[NY].mergedFrom = ids.map((personId) => ({ personId, linje: null, nr: null, nr_label: null }));
    const d = detalje(rows);
    mocks.hentPersonStatus.mockResolvedValue(ids.map((id) => ({ id, navn: null, levende: false, privat: false, upubliceret: false })));
    mocks.hentSamlet.mockResolvedValue(samlet([], { gruppe: { ids, nyesteId: NY, uafklaret: false }, egne: new Set(egne.map((e) => String(e.assertion_id))),
      detail: { ...d, faktaInput: { ...d.faktaInput!, udgaver: m.udgaver!, udgaveForPersonRaekke: forRaekke } },
      livsraekker: ids.map((id) => ({ id, foedt: null, doed: faktatype === 'død' && id !== NY ? vaerdi : null, floruit: null })) }));
    vis({ m });
  };
  test('har flere ældre udgaver samme oplysning, nævnes de alle', async () => {
    treUdgaver('død', '1748', { date_raw: '1748' });
    await waitFor(() => expect(linje('Død').getByText('Læserne ser den i leveårene og på siden, når de vælger DAA 1939 eller DAA 1910')).toBeTruthy());
  });
  test('kun den titel, der faktisk bruges, står ved navnet øverst', async () => {
    treUdgaver('titel', 'amtmand');
    await waitFor(() => expect(linje('Titel').getByText('Læserne ser den ved navnet øverst og på siden, når de vælger DAA 1939 eller DAA 1910')).toBeTruthy());
  });
  test('en titel på den ældste række bruges ikke, når den næstældste har en', async () => {
    const f = raekke(GAMMEL, 'titel', 'kammerherre');
    const egen = raekke(AELDST, 'titel', 'amtmand', redaktoerens);
    treUdgaver('dekoration', 'Eksempelorden', {}, [f, egen]);
    const samletSvar = await mocks.hentSamlet.mock.results[0].value;
    samletSvar.egne.add(String(egen.assertion_id));
    await waitFor(() => expect(sektion('Liv').getByText('amtmand')).toBeTruthy());
    expect(sektion('Liv').queryByText(/ved navnet øverst/)).toBeNull();
  });
  // Den nyeste række har redaktionens navn; biografien findes kun i 1939, så læsernes side åbner på den.
  const navnPaaNyeste = (over: Parameters<typeof raekke>[3] = {}) => {
    const egen = raekke(NY, 'navn', 'Henrik Prøve', { ...redaktoerens, ...over });
    const rows = [raekke(GAMMEL, 'navn', 'Hendrich'), egen];
    const bio = { sourceId: 7, sourceLabel: 'DAA 1939', narrativeText: 'Tekst.', recordRef: 'e:7', recordLabel: '', citationLabel: '', provenanceKind: 'source_record' };
    mocks.hentSamlet.mockResolvedValue(samlet([], { egne: new Set([String(egen.assertion_id)]), detail: detalje(rows, { bioVersions: [bio] as never }) }));
  };
  test('redaktionens navn på den nyeste række ses i navnet øverst, også når siden åbner på en ældre udgave', async () => {
    navnPaaNyeste();
    vis();
    await waitFor(() => expect(sektion('Liv').getByText('Henrik Prøve')).toBeTruthy());
    expect(sektion('Liv').getByText(/^Læserne ser den i navnet øverst/)).toBeTruthy();
  });
  test('et omstridt navn står ikke øverst', async () => {
    navnPaaNyeste({ conclusion_status: 'omstridt' });
    vis();
    await screen.findByRole('region', { name: 'Liv' });
    expect(sektion('Liv').queryByText(/i navnet øverst/)).toBeNull();
  });
  test('en oplysning, læserne ikke ser noget sted, er mærket »Vises ikke for læserne«', async () => {
    const egen = raekke(GAMMEL, 'fødenavn', 'Henrik Prøve', redaktoerens);
    mocks.hentSamlet.mockResolvedValue(samlet([raekke(NY, 'navn', 'Henrik'), raekke(GAMMEL, 'navn', 'Henrik'), egen], { egne: new Set([String(egen.assertion_id)]) }));
    // født i slægten: læsernes faktaliste har intet fødenavn i nogen udgave
    vis({ m: model({ lineage: { byPerson: { [NY]: ['eksempel'] } } as never }) });
    await waitFor(() => expect(sektion('Liv').getByText('Vises ikke for læserne')).toBeTruthy());
    expect(sektion('Liv').getByText('Redaktionens oplysning')).toBeTruthy();
    expect(screen.queryByText(/Læserne ser den/)).toBeNull();
  });
  test('på en »Kun i«-linje ser læserne både bogens ord og redaktionens valg: intet at tilføje', async () => {
    const f = raekke(GAMMEL, 'død', '1741');
    const egen = raekke(GAMMEL, 'død', '1742', { fact_id: f.fact_id, ...redaktoerens });
    mocks.hentSamlet.mockResolvedValue(samlet([raekke(NY, 'navn', 'Henrik'), { ...f, chosen: false }, egen], { egne: new Set([String(egen.assertion_id)]) }));
    vis();
    await waitFor(() => expect(linje('Død').getByText('Kun i DAA 1939')).toBeTruthy());
    expect(linje('Død').getByText('1742')).toBeTruthy();
    expect(linje('Død').getByText('DAA 1939 skriver: 1741')).toBeTruthy();
    expect(linje('Død').queryByText(/[Ll]æserne/)).toBeNull();
  });
  test('ser redaktøren på den ældre udgave, siges det, at læserne først skal vælge den', async () => {
    const f = raekke(GAMMEL, 'tilnavn', 'den lange');
    const egen = raekke(GAMMEL, 'tilnavn', 'den korte', { fact_id: f.fact_id, ...redaktoerens });
    mocks.hentSamlet.mockResolvedValue(samlet([raekke(NY, 'død', '1747'), { ...f, chosen: false }, egen], { egne: new Set([String(egen.assertion_id)]) }));
    vis();
    fireEvent.click(await screen.findByRole('button', { name: 'DAA 1939' }));
    expect(sektion('Liv').getByText('Læserne ser på siden, når de vælger DAA 1939: den lange')).toBeTruthy();
  });
  test('en oplysning uden valg er mærket »Ikke afgjort«', async () => {
    mocks.hentSamlet.mockResolvedValue(samlet([raekke(NY, 'død', '1747', { chosen: false })]));
    vis();
    await waitFor(() => expect(linje('Død').getByText('Ikke afgjort')).toBeTruthy());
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
    expect(linje('Død').getByText('1747 (DAA 2018-20)')).toBeTruthy();
    expect(linje('Død').getByText('1749 (DAA 2018-20)')).toBeTruthy();
    expect(linje('Død').getByRole('link', { name: 'Se den i den gamle visning' }).getAttribute('href')).toBe(`/redaktion/person/${NY}`);
  });
  // Redaktørens egen påstand med en note, som evidensen har den.
  const medNote = (r: PublicPersonFactRow, kilde: Partial<Kilde>): FeltEvidens => ({ felt: 'doed', faktatype: r.faktatype, factId: Number(r.fact_id),
    konklusionAssertionId: Number(r.assertion_id), uenig: false, stedId: null, stedNavn: null, oplysninger: [{ assertionId: Number(r.assertion_id),
      vaerdi: '1748', erKonklusion: true, uforanderlig: false, kilder: [{ sourceId: null, kvalitet: 'sekundær', ...kilde }] }] } as FeltEvidens);
  test.each([['kun en note', {}], ['note ved en registreret kilde', { sourceId: 900011, sourceTitel: 'Eksempel Kirkebog' }]])(
    'noten_ses_i_redaktionen: %s', async (_navn, kilde) => {
      const f = raekke(NY, 'død', '1747');
      const egen = raekke(NY, 'død', '1748', { fact_id: f.fact_id, ...redaktoerens });
      const paaGammel = raekke(GAMMEL, 'titel', 'greve', { ...redaktoerens });
      mocks.hentSamlet.mockResolvedValue(samlet([{ ...f, chosen: false }, egen, paaGammel, raekke(NY, 'titel', 'baron')], { egne: new Set([egen, paaGammel].map((x) => String(x.assertion_id))),
        evidens: new Map([[NY, [medNote(egen, { ...kilde, citatTekst: 'brev, 1747' })]], [GAMMEL, [medNote(paaGammel, { ...kilde, citatTekst: '(kilde mangler)' })]]]) }));
      vis();
      await waitFor(() => expect(linje('Død').getByText('Note, som ikke vises på siden: brev, 1747')).toBeTruthy());
      expect(screen.queryByText(/kilde mangler/)).toBeNull();
    });
  test('noten_ses_i_redaktionen: også når redaktøren har skrevet oplysningen som bogens ord', async () => {
    const a = raekke(NY, 'død', '1748');
    mocks.hentSamlet.mockResolvedValue(samlet([a], { evidens: new Map([[NY, [medNote(a, { sourceId: 8, kvalitet: 'primær', citatTekst: 'nr. 5' })]], [GAMMEL, []]]) }));
    vis();
    await waitFor(() => expect(linje('Død').getByText('Note, som ikke vises på siden: nr. 5')).toBeTruthy());
  });
  test('noten_ses_i_redaktionen: ved en oplysning på en anden udgaves række', async () => {
    const f = raekke(GAMMEL, 'død', '1741');
    const egen = raekke(GAMMEL, 'død', '1742', { fact_id: f.fact_id, ...redaktoerens });
    mocks.hentSamlet.mockResolvedValue(samlet([raekke(NY, 'død', '1747'), { ...f, chosen: false }, egen], { egne: new Set([String(egen.assertion_id)]),
      evidens: new Map([[NY, []], [GAMMEL, [medNote(egen, { citatTekst: 'gravsten' })]]]) }));
    vis();
    await waitFor(() => expect(linje('Død').getByText('Redaktionens oplysning (DAA 1939): 1742. Note, som ikke vises på siden: gravsten')).toBeTruthy());
  });
  test('noten_ses_i_redaktionen: ved et omstridt udsagn, efter det, læserne ser', async () => {
    const a = raekke(NY, 'død', '1747', { conclusion_status: 'omstridt', chosen: false, ...redaktoerens });
    mocks.hentSamlet.mockResolvedValue(samlet([a], { egne: new Set([String(a.assertion_id)]), evidens: new Map([[NY, [medNote(a, { citatTekst: 'brev, 1747' })]], [GAMMEL, []]]) }));
    vis();
    await waitFor(() => expect(linje('Død').getByText('1747 (Redaktionens oplysning). Note, som ikke vises på siden: brev, 1747')).toBeTruthy());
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
  test('embeder: embedet kan rettes, historiske begivenheder kan ikke; med link til den gamle visning', async () => {
    mocks.hentSamlet.mockResolvedValue(samlet([], { relationer: [
      relation(900401, NY, { art: 'hverv', objektType: 'organisation', objektId: '900060', navn: 'Eksempelamt', rolle: 'amtmand', periode: '1730–47', valgtAssertionId: '900901' }),
      relation(900402, NY, { art: 'event', objektType: 'historical_event', objektId: '900070', navn: 'Begivenhed #900070', rolle: 'deltager' })] }));
    vis();
    await screen.findByText('amtmand · Eksempelamt');
    const s = sektion('Embeder');
    expect(s.getByText('Historisk begivenhed · deltager')).toBeTruthy();
    expect(s.queryByText(/900070/)).toBeNull();
    expect(s.getAllByRole('button').map((b) => b.getAttribute('aria-label') ?? b.textContent)).toEqual(['Ret amtmand · Eksempelamt, 1730–47', 'Tilføj et embede']);
    expect(s.getByRole('link', { name: 'Se embederne i den gamle visning' }).getAttribute('href')).toBe(`/redaktion/person/${NY}`);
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
    fireEvent.click(screen.getByRole('button', { name: 'Prøv igen' }));
    await waitFor(() => expect(linje('Død').getByText('1748')).toBeTruthy());
    expect(screen.queryByText(/kan være forældet/)).toBeNull();
  });
  test('»Prøv igen« beholder advarslen og siger, at den henter, til svaret er lykkedes', async () => {
    const svar = udskudt();
    mocks.hentSamlet.mockResolvedValueOnce(samlet([raekke(NY, 'død', '1747')])).mockRejectedValueOnce(new Error('afbrudt'))
      .mockReturnValueOnce(svar.loefte);
    const k = kontrakt();
    const { nyKontrakt } = vis({ k });
    await waitFor(() => expect(linje('Død').getByText('1747')).toBeTruthy());
    nyKontrakt({ ...k, revision: 1 });
    fireEvent.click(await screen.findByRole('button', { name: 'Prøv igen' }));
    expect(screen.getByText(/kan være forældet/)).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Henter…' })); // et klik mere sender intet
    expect(mocks.hentSamlet).toHaveBeenCalledTimes(3);
    await act(async () => { svar.loes(samlet([raekke(NY, 'død', '1748')])); });
    expect(screen.queryByText(/kan være forældet/)).toBeNull();
    expect(linje('Død').getByText('1748')).toBeTruthy();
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

describe('layout', () => {
  afterEach(() => vi.unstubAllGlobals());
  const spalter = async (bredde: number) => {
    vi.stubGlobal('matchMedia', (q: string) => ({ matches: bredde <= Number(/max-width: (\d+)px/.exec(q)![1]), addEventListener() {}, removeEventListener() {} }));
    vis();
    const ord = await screen.findByRole('region', { name: 'Bøgernes egne ord' });
    expect(screen.getByRole('region', { name: 'Liv' }).compareDocumentPosition(ord) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    return ord.parentElement!.style.gridTemplateColumns.split(') ').length;
  };
  test('under 768 px ligger bøgernes ord under linjerne', async () => { expect(await spalter(767)).toBe(1); });
  test('fra 768 px ligger de ved siden af', async () => { expect(await spalter(768)).toBe(2); });
});
