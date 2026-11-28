// Fødenavne (spec 2026-11-28): fetchFoedenavne mod en lille hukommelses-database — kun afklarede konklusioner på
// person-fakta af typen fødenavn giver et navn; en fejl giver {}.

type Row = Record<string, unknown>;
const db: Record<string, Row[]> = {
  fact: [
    { id: 40, subjekt_type: 'person', subjekt_id: 1, faktatype: 'fødenavn' },
    { id: 41, subjekt_type: 'person', subjekt_id: 2, faktatype: 'fødenavn' },
    { id: 42, subjekt_type: 'person', subjekt_id: 3, faktatype: 'fødenavn' },
    { id: 43, subjekt_type: 'lineage', subjekt_id: 4, faktatype: 'fødenavn' },
    { id: 44, subjekt_type: 'person', subjekt_id: 5, faktatype: 'adelsnavn' },
  ],
  conclusion: [
    { id: 1, target_type: 'fact', target_id: 40, valgt_assertion_id: 400, status: 'afklaret' },
    { id: 2, target_type: 'fact', target_id: 41, valgt_assertion_id: 401, status: 'afklaret' },
    { id: 3, target_type: 'fact', target_id: 42, valgt_assertion_id: 402, status: 'omstridt' },
    { id: 4, target_type: 'fact', target_id: 43, valgt_assertion_id: 403, status: 'afklaret' },
    { id: 5, target_type: 'fact', target_id: 44, valgt_assertion_id: 404, status: 'afklaret' },
  ],
  assertion: [
    { id: 400, vaerdi_tekst: 'Anna Testesen' },
    { id: 401, vaerdi_tekst: 'Bo Prøvesen' },
    { id: 402, vaerdi_tekst: 'omstridt' },
    { id: 403, vaerdi_tekst: 'linjefakta tæller ikke' },
    { id: 404, vaerdi_tekst: 'forkert faktatype' },
  ],
};
const mode = { fejl: false };

function query(table: string) {
  const filtre: ((r: Row) => boolean)[] = [];
  const q = {
    select: () => q,
    eq: (k: string, v: unknown) => { filtre.push((r) => r[k] === v); return q; },
    in: (k: string, vs: unknown[]) => { filtre.push((r) => vs.map(String).includes(String(r[k]))); return q; },
    order: () => q,
    range: async (from: number, to: number) => (mode.fejl
      ? { data: null, error: { message: 'netværk' } }
      : { data: (db[table] ?? []).filter((r) => filtre.every((f) => f(r))).slice(from, to + 1), error: null }),
  };
  return q;
}
const sb = { from: (t: string) => query(t) } as never;
// eslint-disable-next-line @typescript-eslint/no-require-imports
const { fetchFoedenavne } = require('../foedenavne');

jest.mock('../../lib/supabase', () => ({ supabase: null }));

test('kun afklarede fødenavne på personer', async () => {
  mode.fejl = false;
  expect(await fetchFoedenavne(sb)).toEqual({ '1': 'Anna Testesen', '2': 'Bo Prøvesen' });
});

test('en fejl giver tomt indeks', async () => {
  mode.fejl = true;
  const warn = jest.spyOn(console, 'warn').mockImplementation(() => {});
  expect(await fetchFoedenavne(sb)).toEqual({});
  expect(warn).toHaveBeenCalled();
  warn.mockRestore();
});
