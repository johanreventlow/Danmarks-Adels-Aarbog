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

  describe('kerne og database er enige på læste linjer — afvigelse kun med note', () => {
    const laeste = linjer.filter((l) => l.tekst !== null && l.db.status === 'laest' && l.kerne !== null);
    for (const l of laeste) {
      it(`${navn(l)} (${l.klasse})`, () => {
        const k = l.kerne as Aar;
        const dbStart = aarAf(l.db.start_max);
        const dbSlut = aarAf(l.db.end_max);
        const afvigelser: string[] = [];
        if (dbSlut !== null && k.e !== null && k.e !== dbSlut) afvigelser.push(`slut: kerne ${k.e} mod db ${dbSlut}`);
        if (dbStart !== null && k.s !== null && k.s !== dbStart) afvigelser.push(`start: kerne ${k.s} mod db ${dbStart}`);
        if (afvigelser.length) {
          expect(l.note, `afvigelse uden forklarende note: ${afvigelser.join('; ')}`).toMatch(/kernen:/);
        }
      });
    }
  });

  describe('betydningsforskelle står forklaret i en »kernen:«-note', () => {
    for (const l of linjer.filter((x) => x.tekst !== null && x.kerne !== null)) {
      const dbLaest = l.db.status === 'laest';
      const kunSlutMedDbStart = dbLaest && (l.kerne as Aar).s === null && l.db.start_max !== null;
      if (!dbLaest || kunSlutMedDbStart) {
        it(`${navn(l)} (${l.klasse})`, () => {
          expect(l.note).toMatch(/kernen:/);
        });
      }
    }
  });
});
