// @vitest-environment jsdom
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { beforeEach, expect, test, vi } from 'vitest';
import type { Linje, Tal } from '../../data/overblik';

const hent = vi.hoisted(() => ({ a: vi.fn(), b: vi.fn(), filer: vi.fn() }));
vi.mock('../../data/overblik', () => ({ LINJER: [
  { key: 'a', label: 'Kø A', til: '/redaktion/estate?filter=uden-sted', hent: hent.a },
  { key: 'b', label: 'Kø B', til: '/redaktion/media', hent: hent.b },
  { key: 'filer', label: 'Filer, der venter på sletning', til: '/redaktion/slettede-personer', hent: hent.filer, kunNaarNogen: true },
] satisfies Linje[] }));
import { KraeverStilling } from '../KraeverStilling';

const tal = (antal: number, ret = {}): Tal => ({ slags: 'tal', antal, ...ret });
const raekke = (navn: string) => within(screen.getByRole('link', { name: navn }).closest('li')!);
beforeEach(() => { hent.a.mockReset().mockResolvedValue(tal(4)); hent.b.mockReset().mockResolvedValue(tal(0)); hent.filer.mockReset().mockResolvedValue(tal(0)); });

test('tal med link, nul_ingen_lige_nu, sammenlign_uden_tal og filer_kun_naar_der_er_nogen', async () => {
  const { rerender } = render(<KraeverStilling revision={0} />);
  expect(raekke('Kø A').getByText('Henter…')).toBeTruthy();
  expect(await screen.findByText('4')).toBeTruthy();
  expect(screen.getByRole('link', { name: 'Kø A' }).getAttribute('href')).toBe('/redaktion/estate?filter=uden-sted');
  expect(raekke('Kø B').getByText('Ingen lige nu')).toBeTruthy();
  expect(screen.getByRole('link', { name: 'Sammenlign udgaver' }).parentElement!.textContent).toBe('Sammenlign udgaver');
  expect(screen.queryByText(/venter på sletning/)).toBeNull();
  hent.filer.mockResolvedValue(tal(2));
  hent.a.mockResolvedValue(tal(3));
  rerender(<KraeverStilling revision={1} />); // efter en skrivning hentes tallene igen
  expect(await screen.findByRole('link', { name: /venter på sletning/ })).toBeTruthy();
  expect(await screen.findByText('3')).toBeTruthy();
});

test('fejl_er_ikke_nul, en_fejl_paavirker_ikke_andre og »Prøv igen« henter kun den ene', async () => {
  hent.a.mockResolvedValueOnce({ slags: 'fejl' });
  hent.filer.mockResolvedValue({ slags: 'fejl' });
  hent.b.mockResolvedValue(tal(100, { mindst: true }));
  render(<KraeverStilling revision={0} />);
  expect((await raekke('Kø A').findByRole('alert')).textContent).toContain('Kunne ikke hentes');
  expect(raekke('Kø A').queryByText('0')).toBeNull();
  expect(raekke('Kø B').getByText('100 eller flere')).toBeTruthy();
  expect(raekke('Filer, der venter på sletning').getByRole('alert')).toBeTruthy();
  fireEvent.click(raekke('Kø A').getByRole('button', { name: 'Prøv igen' }));
  await waitFor(() => expect(raekke('Kø A').getByText('4')).toBeTruthy());
  expect(hent.b).toHaveBeenCalledTimes(1);
});
