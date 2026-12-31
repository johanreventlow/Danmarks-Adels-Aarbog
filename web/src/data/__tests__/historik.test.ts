// Læsningen af `red_historik` (#552).
import { beforeEach, expect, test, vi } from 'vitest';
import { hentHistorik, hentSenesteAendringer } from '../historik';
import { supabase } from '../../supabase';

vi.mock('../../supabase', () => ({
  supabase: { rpc: vi.fn(), auth: { onAuthStateChange: vi.fn() } },
}));

beforeEach(() => {
  vi.clearAllMocks();
});

test('hentHistorik kalder red_historik med 50 ad gangen og markøren kun ved ældre sider', async () => {
  const rpc = supabase.rpc as ReturnType<typeof vi.fn>;
  rpc.mockResolvedValue({ data: { saet: [], naeste_foer_id: 12 }, error: null });
  await expect(hentHistorik('family', '5')).resolves.toEqual({ saet: [], naeste_foer_id: 12 });
  expect(rpc).toHaveBeenLastCalledWith('red_historik', { p_type: 'family', p_id: 5, p_limit: 50 });
  await hentHistorik('family', '5', 12);
  expect(rpc).toHaveBeenLastCalledWith('red_historik', { p_type: 'family', p_id: 5, p_limit: 50, p_foer_id: 12 });
});

test('hentHistorik kaster på RPC-fejl og på et svar uden sæt', async () => {
  const rpc = supabase.rpc as ReturnType<typeof vi.fn>;
  rpc.mockResolvedValueOnce({ data: null, error: { message: 'Kun redaktion' } });
  await expect(hentHistorik('person', '7')).rejects.toThrow('Kun redaktion');
  rpc.mockResolvedValueOnce({ data: null, error: null });
  await expect(hentHistorik('person', '7')).rejects.toThrow('Ugyldigt svar');
});

test('hentSenesteAendringer: 20 ad gangen, markør og nøgle kun når de er valgt, og et ugyldigt svar er en fejl', async () => {
  const rpc = supabase.rpc as ReturnType<typeof vi.fn>;
  rpc.mockResolvedValue({ data: { raekker: [], naeste_foer_id: null }, error: null });
  await expect(hentSenesteAendringer()).resolves.toEqual({ raekker: [], naeste_foer_id: null });
  expect(rpc).toHaveBeenLastCalledWith('red_seneste_aendringer', { p_limit: 20 });
  await hentSenesteAendringer({ foerId: 9, noegle: 'n' });
  expect(rpc).toHaveBeenLastCalledWith('red_seneste_aendringer', { p_limit: 20, p_foer_id: 9, p_noegle: 'n' });
  rpc.mockResolvedValueOnce({ data: null, error: null });
  await expect(hentSenesteAendringer()).rejects.toThrow('Ugyldigt svar');
});
