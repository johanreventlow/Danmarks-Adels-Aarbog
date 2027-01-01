// @vitest-environment jsdom
// Søgning på tværs (#552, etape 3). Navne og numre er opdigtede.
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { beforeEach, expect, test, vi } from 'vitest';
import type { ListeRaekke } from '../slags';

const mocks = vi.hoisted(() => ({ liste: vi.fn(), former: vi.fn() }));
vi.mock('../../supabase', () => ({ supabase: { auth: { onAuthStateChange: vi.fn() } } }));
vi.mock('../../data/kortredaktoer', async (i) => ({ ...(await i<typeof import('../../data/kortredaktoer')>()), hentKortredaktoerListe: mocks.liste, hentAlleNavneformer: mocks.former }));
import { Soegning } from '../Soegning';

const r = (id: string, navn: string): ListeRaekke => ({ id, navn, noegle: '', sted: '', maerker: [], soegetekst: [navn], aar: [] });
const sted = (id: string, navn: string, type = 'by') => ({ id, navn, type, parent_id: null, lat: null, lon: null, koord_kilde: null, koord_sikkerhed: null, wikidata_qid: null, fakta: 0, godser: 0, godssted_for: [], laast_7b: false });
const vis = (q: string, ret = {}) => render(<Soegning kilder={{ person: Array.from({ length: 6 }, (_, i) => r(`-${i + 1}`, `Prøve ${i}`)), estate: 'fejl' }} medSteder q={q} onSoeg={vi.fn()} onProevIgen={vi.fn()} revision={0} {...ret} />);
const gruppe = (navn: string) => within(screen.getByRole('region', { name: navn }));

beforeEach(() => {
  mocks.liste.mockReset().mockResolvedValue({ steder: [sted('-31', 'Eksempelby'), sted('-32', 'Prøveland', 'land')], godser: [{ id: '-11', navn: 'Prøvegaard', slags: 'gård', sted_id: null, ejerforhold: 0, laast_7b: false }] });
  mocks.former.mockReset().mockResolvedValue(new Map([['-31', ['Prøvekøbing']]]));
});

test('navneform_finder_sted; lande og godser er ikke med blandt stederne; »Vis alle« beholder søgningen', async () => {
  vis('prøve');
  const link = await screen.findByRole('link', { name: /Eksempelby/ });
  expect(link.getAttribute('href')).toBe('/redaktion/steder/-31');
  expect(link.textContent).toContain('også Prøvekøbing');
  expect(gruppe('Steder').getAllByRole('listitem')).toHaveLength(1);
  expect(gruppe('Personer').getAllByRole('listitem')).toHaveLength(5);
  expect(gruppe('Personer').getByRole('link', { name: 'Vis alle 6' }).getAttribute('href')).toBe('/redaktion/person?q=pr%C3%B8ve');
});
test('navneformer_fejler_navne_virker', async () => {
  mocks.former.mockRejectedValue(new Error('afvist'));
  vis('eksempelby');
  expect(await screen.findByRole('link', { name: /Eksempelby/ })).toBeTruthy();
  expect(gruppe('Steder').getByRole('status').textContent).toContain('kun på stednavnet');
});
test('steder_kun_for_redaktoer: ingen gruppe og intet kald', () => {
  vis('prøve', { medSteder: false });
  expect(screen.queryByRole('region', { name: 'Steder' })).toBeNull();
  expect(mocks.liste).not.toHaveBeenCalled();
  expect(mocks.former).not.toHaveBeenCalled();
});
test('en_gruppe_fejler: den siger det, og »Prøv igen« gælder kun den', async () => {
  const onProevIgen = vi.fn();
  mocks.liste.mockRejectedValueOnce(new Error('afvist'));
  vis('prøve', { onProevIgen });
  fireEvent.click(gruppe('Godser').getByRole('button', { name: 'Prøv igen' }));
  expect(onProevIgen).toHaveBeenCalledWith('estate');
  fireEvent.click(await gruppe('Steder').findByRole('button', { name: 'Prøv igen' }));
  await waitFor(() => expect(screen.getByRole('link', { name: /Eksempelby/ })).toBeTruthy());
});
test('tom_soegning viser ingen grupper, kun hvad der søges i', () => {
  vis('');
  expect(screen.queryByRole('region')).toBeNull();
  expect(screen.getByText(/Der søges i personer, godser og steder/)).toBeTruthy();
});
