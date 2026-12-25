// R39-12 (#860): fejler det sidste led i opslaget, må markeringen ikke ligne en uden grad og kilde. Opdigtede data.
import { beforeEach, expect, test, vi } from 'vitest';

let mockFejlTabel: string | null;
let mockPaastand: { vaerdi_tekst: string } | null;
vi.mock('../../supabase', () => {
  const svar = (tabel: string) => tabel === mockFejlTabel ? { data: null, error: { message: `nej: ${tabel}` } } : { error: null, data:
    tabel === 'fact' ? [{ id: 900301 }] : tabel === 'conclusion' ? { target_id: 900301, valgt_assertion_id: 900302 }
      : tabel === 'assertion' ? mockPaastand : { citat_tekst: 'Opdigtet note' } };
  const from = (tabel: string) => {
    const kaede: object = new Proxy({}, { get: (_t, felt) => felt === 'then'
      ? (ok: (v: unknown) => unknown) => Promise.resolve(svar(tabel)).then(ok) : () => kaede });
    return kaede;
  };
  return { supabase: { from, auth: { onAuthStateChange: () => ({ data: { subscription: { unsubscribe() {} } } }) } } };
});

import { fetchForaeldreUkendtMarkering } from '../redaktionRead';

beforeEach(() => { mockFejlTabel = null; mockPaastand = { vaerdi_tekst: 'ingen forbindelse angivet' }; });

test('den gemte markering hentes med grad og kilde', async () => {
  expect(await fetchForaeldreUkendtMarkering('900300')).toMatchObject({ factId: 900301, grade: 'ingen forbindelse angivet', kilde: 'Opdigtet note' });
});
test.each(['fact', 'conclusion', 'assertion', 'citation'])('en fejl i %s kaster', async (tabel) => {
  mockFejlTabel = tabel;
  await expect(fetchForaeldreUkendtMarkering('900300')).rejects.toMatchObject({ message: `nej: ${tabel}` });
});
test('mangler oplysningen, kastes der', async () => {
  mockPaastand = null;
  await expect(fetchForaeldreUkendtMarkering('900300')).rejects.toThrow('ikke fundet');
});
