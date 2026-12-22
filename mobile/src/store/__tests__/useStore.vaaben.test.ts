const mockHent = jest.fn();
jest.mock('../../data/load', () => ({ loadFromSupabase: jest.fn(), hentVaabenLag: (...a: unknown[]) => mockHent(...a) }));
jest.mock('../../data/lokalKopi/lager', () => ({ laesKopi: () => Promise.resolve(null) }));
jest.mock('../../lib/supabase', () => ({ supabase: null, supabaseEnabled: false, sessionsloesKlient: () => null }));

import type { Aux } from '../../data/types';
import { useStore } from '../useStore';

const aux = {
  vaaben: [], vaabenKoblinger: [], slaegtIdBySlug: {}, vaabenLinjer: [],
  mediaByObjekt: { 'estate:7': [] }, mediaById: {},
} as unknown as Aux;
const lag = {
  vaaben: [{ id: '3', blasonering: '', note: '' }],
  vaabenKoblinger: [{ ejerType: 'slaegt', ejerId: '9', vaabenId: '3' }],
  slaegtIdBySlug: { eksempel: '9' },
  vaabenMedier: { 'coat_of_arms:3': [{ id: 500, maerke: true }] },
  mediaById: { 500: { id: 500 } },
};

beforeEach(() => {
  mockHent.mockReset();
  useStore.setState({ status: 'ready', source: 'live', aux });
});

test('genhentVaaben lægger det nye våbenlag ind og bremser et kald lige efter, medmindre det tvinges', async () => {
  mockHent.mockResolvedValue(lag);
  await useStore.getState().genhentVaaben();
  expect(useStore.getState().aux?.vaabenKoblinger).toEqual(lag.vaabenKoblinger);
  expect(useStore.getState().aux?.mediaByObjekt).toEqual({ 'estate:7': [], 'coat_of_arms:3': [{ id: 500, maerke: true }] });
  await useStore.getState().genhentVaaben();
  expect(mockHent).toHaveBeenCalledTimes(1);
  await useStore.getState().genhentVaaben({ tving: true });
  expect(mockHent).toHaveBeenCalledTimes(2);
});

test('genhentVaaben beholder de hidtidige våben, når hentningen fejler', async () => {
  mockHent.mockResolvedValue(null);
  await useStore.getState().genhentVaaben({ tving: true });
  expect(useStore.getState().aux).toBe(aux);
});

test('genhentVaaben henter intet uden indlæste data', async () => {
  useStore.setState({ status: 'error', source: null });
  await useStore.getState().genhentVaaben({ tving: true });
  expect(mockHent).not.toHaveBeenCalled();
});
