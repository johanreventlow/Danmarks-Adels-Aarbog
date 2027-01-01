// @vitest-environment jsdom
// »Seneste ændringer« på Overblik (#552, etape 3). Navne og numre er opdigtede.
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { beforeEach, expect, test, vi } from 'vitest';
import type { HistorikSaet } from '@daa/core';
import { useFortryd, type FortrydUdfald } from '../../components/useFortryd';
import { hentSenesteAendringer, type SenesteRaekke } from '../../data/historik';
import { flerePoster, linje, post, saet } from '../../test/historikFixtur';
import { SenesteAendringer, type AarFor } from '../SenesteAendringer';

vi.mock('../../data/historik', () => ({ hentSenesteAendringer: vi.fn() }));
const hent = vi.mocked(hentSenesteAendringer);
const r = (id: number, over: Partial<SenesteRaekke> = {}, s: Partial<HistorikSaet> = {}): SenesteRaekke =>
  ({ noegle: `n${-id}`, antal: 1, antal_fortrudt: 0, saet: saet({ id, ...s }), andre_poster: [], ...over });
const side = (raekker: SenesteRaekke[], naeste: number | null = null) => ({ raekker, naeste_foer_id: naeste });
const udfoer = vi.fn<(s: HistorikSaet, force: boolean) => Promise<FortrydUdfald>>();
const ingenAar = () => undefined;
function Side({ revision = 0, aarFor = ingenAar }: { revision?: number; aarFor?: AarFor }) {
  const { fortryd, dialog } = useFortryd(udfoer);
  return <><SenesteAendringer revision={revision} aarFor={aarFor} fortryd={fortryd} />{dialog}</>;
}
const raekker = () => screen.findAllByTestId('seneste-raekke');
const knap = (navn: string) => screen.getByRole('button', { name: navn });

beforeEach(() => {
  vi.spyOn(console, 'warn').mockImplementation(() => undefined);
  window.history.pushState(null, '', '/redaktion/overblik');
  hent.mockReset().mockResolvedValue(side([r(-900)]));
  udfoer.mockReset().mockResolvedValue('ok');
});

test('posten_naevnes_altid: også når fortrydelsen ikke ville spørge, og med link', async () => {
  render(<Side />);
  expect((await screen.findByRole('link', { name: 'Eksempel 7' })).getAttribute('href')).toBe('/redaktion/person/-7');
  expect(screen.getByText('Rettede køn: mand → kvinde')).toBeTruthy();
  expect(screen.getByText(/siden 25. december 2026/)).toBeTruthy();
});

test('navnebrødre kendes på leveårene; andre poster og personer uden år har kun navnet', async () => {
  hent.mockResolvedValue(side([r(-905, {}, { antal_poster: 4, poster: [post(-7, 'Bent Eksempel'), post(-8, 'Bent Eksempel'), post(-9, 'Carl Eksempel'), post(-7, 'Prøveby', 'place')] })]));
  render(<Side aarFor={(id) => ({ [-7]: '1701–1760', [-8]: '1733–1790' } as Record<number, string>)[id]} />);
  await raekker();
  expect(screen.getAllByRole('link').map((a) => a.textContent)).toEqual(['Bent Eksempel 1701–1760', 'Bent Eksempel 1733–1790', 'Carl Eksempel', 'Prøveby']);
});

test('på telefon åbnes personer på den samlede side, andre poster som før', async () => {
  vi.stubGlobal('matchMedia', () => ({ matches: true }));
  hent.mockResolvedValue(side([r(-906, {}, { antal_poster: 2, poster: [post(-7, 'Anna Eksempel'), post(-31, 'Prøveby', 'place')] })]));
  render(<Side />);
  await raekker();
  expect(screen.getAllByRole('link').map((a) => a.getAttribute('href'))).toEqual(['/redaktion/person/-7/samlet', '/redaktion/steder/-31']);
  vi.unstubAllGlobals();
});

test('familie_med_link, slettet_post_uden_link, teknisk_navn_vises_ikke og de øvrige posttyper', async () => {
  hent.mockResolvedValue(side([
    r(-901, { andre_poster: [{ type: 'family', id: -61, findes: true }, { type: 'source', id: -62, findes: false }, { type: 'coat_of_arms', id: -63, findes: true }, { type: 'lineage', id: -64, findes: true }] }, { poster: [], antal_poster: 0 }),
    r(-902, { andre_poster: [{ type: 'slaegt', id: 1, findes: true }] }, { poster: [post(-31, 'Prøveby', 'place'), post(-41, 'Eksempelregimentet', 'organisation'), post(-51, null, 'media')], antal_poster: 3 }),
  ]));
  const { container } = render(<Side />);
  await raekker();
  const href = (navn: string) => screen.getByRole('link', { name: navn }).getAttribute('href');
  expect([href('En familie'), href('Et våben'), href('En linje'), href('En slægt'), href('Prøveby'), href('Eksempelregimentet')])
    .toEqual(['/redaktion/family/-61', '/redaktion/arms/-63', '/redaktion/slaegt/-64', '/redaktion/slaegt/generelt', '/redaktion/steder/-31', '/redaktion/org/-41']);
  expect(screen.getByText(/En kilde/)).toBeTruthy();
  expect(screen.queryByRole('link', { name: 'En kilde' })).toBeNull();
  expect(container.textContent).not.toMatch(/red_|coat_of_arms|n90/);
});

test('mange poster forkortes', async () => {
  hent.mockResolvedValue(side([r(-903, {}, { antal_poster: 12, poster: Array.from({ length: 7 }, (_, i) => post(-100 - i)) })]));
  render(<Side />);
  expect((await raekker())[0].textContent).toContain('og 7 mere');
});

test('flere_aendringer_foldes_ud, ingen_fortryd_paa_samlet_raekke og delvist_fortrudt', async () => {
  hent.mockImplementation(async ({ noegle, foerId } = {}) => !noegle ? side([r(-910, { noegle: 'fælles', antal: 12, antal_fortrudt: 3 })])
    : foerId ? side([r(-912, { noegle: 'fælles', antal: 12 }, { linjer: [linje({ felt: 'privat', foer: 'false', efter: 'true' })] })])
      : side([r(-910, { noegle: 'fælles', antal: 12 }), r(-911, { noegle: 'fælles', antal: 12 })], 5));
  render(<Side />);
  expect(await screen.findByText('12 ændringer i samme handling')).toBeTruthy();
  expect(screen.getByText('3 af 12 fortrudt')).toBeTruthy();
  expect(screen.queryByRole('button', { name: 'Fortryd' })).toBeNull();
  fireEvent.click(knap('Vis ændringerne'));
  await waitFor(() => expect(screen.getAllByRole('button', { name: 'Fortryd' })).toHaveLength(2));
  fireEvent.click(knap('Vis flere'));
  await waitFor(() => expect(screen.getAllByRole('button', { name: 'Fortryd' })).toHaveLength(3));
  expect(hent).toHaveBeenLastCalledWith({ foerId: 5, noegle: 'fælles' });
  fireEvent.click(screen.getAllByRole('button', { name: 'Fortryd' })[1]);
  await waitFor(() => expect(udfoer.mock.calls[0]?.[0].id).toBe(-911));
});

test('vis_aeldre_uden_gengangere, og en ny revision henter lige så mange sider', async () => {
  hent.mockImplementation(async ({ foerId } = {}) => foerId ? side([r(-900), r(-890)]) : side([r(-901), r(-900)], 7));
  const { rerender } = render(<Side />);
  await raekker();
  fireEvent.click(knap('Vis ældre'));
  await waitFor(() => expect(screen.getAllByTestId('seneste-raekke')).toHaveLength(3));
  expect(screen.queryByRole('button', { name: 'Vis ældre' })).toBeNull();
  hent.mockClear();
  rerender(<Side revision={1} />);
  await waitFor(() => expect(hent).toHaveBeenCalledTimes(2));
  expect(screen.getAllByTestId('seneste-raekke')).toHaveLength(3);
});

test('fortryd_gemt: flere poster spørger først, og konflikt giver »Fortryd alligevel«', async () => {
  udfoer.mockResolvedValueOnce('konflikt');
  hent.mockResolvedValue(side([{ ...r(-900), saet: flerePoster(2) }]));
  render(<Side />);
  fireEvent.click(await screen.findByRole('button', { name: 'Fortryd' }));
  const dialog = await screen.findByRole('dialog', { name: 'Fortryd ændringen?' });
  expect(within(dialog).getByText('Eksempel 7')).toBeTruthy();
  expect(udfoer).not.toHaveBeenCalled();
  fireEvent.click(within(dialog).getByRole('button', { name: 'Fortryd hele ændringen' }));
  fireEvent.click(await screen.findByRole('button', { name: 'Fortryd alligevel' }));
  await waitFor(() => expect(udfoer.mock.calls.map((k) => k[1])).toEqual([false, true]));
});

test('allerede_fortrudt viser det og har ingen knap', async () => {
  hent.mockResolvedValue(side([r(-900, { antal_fortrudt: 1 }, { reverteret_af: -950 })]));
  render(<Side />);
  expect(await screen.findByText('Fortrudt')).toBeTruthy();
  expect(screen.queryByRole('button', { name: 'Fortryd' })).toBeNull();
});

test('manglende_funktion siger, at det ikke kunne hentes; tom_liste_forklares', async () => {
  hent.mockRejectedValueOnce(new Error('findes ikke')).mockResolvedValue(side([]));
  render(<Side />);
  expect((await screen.findByRole('alert')).textContent).toContain('Kunne ikke hentes');
  expect(screen.queryByText(/Ingen ændringer/)).toBeNull();
  fireEvent.click(knap('Prøv igen'));
  expect(await screen.findByText('Ingen ændringer endnu.')).toBeTruthy();
  expect(screen.queryByRole('alert')).toBeNull();
});
