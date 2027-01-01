// @vitest-environment jsdom
// Opgave 7B (#552): begrundelsen i Kildepersonaer og valget i Feed-styring melder sig som ugemte. Opdigtede data.
import { act, cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, test, vi } from 'vitest';
import type { Model } from '../../data/types';
import { ugemteFormularer } from '../../data/ugemt';
import { FeedStyring } from '../FeedStyring';
import { KildepersonaKo } from '../KildepersonaKo';
import { UgemtDialog } from '../UgemtDialog';

const mocks = vi.hoisted(() => ({ decide: vi.fn(), detail: vi.fn(), queue: vi.fn(), stories: vi.fn() }));
vi.mock('../../data/sourcePersona', async (orig) => ({
  ...(await orig<typeof import('../../data/sourcePersona')>()),
  decideSourcePersona: mocks.decide, fetchSourcePersonaDetail: mocks.detail, fetchSourcePersonaQueue: mocks.queue,
  fetchSourcePersonaHistory: vi.fn(async () => []),
}));
vi.mock('../../data/redaktionRead', () => ({
  fetchRedaktionPersoner: vi.fn(async () => [{ id: '-42', navn: 'Eksempel Person', aar: '', born: null, levende: false, privat: false, efternavnAfledt: false }]),
  fetchPubliceredeStories: mocks.stories,
}));
vi.mock('../../data/feedPins', () => ({ fetchFeedPinRows: vi.fn(async () => []) }));

const id = (n: number) => `00000000-0000-0000-0000-${String(n).padStart(12, '0')}`;
const row = (n: number) => ({ sourcePersonaId: id(n), sourceId: 7, personaKey: `Eksempel ${n}`, decisionStatus: 'proposed', version: 0, canonicalPersonId: null, mentionCount: 1 });
const detail = (n: number) => ({
  persona: row(n), mentions: [{ mentionKind: 'person_name', mentionRole: 'primary', verbatimText: `Ordret ${n}`, observationKind: 'name_clause', pageFrom: 1, pageTo: 1, textVersions: [] }],
  placements: [], interpretations: [], candidates: [], familyContext: null, collisions: [], principalPartners: [], reviewReason: null,
});
const noegler = () => ugemteFormularer().map((f) => f.noegle);
const ugemt = () => screen.queryByRole('dialog', { name: 'Du har ugemte ændringer' });
const findUgemt = () => screen.findByRole('dialog', { name: 'Du har ugemte ændringer' });
const klik = (navn: string) => fireEvent.click(screen.getByRole('button', { name: navn }));
function udsat<T>() { let loes!: (v: T) => void; const loefte = new Promise<T>((a) => { loes = a; }); return { loefte, loes }; }

beforeEach(() => {
  vi.clearAllMocks();
  mocks.queue.mockReset().mockResolvedValue([row(1), row(2)]);
  mocks.detail.mockReset().mockImplementation(async (sid: string) => detail(sid === id(1) ? 1 : 2));
  mocks.decide.mockReset().mockResolvedValue(1);
  mocks.stories.mockReset().mockResolvedValue([{ id: -7, titel: 'Eksempelhistorie', tekst: 'Tekst', status: 'publiceret', subjektId: -42, publiceretDato: null }]);
});
afterEach(() => { cleanup(); expect(ugemteFormularer()).toEqual([]); });

describe('Kildepersonaer', () => {
  const note = () => screen.getByLabelText<HTMLTextAreaElement>('Begrundelse');
  const el = (dryRun = false) => <><KildepersonaKo role="redaktion" dryRun={dryRun} /><UgemtDialog /></>;
  const aabn = async (n: number) => { fireEvent.click((await screen.findAllByRole('button', { name: 'Vis kildegrundlag' }))[n - 1]); };
  const skriv = async () => { await aabn(1); await screen.findByText('Ordret 1'); fireEvent.change(note(), { target: { value: 'min begrundelse' } }); };

  test('åbn → ingen; skriv eller vælg → ugemt; øvelse og fejl → stadig; låst under gem; gemt → ingen', async () => {
    const r = render(el(true));
    await aabn(1);
    await screen.findByText('Ordret 1');
    expect(noegler()).toEqual([]);
    fireEvent.change(screen.getByLabelText('Kanonisk kandidat'), { target: { value: '-42' } });
    expect(noegler()).toEqual([`kildepersona:${id(1)}`]);
    fireEvent.change(screen.getByLabelText('Kanonisk kandidat'), { target: { value: '' } });
    expect(noegler()).toEqual([]);
    fireEvent.change(note(), { target: { value: 'min begrundelse' } });
    expect(ugemteFormularer()).toEqual([{ noegle: `kildepersona:${id(1)}`, navn: 'Begrundelse: Eksempel 1' }]);
    const forskellig = () => fireEvent.click(screen.getAllByRole('button', { name: 'Forskellig' })[0]);
    forskellig();
    expect(mocks.decide).not.toHaveBeenCalled();
    expect(noegler()).toHaveLength(1);
    r.rerender(el(false));
    mocks.decide.mockRejectedValueOnce(new Error('opdigtet fejl'));
    forskellig();
    await screen.findByText(/opdigtet fejl/);
    expect(note().value).toBe('min begrundelse');
    expect(noegler()).toHaveLength(1);
    const svar = udsat<number>();
    mocks.decide.mockReturnValueOnce(svar.loefte);
    forskellig();
    expect(note().matches(':disabled')).toBe(true);
    mocks.queue.mockReturnValueOnce(new Promise(() => {})); // køen svarer ikke
    await act(async () => { svar.loes(1); });
    expect(noegler()).toEqual([]);
    expect(screen.queryByLabelText('Begrundelse')).toBeNull();
  });

  test('skift af kildeperson, status, rolle og kilde spørger; »Bliv« bevarer teksten', async () => {
    render(el());
    await skriv();
    const skift = [
      () => aabn(2), () => aabn(1),
      () => fireEvent.change(screen.getByLabelText('Status'), { target: { value: 'accepted' } }),
      () => fireEvent.change(screen.getByLabelText('Rolle'), { target: { value: 'spouse' } }),
      () => fireEvent.change(screen.getByLabelText('Kilde-id'), { target: { value: '7' } }),
    ];
    for (const s of skift) {
      await s();
      await findUgemt();
      klik('Bliv');
      expect(note().value).toBe('min begrundelse');
    }
    expect(mocks.queue).toHaveBeenCalledTimes(1);
    await aabn(2);
    await findUgemt();
    klik('Forlad uden at gemme');
    expect(await screen.findByText('Ordret 2')).toBeTruthy();
    expect(note().value).toBe('');
    expect(noegler()).toEqual([]);
    fireEvent.change(screen.getByLabelText('Status'), { target: { value: 'accepted' } });
    expect(ugemt()).toBeNull();
    await waitFor(() => expect(mocks.queue).toHaveBeenLastCalledWith('accepted', null, null, null));
  });

  test('kildepersona_filter_spoerger, og kildepersona_bliv_beholder_adressen', async () => {
    const onFilter = vi.fn();
    render(<><KildepersonaKo role="redaktion" dryRun={false} onFilter={onFilter} /><UgemtDialog /></>);
    await skriv();
    const skift = () => fireEvent.change(screen.getByLabelText('Status'), { target: { value: 'accepted' } });
    skift();
    await findUgemt();
    klik('Bliv');
    expect(onFilter).not.toHaveBeenCalled();
    skift();
    await findUgemt();
    klik('Forlad uden at gemme');
    expect(onFilter).toHaveBeenCalledWith('accepted');
  });

  test('et sent svar for én kildeperson lukker ikke en anden', async () => {
    render(el());
    await skriv();
    const svar = udsat<number>();
    mocks.decide.mockReturnValueOnce(svar.loefte);
    fireEvent.click(screen.getAllByRole('button', { name: 'Forskellig' })[0]);
    await aabn(2);
    await findUgemt();
    klik('Forlad uden at gemme');
    await screen.findByText('Ordret 2');
    fireEvent.change(note(), { target: { value: 'den anden' } });
    await act(async () => { svar.loes(1); });
    await waitFor(() => expect(mocks.queue).toHaveBeenCalledTimes(2));
    expect(note().value).toBe('den anden');
    expect(noegler()).toEqual([`kildepersona:${id(2)}`]);
  });

  test('et langsomt svar for et gammelt filter overskriver ikke det nye', async () => {
    const gammelt = udsat<unknown>();
    mocks.queue.mockReturnValueOnce(gammelt.loefte).mockResolvedValue([row(2)]);
    render(el());
    fireEvent.change(screen.getByLabelText('Status'), { target: { value: 'accepted' } });
    await screen.findByText('Eksempel 2');
    await act(async () => { gammelt.loes([row(1)]); });
    expect(screen.queryByText('Eksempel 1')).toBeNull();
  });
});

describe('Feed-styring', () => {
  const model = { byId: { '-42': { id: '-42', name: 'Eksempel Person' } } } as unknown as Model;
  const run = vi.fn();
  const el = (role = 'redaktion') => <><FeedStyring role={role} model={model} run={run} spoerg={vi.fn()} /><UgemtDialog /></>;
  beforeEach(() => { run.mockReset(); });

  test('kun »skjul« → ingen; vælg kort → ugemt; øvelse og fejl → stadig; låst under gem; gemt → ingen og valget er ryddet', async () => {
    render(el());
    await screen.findAllByText('Eksempelhistorie');
    expect(noegler()).toEqual([]);
    klik('skjul');
    expect(noegler()).toEqual([]); // uden et valgt kort er der intet at gemme (M4)
    klik('Eksempel Person');
    expect(ugemteFormularer()).toEqual([{ noegle: 'feed:kurering', navn: 'Pin eller skjul et kort' }]);
    for (const svar of [{ dryRun: true }, undefined]) {
      run.mockResolvedValueOnce(svar);
      await act(async () => { klik('Gem kurering'); });
      expect(noegler()).toHaveLength(1);
    }
    const venter = udsat<unknown>();
    run.mockReturnValueOnce(venter.loefte);
    klik('Gem kurering');
    expect(screen.getByRole('button', { name: 'Eksempel Person' }).matches(':disabled')).toBe(true);
    await act(async () => { venter.loes({ dryRun: false }); });
    expect(noegler()).toEqual([]);
    expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Gem kurering' }).disabled).toBe(true);
  });

  test('et medlem får ingen advarsel', async () => {
    render(el('medlem'));
    await screen.findAllByText('Eksempelhistorie');
    klik('Eksempel Person');
    expect(noegler()).toEqual([]);
  });
});
