// @vitest-environment jsdom
// »Det er mig«, når siden kun har én slægts udsnit (#622 punkt 1b, trin 2). Kun opdigtede data.
import { act, renderHook } from '@testing-library/react';
import { beforeEach, expect, test, vi } from 'vitest';

const mocks = vi.hoisted(() => ({ kreds: vi.fn(), person: vi.fn() }));
vi.mock('../kreds', () => ({ hentKreds: mocks.kreds }));
vi.mock('../../supabase', () => ({ supabase: { from: () => ({ select: () => ({ eq: () => ({ limit: mocks.person }) }) }) } }));
import { useMig } from '../useMig';

const model = (navne: Record<string, string>, canonicalIdById: Record<string, string> = {}) =>
  ({ byId: Object.fromEntries(Object.entries(navne).map(([id, name]) => [id, { id, name }])), canonicalIdById }) as never;
const HER = model({ 5: 'En fra slægten' });
type Valg = { id: string | null; m: never; slaaOp: boolean; bruger: string | null };
const brug = (v: Partial<Valg> = {}) => {
  const start: Valg = { id: '1', m: HER, slaaOp: true, bruger: 'u1', ...v };
  const r = renderHook((x: Valg) => useMig(x.id, x.m, x.slaaOp, x.bruger), { initialProps: start });
  return { nu: () => r.result.current, skift: (x: Partial<Valg>) => r.rerender({ ...start, ...x }) };
};
const land = () => act(async () => { await new Promise((r) => setTimeout(r, 0)); });
beforeEach(() => { vi.resetAllMocks(); mocks.kreds.mockResolvedValue({ kreds: model({ 1: 'Mig Selv' }) }); });

test('er personen i modellen, bruges den, og intet hentes', async () => {
  const { nu } = brug({ id: '6', m: model({ 5: 'Mig' }, { 6: '5' }) });
  await land();
  expect(nu()).toEqual({ id: '5', navn: 'Mig' });
  expect(mocks.kreds).not.toHaveBeenCalled();
});
test('uden for udsnittet hentes navnet én gang, også når der skiftes slægt', async () => {
  const { nu, skift } = brug();
  expect(nu()).toBeNull();
  await land();
  expect(nu()).toEqual({ id: '1', navn: 'Mig Selv' });
  skift({ m: model({ 7: 'En anden slægt' }) });
  await land();
  expect(nu()).toEqual({ id: '1', navn: 'Mig Selv' });
  expect(mocks.kreds).toHaveBeenCalledTimes(1);
});
test('hele registret: er personen der ikke, er svaret intet og uden opslag', async () => {
  const { nu } = brug({ slaaOp: false });
  await land();
  expect(nu()).toBeNull();
  expect(mocks.kreds).not.toHaveBeenCalled();
});
test('kan kredsen ikke bruges, hentes kun navnet; er personen skjult, er der ingen', async () => {
  mocks.kreds.mockResolvedValue({ brugFuld: true });
  mocks.person.mockResolvedValue({ data: [{ visning_navn: 'Mig', visning_fuldt_navn: 'Mig Helt Ud' }] });
  const a = brug(); await land();
  expect(a.nu()).toEqual({ id: '1', navn: 'Mig Helt Ud' });
  mocks.person.mockResolvedValue({ data: [] });
  const b = brug(); await land();
  expect(b.nu()).toBeNull();
});
test('fejler opslaget, er der ingen, og siden går videre', async () => {
  vi.spyOn(console, 'warn').mockImplementation(() => {});
  mocks.kreds.mockRejectedValueOnce(new Error('net'));
  const { nu, skift } = brug(); await land();
  expect(nu()).toBeNull();
  skift({ m: null as never }); skift({}); await land(); // næste side: der prøves igen
  expect(nu()).not.toBeNull();
});
test('et skift af læser glemmer navnet', async () => {
  const { nu, skift } = brug(); await land();
  mocks.kreds.mockReturnValue(new Promise(() => {}));
  skift({ bruger: 'u2' });
  expect(nu()).toBeNull();
});
