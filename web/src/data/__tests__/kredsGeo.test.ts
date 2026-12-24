// #622 trin 4, opgave 10: livsrejsens kort af personens egne steder er det samme som af hele slægtens. Stederne er opdigtede og lagt til facitfilen
// her, for databasens facit (personens kreds) har ingen steder.
import { lifeJourney } from '@daa/core';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import type { Raekke } from '@daa/core/test/attrapBase';
import type { Sb } from '../forside/kilder';
import type { AppModel } from '../types';
import { facitBase, laesFacit } from './facitKreds';

const base = vi.hoisted(() => ({ nu: null as unknown as ReturnType<typeof import('./facitKreds').facitBase> }));
vi.mock('../../supabase', () => ({ supabase: { from: (t: string) => base.nu.from(t), rpc: (f: string, a: Raekke) => base.nu.rpc(f, a) } }));
const { loadModel } = await import('../model');
const { hentKreds } = await import('../kreds');

const facit = laesFacit();
const personer = facit.fuld.personer.map((p) => Number(p.id));
const familier = [...new Set(facit.fuld.familiemedlemmer.map((m) => Number(m.family_id)))];

// Steder: 1-9 med punkt; 11-19 låner af 1-9; 21 låner af 11, som selv låner (to led: intet punkt); 31 er et land; 32 uden punkt og uden overordnet.
const sted = (id: number, o: Raekke = {}): Raekke => ({ id, navn: `Prøvested ${id}`, lat: null, lon: null, parent_id: null, type: 'sogn', koord_sikkerhed: null, wikidata_qid: null, koord_kilde: null, ...o });
const steder = [
  ...Array.from({ length: 9 }, (_, i) => sted(i + 1, { lat: 55 + i / 10, lon: 10 + i / 10, koord_sikkerhed: i % 2 ? 'omtrentlig' : null })),
  ...Array.from({ length: 9 }, (_, i) => sted(i + 11, { parent_id: i + 1, type: 'kirke' })),
  sted(21, { parent_id: 11 }), sted(31, { type: 'land', lat: 56, lon: 10 }), sted(32),
];
const stedIder = steder.map((s) => s.id as number);
// Hver person og familie får fakta med skiftende steder, også typer uden punkt (»erhverv«) og et faktum uden sted. Id'erne ligger over facitfilens.
const TYPER = ['fødsel', 'dåb', 'død', 'begravelse', 'bisættelse', 'erhverv'];
const fakta: Raekke[] = [
  ...personer.flatMap((p) => TYPER.filter((_, i) => (p + i) % 3 !== 0).map((faktatype, i) => ({ subjekt_type: 'person', subjekt_id: p, faktatype, sted_id: (p + i) % 11 === 0 ? null : stedIder[(p * 7 + i * 5) % stedIder.length] }))),
  ...familier.flatMap((f) => ['vielse', 'skilsmisse'].map((faktatype, i) => ({ subjekt_type: 'family', subjekt_id: f, faktatype, sted_id: stedIder[(f * 3 + i) % stedIder.length] }))),
].map((f, i) => ({ id: 10_000 + i, ...f }));
const ekstra: Record<string, Raekke[]> = {
  place: steder,
  fact: fakta,
  conclusion: fakta.map((f) => ({ target_type: 'fact', target_id: f.id, status: Number(f.id) % 7 === 0 ? 'omstridt' : 'afklaret', valgt_assertion_id: Number(f.id) + 10_000 })),
  assertion: fakta.map((f) => ({ id: Number(f.id) + 10_000, vaerdi_tekst: null, date_min: `18${10 + (Number(f.id) % 80)}-01-01`, date_max: `18${10 + (Number(f.id) % 80)}-12-31`, date_qualifier: null, date_certainty: null, date_raw: `18${10 + (Number(f.id) % 80)}` })),
  fact_steddetalje: fakta.filter((f) => Number(f.id) % 2).map((f) => ({ fact_id: f.id, detalje: `kapel ${String(f.id)}` })),
};

type Attrap = ReturnType<typeof facitBase>;
const VISTE = Object.keys(facit.kredse).filter((id) => facit.kredse[id] && !['52', '53', '54', '55', '56', '57', '58'].includes(id));
const kredsAf = async (sb: Attrap, id: string) => {
  const svar = await hentKreds(sb as unknown as Sb, id);
  if (!('kreds' in svar)) throw new Error(`ingen kreds for ${id}`);
  return svar.kreds;
};
// Tæller databasekald efter tabel; med `fejler` svarer en tabel med en fejl.
function taelBase(ekstraRaekker = ekstra, fejler: string | null = null) {
  const b = facitBase(facit, ekstraRaekker);
  const kald: string[] = [];
  return { kald, sb: { ...b, from: (t: string) => {
    kald.push(t);
    if (t !== fejler) return b.from(t);
    const q: Record<string, unknown> = {};
    for (const m of ['select', 'eq', 'in', 'not', 'order']) q[m] = () => q;
    q.range = async () => ({ data: null, error: { message: 'opdigtet fejl' } });
    return q;
  } } as unknown as Attrap };
}

beforeEach(() => { vi.spyOn(console, 'warn').mockImplementation(() => {}); });
afterEach(() => vi.restoreAllMocks());

describe('livsrejsen af kredsens egne steder', () => {
  it('er den samme som den fulde models for alle i facitfilen', async () => {
    base.nu = facitBase(facit, ekstra);
    const fuld: AppModel = await loadModel();
    const helt = await fuld.loadGeo();
    expect(helt.fejl).toBe(false);
    const arter = new Set<string>();
    let laant = 0;
    for (const id of VISTE) {
      const kreds = await kredsAf(base.nu, id);
      const { geo, fejl } = await kreds.loadGeo();
      expect(fejl, id).toBe(false);
      const rejse = lifeJourney(geo, kreds.fokusId);
      expect(rejse, id).toEqual(lifeJourney(helt.geo, kreds.fokusId));
      rejse.forEach((p) => { arter.add(p.kind); if (p.laantFra) laant++; });
    }
    // Testen skal have noget at sammenligne: alle arter og lånte punkter.
    expect([...arter].sort()).toEqual(['begravelse', 'bisættelse', 'dåb', 'død', 'fødsel', 'vielse']);
    expect(laant).toBeGreaterThan(5);
  });

  it('spørger kun om personens egne poster og hendes ægteskaber', async () => {
    const { kald, sb } = taelBase();
    const kreds = await kredsAf(sb, '1');
    const { geo } = await kreds.loadGeo();
    expect(geo.points.length).toBeGreaterThan(3);
    expect(geo.points.every((p) => p.personId === '1' || (p.kind === 'vielse' && p.partnere?.includes('1')))).toBe(true);
    expect(geo.byEstate).toEqual({});
    expect(kald).not.toContain('estate');
    expect(kald).not.toContain('person');
  });

  it('antallet af kald afhænger ikke af, hvor stor slægten er', async () => {
    const tael = async (e: Record<string, Raekke[]>) => { const { kald, sb } = taelBase(e); await (await kredsAf(sb, '1')).loadGeo(); return kald; };
    const mange = Array.from({ length: 3000 }, (_, i) => ({ id: 50_000 + i, subjekt_type: 'person', subjekt_id: 5000 + i, faktatype: 'fødsel', sted_id: 1000 + i }));
    const stor = { ...ekstra, fact: [...ekstra.fact, ...mange], place: [...ekstra.place, ...mange.map((f) => sted(f.sted_id, { lat: 55, lon: 9 }))] };
    const lille = await tael(ekstra);
    expect(await tael(stor)).toEqual(lille);
    expect(lille.sort()).toEqual(['assertion', 'conclusion', 'fact', 'fact', 'fact_steddetalje', 'place', 'place']);
  });

  it('kan stederne ikke hentes, er svaret en fejl og aldrig »ingen steder«', async () => {
    for (const tabel of ['fact', 'place']) {
      const kreds = await kredsAf(taelBase(ekstra, tabel).sb, '1');
      expect(await kreds.loadGeo(), tabel).toEqual({ geo: { points: [], byPerson: {}, byEstate: {} }, fejl: true });
    }
  });

  it('en person uden stedfakta: tomt kort uden fejl og uden flere opslag', async () => {
    const { kald, sb } = taelBase({ ...ekstra, fact: [] });
    const kreds = await kredsAf(sb, '1');
    expect(await kreds.loadGeo()).toEqual({ geo: { points: [], byPerson: {}, byEstate: {} }, fejl: false });
    expect(kald).toEqual(['fact', 'fact']);
  });
});
