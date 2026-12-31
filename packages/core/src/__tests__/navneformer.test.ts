import { describe, expect, it } from 'vitest';
import { buildLineage } from '../lineage';
import { buildModel } from '../buildModel';
import { andreNavne, hentNavneformer, navneformerPrSlaegt, skrivesOgsaa } from '../navneformer';
import { slaegtsnavnePrSlaegt } from '../slaegtsregister';
import { personForslag, personTraef, soeg, STANDARD_FILTRE } from '../soeg';
import type { AppPerson, RawExtId, RawLineageContext } from '../types';

type Raekke = Record<string, unknown>;
/** Lille klient over opdigtede tabeller: eq/in filtrerer, order gør intet. */
function klient(tabeller: Record<string, Raekke[]>) {
  const kald: string[] = [];
  const sb = { from: (tabel: string) => ({ select: () => {
    kald.push(tabel);
    let rows = tabeller[tabel] ?? [];
    const q = {
      eq: (k: string, v: unknown) => { rows = rows.filter((r) => r[k] === v); return q; },
      in: (k: string, vs: unknown[]) => { rows = rows.filter((r) => vs.includes(r[k])); return q; },
      order: () => q,
      range: (fra: number, til: number) => Promise.resolve({ data: rows.slice(fra, til + 1), error: null }),
    };
    return q;
  } }) };
  return { sb, kald };
}
const fakta = (id: number, linje: number, faktatype = 'navneform') => ({ id, subjekt_type: 'lineage', subjekt_id: linje, faktatype });
const valg = (id: number, status = 'afklaret') => ({ id, target_type: 'fact', target_id: id, valgt_assertion_id: id + 100, status });

describe('hentNavneformer', () => {
  it('tager kun afklarede skrivemåder; en, der er taget ud, og et adelsnavn er ikke med', async () => {
    const { sb } = klient({
      fact: [fakta(1, 10), fakta(2, 10), fakta(3, 10, 'adelsnavn')],
      conclusion: [valg(1), valg(2, 'tilbagetrukket'), valg(3)],
      assertion: [{ id: 101, vaerdi_tekst: 'Prøveflet' }, { id: 102, vaerdi_tekst: 'Fjernet' }, { id: 103, vaerdi_tekst: 'af Prøvefleth' }],
    });
    expect(await hentNavneformer(sb)).toEqual([{ factId: '1', linjeId: '10', form: 'Prøveflet' }]);
  });
  it('uden skrivemåder er der kun ét opslag', async () => {
    const { sb, kald } = klient({});
    expect(await hentNavneformer(sb)).toEqual([]);
    expect(kald).toEqual(['fact']);
  });
});

const linje = (id: number, slaegt: number, slaegtsnavn: string | null, parent: number | null): RawLineageContext =>
  ({ id, source_id: 1, kode: parent == null ? null : `L${slaegt}`, navn: null, slaegt_id: slaegt, slaegtsnavn, parent_lineage_id: parent }) as unknown as RawLineageContext;
const LINJER = [linje(10, 1, 'Prøvefleth', null), linje(11, 1, null, 10), linje(20, 2, 'Prøveby', null), linje(21, 2, null, 20)];

it('navneformerPrSlaegt: kun slægtens rod tæller', () => {
  const f = (linjeId: string, form: string) => ({ factId: form, linjeId, form });
  expect(navneformerPrSlaegt(LINJER, [f('10', 'Prøveflet'), f('10', 'Prøvevleth'), f('11', 'Gren')])).toEqual({ 1: ['Prøveflet', 'Prøvevleth'] });
});

it('skrivesOgsaa', () => {
  expect(skrivesOgsaa(undefined)).toBeNull();
  expect(skrivesOgsaa([])).toBeNull();
  expect(skrivesOgsaa(['A'])).toBe('Skrives også A');
  expect(skrivesOgsaa(['A', 'B', 'C'])).toBe('Skrives også A, B og C');
});

describe('søgning på tværs af skrivemåder', () => {
  const navne: Record<string, string> = {
    a: 'Ole von Zadeflet', b: 'Ida Zadefleth', c: 'Anna Zadeflet', d: 'Per Zadeflet-Holm', e: 'Kim Zadeflet', f: 'Bo [Zadeflet] (den ældre)', g: 'Karen Zadefletsen',
  };
  const P = ([id, name]: [string, string]): AppPerson => ({ id, name, born: null, died: null, years: '', title: '', bio: '', privat: false });
  const ext = (person_id: string, slaegt: number) => ({ person_id, linje: `L${slaegt}`, nr: 1, source_id: 1 }) as unknown as RawExtId;
  // c er gift ind (ingen linje); e hører til en anden slægt.
  const EXT = [ext('a', 1), ext('b', 1), ext('d', 1), ext('e', 2), ext('f', 1), ext('g', 1)];
  const rows = LINJER.map((l) => (l.id === 10 ? { ...l, slaegtsnavn: 'Zadefleth' } : l));
  const model = {
    ...buildModel({ persons: Object.entries(navne).map(P), unions: [], parentChild: [] }),
    lineage: buildLineage(EXT, rows), slaegtsnavne: slaegtsnavnePrSlaegt(rows), navneformer: { 1: ['Zadeflet', 'Qvadevlet'] },
  };
  const fundne = (m: typeof model, q: string) => soeg(m, [], { ...STANDARD_FILTRE, q }).personer.map((p) => p.id).sort();

  it('slægtens egne findes på alle skrivemåder, også med fornavn; ægtefælle, anden slægt, dobbeltnavn og længere ord gør ikke', () => {
    expect(fundne(model, 'Qvadevlet')).toEqual(['a', 'b', 'f']);
    expect(fundne(model, 'Ole Qvadevlet')).toEqual(['a']);
    expect(fundne(model, 'von Qvadevlet')).toEqual(['a', 'b', 'f']);
    expect(personTraef(model, 'Bo Qvadevlet').map((p) => p.id)).toEqual(['f']);
    expect(personForslag(model, 'Ida Qvadevlet').forslag.map((p) => p.id)).toEqual(['b']);
  });
  it('en person skrevet med den anden skrivemåde står på lige fod med de øvrige', () => {
    // »Zadefleth« ligner »Zadeflet«; uden skrivemåden kom »Ole« efter alle, der er skrevet med h.
    const rang = new Map(soeg(model, [], { ...STANDARD_FILTRE, q: 'Zadefleth' }).personer.map((p) => [p.id, p.rang]));
    expect(rang.get('a')).toBe(rang.get('b'));
  });
  it('navnet findes, selv om det også står i et dobbeltnavn længere fremme, og uanset bindestregs-tegn', () => {
    expect(andreNavne(model, 'a', 'Ole ZADEFLET (søn af Per Zadeflet-Holm)')).toEqual(['Ole Zadefleth (søn af Per Zadeflet-Holm)', 'Ole Qvadevlet (søn af Per Zadeflet-Holm)']);
    expect(andreNavne({ ...model, navneformer: { 1: ['Ny-Zade'] } }, 'a', 'Ole Ny‑Zade')).toEqual(['Ole Zadefleth']);
  });
  it('navnet vises, som det står, og intet fremhæves', () => {
    expect(soeg(model, [], { ...STANDARD_FILTRE, q: 'Ole Qvadevlet' }).personer[0]).toMatchObject({ name: 'Ole von Zadeflet', maerker: [] });
  });
  it('uden skrivemåder er søgningen som før', () => {
    expect(fundne({ ...model, navneformer: undefined as never }, 'Qvadevlet')).toEqual([]);
  });
});
