// @vitest-environment jsdom
import { cleanup, render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, expect, it, vi } from 'vitest';
import { NytStedDialog } from '../NytStedDialog';
import { StedPlacering } from '../StedPlacering';

vi.mock('../../../data/kortredaktoer', () => ({
  hentAlleNavneformer: async () => new Map(), hentKortredaktoerListe: async () => ({ steder: [], godser: [] }),
  hentStedRegister: async () => [],
  hentStedTyper: async () => typer,
}));
vi.mock('../StedDetalje', () => ({ StedDetalje: () => null }));
vi.mock('../../../data/redaktionWrite', async (orig) => ({
  ...(await orig<typeof import('../../../data/redaktionWrite')>()),
  submitChange: vi.fn().mockResolvedValue({ dryRun: false, result: { id: 42, ny: false } }),
}));

afterEach(cleanup);

const typer = [
  { code: 'by', label: 'By' },
  { code: 'land', label: 'Land' },
  { code: 'region', label: 'Region' },
  { code: 'relativ_henvisning', label: 'Relativ henvisning' },
];

it.each([
  ['by', false, 'Stedet fandtes allerede (#42).'],
  ['by', true, 'Gemt.'],
  ['land', false, 'Stedet fandtes allerede (#42). Lande og regioner står ikke i arbejdslisten.'],
  ['region', true, 'Gemt (#42). Lande og regioner står ikke i arbejdslisten.'],
] as const)('sender Nyt sted med typen %s og viser resultatbeskeden', async (type, ny, besked) => {
  const korSted = vi.fn().mockResolvedValue({ ok: true, result: { id: '42', ny } });
  const onFaerdig = vi.fn();
  render(<NytStedDialog register={new Map()} typer={typer} korSted={korSted} onFaerdig={onFaerdig} onLuk={vi.fn()} />);
  expect(screen.queryByRole('option', { name: 'Relativ henvisning' })).toBeNull();
  expect(screen.getByText('Stedets navn er offentligt.')).toBeTruthy();
  await userEvent.type(screen.getByLabelText('Navn'), ' Testby {Enter}');
  await userEvent.selectOptions(screen.getByLabelText('Type'), type);
  expect(korSted).not.toHaveBeenCalled();
  await userEvent.click(screen.getByRole('button', { name: 'Gem' }));
  expect(korSted).toHaveBeenCalledWith({
    art: 'opretSted', subjektType: 'place', subjektId: '', payload: { navn: 'Testby', type, parentId: null },
  });
  expect(onFaerdig).toHaveBeenCalledWith('42', besked);
});

it('sender en valgt forælder og typen null, når typen ikke er angivet', async () => {
  const korSted = vi.fn().mockResolvedValue({ ok: true, result: { id: '42', ny: true } });
  const onFaerdig = vi.fn();
  const foraelder = { id: '7', navn: 'Testby', type: 'by', parent_id: null, lat: null, lon: null, wikidata_qid: null };
  const henvisning = { ...foraelder, id: '8', navn: 'Testby s.st.', type: 'relativ_henvisning' };
  const register = new Map([foraelder, henvisning].map((sted) => [sted.id, sted]));
  render(<NytStedDialog register={register} typer={typer} korSted={korSted} onFaerdig={onFaerdig} onLuk={vi.fn()} />);
  await userEvent.type(screen.getByLabelText('Navn'), 'Testrup');
  expect((screen.getByLabelText('Type') as HTMLSelectElement).value).toBe('');
  await userEvent.type(screen.getByRole('combobox', { name: 'Forælder' }), 'testby');
  const forslag = within(screen.getByRole('listbox', { name: 'Forslag til Forælder' }));
  expect(forslag.getAllByRole('option').map((o) => o.textContent)).toEqual(['Testby · by · #7']);
  await userEvent.click(forslag.getByRole('option', { name: /#7$/ }));
  await userEvent.click(screen.getByRole('button', { name: 'Gem' }));
  expect(korSted).toHaveBeenCalledExactlyOnceWith({
    art: 'opretSted', subjektType: 'place', subjektId: '', payload: { navn: 'Testrup', type: null, parentId: '7' },
  });
  expect(onFaerdig).toHaveBeenCalledWith('42', 'Gemt.');
});

it('viser beskeden fra Nyt sted på StedPlacering efter lukning', async () => {
  render(<StedPlacering dryRun={false} role="redaktion" fortryd={vi.fn()} />);
  await screen.findByText('Ingen poster passer.');
  await userEvent.click(screen.getByRole('button', { name: '+ Nyt sted' }));
  const dialog = within(screen.getByRole('dialog', { name: 'Nyt sted' }));
  await userEvent.type(dialog.getByLabelText('Navn'), 'Testby');
  await userEvent.selectOptions(dialog.getByLabelText('Type'), 'by');
  await userEvent.click(dialog.getByRole('button', { name: 'Gem' }));
  expect(await screen.findByText('Stedet fandtes allerede (#42).')).toBeTruthy();
  expect(screen.queryByRole('dialog')).toBeNull();
  expect(screen.getByRole('button', { name: 'Alle' }).getAttribute('aria-pressed')).toBe('true');
});
