// Kortets fælles testliste for ejerperioder (kort spor 3): databasens læser (private.laes_periode) og kernens
// periodeAnker læser samme tekster. Fixturen deles med tests/sql/test-kort-perioder-laeser.sql.
import { describe, it, expect } from 'vitest';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { periodeAnker } from '../ejerraekke';

type Aar = { s: number | null; e: number | null };
type Linje = {
  tekst: string | null;
  klasse: string;
  db: { start_min: string | null; start_max: string | null; end_min: string | null; end_max: string | null; period_type: string | null; status: string };
  kerne: Aar | null;
  note?: string;
};

const linjer: Linje[] = JSON.parse(
  readFileSync(fileURLToPath(new URL('../../../../tests/fixtures/ejerperioder.json', import.meta.url)), 'utf8'),
);
const aarAf = (d: string | null): number | null => (d == null ? null : Number(d.slice(0, 4)));
const navn = (l: Linje) => JSON.stringify(l.tekst);

describe('ejerperioder: fælles testliste', () => {
  it('fixturen er indlæst', () => {
    expect(linjer.length).toBeGreaterThan(40);
  });

  describe('periodeAnker giver fixturens kerne-værdi', () => {
    for (const l of linjer.filter((x) => x.tekst !== null)) {
      it(`${navn(l)} (${l.klasse})`, () => {
        expect(periodeAnker(l.tekst as string)).toEqual(l.kerne);
      });
    }
  });

  describe('ulæste linjer, som kernen alligevel læser, har en »kernen:«-note', () => {
    for (const l of linjer.filter((x) => x.tekst !== null && x.db.status !== 'laest' && x.kerne !== null)) {
      it(`${navn(l)} (${l.klasse})`, () => {
        expect(l.note ?? '').toMatch(/kernen:/);
      });
    }
  });

  // Aftalen: kernens årstal er altid en delmængde af databasens; enhver forskel (manglende årstal eller byttede
  // roller) kræver en »kernen:«-note, og en note uden forskel er forældet.
  describe('læste linjer: samme årstal altid; rolleforskel kun med »kernen:«-note', () => {
    const laeste = linjer.filter((l) => l.tekst !== null && l.db.status === 'laest' && l.kerne !== null);
    const saet = (a: (number | null)[]) => [...new Set(a.filter((x): x is number => x !== null))].sort((x, y) => x - y);
    for (const l of laeste) {
      it(`${navn(l)} (${l.klasse})`, () => {
        const k = l.kerne as Aar;
        const dbStart = aarAf(l.db.start_max);
        const dbSlut = aarAf(l.db.end_max);
        // Kernen må læse færre årstal end databasen, aldrig et årstal databasen ikke nævner (ingen note kan dæmpe dette).
        const dbAar = saet([dbStart, dbSlut]);
        for (const y of saet([k.s, k.e])) expect(dbAar, `kernen læser årstallet ${y}, som databasen ikke nævner`).toContain(y);
        const rolleforskel = k.s !== dbStart || k.e !== dbSlut;
        const harNote = /kernen:/.test(l.note ?? '');
        if (rolleforskel) expect(harNote, 'rolleforskel uden »kernen:«-note').toBe(true);
        else expect(harNote, 'forældet »kernen:«-note uden rolleforskel').toBe(false);
      });
    }
  });
});
