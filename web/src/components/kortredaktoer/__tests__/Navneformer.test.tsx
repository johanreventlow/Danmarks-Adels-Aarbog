// @vitest-environment jsdom
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, expect, it, vi } from 'vitest';
import { hentNavneformer, type Navneform } from '../../../data/kortredaktoer';
import { FejlVisning, Navneformer } from '../Navneformer';

vi.mock('../../../data/kortredaktoer', () => ({ hentNavneformer: vi.fn() }));

const hent = vi.mocked(hentNavneformer);
const form: Navneform = {
  id: '9', navneform: 'Testrup Kirkes kor', detalje: 'kor', antal_fakta: 2,
  detalje_redaktion: true, opslag: false, oprindelse: 'import',
};
const props = { placeId: '4', revision: 0, travl: false, laast: false };
const aendring = { art: 'retNavneformDetalje', subjektType: 'place', subjektId: '4' };
const konflikt = {
  kode: 'PLACE_DETALJE_KONFLIKT',
  besked: 'Detaljerne er forskellige.',
  details: 'Navneform 9',
  hint: 'Ret detaljen på navneform 9.',
};

beforeEach(() => { hent.mockReset().mockResolvedValue([form]); });
afterEach(cleanup);

it('viser navneform, detalje, antal og markeringer i et åbent afsnit', async () => {
  render(<Navneformer {...props} korSted={vi.fn()} />);
  const navn = await screen.findByText('Testrup Kirkes kor');
  expect(navn.closest('details')?.open).toBe(true);
  for (const tekst of ['kor', 'gælder 2 begivenheder', 'rettet af redaktionen', 'importgenkendelse fra']) {
    expect(screen.getByText(tekst)).toBeTruthy();
  }
});

it('viser en streg og ingen handlinger for en form uden detalje', async () => {
  hent.mockResolvedValue([{ ...form, detalje: null }]);
  render(<Navneformer {...props} korSted={vi.fn()} />);
  expect(await screen.findByText('—')).toBeTruthy();
  expect(screen.queryByRole('button', { name: /^(Ret|Fjern)$/ })).toBeNull();
});

it('forudfylder Ret og gemmer kun en ændret, ikke-tom detalje', async () => {
  const bruger = userEvent.setup();
  const korSted = vi.fn().mockResolvedValue({ ok: true, result: null });
  render(<Navneformer {...props} korSted={korSted} />);
  await bruger.click(await screen.findByRole('button', { name: 'Ret' }));
  expect(screen.getByText('Gælder alle 2 begivenheder med denne navneform. Detaljen er offentlig stedtekst — skriv aldrig noget om en person her.')).toBeTruthy();
  const felt = screen.getByRole<HTMLInputElement>('textbox', { name: /Detalje/ });
  const gem = screen.getByRole<HTMLButtonElement>('button', { name: 'Gem' });
  expect(felt.value).toBe('kor');
  fireEvent.change(felt, { target: { value: '  kor ' } });
  expect(gem.disabled).toBe(true);
  await bruger.clear(felt);
  expect(gem.disabled).toBe(true);
  await bruger.type(felt, '  Koret ');
  await bruger.click(gem);
  expect(korSted).toHaveBeenCalledExactlyOnceWith({
    ...aendring, payload: { navneformId: '9', detalje: 'Koret' },
  });
});

it('kræver bekræftelse ved Fjern og sender eksplicit null', async () => {
  const bruger = userEvent.setup();
  const korSted = vi.fn().mockResolvedValue({ ok: true, result: null });
  render(<Navneformer {...props} korSted={korSted} />);
  await bruger.click(await screen.findByRole('button', { name: 'Fjern' }));
  expect(screen.getByText('Detaljen fjernes fra 2 begivenheder. Den kan ikke tilføjes igen her, men fjernelsen kan fortrydes i Historik.')).toBeTruthy();
  expect(korSted).not.toHaveBeenCalled();
  await bruger.click(screen.getByRole('button', { name: 'Bekræft fjernelse' }));
  expect(korSted).toHaveBeenCalledExactlyOnceWith({
    ...aendring, payload: { navneformId: '9', detalje: null },
  });
});

it('viser konfliktens sætning og HINT og bevarer kladden', async () => {
  const bruger = userEvent.setup();
  const korSted = vi.fn().mockResolvedValue({ ok: false, fejl: konflikt });
  render(<Navneformer {...props} korSted={korSted} />);
  await bruger.click(await screen.findByRole('button', { name: 'Ret' }));
  const felt = screen.getByRole<HTMLInputElement>('textbox');
  fireEvent.change(felt, { target: { value: 'Koret' } });
  await bruger.click(screen.getByRole('button', { name: 'Gem' }));
  const fejl = await screen.findByRole('alert');
  expect(Array.from(fejl.children, (barn) => barn.textContent)).toEqual([
    'Detaljen kan ikke forenes med en eksisterende navneform.',
    konflikt.hint,
  ]);
  expect(felt.value).toBe('Koret');
});

it('viser besked og DETAIL ved en fejl uden HINT', () => {
  render(<FejlVisning fejl={{ ...konflikt, hint: null }} />);
  expect(screen.getByText(konflikt.besked)).toBeTruthy();
  expect(screen.getByText(konflikt.details)).toBeTruthy();
});

it('viser en ukendt kode uden forklaring som en læsbar sætning', () => {
  render(<FejlVisning fejl={{ kode: 'PLACE_NY', besked: '', details: null, hint: null }} />);
  expect(screen.getByRole('alert').textContent).toBe('Handlingen på stedet kunne ikke gennemføres.');
});

it('viser forklaringen til en ukendt kode kun én gang', () => {
  render(<FejlVisning fejl={{ kode: 'PLACE_NY', besked: 'noget gik galt', details: null, hint: null }} />);
  expect(screen.getAllByText(/noget gik galt/i)).toHaveLength(1);
});

it('viser både HINT og DETAIL ved henvisninger', () => {
  render(<FejlVisning fejl={{
    kode: 'PLACE_HAR_HENVISNINGER', besked: 'Stedet har henvisninger.',
    hint: 'Flyt henvisningerne.', details: 'mærke 1\nmærke 2',
  }} />);
  expect(screen.getByText('Stedet bruges et sted, som sammenlægningen ikke kan flytte (fx et mærke).')).toBeTruthy();
  expect(screen.getByText('Flyt henvisningerne.')).toBeTruthy();
  expect(screen.getByText(/mærke 1\s+mærke 2/)).toBeTruthy();
});

it('viser et lukket tomt afsnit og henter igen ved ny revision', async () => {
  hent.mockResolvedValueOnce([]);
  const korSted = vi.fn();
  const { rerender } = render(<Navneformer {...props} korSted={korSted} />);
  expect((await screen.findByText('Ingen navneformer')).closest('details')?.open).toBe(false);
  rerender(<Navneformer {...props} revision={1} korSted={korSted} />);
  await waitFor(() => expect(hent.mock.calls).toEqual([['4'], ['4']]));
  expect((await screen.findByText(form.navneform)).closest('details')?.open).toBe(true);
});

it.each([{ laast: true }, { travl: true }])('spærrer handlingerne ved %o', async (tilstand) => {
  render(<Navneformer {...props} {...tilstand} korSted={vi.fn()} />);
  expect((await screen.findByRole<HTMLButtonElement>('button', { name: 'Ret' })).disabled).toBe(true);
  expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Fjern' }).disabled).toBe(true);
  if ('laast' in tilstand) expect(screen.getByText('Låst: ny import kan stadig fortrydes')).toBeTruthy();
});
