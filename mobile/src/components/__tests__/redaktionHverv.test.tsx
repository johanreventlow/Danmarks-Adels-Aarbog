// Hverv på mobilens personside (#552): de nuværende vises, og knappen åbner organisationsvælgeren. Selve arket: HvervSheet.test.
import { buildModel } from '@daa/core';
import { fireEvent, render, screen } from '@testing-library/react-native';

jest.mock('expo-router', () => ({
  useLocalSearchParams: () => ({ id: '-1' }),
  useRouter: () => ({ push: jest.fn(), back: jest.fn(), navigate: jest.fn() }),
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
