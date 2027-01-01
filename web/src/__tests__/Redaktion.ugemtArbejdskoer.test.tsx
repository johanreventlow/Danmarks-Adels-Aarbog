// @vitest-environment jsdom
// Opgave 7B (#552): at gå væk fra Steder, Kildepersonaer og Feed-styring spørger ved ugemte ændringer. Opdigtede data.
import { act, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { beforeEach, expect, test, vi } from 'vitest';
import { navigate, usePath } from '../router';
import { ugemteFormularer } from '../data/ugemt';

vi.mock('../data/personPurge', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/personPurge')>()), fetchPurgeUdbakke: vi.fn(async () => []),
}));
vi.mock('../data/auth', () => ({
  currentSession: vi.fn(async () => ({ email: 'red@example.dk', role: 'redaktion', userId: 'u1' })), onAuthChange: () => () => undefined, signIn: vi.fn(), signOut: vi.fn(),
}));
vi.mock('../data/redaktionRead', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionRead')>()),
  fetchRedaktionPersoner: vi.fn(async () => []), fetchForaeldreKonfliktAntal: vi.fn(async () => 0), fetchSources: vi.fn(async () => []),
  fetchEntityRecords: vi.fn(async () => []), fetchPubliceredeStories: vi.fn(async () => []),
}));
vi.mock('../data/model', () => ({ loadModel: vi.fn(async () => ({ persons: [], byId: { '-42': { id: '-42', name: 'Eksempel Person' } } })) }));
vi.mock('../data/feedPins', () => ({ fetchFeedPinRows: vi.fn(async () => []) }));
vi.mock('../data/historik', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/historik')>()), hentHistorik: vi.fn(async () => ({ saet: [], naeste_foer_id: null })),
}));
vi.mock('../data/kortredaktoer', async (importOriginal) => {
  const steder = [{ id: '-1', navn: 'Eksempelby', type: 'by', parent_id: null, lat: null, lon: null, koord_kilde: null, koord_sikkerhed: null,
    wikidata_qid: null, fakta: 1, godser: 0, godssted_for: [], laast_7b: false }];
  return {
    ...(await importOriginal<typeof import('../data/kortredaktoer')>()),
    hentAlleNavneformer: async () => new Map(), hentKortredaktoerListe: vi.fn(async () => ({ steder, godser: [] })), hentStedRegister: vi.fn(async () => steder),
    hentStedTyper: vi.fn(async () => []), hentNavneformer: vi.fn(async () => []),
    hentStedBrug: vi.fn(async () => ({ sted: { id: '-1', navn: null, type: null, parent_id: null, parent_navn: null }, fakta: [], godser: [], boern: [],
      antal: { fakta: 0, godser: 0, boern: 0 }, afkortet: false })),
  };
});
vi.mock('../components/kortredaktoer/PlaceringsKort', () => ({ PlaceringsKort: () => null }));
vi.mock('../data/sourcePersona', async (importOriginal) => {
  const persona = { sourcePersonaId: '00000000-0000-0000-0000-000000000001', sourceId: 7, personaKey: 'Eksempel 1', decisionStatus: 'proposed', version: 0, canonicalPersonId: null, mentionCount: 1 };
  return {
    ...(await importOriginal<typeof import('../data/sourcePersona')>()),
    fetchSourcePersonaQueue: vi.fn(async () => [persona]), fetchSourcePersonaHistory: vi.fn(async () => []),
    fetchSourcePersonaDetail: vi.fn(async () => ({ persona, mentions: [], placements: [], interpretations: [], candidates: [], familyContext: null, collisions: [], principalPartners: [], reviewReason: null })),
  };
});

import { vaelgUnderMere } from '../test/menu';
import Redaktion from '../Redaktion';

function App() { return usePath().startsWith('/redaktion') ? <Redaktion /> : <div>Websiden</div>; }
const klik = (navn: string | RegExp) => fireEvent.click(screen.getByRole('button', { name: navn }));
const findUgemt = () => screen.findByRole('dialog', { name: 'Du har ugemte ændringer' }, { timeout: 5000 });

beforeEach(() => { window.localStorage.clear(); });

test.each([
  { side: 'steder', noegle: 'kort:placering:sted:-1',
    skriv: async () => { fireEvent.click(await screen.findByRole('button', { name: /^Eksempelby/ }, { timeout: 5000 })); fireEvent.change(screen.getByLabelText(/^Koordinat/), { target: { value: '55.1, 10.2' } }); },
    staar: () => expect(screen.getByLabelText<HTMLInputElement>(/^Koordinat/).value).toBe('55.1, 10.2') },
  { side: 'kildepersonaer', noegle: 'kildepersona:00000000-0000-0000-0000-000000000001',
    skriv: async () => { fireEvent.click(await screen.findByRole('button', { name: 'Vis kildegrundlag' }, { timeout: 5000 })); fireEvent.change(await screen.findByLabelText('Begrundelse'), { target: { value: 'min begrundelse' } }); },
    staar: () => expect(screen.getByLabelText<HTMLTextAreaElement>('Begrundelse').value).toBe('min begrundelse') },
  { side: 'feed', noegle: 'feed:kurering',
    skriv: async () => { fireEvent.click(await screen.findByRole('button', { name: 'Eksempel Person' }, { timeout: 5000 })); },
    staar: () => expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Gem kurering' }).disabled).toBe(false) },
])('emneskift væk fra $side spørger; »Bliv« bevarer, »Forlad« skifter (M6)', async ({ side, noegle, skriv, staar }) => {
  navigate(`/redaktion/${side}`);
  render(<App />);
  await skriv();
  expect(ugemteFormularer().map((f) => f.noegle)).toEqual([noegle]);
  const skift = [() => vaelgUnderMere('Organisationer'), () => act(() => navigate('/redaktion/org'))];
  for (const s of skift) {
    s();
    await findUgemt();
    klik('Bliv');
    expect(window.location.pathname).toBe(`/redaktion/${side}`);
    staar();
  }
  skift[0]();
  await findUgemt();
  klik('Forlad uden at gemme');
  await waitFor(() => expect(window.location.pathname).toBe('/redaktion/org'));
  expect(ugemteFormularer()).toEqual([]);
});
