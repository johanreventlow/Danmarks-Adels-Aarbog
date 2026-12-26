// Etape 2e (#552): udebliver svaret, mister personsiden ikke det, redaktøren har skrevet (historie, ny oplysning),
// og efter en sletning uden svar går siden tilbage uden at påstå, at noget er gemt. Personen er opdigtet.
import { buildModel } from '@daa/core';
import { act, fireEvent, render, screen } from '@testing-library/react-native';
import { Alert } from 'react-native';

type ArkProps = { change: { art: string; storyId?: number; kilder?: unknown } | null; onClose: () => void;
  onApplied: (r?: unknown) => unknown; onUafklaret?: (gemt: boolean) => void };
let mockArk: ArkProps;
let mockSlet: { onUafklaret?: () => void };
let mockNyHistorie: (post: unknown) => void;
const mockBack = jest.fn();
const mockStories = jest.fn();

jest.mock('expo-router', () => ({
  useLocalSearchParams: () => ({ id: '-1' }),
  useRouter: () => ({ push: jest.fn(), back: mockBack, navigate: jest.fn() }),
  useFocusEffect: jest.fn(),
}));
jest.mock('../TopBar', () => ({ TopBar: () => null }));
jest.mock('../redaktion/SkrivePreviewSheet', () => ({ SkrivePreviewSheet: (p: ArkProps) => { if (p.onUafklaret) mockArk = p; return null; } }));
jest.mock('../redaktion/SletBekraeftSheet', () => ({ SletBekraeftSheet: (p: { onUafklaret?: () => void }) => { mockSlet = p; return null; } }));
jest.mock('../redaktion/NarrativEditor', () => ({ NarrativEditor: () => null }));
jest.mock('../redaktion/HaendelseTidslinje', () => ({ HaendelseTidslinje: (p: { onNyHistorie: (post: unknown) => void }) => { mockNyHistorie = p.onNyHistorie; return null; } }));
jest.mock('../../data/lokalKopi/lager', () => ({ laesKopi: () => Promise.resolve(null) }));
jest.mock('../../data/load', () => ({ loadFromSupabase: jest.fn(() => new Promise(() => undefined)) }));
jest.mock('../../lib/supabase', () => ({
  sessionsloesKlient: () => null,
  supabase: { auth: { getSession: () => new Promise(() => undefined), onAuthStateChange: jest.fn() } },
}));
jest.mock('../../data/redaktionRead', () => {
  const venter = () => new Promise(() => undefined);
  return {
    ...jest.requireActual('../../data/redaktionRead'),
    fetchPersonEvidence: () => Promise.resolve({ felter: {} }), fetchPersonRelationer: venter,
    fetchHaendelserForPerson: () => Promise.resolve([]), fetchStoriesForPerson: () => mockStories(),
    fetchForaeldreUkendtMarkering: venter, fetchSammeSomLinks: venter, fetchPersonFamilie: venter,
    fetchPersonMedia: venter, fetchPersonPrivat: venter,
    fetchForaeldreSlot: venter, fetchBarnFamilie: venter,
  };
});

import PersonEditor from '../../app/redaktion/person/[id]';
import { useStore } from '../../store/useStore';

const HISTORIE_BESKED = 'Vi fik intet svar. Se efter på listen, om historien er der, før du gemmer igen. Er den der, så kontrollér kilderne.';
const KILDER_IKKE_GEMT = 'Teksten er gemt, men kildelisten her er ikke gemt. Tryk »Gem historie« for at gemme den.';
const post = { klausul: 'Eksempel: en opdigtet historie', haendelseId: null, sourceId: 900001, side: '12',
  dato: { min: null, max: null, qualifier: null, raw: null } };

beforeEach(() => {
  jest.spyOn(Alert, 'alert').mockReset();
  mockBack.mockReset();
  mockStories.mockReset().mockResolvedValue([]);
  useStore.setState({
    session: { user: { id: 'u1', email: 'u1@example.dk' } } as never, rolle: 'redaktion', model: null,
    redaktionModel: buildModel({
      persons: [{ id: '-1', name: 'Eksempel Anna', born: null, died: null, years: '', title: '', bio: '', privat: false }],
      unions: [], parentChild: [],
    }) as never, redaktionStatus: 'ready', loadRedaktionModel: async () => 'fejl',
  });
});

const tryk = (tekst: string) => act(async () => { fireEvent.press(screen.getByText(tekst)); });
const udenSvar = () => act(async () => { mockArk.onUafklaret!(false); mockArk.onClose(); });
// #860 R39-02: svaret gik tabt, men opslaget viste, at det blev gemt.
const gemtUdenSvar = () => act(async () => { mockArk.onUafklaret!(true); mockArk.onClose(); });

async function gemHistorie() {
  render(<PersonEditor />);
  await screen.findByText('Ingen historier endnu.');
  await act(async () => { mockNyHistorie(post); });
  fireEvent.changeText(screen.getByDisplayValue(post.klausul), 'Mit lange udkast');
  await tryk('Gem historie');
  expect(mockArk.change).toMatchObject({ art: 'opretStory' });
}

test('uden svar kommer historiens udkast og kilder tilbage, og listen hentes igen', async () => {
  await gemHistorie();
  const hentet = mockStories.mock.calls.length;
  await udenSvar();
  expect(screen.getByDisplayValue('Mit lange udkast')).toBeTruthy();
  expect(screen.getByDisplayValue('12')).toBeTruthy();
  expect(screen.getByText(HISTORIE_BESKED)).toBeTruthy();
  expect(mockStories.mock.calls.length).toBeGreaterThan(hentet);
});

test('lukkes arket for at se listen, bliver udkastet liggende, til det åbnes eller kasseres', async () => {
  await gemHistorie();
  await udenSvar();
  await tryk('Luk');
  expect(screen.queryByDisplayValue('Mit lange udkast')).toBeNull();
  await tryk('Åbn udkastet');
  expect(screen.getByDisplayValue('Mit lange udkast')).toBeTruthy();
  expect(screen.getByText(HISTORIE_BESKED)).toBeTruthy();
  await tryk('Luk');
  await tryk('Kassér');
  expect(screen.queryByText('Åbn udkastet')).toBeNull();
});

test('uden svar på kilderne beholder udkastet historiens nummer, så den ikke oprettes to gange', async () => {
  await gemHistorie();
  await act(async () => { await mockArk.onApplied(900042); });
  expect(mockArk.change).toMatchObject({ art: 'setStoryKilder', storyId: 900042 });
  await udenSvar();
  expect(screen.getByText('Redigér historie #900042')).toBeTruthy();
  expect(screen.getByDisplayValue('Mit lange udkast')).toBeTruthy();
});

test('et vellykket gem lukker historien', async () => {
  await gemHistorie();
  await act(async () => { await mockArk.onApplied(900042); });
  await act(async () => { await mockArk.onApplied(); });
  expect(mockArk.change).toBeNull();
  expect(screen.queryByDisplayValue('Mit lange udkast')).toBeNull();
});

test('uden svar består den nye oplysning i formularen', async () => {
  render(<PersonEditor />);
  await act(async () => {});
  await act(async () => { fireEvent.press(screen.getAllByText(/^\+ Ny /)[0]); });
  fireEvent.changeText(screen.getByPlaceholderText(/^Ny .*…$/), 'Eksempelværdi');
  fireEvent.changeText(screen.getByPlaceholderText('Kilde (valgfri)'), 'Eksempelkilde');
  await tryk('Opret');
  expect(mockArk.change).toMatchObject({ art: 'opretFakta' });
  await udenSvar();
  expect(screen.getByDisplayValue('Eksempelværdi')).toBeTruthy();
  expect(screen.getByDisplayValue('Eksempelkilde')).toBeTruthy();
  expect(screen.getByText('Vi fik intet svar. Se efter på listen, før du gemmer igen.')).toBeTruthy();
});

test('efter en sletning uden svar går siden tilbage og påstår ikke, at noget er gemt', async () => {
  render(<PersonEditor />);
  await act(async () => { fireEvent.press(screen.getByText(/Slet person/)); });
  await act(async () => { mockSlet.onUafklaret!(); });
  expect(mockBack).toHaveBeenCalledTimes(1);
  expect(Alert.alert).toHaveBeenCalledTimes(1);
  const [, tekst, knapper] = (Alert.alert as jest.Mock).mock.calls[0];
  expect(tekst).toBe('De nyeste data kunne ikke hentes, så du ser de hidtidige.');
  await act(async () => { (knapper as { text: string; onPress?: () => void }[]).find((k) => k.text === 'Prøv igen')!.onPress!(); });
  expect((Alert.alert as jest.Mock).mock.calls[1][1]).toBe('De nyeste data kunne ikke hentes, så du ser de hidtidige.');
});

test('lykkes gemmet bagefter, og annulleres kildetrinnet, siger arket, at kun kilderne mangler', async () => {
  await gemHistorie();
  await udenSvar();
  await tryk('Gem historie');
  await act(async () => { await mockArk.onApplied(900042); });
  await act(async () => { mockArk.onClose(); });
  expect(screen.getByText(KILDER_IKKE_GEMT)).toBeTruthy();
  expect(screen.queryByText(HISTORIE_BESKED)).toBeNull();
});

const historie = { id: 900007, titel: 'Eksempeltitel', tekst: 'Eksempeltekst', privat: false, status: 'kladde', haendelseId: null,
  dato: { min: null, max: null, qualifier: null, raw: null }, kilder: [{ sourceId: 900001, side: '12' }] };

async function retHistorie(foerGem: () => Promise<void>) {
  mockStories.mockResolvedValue([historie]);
  render(<PersonEditor />);
  await screen.findByText('Eksempeltitel');
  await tryk('Redigér');
  await foerGem();
  await tryk('Gem historie');
  await act(async () => { await mockArk.onApplied(); });
  await act(async () => { mockArk.onClose(); });
}

test('er alle kilder fjernet, og annulleres kildetrinnet, siger arket, at kildelisten ikke er gemt', async () => {
  await retHistorie(() => tryk('Fjern kilde'));
  expect(screen.getByText(KILDER_IKKE_GEMT)).toBeTruthy();
});

test('er kildelisten uændret, siger arket intet om den', async () => {
  await retHistorie(async () => {});
  expect(screen.getByDisplayValue('Eksempeltekst')).toBeTruthy();
  expect(screen.queryByText(KILDER_IKKE_GEMT)).toBeNull();
});

test('gemt uden svar: historien kan ikke gemmes igen, og arket siger, at kilderne mangler', async () => {
  await gemHistorie();
  await gemtUdenSvar();
  expect(screen.getByText(/Historien er gemt, men kilderne her er ikke gemt/)).toBeTruthy();
  expect(screen.getByDisplayValue('12')).toBeTruthy();
  expect(screen.queryByText(HISTORIE_BESKED)).toBeNull();
  await tryk('Gem historie');
  expect(mockArk.change).toBeNull();
  await tryk('Luk');
  expect(screen.queryByText('Åbn udkastet')).toBeNull();
});

test('et udkast, der åbnes og gemmes igen, sender præcis det samme, så det første forsøg kan findes', async () => {
  await gemHistorie();
  const foerste = mockArk.change;
  await udenSvar();
  await tryk('Luk');
  await tryk('Åbn udkastet');
  await tryk('Gem historie');
  expect(mockArk.change).toEqual(foerste);
});

test('gemt uden svar: formularen til en ny oplysning lukker', async () => {
  render(<PersonEditor />);
  await act(async () => {});
  await act(async () => { fireEvent.press(screen.getAllByText(/^\+ Ny /)[0]); });
  fireEvent.changeText(screen.getByPlaceholderText(/^Ny .*…$/), 'Eksempelværdi');
  await tryk('Opret');
  await gemtUdenSvar();
  expect(screen.queryByDisplayValue('Eksempelværdi')).toBeNull();
  expect(screen.queryByText(/Vi fik intet svar/)).toBeNull();
});
