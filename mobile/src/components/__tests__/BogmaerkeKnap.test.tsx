// Bogmærker på personsiden og på listen (#820, R38-17). Opdigtede personer.
import { fireEvent, render, screen } from '@testing-library/react-native';
import { buildModel, type AppPerson } from '@daa/core';
import BogmaerkerScreen from '../../app/min-side/bogmaerker';
import { useStore } from '../../store/useStore';
import { BogmaerkeKnap } from '../BogmaerkeKnap';

const mockPush = jest.fn();
const mockToggle = jest.fn();
let mockIds = new Set<string>();
let mockCanSave = true;
jest.mock('expo-router', () => ({ useRouter: () => ({ push: mockPush }) }));
jest.mock('../TopBar', () => ({ TopBar: () => null }));
jest.mock('../../lib/supabase', () => ({ supabase: null, supabaseEnabled: false }));
jest.mock('../../navigation/BogmaerkerProvider', () => ({
  useFaellesBogmaerker: () => ({ ids: mockIds, has: (id: string) => mockIds.has(id), toggle: mockToggle, canSave: mockCanSave, fejl: false }),
}));

beforeEach(() => { mockIds = new Set(); mockCanSave = true; jest.clearAllMocks(); });
afterEach(() => useStore.setState(useStore.getInitialState(), true));

it('gemmer og fjerner, og navnet siger hvilken af de to', async () => {
  const view = await render(<BogmaerkeKnap id="7" navn="Anna Testsen" />);
  fireEvent.press(screen.getByRole('button', { name: 'Gem Anna Testsen' }));
  expect(mockToggle).toHaveBeenCalledWith('7');
  mockIds = new Set(['7']);
  await view.rerender(<BogmaerkeKnap id="7" navn="Anna Testsen" />);
  expect(screen.getByRole('button', { name: 'Fjern gemning af Anna Testsen' })).toBeTruthy();
});

it('uden login fører den til Min side', async () => {
  mockCanSave = false;
  await render(<BogmaerkeKnap id="7" navn="Anna Testsen" />);
  fireEvent.press(screen.getByRole('button', { name: 'Gem Anna Testsen' }));
  expect(mockPush).toHaveBeenCalledWith('/min-side');
  expect(mockToggle).not.toHaveBeenCalled();
});

it('på listen kan en person fjernes uden at åbne personen', async () => {
  const p: AppPerson = { id: '7', name: 'Anna Testsen', born: null, died: null, years: '', title: '', bio: '', privat: false, koen: null };
  useStore.setState({ status: 'ready', source: 'live', model: buildModel({ persons: [p], unions: [], parentChild: [] }) });
  mockIds = new Set(['7']);
  await render(<BogmaerkerScreen />);
  fireEvent.press(screen.getByRole('button', { name: 'Fjern gemning af Anna Testsen' }));
  expect(mockToggle).toHaveBeenCalledWith('7');
  expect(mockPush).not.toHaveBeenCalled();
});
