// @vitest-environment jsdom
import { act, renderHook, waitFor } from '@testing-library/react';
import { beforeEach, expect, it, vi } from 'vitest';
import type { VaabenGrundlag } from '../public';

const mock = vi.hoisted(() => ({
  auth: vi.fn(),
  fetchVaabenGrundlag: vi.fn<() => Promise<VaabenGrundlag>>(),
  fetchVaabenRaekker: vi.fn(),
  tomt: { vaaben: [], koblinger: [], medierPrVaaben: {}, linjer: [], slaegtIdBySlug: {} },
}));
vi.mock('../../supabase', () => ({ supabase: { auth: { onAuthStateChange: mock.auth } } }));
vi.mock('../public', () => ({
  fetchVaabenGrundlag: mock.fetchVaabenGrundlag,
  fetchVaabenRaekker: mock.fetchVaabenRaekker,
  TOMT_VAABENGRUNDLAG: mock.tomt,
}));

import { useSlaegtsVaaben, useVaabenData } from '../useSlaegtsVaaben';

const vaaben = { id: '3', blasonering: 'Et sølvskjold', note: '' };
const grundlag: VaabenGrundlag = {
  ...mock.tomt,
  vaaben: [vaaben],
  koblinger: [{ ejerType: 'slaegt', ejerId: '9', vaabenId: '3' }],
  slaegtIdBySlug: { skovstjerne: '9' },
};
const auth = (event: string, id: string | null) => mock.auth.mock.calls[0][0](event, id == null ? null : { user: { id } });

beforeEach(() => {
  act(() => auth('SIGNED_OUT', null));
  mock.fetchVaabenGrundlag.mockReset();
  mock.fetchVaabenRaekker.mockReset();
});

it('deler ét grundlag mellem mærker og feed i sessionen', async () => {
  mock.fetchVaabenGrundlag.mockResolvedValue(grundlag);
  const a = renderHook(() => useSlaegtsVaaben('skovstjerne'));
  const b = renderHook(() => useSlaegtsVaaben('skovstjerne'));
  const feed = renderHook(() => useVaabenData(true));
  expect(a.result.current).toBeNull();
  await waitFor(() => {
    expect(a.result.current?.slaegt?.vaaben).toEqual(vaaben);
    expect(b.result.current?.slaegt?.vaaben).toEqual(vaaben);
    expect(feed.result.current?.vaaben).toEqual([vaaben]);
  });
  act(() => auth('TOKEN_REFRESHED', null));
  expect(mock.fetchVaabenGrundlag).toHaveBeenCalledTimes(1);
});

it('bevarer feedets rækker, når det øvrige våbengrundlag fejler', async () => {
  mock.fetchVaabenGrundlag.mockResolvedValue(mock.tomt);
  mock.fetchVaabenRaekker.mockResolvedValue([vaaben]);
  const feed = renderHook(() => useVaabenData(true));
  const mærke = renderHook(() => useSlaegtsVaaben('skovstjerne'));
  await waitFor(() => expect(feed.result.current?.vaaben).toEqual([vaaben]));
  expect(mærke.result.current?.slaegt).toBeNull();
  expect(mærke.result.current?.oevrige).toEqual([]);
});

it('ignorerer et sent grundlag fra den forrige session', async () => {
  let fuldfoer!: (data: VaabenGrundlag) => void;
  mock.fetchVaabenGrundlag
    .mockImplementationOnce(() => new Promise((resolve) => { fuldfoer = resolve; }))
    .mockResolvedValueOnce({ ...grundlag, koblinger: [], vaaben: [] });
  const a = renderHook(() => useSlaegtsVaaben('skovstjerne'));
  act(() => auth('SIGNED_IN', 'proevebruger'));
  await waitFor(() => expect(a.result.current?.slaegt).toBeNull());
  await act(async () => fuldfoer(grundlag));
  expect(a.result.current?.slaegt).toBeNull();
  expect(mock.fetchVaabenGrundlag).toHaveBeenCalledTimes(2);
});
