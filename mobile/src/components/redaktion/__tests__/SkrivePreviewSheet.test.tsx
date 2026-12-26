// Forhåndsvisningens udfald (#552): et svar fra databasen og intet svar er to forskellige situationer.
import { act, fireEvent, render, screen } from '@testing-library/react-native';

const mockSubmit = jest.fn();
jest.mock('../../../data/redaktionWrite', () => ({
  ...jest.requireActual('../../../data/redaktionWrite'),
  submitChange: (...a: unknown[]) => mockSubmit(...a),
}));
jest.mock('../../../store/useStore', () => ({ useStore: (sel: (s: { dryRun: boolean }) => unknown) => sel({ dryRun: false }) }));

import { GemtUdenSvarFejl } from '../../../data/handling';
import { SkrivePreviewSheet } from '../SkrivePreviewSheet';

const aendring = { art: 'haendelseStatus', subjektType: 'person', subjektId: '900001', haendelseId: 900002, status: 'skjult' } as const;
const NETFEJL = new Error('fetch failed: The network connection was lost.');
const tryk = (tekst: string) => act(async () => { fireEvent.press(screen.getByText(tekst)); });

async function aabn() {
  const kald = { onClose: jest.fn(), onApplied: jest.fn(), onUafklaret: jest.fn() };
  await render(<SkrivePreviewSheet change={aendring} {...kald} />);
  await tryk('Skriv til basen');
  return kald;
}

beforeEach(() => { mockSubmit.mockReset(); });

test('intet svar: hovedknappen lukker og henter igen; »Prøv igen« er den sekundære', async () => {
  mockSubmit.mockRejectedValue(NETFEJL);
  const k = await aabn();
  expect(screen.getByText(/Luk, vent et øjeblik/)).toBeTruthy();
  expect(screen.getByText('Prøv igen')).toBeTruthy();
  expect(screen.queryByText('Skriv til basen')).toBeNull();
  expect(screen.queryByText('Annullér')).toBeNull();
  expect(k.onUafklaret).not.toHaveBeenCalled();
  await tryk('Luk og se efter');
  expect(k.onUafklaret).toHaveBeenCalledTimes(1);
  expect(k.onClose).toHaveBeenCalledTimes(1);
  expect(mockSubmit).toHaveBeenCalledTimes(1);
});

test('intet svar: baggrunden henter også igen', async () => {
  mockSubmit.mockRejectedValue(NETFEJL);
  const k = await aabn();
  await act(async () => { fireEvent.press(screen.getByTestId('preview-baggrund')); });
  expect(k.onUafklaret).toHaveBeenCalledTimes(1);
  expect(k.onClose).toHaveBeenCalledTimes(1);
});

test('»Prøv igen«, der lykkes, melder gemt og intet uafklaret', async () => {
  mockSubmit.mockRejectedValueOnce(NETFEJL).mockResolvedValue({ dryRun: false, result: 1 });
  const k = await aabn();
  await tryk('Prøv igen');
  expect(k.onApplied).toHaveBeenCalledWith(1);
  expect(k.onUafklaret).not.toHaveBeenCalled();
});

test('»Prøv igen«, der afvises: det første kald er stadig uafklaret', async () => {
  mockSubmit.mockRejectedValueOnce(NETFEJL).mockRejectedValue(new Error('kun redaktion'));
  const k = await aabn();
  await tryk('Prøv igen');
  await tryk('Luk og se efter');
  expect(k.onUafklaret).toHaveBeenCalledTimes(1);
});

test('en afvisning fra databasen er et svar: knapperne er uændrede, og intet hentes igen', async () => {
  mockSubmit.mockRejectedValue(new Error('kun redaktion'));
  const k = await aabn();
  expect(screen.getByText('Skriv til basen')).toBeTruthy();
  await tryk('Annullér');
  expect(k.onClose).toHaveBeenCalledTimes(1);
  expect(k.onUafklaret).not.toHaveBeenCalled();
});

test('gemt, men uden svar (kalderen får det at vide): der kan kun lukkes og ses efter, ikke prøves igen', async () => {
  mockSubmit.mockRejectedValue(new GemtUdenSvarFejl('Det er gemt, men svaret gik tabt.'));
  const k = await aabn();
  expect(screen.getByText('Det er gemt, men svaret gik tabt.')).toBeTruthy();
  expect(screen.queryByText('Prøv igen')).toBeNull();
  expect(screen.queryByText('Skriv til basen')).toBeNull();
  await tryk('Luk og se efter');
  expect(k.onUafklaret.mock.calls).toEqual([[true]]);
  expect(k.onClose).toHaveBeenCalledTimes(1);
});
