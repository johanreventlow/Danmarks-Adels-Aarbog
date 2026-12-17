// @vitest-environment jsdom
import { act, cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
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

it('Annullér lukker Ret og Fjern uden at skrive', async () => {
  const bruger = userEvent.setup();
  const korSted = vi.fn();
  render(<Navneformer {...props} korSted={korSted} />);
  await bruger.click(await screen.findByRole('button', { name: 'Ret' }));
  await bruger.click(screen.getByRole('button', { name: 'Annullér' }));
  expect(screen.queryByRole('textbox')).toBeNull();
  await bruger.click(screen.getByRole('button', { name: 'Fjern' }));
  await bruger.click(screen.getByRole('button', { name: 'Annullér' }));
  expect(screen.queryByRole('button', { name: 'Bekræft fjernelse' })).toBeNull();
  expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Ret' }).disabled).toBe(false);
  expect(korSted).not.toHaveBeenCalled();
});

it('viser en læsefejl og ingen liste', async () => {
  hent.mockReset().mockRejectedValue(Object.assign(new Error('PLACE_UKENDT: stedet findes ikke'), { details: null }));
  render(<Navneformer {...props} korSted={vi.fn()} />);
  const fejl = await screen.findByRole('alert');
  expect(fejl.textContent).toContain('Stedet findes ikke længere.');
  expect(screen.queryByRole('button', { name: 'Ret' })).toBeNull();
});

it('beholder kladden i dry-run og viser ingen fejl', async () => {
  const bruger = userEvent.setup();
  const korSted = vi.fn().mockResolvedValue({ ok: 'dryRun' });
  render(<Navneformer {...props} korSted={korSted} />);
  await bruger.click(await screen.findByRole('button', { name: 'Ret' }));
  const felt = screen.getByRole<HTMLInputElement>('textbox');
  fireEvent.change(felt, { target: { value: 'Koret' } });
  await bruger.click(screen.getByRole('button', { name: 'Gem' }));
  expect(korSted).toHaveBeenCalledOnce();
  expect(screen.queryByRole('alert')).toBeNull();
  expect(screen.getByRole<HTMLInputElement>('textbox').value).toBe('Koret');
});

it.each(['Ret', 'Fjern'])('spærrer handlingen midt i %s, når en anden skrivning bliver travl', async (start) => {
  const bruger = userEvent.setup();
  const korSted = vi.fn();
  const { rerender } = render(<Navneformer {...props} korSted={korSted} />);
  await bruger.click(await screen.findByRole('button', { name: start }));
  rerender(<Navneformer {...props} travl korSted={korSted} />);
  const bekraeft = start === 'Ret' ? 'Gem' : 'Bekræft fjernelse';
  expect(screen.getByRole<HTMLButtonElement>('button', { name: bekraeft }).disabled).toBe(true);
  expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Annullér' }).disabled).toBe(true);
  if (start === 'Ret') expect(screen.getByRole<HTMLInputElement>('textbox').disabled).toBe(true);
  await bruger.click(screen.getByRole('button', { name: bekraeft }));
  expect(korSted).not.toHaveBeenCalled();
});

it('bevarer listen og en åben kladde ved genindlæsning af en uvedkommende ændring', async () => {
  const bruger = userEvent.setup();
  const { rerender } = render(<Navneformer {...props} korSted={vi.fn()} />);
  await bruger.click(await screen.findByRole('button', { name: 'Ret' }));
  fireEvent.change(screen.getByRole('textbox'), { target: { value: 'Koret' } });
  let frigiv!: (former: Navneform[]) => void;
  hent.mockImplementationOnce(() => new Promise((resolve) => { frigiv = resolve; }));
  rerender(<Navneformer {...props} revision={1} korSted={vi.fn()} />);
  // Mens genlæsningen venter, står listen og kladden stadig der (ingen blink).
  expect(screen.getByText(form.navneform).closest('details')?.open).toBe(true);
  expect(screen.getByRole<HTMLInputElement>('textbox').value).toBe('Koret');
  await act(async () => { frigiv([{ ...form, antal_fakta: 5 }]); });
  expect(screen.getByText('gælder 5 begivenheder')).toBeTruthy();
  expect(screen.getByRole<HTMLInputElement>('textbox').value).toBe('Koret');
});

it.each(['Ret', 'Fjern'])('opgiver kladden i %s, når navneformens detalje er ændret ved genindlæsningen', async (start) => {
  const bruger = userEvent.setup();
  const { rerender } = render(<Navneformer {...props} korSted={vi.fn()} />);
  await bruger.click(await screen.findByRole('button', { name: start }));
  hent.mockResolvedValueOnce([{ ...form, detalje: 'sidekor' }]);
  rerender(<Navneformer {...props} revision={1} korSted={vi.fn()} />);
  expect(await screen.findByText('sidekor')).toBeTruthy();
  expect(screen.queryByRole('textbox')).toBeNull();
  expect(screen.queryByRole('button', { name: 'Bekræft fjernelse' })).toBeNull();
});

it('opgiver kladden, når dens navneform er væk efter genindlæsning', async () => {
  const bruger = userEvent.setup();
  const { rerender } = render(<Navneformer {...props} korSted={vi.fn()} />);
  await bruger.click(await screen.findByRole('button', { name: 'Ret' }));
  hent.mockResolvedValueOnce([{ ...form, id: '10', navneform: 'Testrup Kirkes sidekapel' }]);
  rerender(<Navneformer {...props} revision={1} korSted={vi.fn()} />);
  expect(await screen.findByText('Testrup Kirkes sidekapel')).toBeTruthy();
  expect(screen.queryByRole('textbox')).toBeNull();
});

it('nulstiller afsnittet, når stedet skifter', async () => {
  const bruger = userEvent.setup();
  const { rerender } = render(<Navneformer {...props} korSted={vi.fn()} />);
  await bruger.click(await screen.findByRole('button', { name: 'Ret' }));
  rerender(<Navneformer {...props} placeId="5" korSted={vi.fn()} />);
  expect(await screen.findByRole('button', { name: 'Ret' })).toBeTruthy();
  expect(screen.queryByRole('textbox')).toBeNull();
});

it.each([{ laast: true }, { travl: true }])('spærrer handlingerne ved %o', async (tilstand) => {
  render(<Navneformer {...props} {...tilstand} korSted={vi.fn()} />);
  expect((await screen.findByRole<HTMLButtonElement>('button', { name: 'Ret' })).disabled).toBe(true);
  expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Fjern' }).disabled).toBe(true);
  if ('laast' in tilstand) expect(screen.getByText('Låst: ny import kan stadig fortrydes')).toBeTruthy();
});
