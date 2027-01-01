// #552 etape 3: alle skrivekald i samme handling bærer samme nummer, så de står som én række i »Seneste ændringer«.
import * as fs from 'node:fs';
import * as path from 'node:path';

const mockKald: { fn: string; noegle: string | null }[] = [];
let mockFejl: { message: string; code: string } | null = null;
jest.mock('expo-crypto', () => ({ randomUUID: () => jest.requireActual('node:crypto').randomUUID() }));
jest.mock('../../lib/supabase', () => ({
  supabase: { auth: { onAuthStateChange: () => undefined }, rpc: (fn: string) => {
    const kald = { fn, noegle: null as string | null };
    mockKald.push(kald);
    return Object.assign(Promise.resolve({ data: mockFejl ? null : 91, error: mockFejl }), { setHeader(n: string, v: string) { if (n === 'x-daa-handling') kald.noegle = v; return this; } });
  } },
}));
import { executeMediaDedupResume } from '../mediaDedup';
import { submitChange } from '../redaktionWrite';

beforeEach(() => { mockKald.length = 0; mockFejl = null; });
const billede = (tier: 'thumb' | 'large') => ({ tier, uri: `file:///${tier}.jpg`, storagePath: `${tier}.jpg`, mimeType: 'image/jpeg', byteSize: 1, bredde: 1, hoejde: 1 });
const slet = { art: 'sletRelation', subjektType: 'person', subjektId: '-1', relationId: '5' } as const;
const performUpload = async () => undefined;
const UUID = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/;

it('hvert_kald_har_nummer, og to_handlinger_to_numre', async () => {
  await submitChange(slet, { dryRun: false });
  await submitChange(slet, { dryRun: false });
  expect(mockKald.every((k) => UUID.test(k.noegle ?? ''))).toBe(true);
  expect(new Set(mockKald.map((k) => k.noegle)).size).toBe(2);
});
it('billede_tre_kald_samme_nummer', async () => {
  await submitChange({ art: 'uploadMedia', subjektType: 'person', subjektId: '-1', payload: { afbildetPersonId: '-1', slags: 'foto', titel: 'Eksempel',
    localUri: 'file:///large.jpg', storagePath: 'large.jpg', mimeType: 'image/jpeg', varianter: [billede('thumb')] } }, { dryRun: false }, { performUpload });
  expect(mockKald.map((k) => k.fn)).toEqual(['red_upload_media', 'red_registrer_media_variant', 'red_bekraeft_media_upload']);
  expect(new Set(mockKald.map((k) => k.noegle)).size).toBe(1);
  expect(mockKald[0].noegle).toMatch(UUID);
});
const genoptag = (dryRun: boolean) => executeMediaDedupResume({ dryRun, mediaId: '91', alreadyLinked: false, target: { maalType: 'person', maalId: '42' }, large: billede('large'), variants: [billede('thumb')] },
  { upload: performUpload, refresh: async () => undefined, link: async (mediaId, maal, noegle) => {
    await submitChange({ art: 'tilknytMedia', subjektType: 'media', subjektId: mediaId, mediaId, payload: { ...maal } }, { dryRun: false, noegle });
  } });
it('genoptaget_billede_samme_nummer, også tilknytningen', async () => {
  await genoptag(false);
  expect(mockKald).toHaveLength(3);
  expect(new Set(mockKald.map((k) => k.noegle)).size).toBe(1);
  expect(mockKald[0].noegle).toMatch(UUID);
});
it('oevetilstand_intet_kald', async () => {
  await genoptag(true);
  await submitChange(slet, { dryRun: true });
  expect(mockKald).toEqual([]);
});
it('fejl_uaendret', async () => {
  mockFejl = { message: 'nej', code: '42501' };
  await expect(submitChange(slet, { dryRun: false })).rejects.toMatchObject({ message: 'nej', code: '42501' });
  await expect(genoptag(false)).rejects.toThrow('nej');
});

// En ny skrivevej uden om de to filer ville mangle nummeret. De nævnte funktioner læser kun.
// deps.rpc er prøvernes egen erstatning i mediaDedup.ts.
it('alle_skriveveje_daekket', () => {
  const LAESER = new Set(['red_min_handling', 'red_slet_person_preview', 'red_person_narrative_records', 'red_udrens_media_preview', 'red_media_interne_felter', 'red_match_personer', 'red_media_efter_sha']);
  const filer = (mappe: string): string[] => fs.readdirSync(mappe, { withFileTypes: true }).flatMap((e) => (e.name === '__tests__' ? [] : e.isDirectory() ? filer(path.join(mappe, e.name)) : /\.tsx?$/.test(e.name) ? [path.join(mappe, e.name)] : []));
  const uden = filer(path.resolve(__dirname, '../..')).flatMap((fil) => [...fs.readFileSync(fil, 'utf8').matchAll(/(medNoegle\(\s*\w+)?(?<!deps)\.rpc\(\s*(?:'(\w+)'|([\w.]+))/g)]
    .filter(([, noegle, fn, variabel]) => !noegle && (fn ? fn.startsWith('red_') && !LAESER.has(fn) : /^(call|step)\.fn$/.test(variabel)))
    .map((m) => `${path.basename(fil)}: ${m[2] ?? m[3]}`));
  expect(uden).toEqual([]);
});
