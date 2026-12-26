import { buildLineage, buildModel, slaegtsnavnePrSlaegt, type RawExtId, type RawLineageContext } from '@daa/core';
import { buildAux } from '../buildAux';
import { feedVaaben, slaegtslag } from '../slaegter';
import { byggPersonUdgave } from '../personUdgave';

const mockLoad = jest.fn();
jest.mock('../load', () => ({ loadFromSupabase: (...a: unknown[]) => mockLoad(...a) }));
const mockLaesKopi = jest.fn();
jest.mock('../lokalKopi/lager', () => ({
  laesKopi: (...a: unknown[]) => mockLaesKopi(...a), sletKopi: async () => undefined, skrivKopi: async () => undefined,
  laesRedaktoerForsoeg: async () => Date.now(), noterRedaktoerForsoeg: async () => true,
}));
jest.mock('../../lib/auth', () => ({ signOut: jest.fn(), signIn: jest.fn(), fetchProfile: jest.fn() }));
jest.mock('../../lib/supabase', () => ({ supabase: { auth: { storageKey: 'x', getSession: () => new Promise(() => undefined), onAuthStateChange: () => ({ data: { subscription: { unsubscribe: () => undefined } } }) } }, sessionsloesKlient: () => ({}) }));
import { useStore } from '../../store/useStore';

const L = [
  { id: 11, source_id: 5, kode: 'I', navn: 'Den gamle linje', slaegt_id: 1, slaegtsnavn: 'Reventlow' },
  { id: 21, source_id: 6, kode: 'S9', navn: 'Skovlinjen', slaegt_id: 2, slaegtsnavn: 'Ask' },
] as unknown as RawLineageContext[];
const EXT = [{ person_id: 'r', source_id: 5, linje: 'I', nr: 1 }, { person_id: 'a', source_id: 6, linje: 'S9', nr: 4 }] as unknown as RawExtId[];
const P = (id: string) => ({ id, name: id, born: null, died: null, years: '', title: '', bio: '', privat: false });
const raekker = (status: string) => [{ id: 1, slug: 'reventlow', navn: 'Reventlow', status: 'active' }, { id: 2, slug: 'ask', navn: 'Ask', status }];
const lag = (ext: RawExtId[]) => ({ lineage: buildLineage(ext, L), slaegtsnavne: slaegtsnavnePrSlaegt(L), udgaver: [], linjeRaekkerBy: {} });
const base = { sources: [], relations: [], estates: [], orgs: [], media: [], slaegter: raekker('inactive') };
const raa = { ...buildModel({ persons: ['r', 'a'].map(P), unions: [], parentChild: [] }), ...lag(EXT), canonicalIdById: {},
  sourcesBy: { a: [{ work: 'Prøvebog', ref: 'Skovlinjen, nr. 4', kort: 'S9, nr. 4', personId: 'a', sourceId: '6', lineageId: '21', linjeNavn: 'Skovlinjen' }] } } as never as Parameters<typeof slaegtslag>[0];

// Fundene fra gennemgangen af #927: gæster må ikke se en skjult slægt, og Aarbogen følger med fra kopi til friske data.
test('gæst: kildelinjen på en synlig person må ikke nævne den skjulte slægts linje', () => {
  const aux = buildAux({ ...base, bogKilder: raa.sourcesBy });
  const { model } = slaegtslag(raa, aux, 'medlem');
  expect(model.sourcesBy).toEqual({});
  const v = byggPersonUdgave(model, 'a', { bioVersions: null, valgtUdgaveId: null, fallbackBio: '', fallbackKilder: aux.sourcesBy.a ?? [] });
  expect(JSON.stringify(v.sources)).not.toMatch(/Skovlinjen|S9/);
});

test('gæst: feedets våbenkort, når koblingerne ikke kunne hentes', () => {
  const aux = buildAux({ ...base, arms: [{ id: 3, blasonering: 'Askeblade', note: '' }], vaabenRelationer: null });
  const { model, slaegter } = slaegtslag(raa, aux, 'medlem');
  expect(feedVaaben(aux, model, slaegter)).toEqual([]);
});

test('redaktør: Asks stamtræ åbnet i kopifasen starter hos Asks stamfader, når de friske data er landet', async () => {
  const svar = (ids: string[], ext: RawExtId[]) => ({
    db: { persons: ids.map(P), unions: [], parentChild: [] }, aux: buildAux(base), udgaveLag: lag(ext), rootId: 'r', focusId: 'r', relAId: 'r', relBId: 'r',
    canonicalIdById: {}, mergedFrom: {}, genCoordsByPerson: {}, parentsUnknownByPerson: {}, livsdatoBy: {}, haendelserBy: {}, storieBy: {}, feedPins: [], degraderet: {},
  });
  mockLaesKopi.mockResolvedValue({ version: 4, skrevet: 1, antalPersoner: 1, fuldstaendig: true, data: { ...svar(['r'], EXT.slice(0, 1)), bioBy: {}, geo: null } });
  let land!: (v: unknown) => void;
  mockLoad.mockReturnValue(new Promise((r) => { land = r; }));
  useStore.setState({ session: { user: { id: 'u' } } as never, rolle: 'redaktion', modelIdentitet: 'u:redaktion' });
  const p = useStore.getState().load();
  for (let i = 0; i < 20; i++) await new Promise((r) => setTimeout(r, 0));
  expect(useStore.getState().source).toBe('cache');
  expect(useStore.getState().slaegter.map((s) => s.slug)).toEqual(['ask', 'reventlow']);
  useStore.getState().aabnSlaegtTrae('ask'); useStore.getState().aktiverTrae('slaegt');
  land({ ...svar(['r', 'a'], EXT), geo: { points: [] }, loadGeo: async () => ({ points: [] }), loadBios: async () => ({ bioBy: {}, komplet: true, hentede: [] }) });
  await p;
  expect(useStore.getState().source).toBe('live');
  useStore.getState().aabnSlaegtTrae('ask'); useStore.getState().aktiverTrae('slaegt'); // skærmen får fokus igen
  expect(useStore.getState().focusId).toBe('a');
});

test('redaktør: rollen bliver kendt, efter at Asks stamtræ er åbnet: det starter hos Asks stamfader', () => {
  const aux = buildAux(base);
  const { traeer } = useStore.getState();
  useStore.setState({ traeer: { ...traeer, slaegt: { ...traeer.slaegt, focusId: 'r' } }, slaegtTraeKlar: true, ...slaegtslag(raa, aux, 'medlem'), aux, rolle: 'medlem', rootId: 'r', status: 'ready', slaegtTraeSlug: 'reventlow', aktivtTrae: 'dit' });
  useStore.getState().aabnSlaegtTrae('ask'); useStore.getState().aktiverTrae('slaegt');
  expect(useStore.getState().focusId).toBe('r');
  useStore.setState(slaegtslag(raa, aux, 'redaktion')); // samme model, rollen er kendt
  useStore.getState().aabnSlaegtTrae('ask');
  expect(useStore.getState().focusId).toBe('a');
});
