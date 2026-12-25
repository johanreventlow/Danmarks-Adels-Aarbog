// Et hverv kræver kilde og tilføjes kun på web (#552): mobilen viser en besked, hvor knappen var.
import { buildModel } from '@daa/core';
import { fireEvent, render, screen } from '@testing-library/react-native';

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
  fetchPersonRelationer: () => Promise.resolve([
    { relationId: -5, art: 'hverv', navn: 'Eksempelrådet', rolle: 'formand', periode: '1900-1910' },
  ]),
}));

import PersonEditor from '../../app/redaktion/person/[id]';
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

test('hverv: en besked i stedet for knappen; nuværende hverv vises som før', async () => {
  await render(<PersonEditor />);
  expect(await screen.findByText('Eksempelrådet · formand')).toBeTruthy();
  expect(screen.getByText('1900-1910')).toBeTruthy();
  expect(screen.getByText('🗑')).toBeTruthy();
  const besked = screen.getByText('Tilføjes på web med kilde');
  expect(screen.queryByText('+ Tilføj hverv')).toBeNull();
  expect(screen.queryByRole('button', { name: 'Tilføjes på web med kilde' })).toBeNull();
  await fireEvent.press(besked);
  expect(mockVaelger).not.toHaveBeenCalled();
  expect(screen.queryByText('Tilføj relation')).toBeNull();
});
