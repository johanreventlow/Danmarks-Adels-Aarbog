// @vitest-environment jsdom
import { cleanup, render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, expect, it, vi } from 'vitest';
import { submitChange } from '../../../data/redaktionWrite';
import type { RegisterSted } from '../../../data/kortredaktoer';
import { RetNavnDialog } from '../RetNavnDialog';
import { StedPlacering } from '../StedPlacering';

const sted: RegisterSted = { id: '4', navn: 'Testrup Kirke', type: 'kirke', parent_id: '1', lat: null, lon: null, wikidata_qid: null };
const foraelder = { ...sted, id: '1', navn: 'Testregion', type: 'region', parent_id: null };
const relativ = { ...sted, id: '5', navn: 'Testrup Henvisning', type: 'relativ_henvisning' };
const typer = [
  { code: 'kirke', label: 'Kirke' },
  { code: 'region', label: 'Region' },
  { code: 'land', label: 'Land' },
  { code: 'relativ_henvisning', label: 'Relativ henvisning' },
];

vi.mock('../../../data/kortredaktoer', async (orig) => ({
  ...(await orig<typeof import('../../../data/kortredaktoer')>()),
  hentAlleNavneformer: async () => new Map(), hentKortredaktoerListe: async () => ({
    steder: [{ ...sted, koord_kilde: null, koord_sikkerhed: null, fakta: 0, godser: 0, godssted_for: [], laast_7b: false }],
    godser: [],
  }),
  hentStedRegister: async () => [sted, foraelder],
  hentStedTyper: async () => typer,
  hentNavneformer: async () => [],
  hentStedBrug: async () => ({ sted, fakta: [], godser: [], boern: [], antal: { fakta: 0, godser: 0, boern: 0 }, afkortet: false }),
}));
vi.mock('../StedDetalje', () => ({ StedDetalje: ({ handlinger }: { handlinger: React.ReactNode }) => handlinger }));
vi.mock('../../../data/redaktionWrite', async (orig) => ({
  ...(await orig<typeof import('../../../data/redaktionWrite')>()),
  submitChange: vi.fn().mockResolvedValue({ dryRun: true, call: { fn: 'red_ret_sted', args: {} } }),
}));

afterEach(cleanup);

function monter(over: Partial<RegisterSted> = {}, korSted = vi.fn().mockResolvedValue({ ok: true, result: { id: 4 } })) {
  const redigeret = { ...sted, ...over };
  const register = new Map([redigeret, foraelder, relativ].map((s) => [s.id, s]));
  const onFaerdig = vi.fn();
  const onSammenlaegMed = vi.fn();
  const el = (spaerret: boolean) => <RetNavnDialog sted={redigeret} register={register} typer={typer} korSted={korSted} spaerret={spaerret}
    onFaerdig={onFaerdig} onLuk={vi.fn()} onSammenlaegMed={onSammenlaegMed} />;
  const { rerender } = render(el(false));
  return { korSted, onFaerdig, onSammenlaegMed, spaer: (spaerret: boolean) => rerender(el(spaerret)) };
}
const navn = () => screen.getByRole<HTMLInputElement>('textbox', { name: 'Navn' });
const gem = () => screen.getByRole<HTMLButtonElement>('button', { name: 'Gem' });
const type = () => screen.getByRole<HTMLSelectElement>('combobox', { name: 'Type' });

it('forudfylder de rå felter og aktiverer ikke Gem ved ændret ydermellemrum', async () => {
  monter();
  expect(navn().value).toBe('Testrup Kirke');
  expect(type().value).toBe('kirke');
  expect(screen.getByText('Testregion · region · #1')).toBeTruthy();
  expect(screen.queryByRole('option', { name: 'Land' })).toBeNull();
  expect(screen.queryByRole('option', { name: 'Region' })).toBeNull();
  expect(screen.getByText('Stedets navn er offentligt.')).toBeTruthy();
  expect(screen.getByText('Det gamle navn gemmes som navneform, når stedet havde et navn, navnet ikke er en relativ henvisning (fx ›s.st.‹), og det ændres mere end i stavemåde.')).toBeTruthy();
  expect(gem().disabled).toBe(true);
  await userEvent.type(navn(), ' ');
  expect(gem().disabled).toBe(true);
});

it('kræver et navn for et navnløst sted og bevarer null som type', async () => {
  const { korSted, onFaerdig } = monter({ navn: null, type: null });
  expect(navn().value).toBe('');
  expect(gem().disabled).toBe(true);
  await userEvent.type(navn(), 'Testrup Kirke{Enter}');
  expect(gem().disabled).toBe(false);
  expect(korSted).not.toHaveBeenCalled();
  await userEvent.click(gem());
  expect(korSted).toHaveBeenCalledWith({
    art: 'retSted', subjektType: 'place', subjektId: '4', placeId: '4',
    payload: { navn: 'Testrup Kirke', type: null, parentId: '1' },
  });
  expect(onFaerdig).toHaveBeenCalledWith('4');
});

it('viser den nuværende regionstype og sender null, når forælderen ryddes', async () => {
  const { korSted } = monter({ type: 'region', navn: ' Testrup Kirke ' });
  expect(type().value).toBe('region');
  await userEvent.click(screen.getByRole('button', { name: 'Ryd valg' }));
  await userEvent.click(gem());
  expect(korSted).toHaveBeenCalledWith({
    art: 'retSted', subjektType: 'place', subjektId: '4', placeId: '4',
    payload: { navn: ' Testrup Kirke ', type: 'region', parentId: null },
  });
});

it('tilbyder »Ikke angivet« kun, når stedets type allerede er tom', () => {
  monter({ type: 'kirke' });
  expect(screen.queryByRole('option', { name: 'Ikke angivet' })).toBeNull();
  cleanup();
  monter({ type: null });
  expect(screen.getByRole('option', { name: 'Ikke angivet' })).toBeTruthy();
  expect(type().value).toBe('');
});

it('udelukker stedet selv og relative henvisninger som forælder', async () => {
  monter({ parent_id: null });
  await userEvent.type(screen.getByRole('combobox', { name: 'Forælder' }), 'Testrup');
  expect(screen.queryByRole('option', { name: /Testrup Kirke/ })).toBeNull();
  expect(screen.queryByRole('option', { name: /Testrup Henvisning/ })).toBeNull();
  expect(screen.getByText('Ingen steder fundet.')).toBeTruthy();
  await userEvent.clear(screen.getByRole('combobox', { name: 'Forælder' }));
  await userEvent.type(screen.getByRole('combobox', { name: 'Forælder' }), 'Testreg');
  expect(screen.getByRole('option', { name: /Testregion/ })).toBeTruthy();
});

it.each(['place_id=42', null])('tilbyder kun sammenlægning med et id i dubletfejlen (%s)', async (details) => {
  const { onSammenlaegMed } = monter({}, vi.fn().mockResolvedValue({
    ok: false, fejl: { kode: 'PLACE_DUBLET', besked: '', details, hint: null },
  }));
  await userEvent.type(navn(), ' Nord');
  await userEvent.click(gem());
  expect(screen.getByRole('alert').textContent).toContain('Der findes allerede et sted med samme navn, type og forælder.');
  const knap = screen.queryByRole('button', { name: 'Læg sammen med det i stedet' });
  if (details) {
    await userEvent.click(knap!);
    expect(onSammenlaegMed).toHaveBeenCalledWith('42');
  } else {
    expect(knap).toBeNull();
  }
});

it('viser dry-run-kaldet i den åbne dialog på StedPlacering', async () => {
  render(<StedPlacering dryRun role="redaktion" fortryd={vi.fn()} />);
  await userEvent.click(await screen.findByText('Testrup Kirke'));
  await userEvent.click(screen.getByRole('button', { name: 'Ret navn…' }));
  const dialog = within(screen.getByRole('dialog'));
  await userEvent.type(dialog.getByLabelText('Navn'), ' Nord');
  await userEvent.click(dialog.getByRole('button', { name: 'Gem' }));
  expect(await dialog.findByText('Øvetilstand · dette ville blive sendt')).toBeTruthy();
  // RPC-navn og JSON står kun foldet sammen under »Teknisk«; selve sætningen er almindeligt dansk (#552).
  expect(dialog.getByText(/^Øvetilstand: ville .*Intet er gemt\.$/)).toBeTruthy();
  const teknisk = dialog.getByText(/red_ret_sted/).closest('details') as HTMLDetailsElement;
  expect(teknisk.open).toBe(false);
  await userEvent.keyboard('{Escape}');
  expect(screen.queryByRole('dialog')).toBeNull();
});

it('åbner ikke »Læg sammen« og gemmer ikke, mens siden er spærret, og beholder det skrevne', async () => {
  const { onSammenlaegMed, spaer } = monter({}, vi.fn().mockResolvedValue({
    ok: false, fejl: { kode: 'PLACE_DUBLET', besked: '', details: 'place_id=42', hint: null },
  }));
  await userEvent.type(navn(), ' Nord');
  await userEvent.click(gem());
  const knap = screen.getByRole<HTMLButtonElement>('button', { name: 'Læg sammen med det i stedet' });
  spaer(true);
  await userEvent.click(knap);
  expect(onSammenlaegMed).not.toHaveBeenCalled();
  expect(gem().disabled).toBe(true);
  expect(navn().value).toBe('Testrup Kirke Nord');
  spaer(false);
  await userEvent.click(knap);
  expect(onSammenlaegMed).toHaveBeenCalledWith('42');
});

it('overfører dublettens id som forvalgt mål på StedPlacering', async () => {
  vi.mocked(submitChange).mockRejectedValueOnce({
    message: 'PLACE_DUBLET: Et andet sted har samme navn.',
    details: 'place_id=42',
  });
  const renderDialog = vi.fn(() => null);
  render(<StedPlacering dryRun={false} role="redaktion" fortryd={vi.fn()} renderDialog={renderDialog} />);
  await userEvent.click(await screen.findByText('Testrup Kirke'));
  await userEvent.click(screen.getByRole('button', { name: 'Ret navn…' }));
  const dialog = within(screen.getByRole('dialog'));
  await userEvent.type(dialog.getByLabelText('Navn'), ' Nord');
  await userEvent.click(dialog.getByRole('button', { name: 'Gem' }));
  await userEvent.click(await dialog.findByRole('button', { name: 'Læg sammen med det i stedet' }));
  expect(screen.queryByRole('dialog', { name: 'Ret navn' })).toBeNull();
  expect(renderDialog).toHaveBeenLastCalledWith(expect.objectContaining({
    aabenDialog: { art: 'sammenlaeg', maalId: '42' },
  }));
});
