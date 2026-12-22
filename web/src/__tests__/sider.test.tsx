// @vitest-environment jsdom
// Sidernes egne filer (#622 trin 4): hentet = vist straks; en fil, der ikke kan hentes, giver besked på sidens plads.
import { render, screen } from '@testing-library/react';
import { useLayoutEffect } from 'react';
import { beforeEach, expect, it, vi } from 'vitest';
import { hentSide, lavSide } from '../components/Side';

const Indhold = ({ navn }: { navn: string }) => <p>siden {navn}</p>;
const modul = { Indhold };

beforeEach(() => { vi.spyOn(console, 'error').mockImplementation(() => {}); });

it('en hentet side vises i første gengivelse', async () => {
  const hent = () => Promise.resolve(modul);
  const Side = lavSide(hent, (m) => m.Indhold);
  await hentSide(hent);
  render(<Side navn="A" />);
  expect(screen.getByText('siden A')).toBeTruthy();
  expect(screen.queryByText('Henter …')).toBeNull();
});

it('en side, der ikke er hentet, viser »Henter …« og derefter siden', async () => {
  const Side = lavSide(() => Promise.resolve(modul), (m) => m.Indhold);
  render(<Side navn="B" />);
  expect(screen.getByText('Henter …')).toBeTruthy();
  expect(await screen.findByText('siden B')).toBeTruthy();
});

it('en side, der lander mellem gengivelsen og effekten, vises', () => {
  // Et svar, der afleveres med det samme: filen lander i layout-effekten, altså efter gengivelsen og før sidens egen effekt.
  const hent = () => ({ then: (ok: (m: typeof modul) => void) => { ok(modul); return Promise.resolve(); } }) as unknown as Promise<typeof modul>;
  const Side = lavSide(hent, (m) => m.Indhold);
  const Lander = () => { useLayoutEffect(() => { void hentSide(hent); }, []); return null; };
  render(<><Side navn="C" /><Lander /></>);
  expect(screen.getByText('siden C')).toBeTruthy();
});

it('en fil, der ikke kan hentes, giver besked; hovedet bliver stående, og en anden side rydder fejlen', async () => {
  const Fejler = lavSide(() => Promise.reject(new Error('404')) as Promise<typeof modul>, (m) => m.Indhold);
  const Anden = lavSide(() => Promise.resolve(modul), (m) => m.Indhold);
  const vis = (side: JSX.Element) => <><header>Aarbogen</header><main>{side}</main></>;
  const { rerender } = render(vis(<Fejler navn="D" />));
  expect(await screen.findByRole('heading', { name: 'Siden kunne ikke hentes' })).toBeTruthy();
  expect(screen.getByRole('button', { name: 'Genindlæs siden' })).toBeTruthy();
  expect(screen.getByText('Aarbogen')).toBeTruthy();
  rerender(vis(<Anden navn="E" />));
  expect(await screen.findByText('siden E')).toBeTruthy();
  expect(screen.queryByRole('alert')).toBeNull();
});

it('en fejl huskes ikke: næste gang siden åbnes, hentes filen igen', async () => {
  const hent = vi.fn<() => Promise<typeof modul>>().mockRejectedValueOnce(new Error('nettet')).mockResolvedValue(modul);
  const Side = lavSide(hent, (m) => m.Indhold);
  const { unmount } = render(<Side navn="G" />);
  await screen.findByRole('heading', { name: 'Siden kunne ikke hentes' });
  unmount();
  render(<Side navn="G" />);
  expect(await screen.findByText('siden G')).toBeTruthy();
});

it('en stille side (panelet) viser hverken ventetilstand eller fejl', async () => {
  const Panel = lavSide(() => Promise.reject(new Error('404')) as Promise<typeof modul>, (m) => m.Indhold, { stille: true });
  const { container } = render(<Panel navn="F" />);
  await vi.waitFor(() => expect(console.error).toHaveBeenCalled());
  expect(container.innerHTML).toBe('');
});
