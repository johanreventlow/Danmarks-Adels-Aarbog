// #775: place.parent_id har ingen fremmednøgle (schema.sql), så PostgREST kan ikke indlejre forælderen
// (`parent_id(navn)` giver PGRST200). Forældrenes navne hentes i et separat opslag på id.
const mockKald: { tabel: string; select: string; in?: [string, unknown[]] }[] = [];
const mockSvar: unknown[][] = [];

function mockBygger(tabel: string) {
  const k: { tabel: string; select: string; in?: [string, unknown[]] } = { tabel, select: '' };
  mockKald.push(k);
  const data = mockSvar.shift() ?? [];
  const b: Record<string, unknown> = {};
  for (const m of ['ilike', 'or', 'order', 'limit', 'neq']) b[m] = () => b;
  b.select = (s: string) => { k.select = s; return b; };
  b.in = (kol: string, v: unknown[]) => { k.in = [kol, v]; return b; };
  b.then = (ok: (r: { data: unknown; error: null }) => unknown) => Promise.resolve(ok({ data, error: null }));
  return b;
}

jest.mock('../../lib/supabase', () => ({ supabase: { from: (t: string) => mockBygger(t) } }));

import { soegSteder, stedHitEtiket } from '../redaktionRead';

beforeEach(() => { mockKald.length = 0; mockSvar.length = 0; });

test('indlejrer ikke forælderen og henter forældrenes navne i et separat opslag', async () => {
  mockSvar.push(
    [{ id: 301, navn: 'Slotskirken', type: 'kirke', parent_id: 9001 },
     { id: 302, navn: 'Slotskirken', type: 'kirke', parent_id: 9002 },
     { id: 303, navn: 'Slotskirken', type: 'kirke', parent_id: null }],
    [{ id: 9001, navn: 'Opdigtby Slot' }, { id: 9002, navn: 'Fiktivstrup Slot' }],
  );
  const hits = await soegSteder('Slotskirken', null);
  expect(mockKald[0].select).not.toMatch(/parent_id\(/);
  expect(mockKald[1]).toMatchObject({ tabel: 'place', in: ['id', [9001, 9002]] });
  expect(hits.map(stedHitEtiket)).toEqual([
    'Slotskirken · kirke · Opdigtby Slot · #301',
    'Slotskirken · kirke · Fiktivstrup Slot · #302',
    'Slotskirken · kirke · #303',
  ]);
});

test('intet forælderopslag, når ingen hits har en forælder', async () => {
  mockSvar.push([{ id: 304, navn: 'Nullkirke', type: 'kirke', parent_id: null }]);
  const hits = await soegSteder('Nullkirke', null);
  expect(mockKald).toHaveLength(1);
  expect(hits[0].foraelder).toBeNull();
});
