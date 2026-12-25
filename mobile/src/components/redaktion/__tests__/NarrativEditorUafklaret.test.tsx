// Etape 2e (#552): udebliver svaret på et gem af biografien, står kladden tilbage, og skærmen siger, at den måske
// ikke er gemt. Et nyt gem henter først den nye tilstand fra databasen uden at røre kladden.
import { act, fireEvent, render, screen } from '@testing-library/react-native';

type ArkProps = { change: { art: string; vaerdi?: string; expectedStateSha256?: string } | null;
  onClose: () => void; onApplied: (r?: unknown) => unknown; onUafklaret?: () => void };
let mockArk: ArkProps;
const mockHent = jest.fn();

jest.mock('../../../data/redaktionRead', () => ({
  fetchNarrativeEditorState: (...args: unknown[]) => mockHent(...args),
  fetchSources: jest.fn(() => Promise.resolve([])),
}));
jest.mock('../../NarrativRenderer', () => ({ NarrativRenderer: () => null }));
jest.mock('../MediaMentionPicker', () => ({ MediaMentionPicker: () => null }));
jest.mock('../MentionPicker', () => ({ MentionPicker: () => null }));
jest.mock('../SkrivePreviewSheet', () => ({ SkrivePreviewSheet: (p: ArkProps) => { mockArk = p; return null; } }));

import { NarrativEditor } from '../NarrativEditor';

const props = { subjektType: 'person', subjektId: '-7', media: [], mediaThumbUris: {} };
const BESKED = 'Vi ved ikke, om teksten er gemt. Det, du ser her, er din kladde. Gem igen.';
const record = (tekst: string, stateSha256: string) =>
  ({ kind: 'editable', tekst, privat: false, side: '', sourceId: 2, recordKey: 'R-900001', stateSha256 });

async function udenSvar() {
  mockHent.mockReset().mockResolvedValue(record('Gammel tekst', 'hash-1'));
  const view = render(<NarrativEditor {...props} />);
  fireEvent.changeText(await screen.findByDisplayValue('Gammel tekst'), 'Min nye tekst');
  fireEvent.press(screen.getByText('Gem narrativ'));
  act(() => { mockArk.onUafklaret!(); mockArk.onClose(); });
  return view;
}
const gemIgen = () => act(async () => { fireEvent.press(screen.getByText('Gem narrativ')); });

test('uden svar består kladden, og beskeden står ved editoren og forhåndsvisningen', async () => {
  await udenSvar();
  expect(screen.getByDisplayValue('Min nye tekst')).toBeTruthy();
  expect(screen.getAllByText(BESKED)).toHaveLength(2);
});

test('står kladden allerede i databasen, gemmes den ikke igen', async () => {
  await udenSvar();
  mockHent.mockResolvedValue(record('Min nye tekst', 'hash-2'));
  await gemIgen();
  expect(mockArk.change).toBeNull();
  expect(screen.queryByText(BESKED)).toBeNull();
  expect(screen.getByText('Teksten var allerede gemt.')).toBeTruthy();
});

test('nåede gemmet ikke frem, gemmes kladden med den friske tilstand', async () => {
  await udenSvar();
  mockHent.mockResolvedValue(record('Gammel tekst', 'hash-2'));
  await gemIgen();
  expect(mockArk.change).toMatchObject({ vaerdi: 'Min nye tekst', expectedStateSha256: 'hash-2' });
  expect(screen.getByDisplayValue('Min nye tekst')).toBeTruthy();
});

test('har en anden ændret teksten imens, gemmes der ikke oven i den', async () => {
  await udenSvar();
  mockHent.mockResolvedValue(record('En andens tekst', 'hash-3'));
  await gemIgen();
  expect(mockArk.change).toBeNull();
  expect(screen.getByDisplayValue('Min nye tekst')).toBeTruthy();
  expect(screen.getByText(/Teksten er ændret, siden du hentede den/)).toBeTruthy();
});

test('et vellykket gem fjerner beskeden', async () => {
  await udenSvar();
  mockHent.mockResolvedValue(record('Gammel tekst', 'hash-2'));
  await gemIgen();
  mockHent.mockResolvedValue(record('Min nye tekst', 'hash-4'));
  await act(async () => { mockArk.onApplied(); });
  expect(screen.queryByText(BESKED)).toBeNull();
});

test('beskeden følger ikke med til den næste person', async () => {
  const view = await udenSvar();
  mockHent.mockResolvedValue(record('Anden persons tekst', 'hash-9'));
  await act(async () => { view.rerender(<NarrativEditor {...props} subjektId="-8" />); });
  expect(screen.queryByText(BESKED)).toBeNull();
});

test('det, der skrives, mens der tjekkes, kommer med i gemmet', async () => {
  await udenSvar();
  let svar!: (v: unknown) => void;
  mockHent.mockReturnValue(new Promise((r) => { svar = r; }));
  fireEvent.press(screen.getByText('Gem narrativ'));
  fireEvent.changeText(screen.getByDisplayValue('Min nye tekst'), 'Min nye tekst og lidt til');
  await act(async () => { svar(record('Gammel tekst', 'hash-2')); });
  expect(mockArk.change).toMatchObject({ vaerdi: 'Min nye tekst og lidt til', expectedStateSha256: 'hash-2' });
});

test('nåede eget gem frem, og der er skrevet videre, gemmes oven i det', async () => {
  await udenSvar();
  fireEvent.changeText(screen.getByDisplayValue('Min nye tekst'), 'Min nye tekst og lidt til');
  mockHent.mockResolvedValue(record('Min nye tekst', 'hash-2'));
  await gemIgen();
  expect(mockArk.change).toMatchObject({ vaerdi: 'Min nye tekst og lidt til', expectedStateSha256: 'hash-2' });
});

test('oprettes en ny udgave, og kladden tømmes, forsvinder beskeden', async () => {
  mockHent.mockReset().mockResolvedValue({ kind: 'legacy', tekst: '', privat: false, side: '', narrativer: [] });
  render(<NarrativEditor {...props} subjektType="lineage" />);
  fireEvent.changeText(await screen.findByPlaceholderText('Skriv biografi her…'), 'Min nye tekst');
  fireEvent.press(screen.getByText('Gem narrativ'));
  act(() => { mockArk.onUafklaret!(); mockArk.onClose(); });
  fireEvent.press(screen.getByText('+ Ny udgave'));
  fireEvent.changeText(screen.getByPlaceholderText('Titel'), 'Eksempeludgave');
  fireEvent.press(screen.getByText('Opret'));
  await act(async () => { mockArk.onApplied(900002); });
  expect(screen.queryByText(BESKED)).toBeNull();
});
