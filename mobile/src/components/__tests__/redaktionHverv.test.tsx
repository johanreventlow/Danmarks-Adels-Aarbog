// Hverv på mobilens personside (#552): de nuværende vises, og knappen åbner organisationsvælgeren. Selve arket: HvervSheet.test.
import { buildModel } from '@daa/core';
import { act, fireEvent, render, screen } from '@testing-library/react-native';

jest.mock('expo-router', () => ({
  useLocalSearchParams: () => ({ id: '-1' }),
  useRouter: () => ({ push: jest.fn(), back: jest.fn(), navigate: jest.fn() }),
  useFocusEffect: jest.fn(),
}));
jest.mock('../TopBar', () => ({ TopBar: () => null }));
jest.mock('../redaktion/SkrivePreviewSheet', () => ({ SkrivePreviewSheet: () => null }));
const mockVaelger = jest.fn((_props: unknown) => null);
jest.mock('../redaktion/EntitetPicker', () => ({ EntitetPicker: (p: unknown) => mockVaelger(p) }));
jest.mock('../../data/lokalKopi/lager', () => ({ laesKopi: () => Promise.resolve(null) }));
jest.mock('../../data/load', () => ({ loadFromSupabase: jest.fn(() => new Promise(() => undefined)) }));
jest.mock('../../lib/supabase', () => ({
  sessionsloesKlient: () => null,
  supabase: { auth: { getSession: () => new Promise(() => undefined), onAuthStateChange: jest.fn() } },
}));
jest.mock('../../data/redaktionRead', () => ({
  ...jest.requireActual('../../data/redaktionRead'),
  fetchPersonEvidence: () => new Promise(() => undefined),
  fetchForaeldreSlot: () => new Promise(() => undefined), fetchBarnFamilie: () => new Promise(() => undefined),
  fetchPersonRelationer: () => Promise.resolve([
    { relationId: -5, art: 'hverv', navn: 'Eksempelrådet', rolle: 'formand', periode: '1900-1910' },
  ]),
}));

import PersonEditor from '../../app/redaktion/person/[id]';
import { loadFromSupabase } from '../../data/load';
import { useStore } from '../../store/useStore';

beforeEach(() => {
  mockVaelger.mockClear();
  useStore.setState({
    session: { user: { id: 'u1', email: 'u1@example.dk' } } as never, rolle: 'redaktion', model: null,
    redaktionModel: buildModel({
      persons: [{ id: '-1', name: 'Eksempel Anna', born: null, died: null, years: '', title: '', bio: '', privat: false }],
      unions: [], parentChild: [],
    }) as never, redaktionStatus: 'ready',
  });
});

test('hverv: knappen åbner organisationsvælgeren; nuværende hverv vises som før', async () => {
  await render(<PersonEditor />);
  expect(await screen.findByText('Eksempelrådet · formand')).toBeTruthy();
  expect(screen.getByText('1900-1910')).toBeTruthy();
  expect(screen.getByText('🗑')).toBeTruthy();
  expect(screen.queryByText('Tilføjes på web med kilde')).toBeNull();
  expect(mockVaelger).not.toHaveBeenCalled();
  await fireEvent.press(screen.getByRole('button', { name: '+ Tilføj hverv' }));
  expect(mockVaelger.mock.calls.at(-1)?.[0]).toMatchObject({ type: 'organisation' });
});

// #899: en genhentning må ikke tage skærmen ned, for så er det skrevne i et åbent ark tabt.
test('et genhentet datasæt lukker ikke det åbne hverv-ark: det skrevne står, imens og bagefter', async () => {
  await render(<PersonEditor />);
  await fireEvent.press(await screen.findByRole('button', { name: '+ Tilføj hverv' }));
  const vaelger = () => mockVaelger.mock.calls.at(-1)![0] as { onValg: (v: unknown) => void; onLukket: () => void };
  await act(async () => { vaelger().onValg({ objektType: 'organisation', objektId: '900031', navn: 'Eksempelrådet' }); });
  await act(async () => { vaelger().onLukket(); });
  await fireEvent.changeText(screen.getByLabelText('Bogens ordlyd for hvervet'), 'skrevet, ikke gemt');

  let svar!: (v: unknown) => void;
  jest.mocked(loadFromSupabase).mockReturnValueOnce(new Promise((ok) => { svar = ok; }) as never);
  let hentning!: Promise<unknown>;
  await act(async () => { hentning = useStore.getState().loadRedaktionModel(true); });
  expect(screen.getByLabelText('Bogens ordlyd for hvervet').props.value).toBe('skrevet, ikke gemt');
  await act(async () => {
    svar({ db: { persons: [{ id: '-1', name: 'Eksempel Anna', born: null, died: null, years: '', title: '', bio: '', privat: false }],
      unions: [], parentChild: [] }, udgaveLag: {}, aux: { kildeListe: [], sourcesBy: {} } });
    expect(await hentning).toBe('ok');
  });
  expect(screen.getByLabelText('Bogens ordlyd for hvervet').props.value).toBe('skrevet, ikke gemt');
});
