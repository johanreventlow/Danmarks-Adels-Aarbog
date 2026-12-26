// #860 R39-02: hele forløbet i arket. Lukkes forhåndsvisningen efter et tabt svar, og trykkes der »opret« igen, må posten ikke komme to gange.
import { act, fireEvent, render, screen } from '@testing-library/react-native';

const mockRpc = jest.fn();
jest.mock('expo-crypto', () => ({ randomUUID: () => jest.requireActual('node:crypto').randomUUID() }));
jest.mock('../../../lib/supabase', () => ({ supabase: {
  rpc: (...a: unknown[]) => Object.assign(Promise.resolve(mockRpc(...a)), { setHeader() { return this; } }),
} }));
jest.mock('expo-router', () => ({ useRouter: () => ({ push: jest.fn() }) }));
jest.mock('../../../store/genindlaesRedaktion', () => ({ genindlaesRedaktion: async (efter?: () => void) => { efter?.(); } }));
jest.mock('../../../store/useStore', () => ({ useStore: (sel: (s: { dryRun: boolean }) => unknown) => sel({ dryRun: false }) }));

import { nulstilUafklarede } from '../../../data/redaktionWrite';
import { OpretSheet } from '../OpretSheet';

const tryk = (tekst: string) => act(async () => { fireEvent.press(screen.getByText(tekst)); });
const skrivekald = () => mockRpc.mock.calls.filter(([fn]) => fn === 'red_opret_estate');
const TABT = { data: null, status: 0, error: { code: '', message: 'Error: The network connection was lost.' } };

test('luk, og opret igen: arket siger, at det første forsøg blev gemt, og sender intet nyt', async () => {
  nulstilUafklarede();
  let antal = 0;
  mockRpc.mockImplementation((fn: string) => (fn === 'red_min_handling'
    ? { data: { saet: [], antal }, error: null } : TABT));
  const onClose = jest.fn();
  await render(<OpretSheet visible onClose={onClose} />);
  await tryk('Gods');
  await act(async () => { fireEvent.changeText(screen.getByPlaceholderText('Navn'), 'Eksempelgård'); });
  await tryk('Gennemse & opret');
  await tryk('Skriv til basen');
  await tryk('Luk og se efter');
  expect(onClose).not.toHaveBeenCalled();
  expect(screen.getByText(/Vi fik intet svar\. Se efter på listen/)).toBeTruthy();
  antal = 1; // det første kald landede
  await tryk('Gennemse & opret');
  await tryk('Skriv til basen');
  expect(screen.getByText(/forrige forsøg blev gemt/)).toBeTruthy();
  expect(screen.queryByText('Prøv igen')).toBeNull();
  await tryk('Luk og se efter');
  expect(onClose).toHaveBeenCalledTimes(1);
  expect(skrivekald()).toHaveLength(1);
});
