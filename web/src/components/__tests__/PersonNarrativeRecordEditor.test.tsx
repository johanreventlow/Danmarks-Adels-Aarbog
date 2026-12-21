// @vitest-environment jsdom
import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { beforeEach, expect, test, vi } from 'vitest';
import { PersonNarrativeRecordEditor as PersonNarrativeRecordEditorRaa } from '../PersonNarrativeRecordEditor';
import { fetchOverviewMarks, fetchPersonNarrativeRecords } from '../../data/redaktionRead';
import { medBekraeft } from './spoergHarness';
import { ugemteFormularer } from '../../data/ugemt';
import { UgemtDialog } from '../UgemtDialog';

// Editoren spørger gennem `spoerg`; i appen ejes dialogen af Arbejdsbord, her af en lille ramme med samme dialog.
const PersonNarrativeRecordEditor = medBekraeft(PersonNarrativeRecordEditorRaa);
// Kassér kladde spørger først (#552): bekræft i dialogen.
const bekraeftKassering = async () => fireEvent.click(within(await screen.findByRole('dialog')).getByRole('button', { name: 'Kassér kladden' }));

vi.mock('../../data/redaktionRead', () => ({ fetchPersonNarrativeRecords: vi.fn(), fetchOverviewMarks: vi.fn() }));

const record = (overrides: Record<string, unknown> = {}) => ({
  sourceId: 2018,
  sourceYear: 2018,
  sourceLabel: 'DAA 2018-20',
  recordKey: 'R-20',
  sourceRecordRef: 'record-20',
  status: 'none',
  stateSha256: 'a'.repeat(64),
  text: '',
  recordLabel: 'Kildepost 20',
  citationLabel: 'DAA 2018-20, s. 20',
  allowedActions: ['create_draft'],
  blockingReason: null,
  ...overrides,
});

const legacy = (overrides: Record<string, unknown> = {}) => ({
  legacyPublicationRef: 'legacy-1',
  sourceId: 19,
  narrativeId: 501,
  status: 'legacy_active',
  stateSha256: 'b'.repeat(64),
  text: 'Bevaret overgangstekst',
  allowedActions: ['withdraw_legacy'],
  blockingReason: null,
  ...overrides,
});

beforeEach(() => {
  vi.clearAllMocks();
  // clearAllMocks beholder ubrugte »once«-svar, så en fejlet test ellers får de næste til at fejle.
  (fetchPersonNarrativeRecords as ReturnType<typeof vi.fn>).mockReset();
  (fetchOverviewMarks as ReturnType<typeof vi.fn>).mockResolvedValue({ bySource: new Map(), byNarrative: new Map() });
});

test('sorterer sources nyeste først og recordkort efter side før record key', async () => {
  (fetchPersonNarrativeRecords as ReturnType<typeof vi.fn>).mockResolvedValue({
    records: [
      record({ recordKey: 'R-20', recordLabel: 'Kildepost 20', citationLabel: 'DAA 2018-20, s. 20' }),
      record({ recordKey: 'R-05', recordLabel: 'Kildepost 05', citationLabel: 'DAA 2018-20, s. 5' }),
      record({ sourceId: 1939, sourceYear: 1939, sourceLabel: 'DAA 1939', recordKey: 'A-01', recordLabel: 'Kildepost 01', citationLabel: 'DAA 1939, s. 1' }),
    ],
    legacyPublications: [],
  });

  render(<PersonNarrativeRecordEditor personId={5} onChange={vi.fn()} />);

  await screen.findByRole('article', { name: /DAA 2018-20.*Kildepost 05/ });
  expect(screen.getAllByRole('article').map((card) => card.getAttribute('aria-label'))).toEqual([
    'DAA 2018-20 — Kildepost 05',
    'DAA 2018-20 — Kildepost 20',
    'DAA 1939 — Kildepost 01',
  ]);
});

test('viser kun autoriserede recordhandlinger og aldrig almindeligt gem for publiceret tekst', async () => {
  (fetchPersonNarrativeRecords as ReturnType<typeof vi.fn>).mockResolvedValue({
    records: [
      record({ recordKey: 'draft', recordLabel: 'Kladde', status: 'draft', text: 'Kladde', allowedActions: ['save_draft', 'discard_draft', 'publish'] }),
      record({ recordKey: 'published', recordLabel: 'Publiceret', status: 'published', text: 'Gammel tekst', allowedActions: ['publish_revision', 'withdraw'] }),
      record({ recordKey: 'stale', recordLabel: 'Stale', status: 'stale_published', allowedActions: ['revalidate'] }),
      record({ recordKey: 'withdrawn', recordLabel: 'Tilbagetrukket', status: 'withdrawn', allowedActions: ['create_draft'] }),
      record({ recordKey: 'blocked', recordLabel: 'Blokeret', status: 'blocked', allowedActions: [], blockingReason: 'NARRATIVE_RECORD_IDENTITY_REQUIRED' }),
    ],
    legacyPublications: [legacy(), legacy({ legacyPublicationRef: 'legacy-2', status: 'legacy_withdrawn', allowedActions: [] })],
  });
  const onChange = vi.fn().mockResolvedValue(true);
  render(<PersonNarrativeRecordEditor personId={5} onChange={onChange} />);

  expect(await screen.findByRole('button', { name: 'Gem kladde' })).toBeTruthy();
  expect(screen.getByRole('button', { name: 'Gem kladde' })).toBeTruthy();
  expect(screen.getByRole('button', { name: 'Kassér kladde' })).toBeTruthy();
  expect(screen.getByRole('button', { name: 'Publicér' })).toBeTruthy();
  expect(screen.getByRole('button', { name: 'Publicér ændring' })).toBeTruthy();
  expect(screen.getByRole('button', { name: 'Træk publicering tilbage' })).toBeTruthy();
  expect(screen.getByRole('button', { name: 'Genvalidér publicering' })).toBeTruthy();
  expect(screen.getByText('NARRATIVE_RECORD_IDENTITY_REQUIRED')).toBeTruthy();
  expect(screen.queryByRole('button', { name: 'Gem publiceret tekst' })).toBeNull();
  expect(screen.getByLabelText('Tekst for Tilbagetrukket')).toBeTruthy();

  fireEvent.change(screen.getByLabelText('Tekst for Publiceret'), { target: { value: 'Ny publiceret tekst' } });
  expect(screen.getByText('Før publicering')).toBeTruthy();
  expect(screen.getByText('Gammel tekst')).toBeTruthy();
  expect(screen.getByText('Efter publicering')).toBeTruthy();
  expect(screen.getByLabelText('Publiceringskonsekvens').textContent).toContain('Ny publiceret tekst');
  fireEvent.click(screen.getByRole('button', { name: 'Publicér ændring' }));
  await waitFor(() => expect(onChange).toHaveBeenCalledWith(expect.objectContaining({
    art: 'narrativRecord',
    payload: expect.objectContaining({ action: 'publish_revision', recordKey: 'published', tekst: 'Ny publiceret tekst' }),
  }), 'Publicér ændring'));
});

test('tekstfeltet følger serverens autoriserede teksthandlinger', async () => {
  (fetchPersonNarrativeRecords as ReturnType<typeof vi.fn>).mockResolvedValue({
    records: [
      record({ recordKey: 'withdraw-only', recordLabel: 'Kun nedtagning', status: 'published', text: 'Offentlig tekst', allowedActions: ['withdraw'] }),
      record({ recordKey: 'withdrawn', recordLabel: 'Tilbagetrukket', status: 'withdrawn', text: 'Gammel kladde', allowedActions: ['create_draft'] }),
    ],
    legacyPublications: [],
  });
  render(<PersonNarrativeRecordEditor personId={5} onChange={vi.fn()} />);

  await screen.findByText('Kun nedtagning');
  expect(screen.queryByLabelText('Tekst for Kun nedtagning')).toBeNull();
  expect(screen.getByText('Offentlig tekst')).toBeTruthy();
  expect((screen.getByLabelText('Tekst for Tilbagetrukket') as HTMLTextAreaElement).value).toBe('Gammel kladde');
});

test('en vellykket kassering fjerner lokal tekst før den friske servertilstand vises', async () => {
  const fetch = fetchPersonNarrativeRecords as ReturnType<typeof vi.fn>;
  fetch
    .mockResolvedValueOnce({ records: [record({ status: 'draft', text: 'Serverkladde', allowedActions: ['save_draft', 'discard_draft'] })], legacyPublications: [] })
    .mockResolvedValueOnce({ records: [record({ status: 'none', text: '', allowedActions: ['create_draft'] })], legacyPublications: [] });
  const onChange = vi.fn().mockResolvedValue(true);
  render(<PersonNarrativeRecordEditor personId={5} onChange={onChange} />);

  const text = await screen.findByLabelText('Tekst for Kildepost 20');
  fireEvent.change(text, { target: { value: 'Lokal kladde der skal væk' } });
  fireEvent.click(screen.getByRole('button', { name: 'Kassér kladde' }));
  await bekraeftKassering();

  await waitFor(() => expect(fetch).toHaveBeenCalledTimes(2));
  expect((screen.getByLabelText('Tekst for Kildepost 20') as HTMLTextAreaElement).value).toBe('');
});

test('en dry-run beholder lokal tekst og genindlæser ikke uændret servertilstand', async () => {
  const fetch = fetchPersonNarrativeRecords as ReturnType<typeof vi.fn>;
  fetch.mockResolvedValue({ records: [record({ status: 'draft', text: 'Serverkladde', allowedActions: ['save_draft'] })], legacyPublications: [] });
  const onChange = vi.fn().mockResolvedValue(false);
  render(<PersonNarrativeRecordEditor personId={5} onChange={onChange} />);

  const text = await screen.findByLabelText('Tekst for Kildepost 20');
  fireEvent.change(text, { target: { value: 'Lokal dry-run tekst' } });
  fireEvent.click(screen.getByRole('button', { name: 'Gem kladde' }));

  await waitFor(() => expect(onChange).toHaveBeenCalledTimes(1));
  expect((screen.getByLabelText('Tekst for Kildepost 20') as HTMLTextAreaElement).value).toBe('Lokal dry-run tekst');
  expect(fetch).toHaveBeenCalledTimes(1);
});

test('et sent svar fra den tidligere person kan ikke overskrive den nye person', async () => {
  let resolveFirst!: (value: { records: ReturnType<typeof record>[]; legacyPublications: [] }) => void;
  let resolveSecond!: (value: { records: ReturnType<typeof record>[]; legacyPublications: [] }) => void;
  (fetchPersonNarrativeRecords as ReturnType<typeof vi.fn>)
    .mockImplementationOnce(() => new Promise((resolve) => { resolveFirst = resolve; }))
    .mockImplementationOnce(() => new Promise((resolve) => { resolveSecond = resolve; }));
  const view = render(<PersonNarrativeRecordEditor personId={5} onChange={vi.fn()} />);
  view.rerender(<PersonNarrativeRecordEditor personId={6} onChange={vi.fn()} />);
  await waitFor(() => expect(fetchPersonNarrativeRecords).toHaveBeenCalledTimes(2));

  resolveSecond({ records: [record({ recordLabel: 'Person seks' })], legacyPublications: [] });
  expect(await screen.findByText('Person seks')).toBeTruthy();
  resolveFirst({ records: [record({ recordLabel: 'Person fem' })], legacyPublications: [] });

  await waitFor(() => expect(screen.queryByText('Person fem')).toBeNull());
});

test('legacy-nedtagning kræver begrundelse og en bekræftelse af netop den valgte biografi', async () => {
  (fetchPersonNarrativeRecords as ReturnType<typeof vi.fn>).mockResolvedValue({ records: [], legacyPublications: [legacy()] });
  const onChange = vi.fn().mockResolvedValue(true);
  render(<PersonNarrativeRecordEditor personId={5} onChange={onChange} />);

  fireEvent.click(await screen.findByRole('button', { name: 'Tag biografi ned' }));
  expect(screen.getByText(/kun den valgte overgangsbiografi/)).toBeTruthy();
  expect(screen.getByText(/Valgt biografi: Bevaret overgangstekst/)).toBeTruthy();
  const confirm = screen.getByRole('checkbox', { name: /Jeg bekræfter/ });
  const submit = screen.getByRole('button', { name: 'Bekræft nedtagning' });
  expect(submit.hasAttribute('disabled')).toBe(true);
  fireEvent.change(screen.getByLabelText('Begrundelse for nedtagning'), { target: { value: 'Samtykke trukket' } });
  fireEvent.click(confirm);
  fireEvent.click(submit);

  await waitFor(() => expect(onChange).toHaveBeenCalledWith(expect.objectContaining({
    art: 'narrativRecord',
    payload: expect.objectContaining({
      action: 'withdraw_legacy', legacyPublicationRef: 'legacy-1', expectedStateSha256: 'b'.repeat(64), begrundelse: 'Samtykke trukket',
    }),
  }), 'Tag biografi ned'));
});

test('stale state beholder lokal tekst og henter ny servertilstand uden automatisk replay', async () => {
  const fetch = fetchPersonNarrativeRecords as ReturnType<typeof vi.fn>;
  const freshRecord = record({ status: 'draft', text: 'Ny servertekst', allowedActions: ['save_draft'], stateSha256: 'c'.repeat(64) });
  fetch
    .mockResolvedValueOnce({ records: [record({ status: 'draft', text: 'Servertekst', allowedActions: ['save_draft'] })], legacyPublications: [] })
    .mockResolvedValue({ records: [freshRecord], legacyPublications: [] });
  const onChange = vi.fn()
    .mockRejectedValueOnce(new Error('NARRATIVE_RECORD_STATE_STALE'))
    .mockResolvedValueOnce(false);
  render(<PersonNarrativeRecordEditor personId={5} onChange={onChange} />);

  fireEvent.change(await screen.findByLabelText('Tekst for Kildepost 20'), { target: { value: 'Min lokale tekst' } });
  fireEvent.click(screen.getByRole('button', { name: 'Gem kladde' }));

  expect(await screen.findByText('Din lokale tekst')).toBeTruthy();
  expect(screen.getByRole('alert').textContent).toContain('Min lokale tekst');
  expect(screen.getByText('Ny servertekst')).toBeTruthy();
  expect(screen.getByRole('button', { name: 'Kopiér lokal tekst' })).toBeTruthy();
  expect(screen.getByRole('button', { name: 'Brug teksten fra serveren' })).toBeTruthy();
  expect(onChange).toHaveBeenCalledTimes(1);
  expect(fetch).toHaveBeenCalledTimes(2);

  fireEvent.click(screen.getByRole('button', { name: 'Brug teksten fra serveren' }));
  await waitFor(() => expect((screen.getByLabelText('Tekst for Kildepost 20') as HTMLTextAreaElement).value).toBe('Ny servertekst'));
  fireEvent.click(screen.getByRole('button', { name: 'Gem kladde' }));

  await waitFor(() => expect(onChange).toHaveBeenCalledTimes(2));
  expect(onChange).toHaveBeenNthCalledWith(2, expect.objectContaining({
    art: 'narrativRecord',
    payload: expect.objectContaining({
      action: 'save_draft', tekst: 'Ny servertekst', expectedStateSha256: 'c'.repeat(64),
    }),
  }), 'Gem kladde');
});

test('viser oversigtsmærke kun på kildens markerede narrativ', async () => {
  (fetchPersonNarrativeRecords as ReturnType<typeof vi.fn>).mockResolvedValue({
    records: [
      record({ recordKey: 'M', recordLabel: 'Markeret', text: 'Omtale' }),
      record({ sourceId: 1939, sourceYear: 1939, sourceLabel: 'DAA 1939', recordKey: 'A', recordLabel: 'Anden', citationLabel: 'DAA 1939, s. 1' }),
    ],
    legacyPublications: [],
  });
  (fetchOverviewMarks as ReturnType<typeof vi.fn>).mockResolvedValue({ bySource: new Map([[2018, 77]]), byNarrative: new Map([[900, 77]]) });
  render(<PersonNarrativeRecordEditor personId={5} onChange={vi.fn()} />);
  expect(await screen.findByText('Oversigtsomtale — vises ikke som biografi (detaljepost: person 77)')).toBeTruthy();
  expect(screen.getAllByText(/Oversigtsomtale —/)).toHaveLength(1);
  expect(fetchOverviewMarks).toHaveBeenCalledWith(5);
});

test('RPC-fejl på oversigtsmærket giver intet mærke og editoren vises', async () => {
  const warn = vi.spyOn(console, 'warn').mockImplementation(() => {});
  (fetchPersonNarrativeRecords as ReturnType<typeof vi.fn>).mockResolvedValue({ records: [record({ recordLabel: 'Kildepost 20' })], legacyPublications: [] });
  (fetchOverviewMarks as ReturnType<typeof vi.fn>).mockRejectedValue(new Error('REDAKTION_REQUIRED'));
  render(<PersonNarrativeRecordEditor personId={5} onChange={vi.fn()} />);
  expect(await screen.findByRole('article', { name: /Kildepost 20/ })).toBeTruthy();
  await waitFor(() => expect(warn).toHaveBeenCalled());
  expect(screen.queryByText(/Oversigtsomtale —/)).toBeNull();
  expect(screen.queryByRole('alert')).toBeNull();
  warn.mockRestore();
});

test('overgangsbiografi får oversigtsmærket på sin egen narrativ, ikke på udgaven', async () => {
  (fetchOverviewMarks as ReturnType<typeof vi.fn>).mockResolvedValue({ bySource: new Map([[19, 7]]), byNarrative: new Map([[501, 7]]) });
  (fetchPersonNarrativeRecords as ReturnType<typeof vi.fn>).mockResolvedValue({
    records: [],
    legacyPublications: [
      legacy(),
      legacy({ legacyPublicationRef: 'legacy-2', sourceId: 20, narrativeId: 502 }),
      legacy({ legacyPublicationRef: 'legacy-3', sourceId: null, narrativeId: 503 }),
      // Samme kilde som den markerede, men en anden narrativ: intet mærke.
      legacy({ legacyPublicationRef: 'legacy-4', sourceId: 19, narrativeId: 504 }),
    ],
  });

  render(<PersonNarrativeRecordEditor personId={5} onChange={vi.fn()} />);

  const cards = await screen.findAllByRole('article', { name: 'Overgangsbiografi' });
  expect(cards).toHaveLength(4);
  expect(within(cards[0]).getByRole('note').textContent).toBe('Oversigtsomtale — vises ikke som biografi (detaljepost: person 7)');
  expect(within(cards[1]).queryByRole('note')).toBeNull();
  expect(within(cards[2]).queryByRole('note')).toBeNull();
  expect(within(cards[3]).queryByRole('note')).toBeNull();
  expect(fetchOverviewMarks).toHaveBeenCalledTimes(1);
});

test('tom postetiket: h3 og aria-label falder tilbage til citationLabel, ingen tom h3', async () => {
  (fetchPersonNarrativeRecords as ReturnType<typeof vi.fn>).mockResolvedValue({
    records: [record({ sourceLabel: 'DAA 1939', recordLabel: '', citationLabel: 'DAA 1939, s. 52' })], legacyPublications: [],
  });
  render(<PersonNarrativeRecordEditor personId={5} onChange={vi.fn()} />);
  const kort = await screen.findByRole('article', { name: 'DAA 1939 — DAA 1939, s. 52' });
  const h3 = kort.querySelector('h3');
  expect(h3?.textContent).toBe('DAA 1939, s. 52');
  expect(screen.queryAllByRole('heading', { level: 3 }).every((h) => (h.textContent ?? '') !== '')).toBe(true);
});

// #552 I2: en fejl ved en skrivning må ikke erstatte editoren, så den indtastede tekst går tabt.
test('en fejl ved gem viser fejlen ved siden af den bevarede tekst', async () => {
  (fetchPersonNarrativeRecords as ReturnType<typeof vi.fn>).mockResolvedValue({
    records: [record({ recordKey: 'draft', recordLabel: 'Kladde', status: 'draft', text: 'Gammel', allowedActions: ['save_draft'] })],
    legacyPublications: [],
  });
  const onChange = vi.fn().mockRejectedValue(new Error('KILDE_UKENDT'));
  render(<PersonNarrativeRecordEditor personId={5} onChange={onChange} />);
  const felt = await screen.findByRole('textbox');
  fireEvent.change(felt, { target: { value: 'Min nye tekst, der ikke må gå tabt' } });
  fireEvent.click(screen.getByRole('button', { name: 'Gem kladde' }));
  expect((await screen.findByRole('alert')).textContent).toContain('KILDE_UKENDT');
  expect((screen.getByRole('textbox') as HTMLTextAreaElement).value).toBe('Min nye tekst, der ikke må gå tabt');
  expect(screen.getByRole('button', { name: 'Gem kladde' })).toBeTruthy();
});

test('en indlæsningsfejl uden data står alene', async () => {
  (fetchPersonNarrativeRecords as ReturnType<typeof vi.fn>).mockRejectedValue(new Error('permission denied'));
  render(<PersonNarrativeRecordEditor personId={5} onChange={vi.fn()} />);
  expect((await screen.findByRole('alert')).textContent).toContain('permission denied');
  expect(screen.queryByRole('textbox')).toBeNull();
});

// #552 N1: lykkes gem, men fejler genindlæsningen, må den gamle tekst, status og de gamle knapper ikke stå som aktuelle.
test.each([
  ['Gem kladde', 'save_draft', { status: 'draft', allowedActions: ['save_draft', 'discard_draft', 'publish'] }],
  ['Kassér kladde', 'discard_draft', { status: 'draft', allowedActions: ['save_draft', 'discard_draft', 'publish'] }],
  ['Publicér', 'publish', { status: 'draft', allowedActions: ['save_draft', 'discard_draft', 'publish'] }],
  ['Træk publicering tilbage', 'withdraw', { status: 'published', text: 'Publiceret', allowedActions: ['withdraw'] }],
] as const)('%s lykkes, men genindlæsningen fejler: gammel visning skjules, og »Hent igen« virker', async (knap, action, over) => {
  const laes = fetchPersonNarrativeRecords as ReturnType<typeof vi.fn>;
  const foer = { records: [record({ recordKey: 'k', recordLabel: 'Kladde', text: 'Gammel tekst', ...over })], legacyPublications: [] };
  const efter = { records: [record({ recordKey: 'k', recordLabel: 'Kladde', status: 'draft', text: 'Ny tekst fra serveren', allowedActions: ['save_draft'] })], legacyPublications: [] };
  laes.mockResolvedValueOnce(foer).mockRejectedValueOnce(new Error('permission denied')).mockResolvedValueOnce(efter);
  const onChange = vi.fn().mockResolvedValue(true);
  render(<PersonNarrativeRecordEditor personId={5} onChange={onChange} />);
  fireEvent.click(await screen.findByRole('button', { name: knap }));
  if (action === 'discard_draft') await bekraeftKassering();
  await waitFor(() => expect(onChange).toHaveBeenCalledTimes(1));
  expect(onChange.mock.calls[0][0].payload.action).toBe(action);
  const besked = await screen.findByText(/Gemt, men kunne ikke genindlæses/);
  expect(besked).toBeTruthy();
  // Ingen gammel tekst, status eller knapper for posten.
  expect(screen.queryByRole('textbox')).toBeNull();
  expect(screen.queryByText('Gammel tekst')).toBeNull();
  expect(screen.queryByText('Publiceret')).toBeNull();
  expect(screen.queryByRole('button', { name: knap })).toBeNull();
  fireEvent.click(screen.getByRole('button', { name: 'Hent igen' }));
  expect((await screen.findByRole('textbox') as HTMLTextAreaElement).value).toBe('Ny tekst fra serveren');
  expect(screen.queryByText(/Gemt, men kunne ikke genindlæses/)).toBeNull();
});

test('en skrivefejl er stadig en skrivefejl: teksten bevares, og der står ikke »Gemt, men …«', async () => {
  (fetchPersonNarrativeRecords as ReturnType<typeof vi.fn>).mockResolvedValue({
    records: [record({ recordKey: 'd', recordLabel: 'Kladde', status: 'draft', text: 'Gammel', allowedActions: ['save_draft'] })], legacyPublications: [],
  });
  render(<PersonNarrativeRecordEditor personId={5} onChange={vi.fn().mockRejectedValue(new Error('KILDE_UKENDT'))} />);
  fireEvent.click(await screen.findByRole('button', { name: 'Gem kladde' }));
  await screen.findByRole('alert');
  expect(screen.queryByText(/Gemt, men kunne ikke genindlæses/)).toBeNull();
  expect(screen.getByRole('textbox')).toBeTruthy();
});

test('overgangsbiografi: nedtagning lykkes, genindlæsning fejler → biografien skjules, »Hent igen« virker', async () => {
  const laes = fetchPersonNarrativeRecords as ReturnType<typeof vi.fn>;
  laes.mockResolvedValueOnce({ records: [], legacyPublications: [legacy()] })
    .mockRejectedValueOnce(new Error('permission denied'))
    .mockResolvedValueOnce({ records: [], legacyPublications: [legacy({ status: 'legacy_withdrawn', allowedActions: [] })] });
  render(<PersonNarrativeRecordEditor personId={5} onChange={vi.fn().mockResolvedValue(true)} />);
  fireEvent.click(await screen.findByRole('button', { name: 'Tag biografi ned' }));
  fireEvent.change(screen.getByLabelText('Begrundelse for nedtagning'), { target: { value: 'Opdigtet grund' } });
  fireEvent.click(screen.getByRole('checkbox'));
  fireEvent.click(screen.getByRole('button', { name: 'Bekræft nedtagning' }));
  await screen.findByText(/Gemt, men kunne ikke genindlæses/);
  expect(screen.queryByText('Bevaret overgangstekst')).toBeNull();
  fireEvent.click(screen.getByRole('button', { name: 'Hent igen' }));
  expect(await screen.findByText('Tilbagetrukket overgangsbiografi')).toBeTruthy();
});

// #552 P1: et vellykket gem må aldrig vise fejlbeskeden, heller ikke mens genindlæsningen kører; editoren afmonteres ikke.
test('vellykket gem: ingen fejlbesked under genindlæsningen, og tekstfeltet bevarer sin plads', async () => {
  const laes = fetchPersonNarrativeRecords as ReturnType<typeof vi.fn>;
  const foer = { records: [record({ recordKey: 'k', recordLabel: 'Kladde', status: 'draft', text: 'Gammel', allowedActions: ['save_draft'] })], legacyPublications: [] };
  const efter = { records: [record({ recordKey: 'k', recordLabel: 'Kladde', status: 'draft', text: 'Ny fra serveren', allowedActions: ['save_draft'] })], legacyPublications: [] };
  let afslut!: (v: unknown) => void;
  laes.mockResolvedValueOnce(foer).mockReturnValueOnce(new Promise((r) => { afslut = r; }));
  render(<PersonNarrativeRecordEditor personId={5} onChange={vi.fn().mockResolvedValue(true)} />);
  const felt = await screen.findByRole('textbox');
  fireEvent.click(screen.getByRole('button', { name: 'Gem kladde' }));
  await screen.findByText('Gemt. Henter igen …');
  expect(screen.queryByText(/Gemt, men kunne ikke genindlæses/)).toBeNull();
  expect(screen.queryByRole('alert')).toBeNull();
  expect(screen.getByRole('textbox')).toBe(felt); // ikke afmonteret → fokus og plads bevares
  afslut(efter);
  await waitFor(() => expect((screen.getByRole('textbox') as HTMLTextAreaElement).value).toBe('Ny fra serveren'));
  expect(screen.queryByText('Gemt. Henter igen …')).toBeNull();
  expect(screen.queryByRole('alert')).toBeNull();
});

// #552 P2: en vellykket genindlæsning henter alle poster, så markeringen af en anden post ryddes.
test('A genindlæses ikke, B gemmes med succes: A vises igen', async () => {
  const laes = fetchPersonNarrativeRecords as ReturnType<typeof vi.fn>;
  const post = (key: string, label: string, text: string) => record({ recordKey: key, recordLabel: label, status: 'draft', text, allowedActions: ['save_draft'] });
  laes.mockResolvedValueOnce({ records: [post('a', 'Post A', 'A gammel'), post('b', 'Post B', 'B gammel')], legacyPublications: [] })
    .mockRejectedValueOnce(new Error('permission denied'))
    .mockResolvedValueOnce({ records: [post('a', 'Post A', 'A fra serveren'), post('b', 'Post B', 'B fra serveren')], legacyPublications: [] });
  render(<PersonNarrativeRecordEditor personId={5} onChange={vi.fn().mockResolvedValue(true)} />);
  await screen.findAllByRole('textbox');
  fireEvent.click(within(screen.getByRole('article', { name: /Post A/ })).getByRole('button', { name: 'Gem kladde' }));
  await screen.findByText(/Gemt, men kunne ikke genindlæses/);
  // B gemmes fra den stadig viste post; dens genindlæsning lykkes og henter også A.
  fireEvent.click(within(screen.getByRole('article', { name: /Post B/ })).getByRole('button', { name: 'Gem kladde' }));
  await waitFor(() => expect(screen.queryByText(/Gemt, men kunne ikke genindlæses/)).toBeNull());
  const felter = screen.getAllByRole('textbox') as HTMLTextAreaElement[];
  expect(felter.map((f) => f.value)).toEqual(['A fra serveren', 'B fra serveren']);
});

// #552 Q1: efter et gem viser feltet den gemte tekst, låst, til serverens er hentet; ellers kan der skrives videre på gammel
// tekst, som ved næste gem sendes med frisk stateSha256 og lydløst overskriver det netop gemte.
type Laesning = { records: ReturnType<typeof record>[]; legacyPublications: ReturnType<typeof legacy>[] };
const laesning = (...records: ReturnType<typeof record>[]): Laesning => ({ records, legacyPublications: [] });
const kladdepost = (key: string, text: string, over: Record<string, unknown> = {}) => record({
  recordKey: key, recordLabel: `Post ${key}`, status: 'draft', text, allowedActions: ['save_draft', 'discard_draft', 'publish'], ...over,
});
const udskudt = <T,>() => {
  let loes!: (v: T) => void;
  let afvis!: (e: Error) => void;
  const loefte = new Promise<T>((a, b) => { loes = a; afvis = b; });
  return { loefte, loes, afvis };
};
const laesMock = () => fetchPersonNarrativeRecords as ReturnType<typeof vi.fn>;
const felt = (key: string) => screen.getByLabelText(`Tekst for Post ${key}`) as HTMLTextAreaElement;
const skriv = (key: string, value: string) => fireEvent.change(felt(key), { target: { value } });
const knap = (key: string, navn: string) =>
  within(screen.getByRole('article', { name: new RegExp(`Post ${key}$`) })).getByRole('button', { name: navn }) as HTMLButtonElement;

test('ændret tekst gemmes: feltet viser den gemte tekst, låst og med fokus, til serverens tekst er hentet', async () => {
  const skrivning = udskudt<boolean>();
  const hentning = udskudt<Laesning>();
  laesMock().mockResolvedValueOnce(laesning(kladdepost('A', 'Gammel'))).mockReturnValueOnce(hentning.loefte);
  const onChange = vi.fn().mockReturnValueOnce(skrivning.loefte).mockResolvedValue(false);
  render(<PersonNarrativeRecordEditor personId={5} onChange={onChange} />);
  await screen.findByLabelText('Tekst for Post A');
  const foer = felt('A');
  foer.focus();
  skriv('A', 'Min nye tekst');
  fireEvent.click(knap('A', 'Gem kladde'));

  // Skriver: låst, teksten står.
  expect(felt('A').readOnly).toBe(true);
  skriv('A', 'Skrevet under skrivning');
  expect(felt('A').value).toBe('Min nye tekst');
  skrivning.loes(true);

  // Gemt og henter: den gemte tekst, ikke serverens gamle; stadig låst; status er ukendt og vises ikke.
  await screen.findByText('Gemt. Henter igen …');
  expect(felt('A').value).toBe('Min nye tekst');
  expect(felt('A').readOnly).toBe(true);
  skriv('A', 'Skrevet under hentning');
  expect(felt('A').value).toBe('Min nye tekst');
  expect(knap('A', 'Gem kladde').disabled).toBe(true);
  expect(screen.queryByText('Kladde')).toBeNull();
  expect(screen.queryByRole('alert')).toBeNull();

  hentning.loes(laesning(kladdepost('A', 'Serverens udgave', { stateSha256: 'c'.repeat(64) })));
  await waitFor(() => expect(felt('A').value).toBe('Serverens udgave'));
  expect(felt('A')).toBe(foer);
  expect(document.activeElement).toBe(foer);
  expect(felt('A').readOnly).toBe(false);
  skriv('A', 'Næste rettelse');
  fireEvent.click(knap('A', 'Gem kladde'));
  await waitFor(() => expect(onChange).toHaveBeenCalledTimes(2));
  expect(onChange.mock.calls[1][0].payload).toMatchObject({ tekst: 'Næste rettelse', expectedStateSha256: 'c'.repeat(64) });
});

test('»Hent igen« viser den gemte tekst låst, og den ryddes først, når hentningen lykkes', async () => {
  const anden = udskudt<Laesning>();
  const tredje = udskudt<Laesning>();
  laesMock().mockResolvedValueOnce(laesning(kladdepost('A', 'Gammel'))).mockRejectedValueOnce(new Error('permission denied'))
    .mockReturnValueOnce(anden.loefte).mockReturnValueOnce(tredje.loefte);
  render(<PersonNarrativeRecordEditor personId={5} onChange={vi.fn().mockResolvedValue(true)} />);
  await screen.findByLabelText('Tekst for Post A');
  skriv('A', 'Min nye tekst');
  fireEvent.click(knap('A', 'Gem kladde'));
  await screen.findByText(/Gemt, men kunne ikke genindlæses/);

  fireEvent.click(screen.getByRole('button', { name: 'Hent igen' }));
  expect(screen.getByText('Gemt. Henter igen …')).toBeTruthy();
  expect(felt('A').value).toBe('Min nye tekst');
  expect(felt('A').readOnly).toBe(true);
  anden.afvis(new Error('permission denied'));
  await screen.findByText(/Gemt, men kunne ikke genindlæses/);
  expect(screen.queryByRole('textbox')).toBeNull();

  fireEvent.click(screen.getByRole('button', { name: 'Hent igen' }));
  expect(felt('A').value).toBe('Min nye tekst');
  tredje.loes(laesning(kladdepost('A', 'Serverens udgave')));
  await waitFor(() => expect(felt('A').value).toBe('Serverens udgave'));
  expect(felt('A').readOnly).toBe(false);
});

test('en ugemt kladde i en anden post røres ikke, og dens knapper venter, mens der gemmes og hentes', async () => {
  const hentning = udskudt<Laesning>();
  laesMock().mockResolvedValueOnce(laesning(kladdepost('A', 'A gammel'), kladdepost('B', 'B gammel')))
    .mockRejectedValueOnce(new Error('permission denied')).mockReturnValueOnce(hentning.loefte);
  render(<PersonNarrativeRecordEditor personId={5} onChange={vi.fn().mockResolvedValue(true)} />);
  await screen.findByLabelText('Tekst for Post A');
  skriv('B', 'B ugemt');
  skriv('A', 'A ny');
  fireEvent.click(knap('A', 'Gem kladde'));
  await screen.findByText(/Gemt, men kunne ikke genindlæses/);
  expect(felt('B').value).toBe('B ugemt');
  expect(knap('B', 'Gem kladde').disabled).toBe(false);

  fireEvent.click(screen.getByRole('button', { name: 'Hent igen' }));
  expect(knap('B', 'Gem kladde').disabled).toBe(true);
  expect(felt('B').readOnly).toBe(false);
  skriv('B', 'B ugemt, skrevet videre');
  hentning.loes(laesning(kladdepost('A', 'A fra serveren'), kladdepost('B', 'B gammel')));
  await waitFor(() => expect(felt('A').value).toBe('A fra serveren'));
  expect(felt('B').value).toBe('B ugemt, skrevet videre');
  expect(knap('B', 'Gem kladde').disabled).toBe(false);
});

test('efter kassér vises hverken den lokale eller den kasserede tekst, mens der hentes', async () => {
  const hentning = udskudt<Laesning>();
  laesMock().mockResolvedValueOnce(laesning(kladdepost('A', 'Kasseret serverkladde'))).mockReturnValueOnce(hentning.loefte);
  render(<PersonNarrativeRecordEditor personId={5} onChange={vi.fn().mockResolvedValue(true)} />);
  await screen.findByLabelText('Tekst for Post A');
  skriv('A', 'Kasseret lokal tekst');
  fireEvent.click(knap('A', 'Kassér kladde'));
  await bekraeftKassering();
  await screen.findByText('Gemt. Henter igen …');
  expect(felt('A').value).toBe('');
  expect(felt('A').readOnly).toBe(true);
  hentning.loes(laesning(kladdepost('A', 'Tekst efter kassering', { status: 'none', allowedActions: ['create_draft'] })));
  await waitFor(() => expect(felt('A').value).toBe('Tekst efter kassering'));
});

test('publicér ændring: før/efter-visningen står ikke som ventende, når ændringen er gemt', async () => {
  const hentning = udskudt<Laesning>();
  laesMock().mockResolvedValueOnce(laesning(kladdepost('A', 'Offentlig', { status: 'published', allowedActions: ['publish_revision', 'withdraw'] })))
    .mockReturnValueOnce(hentning.loefte);
  render(<PersonNarrativeRecordEditor personId={5} onChange={vi.fn().mockResolvedValue(true)} />);
  await screen.findByLabelText('Tekst for Post A');
  skriv('A', 'Ny offentlig');
  expect(screen.getByLabelText('Publiceringskonsekvens')).toBeTruthy();
  fireEvent.click(knap('A', 'Publicér ændring'));
  await screen.findByText('Gemt. Henter igen …');
  expect(felt('A').value).toBe('Ny offentlig');
  expect(screen.queryByLabelText('Publiceringskonsekvens')).toBeNull();
});

// #552 Q2: konfliktens hentning henter også alle poster og rydder derfor andre posters fejlmarkering.
test('forældet konflikt i B henter også A igen; B\'s lokale tekst bevares, til »Brug teksten fra serveren« er valgt', async () => {
  const frisk = laesning(kladdepost('A', 'A fra serveren'), kladdepost('B', 'B fra en anden'));
  laesMock().mockResolvedValueOnce(laesning(kladdepost('A', 'A gammel'), kladdepost('B', 'B gammel')))
    .mockRejectedValueOnce(new Error('permission denied'))
    .mockResolvedValueOnce(frisk);
  const onChange = vi.fn().mockResolvedValueOnce(true).mockRejectedValueOnce(new Error('NARRATIVE_RECORD_STATE_STALE'));
  render(<PersonNarrativeRecordEditor personId={5} onChange={onChange} />);
  await screen.findByLabelText('Tekst for Post A');
  fireEvent.click(knap('A', 'Gem kladde'));
  await screen.findByText(/Gemt, men kunne ikke genindlæses/);
  skriv('B', 'B lokal');
  fireEvent.click(knap('B', 'Gem kladde'));

  const konflikt = await screen.findByRole('alert', { name: 'Stale konflikt' });
  expect(konflikt.textContent).toContain('Post B');
  expect(konflikt.textContent).toContain('B lokal');
  expect(konflikt.textContent).toContain('B fra en anden');
  expect(screen.queryByText(/Gemt, men kunne ikke genindlæses/)).toBeNull();
  expect(felt('A').value).toBe('A fra serveren');
  expect(felt('B').value).toBe('B lokal');

  fireEvent.click(screen.getByRole('button', { name: 'Brug teksten fra serveren' }));
  await waitFor(() => expect(felt('B').value).toBe('B fra en anden'));
  expect(screen.queryByRole('alert')).toBeNull();
});

test('overgangsbiografi: den gamle status vises ikke som aktuel, mens der hentes efter nedtagning', async () => {
  const hentning = udskudt<Laesning>();
  laesMock().mockResolvedValueOnce({ records: [], legacyPublications: [legacy()] }).mockReturnValueOnce(hentning.loefte);
  render(<PersonNarrativeRecordEditor personId={5} onChange={vi.fn().mockResolvedValue(true)} />);
  fireEvent.click(await screen.findByRole('button', { name: 'Tag biografi ned' }));
  fireEvent.change(screen.getByLabelText('Begrundelse for nedtagning'), { target: { value: 'Opdigtet grund' } });
  fireEvent.click(screen.getByRole('checkbox'));
  fireEvent.click(screen.getByRole('button', { name: 'Bekræft nedtagning' }));
  await screen.findByText('Gemt. Henter igen …');
  expect(screen.queryByText('Aktiv overgangsbiografi')).toBeNull();
  expect((screen.getByRole('button', { name: 'Tag biografi ned' }) as HTMLButtonElement).disabled).toBe(true);
  hentning.loes({ records: [], legacyPublications: [legacy({ status: 'legacy_withdrawn', allowedActions: [] })] });
  expect(await screen.findByText('Tilbagetrukket overgangsbiografi')).toBeTruthy();
});

test('kan en post ikke længere redigeres efter hentningen, vises serverens tekst, ikke den ugemte rettelse', async () => {
  const publiceret = (handlinger: string[]) => kladdepost('B', 'B offentlig', { status: 'published', allowedActions: handlinger });
  laesMock().mockResolvedValueOnce(laesning(kladdepost('A', 'A gammel'), publiceret(['publish_revision', 'withdraw'])))
    .mockResolvedValueOnce(laesning(kladdepost('A', 'A fra serveren'), publiceret(['withdraw'])));
  render(<PersonNarrativeRecordEditor personId={5} onChange={vi.fn().mockResolvedValue(true)} />);
  await screen.findByLabelText('Tekst for Post A');
  skriv('B', 'B ugemt');
  fireEvent.click(knap('A', 'Gem kladde'));
  await waitFor(() => expect(felt('A').value).toBe('A fra serveren'));
  expect(screen.queryByLabelText('Tekst for Post B')).toBeNull();
  expect(screen.getByText('B offentlig')).toBeTruthy();
  expect(screen.queryByText('B ugemt')).toBeNull();
});

// Opgave 5 (#552): Kassér kladde spørger først, fordi teksten går tabt og ikke kan fortrydes.
test('Kassér kladde spørger først: Annullér sender intet og bevarer teksten, bekræft sender ét kald', async () => {
  (fetchPersonNarrativeRecords as ReturnType<typeof vi.fn>).mockResolvedValue({
    records: [record({ status: 'draft', text: 'Serverkladde', allowedActions: ['save_draft', 'discard_draft'] })], legacyPublications: [],
  });
  const onChange = vi.fn().mockResolvedValue(false);
  render(<PersonNarrativeRecordEditor personId={5} onChange={onChange} />);
  const tekst = await screen.findByLabelText('Tekst for Kildepost 20');
  fireEvent.change(tekst, { target: { value: 'Min ugemte tekst' } });
  fireEvent.click(screen.getByRole('button', { name: 'Kassér kladde' }));
  const d = await screen.findByRole('dialog');
  expect(within(d).getByRole('heading', { name: 'Kassér kladden?' })).toBeTruthy();
  expect(d.textContent).toContain('Teksten går tabt.');
  expect(d.textContent).toContain('Kan ikke fortrydes.');
  expect(document.activeElement).toBe(within(d).getByRole('button', { name: 'Annullér' }));
  expect(onChange).not.toHaveBeenCalled();
  fireEvent.click(within(d).getByRole('button', { name: 'Annullér' }));
  expect(screen.queryByRole('dialog')).toBeNull();
  expect(onChange).not.toHaveBeenCalled();
  expect((screen.getByLabelText('Tekst for Kildepost 20') as HTMLTextAreaElement).value).toBe('Min ugemte tekst');
  fireEvent.click(screen.getByRole('button', { name: 'Kassér kladde' }));
  fireEvent.click(within(await screen.findByRole('dialog')).getByRole('button', { name: 'Kassér kladden' }));
  await waitFor(() => expect(onChange).toHaveBeenCalledTimes(1));
  expect(onChange.mock.calls[0][0].payload.action).toBe('discard_draft');
  await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
  expect(onChange).toHaveBeenCalledTimes(1);
});

test('Gem kladde og Publicér spørger ikke (kun kassering)', async () => {
  (fetchPersonNarrativeRecords as ReturnType<typeof vi.fn>).mockResolvedValue({
    records: [record({ status: 'draft', text: 'Serverkladde', allowedActions: ['save_draft', 'publish'] })], legacyPublications: [],
  });
  const onChange = vi.fn().mockResolvedValue(false);
  render(<PersonNarrativeRecordEditor personId={5} onChange={onChange} />);
  fireEvent.click(await screen.findByRole('button', { name: 'Gem kladde' }));
  await waitFor(() => expect(onChange).toHaveBeenCalledTimes(1));
  fireEvent.click(screen.getByRole('button', { name: 'Publicér' }));
  await waitFor(() => expect(onChange).toHaveBeenCalledTimes(2));
  expect(screen.queryByRole('dialog')).toBeNull();
});

// Opgave 7A (#552): en ugemt rettelse i en kildepost meldes og går ikke tabt uden spørgsmål. Opdigtede tekster.
const ugemte = () => ugemteFormularer().map((f) => f.noegle);
const svarUgemt = async (svar: 'Bliv' | 'Forlad uden at gemme') =>
  fireEvent.click(within(await screen.findByRole('dialog', { name: 'Du har ugemte ændringer' })).getByRole('button', { name: svar }));
const nySha = 'c'.repeat(64);

test('kildepost: åbn → ingen; skriv → navnet; sæt tilbage → ingen; øvelse og fejl → stadig; gemt → ingen', async () => {
  laesMock().mockResolvedValue(laesning(kladdepost('A', 'Gammel')));
  const onChange = vi.fn().mockResolvedValueOnce(false).mockRejectedValueOnce(new Error('KILDE_UKENDT')).mockResolvedValue(true);
  render(<PersonNarrativeRecordEditor personId={-5} onChange={onChange} />);
  await screen.findByLabelText('Tekst for Post A');
  expect(ugemte()).toEqual([]);
  skriv('A', 'Ny');
  expect(ugemteFormularer()).toEqual([{ noegle: 'kildepost:2018:A', navn: 'Biografi: Post A (DAA 2018-20)' }]);
  skriv('A', 'Gammel');
  expect(ugemte()).toEqual([]);
  skriv('A', 'Ny');
  for (const n of [1, 2]) {
    fireEvent.click(knap('A', 'Gem kladde'));
    await waitFor(() => expect(onChange).toHaveBeenCalledTimes(n));
    await waitFor(() => expect(knap('A', 'Gem kladde').disabled).toBe(false));
    expect(ugemte()).toEqual(['kildepost:2018:A']);
  }
  laesMock().mockResolvedValue(laesning(kladdepost('A', 'Ny', { stateSha256: nySha })));
  fireEvent.click(knap('A', 'Gem kladde'));
  await waitFor(() => expect(ugemte()).toEqual([]));
  await waitFor(() => expect(felt('A').readOnly).toBe(false));
  expect(ugemte()).toEqual([]);
});

test('et medlem får ingen advarsel (advar=false)', async () => {
  laesMock().mockResolvedValue(laesning(kladdepost('A', 'Gammel')));
  render(<PersonNarrativeRecordEditor personId={-5} advar={false} onChange={vi.fn()} />);
  await screen.findByLabelText('Tekst for Post A');
  skriv('A', 'Ny');
  expect(ugemte()).toEqual([]);
});

// Punkt b: disse knapper sender ikke feltets tekst.
test.each([
  ['Publicér', 'publish', { status: 'draft', allowedActions: ['save_draft', 'publish'] }],
  ['Træk publicering tilbage', 'withdraw', { status: 'published', allowedActions: ['publish_revision', 'withdraw'] }],
  ['Genvalidér publicering', 'revalidate', { status: 'stale_published', allowedActions: ['publish_revision', 'revalidate'] }],
] as const)('%s med ugemt tekst i samme post spørger først', async (navn, action, over) => {
  laesMock().mockResolvedValue(laesning(kladdepost('A', 'Gammel', over), kladdepost('B', 'B gammel')));
  const onChange = vi.fn().mockResolvedValue(false);
  render(<><PersonNarrativeRecordEditor personId={-5} onChange={onChange} /><UgemtDialog /></>);
  await screen.findByLabelText('Tekst for Post A');
  skriv('B', 'B ugemt');
  skriv('A', 'A ugemt');
  fireEvent.click(knap('A', navn));
  const d = await screen.findByRole('dialog', { name: 'Du har ugemte ændringer' });
  expect(within(d).getAllByRole('listitem').map((l) => l.textContent)).toEqual(['Biografi: Post A (DAA 2018-20)']);
  await svarUgemt('Bliv');
  expect(onChange).not.toHaveBeenCalled();
  expect(felt('A').value).toBe('A ugemt');
  fireEvent.click(knap('A', navn));
  await svarUgemt('Forlad uden at gemme');
  await waitFor(() => expect(onChange).toHaveBeenCalledTimes(1));
  expect(onChange.mock.calls[0][0].payload).toMatchObject({ action });
  expect(onChange.mock.calls[0][0].payload.tekst).toBeUndefined();
  await waitFor(() => expect(felt('A').value).toBe('Gammel'));
  expect(felt('B').value).toBe('B ugemt');
  expect(ugemte()).toEqual(['kildepost:2018:B']);
});

test('ugemt tekst kun i en ANDEN post: »Publicér« spørger ikke', async () => {
  laesMock().mockResolvedValue(laesning(kladdepost('A', 'Gammel'), kladdepost('B', 'B gammel')));
  const onChange = vi.fn().mockResolvedValue(false);
  render(<><PersonNarrativeRecordEditor personId={-5} onChange={onChange} /><UgemtDialog /></>);
  await screen.findByLabelText('Tekst for Post A');
  skriv('B', 'B ugemt');
  fireEvent.click(knap('A', 'Publicér'));
  await waitFor(() => expect(onChange).toHaveBeenCalledTimes(1));
  expect(screen.queryByRole('dialog')).toBeNull();
});

test('en kasseret tekst kommer ikke tilbage som konflikt, når »Publicér« bagefter er forældet', async () => {
  laesMock().mockResolvedValueOnce(laesning(kladdepost('A', 'Gammel'))).mockResolvedValue(laesning(kladdepost('A', 'Fra serveren', { stateSha256: nySha })));
  render(<><PersonNarrativeRecordEditor personId={-5} onChange={vi.fn().mockRejectedValue(new Error('NARRATIVE_RECORD_STATE_STALE'))} /><UgemtDialog /></>);
  await screen.findByLabelText('Tekst for Post A');
  skriv('A', 'Kasseret tekst');
  fireEvent.click(knap('A', 'Publicér'));
  await svarUgemt('Forlad uden at gemme');
  await waitFor(() => expect(felt('A').value).toBe('Fra serveren'));
  expect(screen.queryByText('Kasseret tekst')).toBeNull();
  expect(ugemte()).toEqual([]);
});

// Punkt c: ny revision (fx en fortrudt publicering).
test('ny revision: uændrede poster får serverens tekst, en kladde med uændret post står', async () => {
  laesMock().mockResolvedValueOnce(laesning(kladdepost('A', 'A gammel'), kladdepost('B', 'B gammel')))
    .mockResolvedValue(laesning(kladdepost('A', 'A gammel'), kladdepost('B', 'B ny', { stateSha256: nySha })));
  const onChange = vi.fn();
  const { rerender } = render(<PersonNarrativeRecordEditor personId={-5} revision={0} onChange={onChange} />);
  await screen.findByLabelText('Tekst for Post A');
  const foer = felt('A');
  skriv('A', 'A ugemt');
  rerender(<PersonNarrativeRecordEditor personId={-5} revision={1} onChange={onChange} />);
  await waitFor(() => expect(felt('B').value).toBe('B ny'));
  expect(felt('A')).toBe(foer);
  expect(felt('A').value).toBe('A ugemt');
  expect(screen.queryByRole('alert')).toBeNull();
  expect(ugemte()).toEqual(['kildepost:2018:A']);
});

test('ny revision med ændret stateSha256 for en post med kladde: konflikten vises, og kladden beholdes', async () => {
  laesMock().mockResolvedValueOnce(laesning(kladdepost('A', 'A gammel'))).mockResolvedValue(laesning(kladdepost('A', 'A fra serveren', { stateSha256: nySha })));
  const { rerender } = render(<PersonNarrativeRecordEditor personId={-5} revision={0} onChange={vi.fn()} />);
  await screen.findByLabelText('Tekst for Post A');
  skriv('A', 'A ugemt');
  rerender(<PersonNarrativeRecordEditor personId={-5} revision={1} onChange={vi.fn()} />);
  const konflikt = await screen.findByRole('alert', { name: 'Stale konflikt' });
  expect(konflikt.textContent).toContain('A ugemt');
  expect(konflikt.textContent).toContain('A fra serveren');
  expect(felt('A').value).toBe('A ugemt');
  expect(ugemte()).toEqual(['kildepost:2018:A']);
});

test('gem af A henter også B: er B ændret på serveren, mens den har en kladde, vises konflikten', async () => {
  laesMock().mockResolvedValueOnce(laesning(kladdepost('A', 'A gammel'), kladdepost('B', 'B gammel')))
    .mockResolvedValue(laesning(kladdepost('A', 'A ny', { stateSha256: nySha }), kladdepost('B', 'B fra en anden', { stateSha256: nySha })));
  render(<PersonNarrativeRecordEditor personId={-5} onChange={vi.fn().mockResolvedValue(true)} />);
  await screen.findByLabelText('Tekst for Post A');
  skriv('B', 'B ugemt');
  fireEvent.click(knap('A', 'Gem kladde'));
  const konflikt = await screen.findByRole('alert', { name: 'Stale konflikt' });
  expect(konflikt.textContent).toContain('B ugemt');
  expect(felt('B').value).toBe('B ugemt');
  expect(felt('A').value).toBe('A ny');
  expect(ugemte()).toEqual(['kildepost:2018:B']);
});

// I1: efter en konflikt må den lokale tekst ikke overskrive serverens, før redaktøren har set den og valgt.
const SENDER_TEKST = { allowedActions: ['create_draft', 'save_draft', 'publish_revision', 'publish'] };
const TEKSTKNAPPER = ['Opret kladde', 'Gem kladde', 'Publicér ændring'];
const spaerret = (key: string) => TEKSTKNAPPER.map((navn) => (knap(key, navn) as HTMLButtonElement).disabled);
const iKonflikt = async (onChange: (...a: unknown[]) => Promise<boolean>) => {
  laesMock().mockResolvedValueOnce(laesning(kladdepost('A', 'A gammel', SENDER_TEKST), kladdepost('B', 'B gammel', SENDER_TEKST)))
    .mockResolvedValue(laesning(kladdepost('A', 'A fra serveren', { ...SENDER_TEKST, stateSha256: nySha }), kladdepost('B', 'B gammel', SENDER_TEKST)));
  const ui = (revision: number) => <><PersonNarrativeRecordEditor personId={-5} revision={revision} onChange={onChange} /><UgemtDialog /></>;
  const { rerender } = render(ui(0));
  await screen.findByLabelText('Tekst for Post A');
  skriv('A', 'A ugemt');
  rerender(ui(1));
  await screen.findByRole('alert', { name: 'Stale konflikt' });
  return (revision: number) => rerender(ui(revision));
};

test('konflikt: den vises i selve artiklen, og alle knapper, der sender postens tekst, er spærret', async () => {
  const onChange = vi.fn().mockResolvedValue(true);
  await iKonflikt(onChange);
  const konflikt = within(felt('A').closest('article') as HTMLElement).getByRole('alert', { name: 'Stale konflikt' });
  expect(konflikt.textContent).toContain('A fra serveren');
  expect(spaerret('A')).toEqual([true, true, true]);
  for (const navn of TEKSTKNAPPER) fireEvent.click(knap('A', navn));
  expect(onChange).not.toHaveBeenCalled();
  expect(spaerret('B')).toEqual([false, false, false]);
});

test('»Behold min tekst«: kladden sendes mod den viste nye hash, og en ny ændring på serveren kræver et nyt valg', async () => {
  const onChange = vi.fn().mockResolvedValue(false);
  const revision = await iKonflikt(onChange);
  fireEvent.click(screen.getByRole('button', { name: 'Behold min tekst' }));
  expect(screen.queryByRole('alert')).toBeNull();
  expect(felt('A').value).toBe('A ugemt');
  expect(ugemte()).toEqual(['kildepost:2018:A']);
  fireEvent.click(knap('A', 'Gem kladde'));
  await waitFor(() => expect(onChange).toHaveBeenCalledTimes(1));
  expect(onChange.mock.calls[0][0].payload).toMatchObject({ action: 'save_draft', tekst: 'A ugemt', expectedStateSha256: nySha });
  await waitFor(() => expect(spaerret('A')).toEqual([false, false, false]));

  laesMock().mockResolvedValue(laesning(kladdepost('A', 'A ændret igen', { ...SENDER_TEKST, stateSha256: 'd'.repeat(64) }), kladdepost('B', 'B gammel', SENDER_TEKST)));
  revision(2);
  expect((await screen.findByRole('alert', { name: 'Stale konflikt' })).textContent).toContain('A ændret igen');
  expect(spaerret('A')).toEqual([true, true, true]);
  fireEvent.click(knap('A', 'Gem kladde'));
  expect(onChange).toHaveBeenCalledTimes(1);
});

test('»Brug teksten fra serveren« kasserer kladden; valget er selv spørgsmålet', async () => {
  const onChange = vi.fn().mockResolvedValue(true);
  await iKonflikt(onChange);
  fireEvent.click(screen.getByRole('button', { name: 'Brug teksten fra serveren' }));
  expect(screen.queryByRole('dialog')).toBeNull();
  expect(felt('A').value).toBe('A fra serveren');
  expect(screen.queryByRole('alert')).toBeNull();
  expect(ugemte()).toEqual([]);
  expect(spaerret('A')).toEqual([false, false, false]);
  expect(onChange).not.toHaveBeenCalled();
});

test('afviser serveren et gem, fordi posten er ændret, er knapperne spærret, til der er valgt, også anden gang', async () => {
  laesMock().mockResolvedValueOnce(laesning(kladdepost('A', 'A gammel', SENDER_TEKST)))
    .mockResolvedValueOnce(laesning(kladdepost('A', 'A fra serveren', { ...SENDER_TEKST, stateSha256: nySha })))
    .mockResolvedValue(laesning(kladdepost('A', 'A ændret igen', { ...SENDER_TEKST, stateSha256: 'd'.repeat(64) })));
  const onChange = vi.fn().mockRejectedValue(new Error('NARRATIVE_RECORD_STATE_STALE'));
  render(<PersonNarrativeRecordEditor personId={-5} onChange={onChange} />);
  await screen.findByLabelText('Tekst for Post A');
  skriv('A', 'A ugemt');
  fireEvent.click(knap('A', 'Publicér ændring'));
  await screen.findByRole('alert', { name: 'Stale konflikt' });
  expect(spaerret('A')).toEqual([true, true, true]);
  fireEvent.click(screen.getByRole('button', { name: 'Behold min tekst' }));
  fireEvent.click(knap('A', 'Publicér ændring'));
  await waitFor(() => expect(onChange).toHaveBeenCalledTimes(2));
  expect(onChange.mock.calls[1][0].payload).toMatchObject({ tekst: 'A ugemt', expectedStateSha256: nySha });
  expect((await screen.findByRole('alert', { name: 'Stale konflikt' })).textContent).toContain('A ændret igen');
  expect(felt('A').value).toBe('A ugemt');
  expect(spaerret('A')).toEqual([true, true, true]);
});

// N2: posten ændres på serveren, mens en skrivning er undervejs, og skrivningen gemmer ikke.
test.each([
  ['øvelse', (s: { loes: (v: boolean) => void }) => s.loes(false)],
  ['netværksfejl', (s: { afvis: (e: Error) => void }) => s.afvis(new Error('Failed to fetch'))],
])('ny hash under en skrivning, der ender som %s: konflikten vises, og knapperne er spærret', async (_navn, slut) => {
  laesMock().mockResolvedValueOnce(laesning(kladdepost('A', 'A gammel', SENDER_TEKST)))
    .mockResolvedValue(laesning(kladdepost('A', 'A fra serveren', { ...SENDER_TEKST, stateSha256: nySha })));
  const skrivning = udskudt<boolean>();
  const onChange = vi.fn().mockReturnValueOnce(skrivning.loefte);
  const { rerender } = render(<PersonNarrativeRecordEditor personId={-5} revision={0} onChange={onChange} />);
  await screen.findByLabelText('Tekst for Post A');
  skriv('A', 'A ugemt');
  fireEvent.click(knap('A', 'Gem kladde'));
  rerender(<PersonNarrativeRecordEditor personId={-5} revision={1} onChange={onChange} />);
  await waitFor(() => expect(laesMock()).toHaveBeenCalledTimes(2));
  await act(async () => { slut(skrivning); });
  expect(felt('A').value).toBe('A ugemt');
  expect(spaerret('A')).toEqual([true, true, true]);
  expect(screen.getByRole('alert', { name: 'Stale konflikt' }).textContent).toContain('A fra serveren');
});

test('en afvist handling uden ugemt tekst: serverens tekst vises, og der er intet at vælge', async () => {
  laesMock().mockResolvedValueOnce(laesning(kladdepost('A', 'A gammel', SENDER_TEKST)))
    .mockResolvedValue(laesning(kladdepost('A', 'A fra serveren', { ...SENDER_TEKST, stateSha256: nySha })));
  render(<PersonNarrativeRecordEditor personId={-5} onChange={vi.fn().mockRejectedValue(new Error('NARRATIVE_RECORD_STATE_STALE'))} />);
  await screen.findByLabelText('Tekst for Post A');
  fireEvent.click(knap('A', 'Publicér'));
  expect((await screen.findByRole('alert')).textContent).toContain('ændret på serveren');
  expect(felt('A').value).toBe('A fra serveren');
  expect(screen.queryByText('Din lokale tekst')).toBeNull();
  expect(screen.queryByRole('button', { name: 'Behold min tekst' })).toBeNull();
  expect(spaerret('A')).toEqual([false, false, false]);
});

test('to samtidige hentninger: kun den nyeste vises, og gemmet venter på den', async () => {
  const efterGem = udskudt<Laesning>();
  const efterRevision = udskudt<Laesning>();
  laesMock().mockResolvedValueOnce(laesning(kladdepost('A', 'Gammel'))).mockReturnValueOnce(efterGem.loefte).mockReturnValueOnce(efterRevision.loefte);
  const onChange = vi.fn().mockResolvedValue(true);
  const { rerender } = render(<PersonNarrativeRecordEditor personId={-5} revision={0} onChange={onChange} />);
  await screen.findByLabelText('Tekst for Post A');
  skriv('A', 'Ny');
  fireEvent.click(knap('A', 'Gem kladde'));
  await screen.findByText('Gemt. Henter igen …');
  rerender(<PersonNarrativeRecordEditor personId={-5} revision={1} onChange={onChange} />);
  await waitFor(() => expect(laesMock()).toHaveBeenCalledTimes(3));
  await act(async () => { efterRevision.loes(laesning(kladdepost('A', 'Nyeste', { stateSha256: nySha }))); });
  expect(felt('A').value).toBe('Nyeste');
  await act(async () => { efterGem.loes(laesning(kladdepost('A', 'Forældet'))); });
  expect(felt('A').value).toBe('Nyeste');
  expect(felt('A').readOnly).toBe(false);
});

test('kan en post ikke længere redigeres, siges det, at den ugemte tekst ikke kan gemmes, og den er stadig ugemt', async () => {
  const publiceret = (handlinger: string[]) => kladdepost('B', 'B offentlig', { status: 'published', allowedActions: handlinger });
  laesMock().mockResolvedValueOnce(laesning(publiceret(['publish_revision']))).mockResolvedValue(laesning(publiceret(['withdraw'])));
  const { rerender } = render(<PersonNarrativeRecordEditor personId={-5} revision={0} onChange={vi.fn()} />);
  await screen.findByLabelText('Tekst for Post B');
  skriv('B', 'B ugemt');
  rerender(<PersonNarrativeRecordEditor personId={-5} revision={1} onChange={vi.fn()} />);
  expect(await screen.findByText(/Posten kan ikke længere redigeres/)).toBeTruthy();
  expect(screen.getByRole('button', { name: 'Kopiér lokal tekst' })).toBeTruthy();
  expect(ugemte()).toEqual(['kildepost:2018:B']);
});

test('nedtagning af overgangsbiografi: begrundelsen er ugemt, låst under gem, og skift til en anden spørger', async () => {
  laesMock().mockResolvedValue({ records: [], legacyPublications: [legacy(), legacy({ legacyPublicationRef: 'legacy-2', narrativeId: 502, text: 'En anden overgangstekst' })] });
  const gem = udskudt<boolean>();
  const onChange = vi.fn().mockResolvedValueOnce(false).mockReturnValue(gem.loefte);
  render(<><PersonNarrativeRecordEditor personId={-5} onChange={onChange} /><UgemtDialog /></>);
  const knapper = await screen.findAllByRole('button', { name: 'Tag biografi ned' });
  fireEvent.click(knapper[0]);
  const grund = () => screen.getByLabelText('Begrundelse for nedtagning') as HTMLTextAreaElement;
  expect(ugemte()).toEqual([]);
  fireEvent.change(grund(), { target: { value: 'Opdigtet grund' } });
  expect(ugemte()).toEqual(['kildepost:overgang:legacy-1']);
  fireEvent.change(grund(), { target: { value: '' } });
  expect(ugemte()).toEqual([]);
  fireEvent.change(grund(), { target: { value: 'Opdigtet grund' } });
  fireEvent.click(knapper[1]);
  await svarUgemt('Bliv');
  expect(grund().value).toBe('Opdigtet grund');
  fireEvent.click(screen.getByRole('checkbox'));
  fireEvent.click(screen.getByRole('button', { name: 'Bekræft nedtagning' })); // øvetilstand
  await waitFor(() => expect(onChange).toHaveBeenCalledTimes(1));
  await waitFor(() => expect(grund().matches(':disabled')).toBe(false));
  expect(ugemte()).toEqual(['kildepost:overgang:legacy-1']);
  fireEvent.click(screen.getByRole('button', { name: 'Bekræft nedtagning' }));
  expect(grund().matches(':disabled')).toBe(true);
  await act(async () => { gem.loes(true); });
  expect(ugemte()).toEqual([]);
  expect(screen.queryByLabelText('Begrundelse for nedtagning')).toBeNull();
});

test('et sent svar fra en lukket editor melder ikke den nye editors kladde gemt', async () => {
  laesMock().mockResolvedValue(laesning(kladdepost('A', 'Gammel')));
  const gem = udskudt<boolean>();
  const { unmount } = render(<PersonNarrativeRecordEditor personId={-5} onChange={() => gem.loefte} />);
  await screen.findByLabelText('Tekst for Post A');
  skriv('A', 'Første');
  fireEvent.click(knap('A', 'Gem kladde'));
  unmount();
  render(<PersonNarrativeRecordEditor personId={-5} onChange={vi.fn()} />);
  await screen.findByLabelText('Tekst for Post A');
  skriv('A', 'Anden');
  await act(async () => { gem.loes(true); });
  expect(ugemte()).toEqual(['kildepost:2018:A']);
  expect(felt('A').value).toBe('Anden');
});

test('ny revision og en åben nedtagning: ændret biografi skal bekræftes igen, og forsvinder den, siges det', async () => {
  const hent = (...l: ReturnType<typeof legacy>[]) => ({ records: [], legacyPublications: l });
  laesMock().mockResolvedValueOnce(hent(legacy())).mockResolvedValueOnce(hent(legacy({ stateSha256: nySha, text: 'Ændret overgangstekst' })))
    .mockResolvedValue(hent(legacy({ status: 'legacy_withdrawn', allowedActions: [] })));
  const onChange = vi.fn().mockResolvedValue(false);
  const ui = (revision: number) => <PersonNarrativeRecordEditor personId={-5} revision={revision} onChange={onChange} />;
  const { rerender } = render(ui(0));
  fireEvent.click(await screen.findByRole('button', { name: 'Tag biografi ned' }));
  fireEvent.change(screen.getByLabelText('Begrundelse for nedtagning'), { target: { value: 'Opdigtet grund' } });
  fireEvent.click(screen.getByRole('checkbox'));
  rerender(ui(1));
  await screen.findByText(/Valgt biografi: Ændret overgangstekst/);
  expect((screen.getByRole('checkbox') as HTMLInputElement).checked).toBe(false);
  fireEvent.click(screen.getByRole('checkbox'));
  fireEvent.click(screen.getByRole('button', { name: 'Bekræft nedtagning' }));
  await waitFor(() => expect(onChange).toHaveBeenCalledTimes(1));
  expect(onChange.mock.calls[0][0].payload).toMatchObject({ expectedStateSha256: nySha, begrundelse: 'Opdigtet grund' });
  rerender(ui(2));
  expect((await screen.findByRole('alert')).textContent).toContain('»Opdigtet grund«');
  expect(screen.queryByLabelText('Begrundelse for nedtagning')).toBeNull();
  expect(ugemte()).toEqual([]);
});

test('en post med kladde, der forsvinder ved genhentning: teksten vises stadig og er ugemt', async () => {
  laesMock().mockResolvedValueOnce(laesning(kladdepost('A', 'A gammel'), kladdepost('B', 'B gammel'))).mockResolvedValue(laesning(kladdepost('B', 'B gammel')));
  const { rerender } = render(<PersonNarrativeRecordEditor personId={-5} revision={0} onChange={vi.fn()} />);
  await screen.findByLabelText('Tekst for Post A');
  skriv('A', 'A ugemt');
  rerender(<PersonNarrativeRecordEditor personId={-5} revision={1} onChange={vi.fn()} />);
  expect((await screen.findByRole('alert')).textContent).toContain('A ugemt');
  expect(ugemte()).toEqual(['kildepost:2018:A']);
});
