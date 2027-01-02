// @vitest-environment jsdom
// Hvornår siderne hentes (#622 trin 4): sidens egen straks, de øvrige i baggrunden, når den viste side har sine data.
import { act, render, waitFor } from '@testing-library/react';
import { beforeEach, expect, test, vi } from 'vitest';
import { kredsSvar, personRaekke, raekker } from '../test/kredsSvar';

const mocks = vi.hoisted(() => ({ loadModel: vi.fn(), fetchPersonDetail: vi.fn(), currentSession: vi.fn(), rpc: vi.fn() }));
// Hver side »hentes« aldrig færdig; testen ser kun, hvilke der er sat i gang.
const sider = vi.hoisted(() => Object.fromEntries(['person', 'home', 'tree', 'relate', 'estates', 'arms', 'about', 'bookmarks', 'minSide', 'kort', 'praesens', 'soeg']
  .map((navn) => [navn, vi.fn(() => new Promise<never>(() => {}))])));
vi.mock('../sider', () => ({ SIDER: sider }));
vi.mock('../supabase', async () => ({ supabase: (await import('../test/kredsSvar')).klientMed(mocks.rpc) }));
vi.mock('../data/model', () => ({ loadModel: mocks.loadModel }));
vi.mock('../data/public', async (importOriginal) => ({
  ...await importOriginal<typeof import('../data/public')>(),
  fetchPersonDetail: mocks.fetchPersonDetail,
}));
vi.mock('../data/sammeSomKanter', () => ({ hentSammeSomNaboer: () => Promise.reject(new Error('nej')) }));
vi.mock('../data/auth', () => ({
  currentSession: mocks.currentSession, signIn: vi.fn(), signOut: vi.fn(), onAuthChange: () => () => {}, loginFejlTekst: () => '',
}));
vi.mock('../data/bookmarks', () => ({
  useBookmarks: () => ({ canSave: false, ready: true, hydrationVersion: 1, ids: new Set<string>(), viste: new Set<string>(), has: () => false, toggle: vi.fn() }),
}));

import Folgesvend from '../Folgesvend';

const hentede = () => Object.keys(sider).filter((n) => sider[n].mock.calls.length > 0).sort();
const alle = Object.keys(sider).sort();
let afleverKreds!: () => void;
const vent = () => act(async () => { await new Promise((r) => setTimeout(r, 20)); });

beforeEach(() => {
  vi.stubGlobal('requestIdleCallback', (f: () => void) => { f(); return 1; });
  vi.stubGlobal('cancelIdleCallback', () => {});
  window.history.replaceState({}, '', '/person/1');
  const alt = raekker({ personer: [personRaekke({ id: '1', visning_navn: 'Testperson', visning_doed: '1900' })] });
  mocks.rpc.mockReturnValue(new Promise((r) => { afleverKreds = () => r({ data: kredsSvar(alt, '1'), error: null }); }));
  mocks.currentSession.mockResolvedValue(null);
});

// Én test: hentningen huskes på tværs af visninger (som i appen).
test('gæst på en personside: kun personsiden, allerede før kredsen og indtil biografien er landet; derefter alle undtagen præsenslisten', async () => {
  let aflever!: (d: unknown) => void;
  mocks.fetchPersonDetail.mockReturnValue(new Promise((r) => { aflever = r; }));
  render(<Folgesvend />);
  await vent();
  expect(hentede()).toEqual(['person']);
  await act(async () => { afleverKreds(); });
  await waitFor(() => expect(mocks.fetchPersonDetail).toHaveBeenCalled());
  await vent();
  expect(hentede()).toEqual(['person']);
  await act(async () => { aflever({ bio: '', bioVersions: [], offices: [], estates: [], media: [], sources: [], facts: [], factsError: false, faktaInput: null }); });
  await vent();
  expect(hentede()).toEqual(alle.filter((n) => n !== 'praesens'));
  expect(mocks.loadModel).not.toHaveBeenCalled();
});
