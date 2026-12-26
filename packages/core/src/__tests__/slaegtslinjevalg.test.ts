import { describe, expect, test } from 'vitest';
import { filterKvalitetsark, sortKvalitetsark, type PersonKvalitetsarkRow } from '../ocrKvalitet';
import { filterlinjerUnderSlaegt, linjerTilTekst, linjerUnderSlaegt, linjevalg, medLinjensSlaegt } from '../slaegtslinjevalg';

const SLAEGTER = [
  { id: '3', slug: 'dugelm', navn: 'Dugelm', ikkeUdgivet: true },
  { id: '2', slug: 'maanegran', navn: 'Månegran', ikkeUdgivet: true },
  { id: '1', slug: 'reventlow', navn: 'Reventlow' },
];
const LINJER = [
  { id: 10, source_id: 5, kode: 'I', navn: 'Nordre Linje', slaegt_id: 1 },
  { id: 20, source_id: 5, kode: null, navn: 'Månegran', slaegt_id: 2 },
  { id: 21, source_id: 5, kode: 'S9', navn: 'Månegran', slaegt_id: 2 },
  { id: 30, source_id: 5, kode: null, navn: 'Dugelm', slaegt_id: 3 },
  { id: 31, source_id: 6, kode: 'I', navn: null, slaegt_id: 3 },
  { id: 32, source_id: 6, kode: 'II', navn: 'Dugelm', slaegt_id: 3 },
];

describe('linjevalg', () => {
  test('står pr. slægt, uden rødder, og den tekniske linje hedder som slægten', () => {
    expect(linjevalg(LINJER, SLAEGTER).map((v) => [v.slaegt?.navn, v.id, v.label, v.sub])).toEqual([
      ['Dugelm', '31', 'Linje I', 'Linje I'], ['Dugelm', '32', 'Dugelm', 'Linje II'],
      ['Månegran', '21', 'Månegran', 'hele slægten'],
      ['Reventlow', '10', 'Nordre Linje', 'Linje I'],
    ]);
  });
  test('før slægtslisten er hentet: alle linjer uden slægt', () => {
    const v = linjevalg(LINJER, [{ slug: 'reventlow', navn: 'Reventlow' }]);
    expect(v.map((x) => x.id)).toEqual(['10', '21', '31', '32']);
    expect(v.every((x) => x.slaegt === null)).toBe(true);
  });
});

test('tekster kan kun skrives til linjer i en udgivet slægt, og ikke før slægterne er hentet', () => {
  expect(linjerTilTekst(LINJER, SLAEGTER).map((v) => v.id)).toEqual(['10']);
  expect(linjerTilTekst(LINJER, SLAEGTER.map((s) => ({ ...s, ikkeUdgivet: false }))).map((v) => v.id)).toEqual(['31', '32', '21', '10']);
  expect(linjerTilTekst(LINJER, [{ slug: 'reventlow', navn: 'Reventlow' }])).toEqual([]);
});

test('en linje uden slægt er standardslægtens; en ukendt slægt taber ikke linjen', () => {
  const grupper = linjerUnderSlaegt(SLAEGTER, [{ s: null, n: 'a' }, { s: '9', n: 'b' }], (l) => l.s);
  expect(grupper.map((g) => [g.slaegt?.navn ?? null, g.linjer.map((l) => l.n)])).toEqual([['Reventlow', ['a']], [null, ['b']]]);
});

test('linjefiltret: en linje, der ikke er oprettet, står ikke under Reventlow', () => {
  const l = (linje: string) => ({ linje, navn: null, count: 1, headId: null });
  const ud = filterlinjerUnderSlaegt(SLAEGTER, [l('slaegt:2:lineage:21'), l('legacy-source:5:IX'), l('I')]);
  expect(ud.map((g) => [g.slaegt?.navn ?? null, g.linjer.map((x) => x.linje)])).toEqual([
    ['Månegran', ['slaegt:2:lineage:21']], ['Reventlow', ['I']], [null, ['legacy-source:5:IX']],
  ]);
});

describe('kvalitetsarket', () => {
  const raekke = (personId: string, sourceId: string | null, linje: string | null) =>
    ({ personId, sourceId, linje, navn: personId, reviewStatus: {}, qaKoder: [], sammeSomStatus: null, staged: false }) as unknown as PersonKvalitetsarkRow;
  const rows = medLinjensSlaegt([raekke('a', '5', 'I'), raekke('b', '6', 'I'), raekke('c', '5', 'S9'), raekke('d', null, null)], LINJER, SLAEGTER);
  const filter = { preset: 'alle' as const, query: '', source: null, linje: null, felt: null, reviewStatus: null, staged: null, sammeSom: null };
  const ider = (f: object) => filterKvalitetsark(rows, { ...filter, ...f }).map((r) => r.personId);

  test('samme kode i to slægter holdes adskilt i filter og søgning', () => {
    expect(rows.map((r) => r.slaegt?.navn ?? null)).toEqual(['Reventlow', 'Dugelm', 'Månegran', null]);
    expect(rows[2].slaegt?.hele).toBe(true);
    expect(ider({ linje: 'I' })).toEqual(['a', 'b']);
    expect(ider({ linje: 'I', slaegt: '3' })).toEqual(['b']);
    expect(ider({ slaegt: '2' })).toEqual(['c']);
    expect(ider({ query: 'dugelm' })).toEqual(['b']);
  });
  test('sorteres efter slægt og linje, uden linje sidst', () => {
    expect(sortKvalitetsark(rows, 'linje', 'asc').map((r) => r.personId)).toEqual(['b', 'c', 'a', 'd']);
  });
});
