// Våbengalleriet (spec 2026-11-24-billeder-2018-20-design.md, runde 3): alle gæste-synlige medier af én slags, i id-orden.
import { beforeEach, describe, expect, it, vi } from 'vitest';

type FakeRow = Record<string, unknown>;
let byTable: Record<string, FakeRow[]> = {};
let afbildningerFejler = false;
const eqKald: Array<[string, string, unknown]> = [];

vi.mock('../../supabase', () => ({
  supabase: {
    storage: {
      from: vi.fn(() => ({
        createSignedUrls: vi.fn(async (paths: string[]) => ({
          data: paths.map((p) => ({ path: p, signedUrl: `signed:${p}` })), error: null,
        })),
      })),
    },
    auth: { onAuthStateChange: vi.fn() },
    from(table: string) {
      let rows = byTable[table] ?? [];
      const builder = {
        select: () => builder,
        eq: (kol: string, v: unknown) => { eqKald.push([table, kol, v]); return builder; },
        in: (kol: string, ids: number[]) => { rows = rows.filter((r) => ids.includes(Number(r[kol]))); return builder; },
        order: () => builder,
        range: async (from: number, to: number) => table === 'relation' && afbildningerFejler
          ? { data: null, error: { message: 'Testfejl i afbildninger' } }
          : { data: rows.slice(from, to + 1), error: null },
        then(resolve: (value: { data: FakeRow[]; error: null }) => void) {
          return Promise.resolve(resolve({ data: rows, error: null }));
        },
      };
      return builder;
    },
  },
}));

import { fetchMediaAfSlags, fetchPersonMedia } from '../media';
import { fetchVaabenGalleri } from '../public';

beforeEach(() => {
  eqKald.length = 0;
  afbildningerFejler = false;
  byTable = {
    media: [
      { id: 190, slags: 'våben', titel: 'Grevskabet Vallø', kunstner: null, datering: '1713', storage_path: 'l/190.jpg' },
      { id: 185, slags: 'våben', titel: 'Våben: von Reventlow', kunstner: null, datering: null, storage_path: 'l/185.jpg' },
    ],
    media_variant: [], fact: [], conclusion: [], assertion: [],
  };
});

describe('fetchMediaAfSlags', () => {
  it('henter kun den ønskede slags og giver dem i id-orden med signeret url', async () => {
    const items = await fetchMediaAfSlags('våben');
    expect(eqKald).toContainEqual(['media', 'slags', 'våben']);
    expect(items.map((m) => m.id)).toEqual(['185', '190']);
    expect(items[0].url).toBe('signed:l/185.jpg');
    expect(items[1].titel).toBe('Grevskabet Vallø');
  });

  it('ingen medier giver en tom liste', async () => {
    byTable.media = [];
    expect(await fetchMediaAfSlags('våben')).toEqual([]);
  });
});

it('boggalleriet udelader aktuelle våbenafbildninger uden et tidligere sessionsgrundlag', async () => {
  byTable.media = [
    { id: 501, slags: 'våben', titel: 'Nyt mærke', storage_path: 'maerke.jpg' },
    { id: 503, slags: 'våben', titel: 'Bogskjold', storage_path: 'bogskjold.jpg' },
  ];
  byTable.relation = [{ subjekt_id: 501, kvalifikator: { maerke: true } }];
  expect((await fetchVaabenGalleri()).map((m) => m.id)).toEqual(['503']);
});

it('boggalleriet er tomt, hvis de aktuelle våbenafbildninger ikke kan læses', async () => {
  afbildningerFejler = true;
  await expect(fetchVaabenGalleri()).resolves.toEqual([]);
});

// #552: redaktionens »Ret billederne« skal ramme den personrække, billedet hører til.
describe('fetchPersonMedia mærker billedet med sin række', () => {
  beforeEach(() => {
    byTable.relation = [{ subjekt_id: 900001, objekt_id: 185, kvalifikator: null }, { subjekt_id: 900002, objekt_id: 190, kvalifikator: null }];
  });
  it('to sammenlagte rækker: hvert billede får sin egen', async () => {
    const media = await fetchPersonMedia([900001, 900002]);
    expect(media.map((m) => [m.id, m.personId])).toEqual([['185', '900001'], ['190', '900002']]);
  });
  it('én række: intet mærke', async () => {
    const media = await fetchPersonMedia([900001]);
    expect(media).toHaveLength(1);
    expect(media[0]).not.toHaveProperty('personId');
  });
});
