import { describe, it, expect } from 'vitest';
import { FAKTA_UDELADT, factValue, type PublicPersonFactRow } from '../personFacts';
import { ENKELTVAERDI_TYPER, faktaVaerdierEns } from '../factEquality';
import { erRelativDato } from '../relativeDates';
import { fornavneFoerFoedenavn } from '../slaegtsnavn';
import { bogensNavnTekst, faktaLinjeVaerdi, faktaTypeNavn, visningForFoedtISlaegten } from '../faktaVisning';
import type { Koordinat, PostMarkering } from '../postMarkeringer';
import {
  byggOp,
  byggUdgaveFakta,
  ogsaaSomTekst,
  relativeDatoer,
  udgaveForRaekker,
  erUdgavensOrd,
  udgaverMedFakta,
  type Udgave,
  type UdgaveFaktaInput,
  type UdgaveFaktaVisning,
} from '../editionFacts';

let next = 1;
const row = (o: Partial<PublicPersonFactRow> = {}): PublicPersonFactRow => {
  const id = next++;
  return {
    person_id: 1,
    fact_id: id,
    faktatype: 'død',
    conclusion_status: 'afklaret',
    assertion_id: id,
    chosen: true,
    vaerdi_tekst: null,
    date_raw: '1850',
    date_min: null,
    date_max: null,
    date_qualifier: null,
    date_certainty: null,
    source_id: 1,
    source_label: 'DAA 2018-20',
    side: null,
    record_ref: null,
    record_label: null,
    citation_label: null,
    ...o,
  };
};

const D18: Udgave = { sourceId: '1', label: 'DAA 2018-20', aar: 2018 };
const D39: Udgave = { sourceId: '3', label: 'DAA 1939', aar: 1939 };
const UDGAVER = [D39, D18]; // bevidst ikke i årsorden

// Tekst-fakta (navn, titel, begravelse …) bærer værdien i vaerdi_tekst.
const tekst = (o: Partial<PublicPersonFactRow>) => row({ date_raw: null, ...o });
const r18 = (o: Partial<PublicPersonFactRow>) => row({ source_id: 1, source_label: 'DAA 2018-20', ...o });
const r39 = (o: Partial<PublicPersonFactRow>) => row({ source_id: 3, source_label: 'DAA 1939', ...o });

const input = (rows: PublicPersonFactRow[], o: Partial<UdgaveFaktaInput> = {}): UdgaveFaktaInput => ({
  rows,
  udgaver: UDGAVER,
  udgaveForPersonRaekke: {},
  fritekstKilde: {},
  ...o,
});

type Fixture = { navn: string; input: UdgaveFaktaInput; undtaget?: string[] };
const FIXTURES: Fixture[] = [];
const fixture = (navn: string, inp: UdgaveFaktaInput, undtaget?: string[]) => {
  FIXTURES.push({ navn, input: inp, undtaget });
  return inp;
};

// ---- Conrad Reventlow (255 III-58, 392 V-1, 1198 1939) ----
const conradNavnRed = tekst({ person_id: 392, fact_id: 3920, faktatype: 'navn', assertion_id: 39200, chosen: true,
  vaerdi_tekst: 'Conrad', source_id: null, source_label: null });
const conrad = fixture('Conrad', input([
  conradNavnRed,
  tekst({ person_id: 392, fact_id: 3920, faktatype: 'navn', assertion_id: 39201, chosen: false,
    vaerdi_tekst: 'Conrad de Reventlow', source_id: 1, source_label: 'DAA 2018-20', side: '201' }),
  tekst({ person_id: 255, fact_id: 2551, faktatype: 'titel', vaerdi_tekst: 'greve', source_id: 1, source_label: 'DAA 2018-20',
    record_ref: 'rec-iii58', record_label: 'III-58', citation_label: 'DAA 2018-20, s. 137' }),
  tekst({ person_id: 392, fact_id: 3921, faktatype: 'titel', vaerdi_tekst: 'Greve', source_id: 1, source_label: 'DAA 2018-20',
    record_ref: 'rec-v1', record_label: 'V-1', citation_label: 'DAA 2018-20, s. 201-202' }),
  r18({ person_id: 392, fact_id: 3922, faktatype: 'fødsel', date_raw: '21. april 1644', date_min: '1644-04-21' }),
  r18({ person_id: 392, fact_id: 3923, faktatype: 'død', date_raw: '21. juli 1708', date_min: '1708-07-21' }),
  ...(() => {
    const bundet = { source_id: 3, source_label: 'DAA 1939', record_ref: 'rec-1939',
      record_label: 'record-07565168-b903-4444-9189-43d62d5c6ed6', citation_label: 'DAA 1939, s. 541' };
    return [
      tekst({ person_id: 1198, fact_id: 11980, faktatype: 'navn', vaerdi_tekst: 'Conrad Reventlow', ...bundet }),
      tekst({ person_id: 1198, fact_id: 11981, faktatype: 'titel', vaerdi_tekst: 'Greve', ...bundet }),
      row({ person_id: 1198, fact_id: 11982, faktatype: 'fødsel', date_raw: '21 April 1644', ...bundet }),
      row({ person_id: 1198, fact_id: 11983, faktatype: 'død', date_raw: '21 Juli 1708', date_min: '1708-01-01', ...bundet }),
    ];
  })(),
], {
  udgaveForPersonRaekke: { '255': '1', '392': '1', '1198': '3' },
  fritekstKilde: { '39200': ['Dansk Adels Aarbog – DAA 1939'] },
}));

const RELATIV_FRI = ['navn', 'tilnavn'];
const linje = (v: UdgaveFaktaVisning, type: string) => v.linjer.filter((l) => l.faktatype === type);

describe('byggUdgaveFakta', () => {
  it('Conrad: 2018-20 viser bøgernes ord med noter', () => {
    const v = byggUdgaveFakta(conrad, '1');
    const [navn, ...flereNavne] = linje(v, 'navn');
    expect(flereNavne).toEqual([]);
    expect(navn.vaerdi).toBe('Conrad de Reventlow');
    expect(navn.noter).toEqual([{ art: 'skriver', udgave: D39, vaerdier: ['Conrad Reventlow'] }]);
    // redaktionens valg ses kun i navnet øverst, ikke som »andet udsagn« i fakta-blokken (§5.2)
    expect(navn.andre.map((a) => a.value)).not.toContain('Conrad');
    expect(navn.andre).toEqual([]);

    const titler = linje(v, 'titel');
    expect(titler).toHaveLength(1);
    expect(titler[0].kilder.map((k) => k.label).sort()).toEqual(['DAA 2018-20, s. 137 · III-58', 'DAA 2018-20, s. 201-202 · V-1']);
    expect(titler[0].noter).toEqual([{ art: 'enig', udgave: D39 }]);

    expect(linje(v, 'fødsel').map((l) => l.noter)).toEqual([[{ art: 'enig', udgave: D39 }]]);
    expect(linje(v, 'død').map((l) => l.noter)).toEqual([[{ art: 'enig', udgave: D39 }]]);
    expect(v.kunI).toEqual([]);
    expect(v.linjer.map((l) => l.faktatype)).toEqual(['navn', 'fødsel', 'titel', 'død']);
  });

  it("Conrad: 1939 viser 1939's ord og 2018-20 som note", () => {
    const v = byggUdgaveFakta(conrad, '3');
    const navn = linje(v, 'navn');
    expect(navn).toHaveLength(1);
    expect(navn[0].vaerdi).toBe('Conrad Reventlow');
    expect(navn[0].noter).toEqual([{ art: 'skriver', udgave: D18, vaerdier: ['Conrad de Reventlow'] }]);
    const labels = v.linjer.flatMap((l) => [...l.kilder.map((k) => k.label), ...l.andre.map((a) => a.source.label)]);
    expect(labels.length).toBeGreaterThan(0);
    expect(labels.some((l) => l.includes('record-'))).toBe(false);
    expect(linje(v, 'titel').map((l) => l.noter)).toEqual([[{ art: 'enig', udgave: D18 }]]);
    expect(v.kunI).toEqual([]);
  });

  it('OCR-rettelse med fritekst for samme udgave vises som udgavens egen', () => {
    const inp = fixture('OCR', input([
      tekst({ person_id: 1073, fact_id: 10730, faktatype: 'navn', assertion_id: 107301, chosen: false,
        vaerdi_tekst: 'Ditlev Chriftian', source_id: 3, source_label: 'DAA 1939', record_ref: 'rec-1073',
        record_label: 'record-11111111-2222-3333-4444-555555555555', citation_label: 'DAA 1939, s. 521' }),
      tekst({ person_id: 1073, fact_id: 10730, faktatype: 'navn', assertion_id: 107302, chosen: true,
        vaerdi_tekst: 'Ditlev Christian', source_id: null, source_label: null }),
      tekst({ person_id: 73, fact_id: 730, faktatype: 'navn', vaerdi_tekst: 'Ditlev Christian' }),
    ], {
      udgaveForPersonRaekke: { '1073': '3', '73': '1' },
      fritekstKilde: { '107302': ['Dansk Adels Aarbog – DAA 1939, 521'] },
    }));
    const v = byggUdgaveFakta(inp, '3');
    expect(linje(v, 'navn').map((l) => l.vaerdi)).toEqual(['Ditlev Christian']);
    expect(linje(v, 'navn')[0].noter).toEqual([{ art: 'enig', udgave: D18 }]);
    expect(linje(v, 'navn')[0].andre.map((a) => a.value)).toEqual(['Ditlev Chriftian']);
  });

  it('redaktørfaktum uden udgaveegen påstand vises som i dag og uden noter', () => {
    const inp = fixture('redaktør alene', input([
      r18({ person_id: 5, faktatype: 'overhoved', vaerdi_tekst: 'Slægtens overhoved', date_raw: null, assertion_id: 5001,
        source_id: null, source_label: null }),
      r39({ person_id: 6, faktatype: 'overhoved', vaerdi_tekst: 'Overhoved', date_raw: null,
        record_ref: 'rec-6', citation_label: 'DAA 1939, s. 9' }),
    ], {
      udgaveForPersonRaekke: { '5': '1', '6': '3' },
      fritekstKilde: { '5001': ['(kilde mangler)'] },
    }), ['Slægtens overhoved']);
    const v = byggUdgaveFakta(inp, '1');
    const l = linje(v, 'overhoved');
    expect(l).toHaveLength(1);
    expect(l[0].vaerdi).toBe('Slægtens overhoved');
    expect(l[0].kilder).toEqual([{ kind: 'ingen', label: 'Kilde ikke registreret', recordRef: null }]);
    expect(l[0].noter).toEqual([]);
    // den anden udgaves egen værdi er ikke dækket af en note → kunI
    expect(v.kunI).toEqual([{ udgave: D39, faktatype: 'overhoved', vaerdier: ['Overhoved'], factIds: expect.any(Array) }]);
  });

  it('enkeltværdi: flere forskellige værdier i den anden udgave giver skriver a; b, aldrig ✓', () => {
    const inp = fixture('enkeltværdi', input([
      r18({ person_id: 10, date_raw: '1850' }),
      r39({ person_id: 11, date_raw: '1850' }),
      r39({ person_id: 12, date_raw: '1851' }),
    ], { udgaveForPersonRaekke: { '10': '1', '11': '3', '12': '3' } }));
    const v = byggUdgaveFakta(inp, '1');
    expect(linje(v, 'død').map((l) => l.noter)).toEqual([[{ art: 'skriver', udgave: D39, vaerdier: ['1850', '1851'] }]]);
    expect(v.kunI).toEqual([]);
    // omvendt: to linjer i 1939 (uenighed inden for udgaven), hver med sin note
    const w = byggUdgaveFakta(inp, '3');
    expect(linje(w, 'død').map((l) => [l.vaerdi, l.noter])).toEqual([
      ['1850', [{ art: 'enig', udgave: D18 }]],
      ['1851', [{ art: 'skriver', udgave: D18, vaerdier: ['1850'] }]],
    ]);
  });

  it('flerværdi: uparret titel går til kunI', () => {
    const inp = fixture('flerværdi', input([
      tekst({ person_id: 20, faktatype: 'titel', vaerdi_tekst: 'Greve' }),
      tekst({ person_id: 20, faktatype: 'titel', vaerdi_tekst: 'hvid ridder' }),
      tekst({ person_id: 21, faktatype: 'titel', vaerdi_tekst: 'greve', source_id: 3, source_label: 'DAA 1939' }),
      tekst({ person_id: 21, faktatype: 'titel', vaerdi_tekst: 'Kammerherre', source_id: 3, source_label: 'DAA 1939' }),
    ], { udgaveForPersonRaekke: { '20': '1', '21': '3' } }));
    const v = byggUdgaveFakta(inp, '1');
    expect(linje(v, 'titel').map((l) => [l.vaerdi, l.noter])).toEqual([
      ['Greve', [{ art: 'enig', udgave: D39 }]],
      ['hvid ridder', []],
    ]);
    expect(v.kunI).toEqual([{ udgave: D39, faktatype: 'titel', vaerdier: ['Kammerherre'], factIds: expect.any(Array) }]);
  });

  it('type kun i den anden udgave går til kunI', () => {
    const inp = fixture('kun i anden', input([
      r18({ person_id: 30, date_raw: '1850' }),
      r39({ person_id: 31, date_raw: '1850' }),
      r39({ person_id: 31, faktatype: 'begravelse', date_raw: null, vaerdi_tekst: 'Slesvig Domkirke' }),
      r39({ person_id: 31, faktatype: 'dekoration', date_raw: null, vaerdi_tekst: 'R.' }),
    ], { udgaveForPersonRaekke: { '30': '1', '31': '3' } }));
    const v = byggUdgaveFakta(inp, '1');
    expect(v.linjer.map((l) => l.faktatype)).toEqual(['død']);
    expect(v.kunI).toEqual([
      { udgave: D39, faktatype: 'dekoration', vaerdier: ['R.'], factIds: expect.any(Array) },
      { udgave: D39, faktatype: 'begravelse', vaerdier: ['Slesvig Domkirke'], factIds: expect.any(Array) },
    ]);
  });

  it('slukketEnighed gør enig til skriver for typen', () => {
    const rows = [
      r18({ person_id: 40, date_raw: '1850' }),
      tekst({ person_id: 40, faktatype: 'titel', vaerdi_tekst: 'Greve' }),
      tekst({ person_id: 40, faktatype: 'titel', vaerdi_tekst: 'hvid ridder' }),
      r39({ person_id: 41, date_raw: '1850' }),
      tekst({ person_id: 41, faktatype: 'titel', vaerdi_tekst: 'greve', source_id: 3, source_label: 'DAA 1939' }),
    ];
    const ext = { '40': '1', '41': '3' };
    fixture('slukket', input(rows, { udgaveForPersonRaekke: ext, slukketEnighed: new Set(['død', 'titel']) }));
    const foer = byggUdgaveFakta(input(rows, { udgaveForPersonRaekke: ext }), '1');
    expect(linje(foer, 'død')[0].noter).toEqual([{ art: 'enig', udgave: D39 }]);
    expect(linje(foer, 'titel').map((l) => l.noter)).toEqual([[{ art: 'enig', udgave: D39 }], []]);

    const doed = byggUdgaveFakta(input(rows, { udgaveForPersonRaekke: ext, slukketEnighed: new Set(['død']) }), '1');
    expect(linje(doed, 'død')[0].noter).toEqual([{ art: 'skriver', udgave: D39, vaerdier: ['1850'] }]);
    expect(linje(doed, 'titel')[0].noter).toEqual([{ art: 'enig', udgave: D39 }]);

    const titel = byggUdgaveFakta(input(rows, { udgaveForPersonRaekke: ext, slukketEnighed: new Set(['titel']) }), '1');
    expect(linje(titel, 'død')[0].noter).toEqual([{ art: 'enig', udgave: D39 }]);
    expect(linje(titel, 'titel').map((l) => l.noter)).toEqual([
      [{ art: 'skriver', udgave: D39, vaerdier: ['greve'] }],
      [{ art: 'skriver', udgave: D39, vaerdier: ['greve'] }],
    ]);
    expect(titel.kunI).toEqual([]);
  });

  it('redaktørfaktum i valgt udgave: den anden udgaves egen værdi går til kunI', () => {
    const inp = fixture('redaktør i valgt', input([
      r18({ person_id: 50, date_raw: '1708?', assertion_id: 5050, source_id: null, source_label: null }),
      r39({ person_id: 51, date_raw: '1708', record_ref: 'rec-51', citation_label: 'DAA 1939, s. 541' }),
    ], {
      udgaveForPersonRaekke: { '50': '1', '51': '3' },
      fritekstKilde: { '5050': ['(kilde mangler)'] },
    }), ['1708?']);
    const v = byggUdgaveFakta(inp, '1');
    expect(linje(v, 'død').map((l) => [l.vaerdi, l.noter])).toEqual([['1708?', []]]);
    expect(v.kunI).toEqual([{ udgave: D39, faktatype: 'død', vaerdier: ['1708'], factIds: expect.any(Array) }]);
    // Bevidst valg (spec §5.2 »indgår ikke i noter«): redaktørfaktummet nævnes ikke i 1939-visningen.
    const w = byggUdgaveFakta(inp, '3');
    expect(linje(w, 'død').map((l) => [l.vaerdi, l.noter])).toEqual([['1708', []]]);
    expect(w.kunI).toEqual([]);
  });

  it('fritekst: flere citationer med modstridende udgaver → ikke egen, uanset rækkefølge', () => {
    const lav = (pid: number, tekster: string[]) => {
      const valgt = tekst({ person_id: pid, fact_id: pid * 10, faktatype: 'navn', chosen: true, vaerdi_tekst: 'Rettet',
        source_id: null, source_label: null });
      const bundet = tekst({ person_id: pid, fact_id: pid * 10, faktatype: 'navn', chosen: false, vaerdi_tekst: 'Bogens',
        source_id: 3, source_label: 'DAA 1939', record_ref: `rec-${pid}`, citation_label: 'DAA 1939, s. 1' });
      return { rows: [valgt, bundet], fritekst: { [String(valgt.assertion_id)]: tekster } };
    };
    for (const tekster of [
      ['Dansk Adels Aarbog – DAA 1939', 'Dansk Adels Aarbog – DAA 2018-20'],
      ['Dansk Adels Aarbog – DAA 2018-20', 'Dansk Adels Aarbog – DAA 1939'],
      ['DAA 1939 og DAA 2018-20'],
      [],
    ]) {
      const { rows, fritekst } = lav(60, tekster);
      const inp = fixture(`fritekst ${tekster.join('|')}`, input(rows, { udgaveForPersonRaekke: { '60': '3' }, fritekstKilde: fritekst }));
      expect(linje(byggUdgaveFakta(inp, '3'), 'navn').map((l) => l.vaerdi)).toEqual(['Bogens']);
    }
    // og kontrol: samme udgave i alle tekster → egen
    const { rows, fritekst } = lav(61, ['Dansk Adels Aarbog – DAA 1939', 'DAA 1939, s. 4']);
    const ok = input(rows, { udgaveForPersonRaekke: { '61': '3' }, fritekstKilde: fritekst });
    expect(linje(byggUdgaveFakta(ok, '3'), 'navn').map((l) => l.vaerdi)).toEqual(['Rettet']);
  });

  it('ægtefælle uden ekstern nøgle får udgave fra citationerne', () => {
    const inp = fixture('ægtefælle', input([
      tekst({ person_id: 70, faktatype: 'navn', vaerdi_tekst: 'Anna Holck', source_id: 3, source_label: 'DAA 1939' }),
      r39({ person_id: 70, date_raw: '1801' }),
      // ikke-DAA-kilde gør ikke rækken flertydig
      r39({ person_id: 70, faktatype: 'begravelse', vaerdi_tekst: 'Roskilde', date_raw: null, source_id: 99, source_label: 'Kirkebog' }),
      tekst({ person_id: 71, faktatype: 'navn', vaerdi_tekst: 'Anna Holck' }),
    ], { udgaveForPersonRaekke: { '71': '1' } }), ['Roskilde']);
    expect(udgaveForRaekker(inp)).toEqual({ '70': '3', '71': '1' });
    const v = byggUdgaveFakta(inp, '1');
    expect(linje(v, 'navn').map((l) => l.noter)).toEqual([[{ art: 'enig', udgave: D39 }]]);
    // kirkebogens begravelse er ikke 1939's egne ord → hverken note eller kunI (vises i 1939-visningen som i dag)
    expect(v.kunI).toEqual([{ udgave: D39, faktatype: 'død', vaerdier: ['1801'], factIds: expect.any(Array) }]);
    const w = byggUdgaveFakta(inp, '3');
    expect(w.linjer.map((l) => [l.faktatype, l.vaerdi])).toEqual([['navn', 'Anna Holck'], ['død', '1801'], ['begravelse', 'Roskilde']]);
  });

  it('#389: kun bogens ord er udgavens egen tekst (udgavens_ord)', () => {
    const mk = (uo: boolean | undefined) => input([
      row({ person_id: 90, faktatype: 'død', date_raw: '1850', source_id: 1, source_label: 'DAA 2018-20' }),
      row({ person_id: 92, faktatype: 'død', date_raw: '1850', source_id: 3, source_label: 'DAA 1939',
        ...(uo === undefined ? {} : { udgavens_ord: uo }) }),
    ], { udgaveForPersonRaekke: { '90': '1', '92': '3' } });
    const noterFor = (uo: boolean | undefined) => linje(byggUdgaveFakta(mk(uo), '1'), 'død').flatMap((l) => l.noter);
    expect(noterFor(false)).toEqual([]);
    expect(noterFor(true)).toEqual([{ art: 'enig', udgave: D39 }]);
    expect(noterFor(undefined)).toEqual([{ art: 'enig', udgave: D39 }]);
    expect(erUdgavensOrd({ udgavens_ord: false })).toBe(false);
    expect(erUdgavensOrd({ udgavens_ord: null })).toBe(true);
    expect(erUdgavensOrd({})).toBe(true);
    // i 1939-visningen: redaktørens valg (1851) vs. 1939's udsagn (1850); kun bogens ord vises som udgavens egen
    const vis = (uo: boolean) => linje(byggUdgaveFakta(input([
      row({ person_id: 93, fact_id: 930, assertion_id: 931, faktatype: 'død', date_raw: '1851', source_id: null, source_label: null, chosen: true }),
      row({ person_id: 93, fact_id: 930, assertion_id: 932, faktatype: 'død', date_raw: '1850', source_id: 3, source_label: 'DAA 1939', chosen: false, udgavens_ord: uo }),
    ], { udgaveForPersonRaekke: { '93': '3' } }), '3'), 'død')[0];
    expect(vis(true).vaerdi).toBe('1850');
    expect(vis(false).vaerdi).toBe('1851');
    expect(vis(false).andre.map((x) => x.value)).toContain('1850');
  });

  it('#389: person uden ekstern nøgle placeres ikke i udgaven af en »min vurdering«-række', () => {
    const mk = (uo: boolean) => input([
      row({ person_id: 91, faktatype: 'navn', vaerdi_tekst: 'Ib', date_raw: null, source_id: 3, source_label: 'DAA 1939', udgavens_ord: uo }),
    ]);
    expect(udgaveForRaekker(mk(false))).toEqual({ '91': null });
    expect(udgaveForRaekker(mk(true))).toEqual({ '91': '3' });
  });

  it('række med citationer til to udgaver vises i alle og indgår ikke i noter', () => {
    const inp = fixture('to udgaver', input([
      tekst({ person_id: 80, faktatype: 'navn', vaerdi_tekst: 'Sophie' }),
      r39({ person_id: 80, date_raw: '1800' }),
      r18({ person_id: 81, date_raw: '1801' }),
      r39({ person_id: 82, faktatype: 'begravelse', date_raw: null, vaerdi_tekst: 'Vor Frue' }),
      r18({ person_id: 83, faktatype: 'begravelse', date_raw: null, vaerdi_tekst: 'X' }),
    ], { udgaveForPersonRaekke: { '81': '1', '82': '3' } }));
    // 83 citerer kun 2018-20 → udgave 1; 80 citerer begge → null
    expect(udgaveForRaekker(inp)).toEqual({ '80': null, '81': '1', '82': '3', '83': '1' });
    const v = byggUdgaveFakta(inp, '1');
    expect(linje(v, 'navn').map((l) => [l.vaerdi, l.noter])).toEqual([['Sophie', []]]);
    // 80's død 1800 (fra 1939-citation) bekræfter/modsiger ikke 81's 1801
    expect(linje(v, 'død').map((l) => [l.vaerdi, l.noter])).toEqual([['1800', []], ['1801', []]]);
    expect(v.kunI).toEqual([]);
    const w = byggUdgaveFakta(inp, '3');
    expect(linje(w, 'navn').map((l) => [l.vaerdi, l.noter])).toEqual([['Sophie', []]]);
    expect(linje(w, 'død').map((l) => [l.vaerdi, l.noter])).toEqual([['1800', []]]);
    expect(w.kunI).toEqual([{ udgave: D18, faktatype: 'død', vaerdier: ['1801'], factIds: expect.any(Array) }]);
    expect(linje(w, 'begravelse').map((l) => l.noter)).toEqual([[{ art: 'skriver', udgave: D18, vaerdier: ['X'] }]]);
  });

  it('omstridt uden valgt påstand: alle udsagn som skriver i den anden udgave', () => {
    const inp = fixture('omstridt', input([
      r18({ person_id: 90, date_raw: '1850' }),
      tekst({ person_id: 90, faktatype: 'titel', vaerdi_tekst: 'Greve' }),
      r39({ person_id: 91, fact_id: 910, conclusion_status: 'omstridt', chosen: false, date_raw: '1850' }),
      r39({ person_id: 91, fact_id: 910, conclusion_status: 'omstridt', chosen: false, date_raw: '1851' }),
      tekst({ person_id: 91, fact_id: 911, faktatype: 'titel', conclusion_status: 'omstridt', chosen: false,
        vaerdi_tekst: 'Greve', source_id: 3, source_label: 'DAA 1939' }),
    ], { udgaveForPersonRaekke: { '90': '1', '91': '3' } }));
    const v = byggUdgaveFakta(inp, '1');
    expect(linje(v, 'død')[0].noter).toEqual([{ art: 'skriver', udgave: D39, vaerdier: ['1850', '1851'] }]);
    // flerværdi: et omstridt udsagn parres aldrig som ✓ — det står under »Kun i«
    expect(linje(v, 'titel')[0].noter).toEqual([]);
    expect(v.kunI).toEqual([{ udgave: D39, faktatype: 'titel', vaerdier: ['Greve'], factIds: expect.any(Array) }]);

    const w = byggUdgaveFakta(inp, '3');
    const d = linje(w, 'død');
    expect(d).toHaveLength(1);
    expect(d[0].omstridt).toBe(true);
    expect(d[0].vaerdi).toBe('');
    expect(d[0].kilder).toEqual([]);
    expect(d[0].andre.map((a) => a.value)).toEqual(['1850', '1851']);
    expect(d[0].noter).toEqual([]);
    expect(w.kunI).toEqual([
      { udgave: D18, faktatype: 'titel', vaerdier: ['Greve'], factIds: expect.any(Array) },
      { udgave: D18, faktatype: 'død', vaerdier: ['1850'], factIds: expect.any(Array) },
    ]);
  });

  it('to poster med samme etiket men forskellig recordRef er to kilder; samme recordRef er én', () => {
    const a = r18({ person_id: 100, record_ref: 'rec-a', citation_label: 'DAA 2018-20, s. 12', record_label: 'V-1' });
    const b = r18({ person_id: 100, record_ref: 'rec-b', citation_label: 'DAA 2018-20, s. 12', record_label: 'V-1', assertion_id: 2 });
    const to = byggUdgaveFakta(input([a, b], { udgaveForPersonRaekke: { '100': '1' } }), '1');
    expect(to.linjer[0].kilder).toHaveLength(2);
    const en = byggUdgaveFakta(input([a, { ...a, assertion_id: 3 }], { udgaveForPersonRaekke: { '100': '1' } }), '1');
    expect(en.linjer[0].kilder).toHaveLength(1);
  });

  it('ubundne fakta (recordRef null) med samme label foldes stadig til én kilde', () => {
    const a = r18({ person_id: 100, side: '12', assertion_id: 1 });
    const b = r18({ person_id: 100, side: '12', assertion_id: 2 });
    const v = byggUdgaveFakta(input([a, b], { udgaveForPersonRaekke: { '100': '1' } }), '1');
    expect(v.linjer[0].kilder).toHaveLength(1);
  });

  it("samme række fra flere medlems-id'er tælles én gang", () => {
    const a = r18({ person_id: 100, date_raw: '1850', side: '12' });
    const b = r39({ person_id: 101, date_raw: '1851' });
    const inp = fixture('dubletter', input([a, { ...a }, b, { ...b }], { udgaveForPersonRaekke: { '100': '1', '101': '3' } }));
    const v = byggUdgaveFakta(inp, '1');
    expect(v.linjer).toHaveLength(1);
    expect(v.linjer[0].kilder).toHaveLength(1);
    expect(v.linjer[0].andre).toEqual([]);
    expect(v.linjer[0].noter).toEqual([{ art: 'skriver', udgave: D39, vaerdier: ['1851'] }]);
  });

  it('én udgave: ingen noter, dubletter lagt sammen', () => {
    const inp = fixture('én udgave', input([
      r18({ person_id: 110, date_raw: '21. juli 1708', side: '137' }),
      r18({ person_id: 111, date_raw: '21 Juli 1708', side: '201' }),
      tekst({ person_id: 110, faktatype: 'titel', vaerdi_tekst: 'Greve', side: '137' }),
      tekst({ person_id: 111, faktatype: 'titel', vaerdi_tekst: 'greve', side: '201' }),
      tekst({ person_id: 111, faktatype: 'titel', vaerdi_tekst: 'hvid ridder', side: '201' }),
    ], { udgaveForPersonRaekke: { '110': '1', '111': '1' } }));
    expect(udgaverMedFakta(inp)).toEqual(['1']);
    const v = byggUdgaveFakta(inp, '1');
    expect(v.linjer.map((l) => [l.faktatype, l.vaerdi, l.kilder.map((k) => k.label)])).toEqual([
      ['titel', 'Greve', ['DAA 2018-20, s. 137', 'DAA 2018-20, s. 201']],
      ['titel', 'hvid ridder', ['DAA 2018-20, s. 201']],
      ['død', '21. juli 1708', ['DAA 2018-20, s. 137', 'DAA 2018-20, s. 201']],
    ]);
    expect(v.linjer.every((l) => l.noter.length === 0)).toBe(true);
    expect(v.kunI).toEqual([]);
    // valgt = null: samme billede
    expect(byggUdgaveFakta(inp, null)).toEqual(v);
  });

  it('tomt udgaveegent alternativ sluger ikke redaktørens valg', () => {
    const inp = fixture('tomt alternativ', input([
      r39({ person_id: 130, fact_id: 1300, faktatype: 'begravelse', date_raw: null, vaerdi_tekst: '—', chosen: false,
        record_ref: 'rec-130', citation_label: 'DAA 1939, s. 7' }),
      r39({ person_id: 130, fact_id: 1300, faktatype: 'begravelse', date_raw: null, vaerdi_tekst: 'Vor Frue Kirke',
        chosen: true, assertion_id: 13002, source_id: null, source_label: null }),
      r18({ person_id: 131, faktatype: 'begravelse', date_raw: null, vaerdi_tekst: 'Vor Frue Kirke' }),
    ], {
      udgaveForPersonRaekke: { '130': '3', '131': '1' },
      fritekstKilde: { '13002': ['(kilde mangler)'] },
    }), ['Vor Frue Kirke@3']);
    const v = byggUdgaveFakta(inp, '3');
    expect(linje(v, 'begravelse').map((l) => [l.vaerdi, l.noter])).toEqual([['Vor Frue Kirke', []]]);
    expect(v.kunI).toEqual([{ udgave: D18, faktatype: 'begravelse', vaerdier: ['Vor Frue Kirke'], factIds: expect.any(Array) }]);
  });

  it('binding til en anden udgaves post gør ikke påstanden til udgavens egen (ingen selvbekræftelse)', () => {
    const bundet39 = { source_id: 3, source_label: 'DAA 1939', record_ref: 'rec-39', citation_label: 'DAA 1939, s. 5' };
    const inp = fixture('binding til anden udgave', input([
      r18({ person_id: 140, date_raw: '1708', ...bundet39 }),
      r39({ person_id: 141, date_raw: '1708', ...bundet39 }),
    ], { udgaveForPersonRaekke: { '140': '1', '141': '3' } }), ['1708@1']);
    const v = byggUdgaveFakta(inp, '3');
    expect(linje(v, 'død').map((l) => [l.vaerdi, l.noter])).toEqual([['1708', []]]);
    expect(v.kunI).toEqual([]);
    const w = byggUdgaveFakta(inp, '1');
    expect(linje(w, 'død').map((l) => [l.vaerdi, l.noter])).toEqual([['1708', []]]);
    expect(w.kunI).toEqual([{ udgave: D39, faktatype: 'død', vaerdier: ['1708'], factIds: expect.any(Array) }]);
  });

  it('tomt valg skjuler ikke udgavens andre udsagn', () => {
    const inp = fixture('tomt valg', input([
      r18({ person_id: 150, fact_id: 1500, faktatype: 'begravelse', date_raw: null, vaerdi_tekst: '—', chosen: true,
        record_ref: 'rec-150', citation_label: 'DAA 2018-20, s. 3' }),
      r18({ person_id: 150, fact_id: 1500, faktatype: 'begravelse', date_raw: null, vaerdi_tekst: 'Vor Frue', chosen: false }),
      // et udsagn med citation til 1939 på 2018-20-rækken: vises, men er ikke 2018-20's ord
      r18({ person_id: 150, fact_id: 1500, faktatype: 'begravelse', date_raw: null, vaerdi_tekst: 'Domkirken', chosen: false,
        source_id: 3, source_label: 'DAA 1939' }),
      r39({ person_id: 151, faktatype: 'begravelse', date_raw: null, vaerdi_tekst: 'Vor Frue' }),
    ], { udgaveForPersonRaekke: { '150': '1', '151': '3' } }), ['Domkirken@1']);
    const v = byggUdgaveFakta(inp, '1');
    const b = linje(v, 'begravelse');
    expect(b).toHaveLength(1);
    expect(b[0].vaerdi).toBe('');
    expect(b[0].kilder).toEqual([]);
    expect(b[0].andre.map((a) => a.value)).toEqual(['Vor Frue', 'Domkirken']);
    expect(b[0].noter).toEqual([]);
    expect(v.kunI).toEqual([{ udgave: D39, faktatype: 'begravelse', vaerdier: ['Vor Frue'], factIds: expect.any(Array) }]);
    // fra 1939: 2018-20's egne udsagn som »skriver«, aldrig ✓ — og ikke det 1939-citerede »Domkirken«
    const w = byggUdgaveFakta(inp, '3');
    expect(linje(w, 'begravelse').map((l) => [l.vaerdi, l.noter])).toEqual([
      ['Vor Frue', [{ art: 'skriver', udgave: D18, vaerdier: ['Vor Frue'] }]],
    ]);
    expect(w.kunI).toEqual([]);
  });

  it('tom værdi giver hverken linje, note eller kunI', () => {
    const inp = fixture('tom værdi', input([
      r18({ person_id: 120, faktatype: 'begravelse', vaerdi_tekst: '—', date_raw: null }),
      r18({ person_id: 120, faktatype: 'dødsårsag', vaerdi_tekst: ' .; ', date_raw: null }),
      r18({ person_id: 120, faktatype: 'dåb', vaerdi_tekst: null, date_raw: null }),
      r39({ person_id: 121, faktatype: 'begravelse', vaerdi_tekst: '—', date_raw: null }),
      r39({ person_id: 121, faktatype: 'dødsårsag', vaerdi_tekst: 'Kopper', date_raw: null }),
      r18({ person_id: 120, faktatype: 'forældrefamilie', vaerdi_tekst: 'X', date_raw: null }),
    ], { udgaveForPersonRaekke: { '120': '1', '121': '3' } }));
    const v = byggUdgaveFakta(inp, '1');
    expect(v.linjer).toEqual([]);
    // 2018-20's tomme dødsårsag dækker ikke 1939's »Kopper«
    expect(v.kunI).toEqual([{ udgave: D39, faktatype: 'dødsårsag', vaerdier: ['Kopper'], factIds: expect.any(Array) }]);
    const w = byggUdgaveFakta(inp, '3');
    expect(w.linjer.map((l) => [l.faktatype, l.noter])).toEqual([['dødsårsag', []]]);
    expect(w.kunI).toEqual([]);
    expect(udgaverMedFakta(inp)).toEqual(['3']);
  });

  it('udgaverMedFakta: udgaver med viste fakta, nyeste først', () => {
    expect(udgaverMedFakta(conrad)).toEqual(['1', '3']);
  });

  it('valgt = null: alle rækker som én udgave uden noter', () => {
    const v = byggUdgaveFakta(conrad, null);
    expect(v.kunI).toEqual([]);
    expect(v.linjer.every((l) => l.noter.length === 0)).toBe(true);
    // valgt påstand som i dag; ens værdier på tværs lagt sammen
    expect(linje(v, 'navn').map((l) => l.vaerdi)).toEqual(['Conrad', 'Conrad Reventlow']);
    expect(linje(v, 'titel')).toHaveLength(1);
    expect(linje(v, 'titel')[0].kilder).toHaveLength(3);
  });

  // ---- relative datoer (spec §5.4a, afgørelse 12) ----
  const ext2 = (a: number, b: number) => ({ [String(a)]: '1', [String(b)]: '3' });

  it('dåb s.m. vises opløst ud fra fødslen', () => {
    const inp = fixture('relativ dåb', input([
      r18({ person_id: 200, faktatype: 'fødsel', date_raw: '* 21. april 1644' }),
      r18({ person_id: 200, faktatype: 'dåb', date_raw: '29. s.m.' }),
      r18({ person_id: 200, faktatype: 'død', date_raw: '21. juli 1708' }),
      r18({ person_id: 200, faktatype: 'begravelse', vaerdi_tekst: 'begr. 30. s.m. i Slesvig Domkirke', date_raw: null }),
      r39({ person_id: 201, faktatype: 'fødsel', date_raw: '21 April 1644' }),
      r39({ person_id: 201, faktatype: 'dåb', date_raw: '29 s. M.' }),
      r39({ person_id: 201, faktatype: 'død', date_raw: '21 Juli 1708' }),
      r39({ person_id: 201, faktatype: 'begravelse', vaerdi_tekst: 'begr. 30. Juli 1708 i Slesvig Domkirke', date_raw: null }),
    ], { udgaveForPersonRaekke: ext2(200, 201) }));
    const v = byggUdgaveFakta(inp, '1');
    expect(linje(v, 'fødsel').map((l) => [l.vaerdi, l.noter])).toEqual([['21. april 1644', [{ art: 'enig', udgave: D39 }]]]);
    expect(linje(v, 'dåb').map((l) => [l.vaerdi, l.noter])).toEqual([['29. april 1644', [{ art: 'enig', udgave: D39 }]]]);
    // resten af bogens ord bevares; begravelse opløses ud fra døden
    expect(linje(v, 'begravelse').map((l) => [l.vaerdi, l.noter]))
      .toEqual([['begr. 30. juli 1708 i Slesvig Domkirke', [{ art: 'enig', udgave: D39 }]]]);
    expect(v.kunI).toEqual([]);
    const w = byggUdgaveFakta(inp, '3');
    expect(linje(w, 'dåb').map((l) => [l.vaerdi, l.noter])).toEqual([['29. april 1644', [{ art: 'enig', udgave: D18 }]]]);
    // uden udgaver (valgt = null) opløses også ud fra samme personrække — og de opløste værdier lægges sammen
    expect(linje(byggUdgaveFakta(inp, null), 'dåb').map((l) => [l.vaerdi, l.kilder.length])).toEqual([['29. april 1644', 2]]);
  });

  it('ens relativ tekst men forskellig fødselsmåned giver skriver, ikke ✓', () => {
    const inp = fixture('relativ dåb, forskellig måned', input([
      r18({ person_id: 210, faktatype: 'fødsel', date_raw: '21. april 1644' }),
      r18({ person_id: 210, faktatype: 'dåb', date_raw: '29. s.m.' }),
      r39({ person_id: 211, faktatype: 'fødsel', date_raw: '21. maj 1644' }),
      r39({ person_id: 211, faktatype: 'dåb', date_raw: '29. s.m.' }),
    ], { udgaveForPersonRaekke: ext2(210, 211) }));
    const v = byggUdgaveFakta(inp, '1');
    expect(linje(v, 'dåb').map((l) => [l.vaerdi, l.noter]))
      .toEqual([['29. april 1644', [{ art: 'skriver', udgave: D39, vaerdier: ['29. maj 1644'] }]]]);
    const w = byggUdgaveFakta(inp, '3');
    expect(linje(w, 'dåb').map((l) => [l.vaerdi, l.noter]))
      .toEqual([['29. maj 1644', [{ art: 'skriver', udgave: D18, vaerdier: ['29. april 1644'] }]]]);
  });

  it('uopløselig relativ dato vises som bogens tekst og giver aldrig ✓', () => {
    // begge uopløselige (fødslen mangler måned) med ens tekst
    const inp = fixture('relativ dåb, uopløselig', input([
      r18({ person_id: 220, faktatype: 'fødsel', date_raw: '1644' }),
      r18({ person_id: 220, faktatype: 'dåb', date_raw: '29. s.m.' }),
      r39({ person_id: 221, faktatype: 'fødsel', date_raw: '1644' }),
      r39({ person_id: 221, faktatype: 'dåb', date_raw: '29. s.m.' }),
    ], { udgaveForPersonRaekke: ext2(220, 221) }));
    for (const [valgt, anden] of [['1', D39], ['3', D18]] as const) {
      const v = byggUdgaveFakta(inp, valgt);
      expect(linje(v, 'dåb').map((l) => [l.vaerdi, l.noter])).toEqual([['29. s.m.', [{ art: 'skriver', udgave: anden, vaerdier: ['29. s.m.'] }]]]);
    }
    // uopløselig mod opløst — i begge retninger skriver; og en usikker reference opløses ikke
    const blandet = fixture('relativ dåb, én side uopløselig', input([
      r18({ person_id: 230, faktatype: 'dåb', date_raw: '29. s.m.' }),
      r18({ person_id: 230, faktatype: 'begravelse', vaerdi_tekst: '6. aug. s.å.', date_raw: null }),
      r18({ person_id: 230, faktatype: 'død', date_raw: 'ca. 1700' }),
      r39({ person_id: 231, faktatype: 'fødsel', date_raw: '21. april 1644' }),
      r39({ person_id: 231, faktatype: 'dåb', date_raw: '29. s.m.' }),
      r39({ person_id: 231, faktatype: 'begravelse', vaerdi_tekst: '6. aug. 1700', date_raw: null }),
      r39({ person_id: 231, faktatype: 'død', date_raw: 'ca. 1700' }),
    ], { udgaveForPersonRaekke: ext2(230, 231) }));
    const v = byggUdgaveFakta(blandet, '1');
    expect(linje(v, 'dåb').map((l) => [l.vaerdi, l.noter])).toEqual([['29. s.m.', [{ art: 'skriver', udgave: D39, vaerdier: ['29. april 1644'] }]]]);
    expect(linje(v, 'begravelse').map((l) => [l.vaerdi, l.noter])).toEqual([['6. aug. s.å.', [{ art: 'skriver', udgave: D39, vaerdier: ['6. aug. 1700'] }]]]);
    const w = byggUdgaveFakta(blandet, '3');
    expect(linje(w, 'dåb').map((l) => [l.vaerdi, l.noter])).toEqual([['29. april 1644', [{ art: 'skriver', udgave: D18, vaerdier: ['29. s.m.'] }]]]);
    expect(linje(w, 'begravelse').map((l) => [l.vaerdi, l.noter])).toEqual([['6. aug. 1700', [{ art: 'skriver', udgave: D18, vaerdier: ['6. aug. s.å.'] }]]]);
    // en dåb, der opløst ville ligge før fødslen, vises som bogens tekst
    const foerFoedsel = fixture('relativ dåb før fødslen', input([
      r18({ person_id: 235, faktatype: 'fødsel', date_raw: '28. nov. 1883' }),
      r18({ person_id: 235, faktatype: 'dåb', date_raw: '25. juli s.å.' }),
      r39({ person_id: 236, faktatype: 'fødsel', date_raw: '28. nov. 1883' }),
      r39({ person_id: 236, faktatype: 'dåb', date_raw: '25. juli s.å.' }),
    ], { udgaveForPersonRaekke: ext2(235, 236) }));
    expect(linje(byggUdgaveFakta(foerFoedsel, '1'), 'dåb').map((l) => [l.vaerdi, l.noter]))
      .toEqual([['25. juli s.å.', [{ art: 'skriver', udgave: D39, vaerdier: ['25. juli s.å.'] }]]]);
    // to rækker i samme udgave med ens uopløselig tekst lægges ikke sammen (betydningen kan være forskellig)
    const samme = fixture('relativ dåb, to rækker i samme udgave', input([
      r18({ person_id: 240, faktatype: 'dåb', date_raw: '29. s.m.' }),
      r18({ person_id: 241, faktatype: 'dåb', date_raw: '29. s.m.' }),
    ], { udgaveForPersonRaekke: { '240': '1', '241': '1' } }));
    expect(linje(byggUdgaveFakta(samme, '1'), 'dåb').map((l) => l.vaerdi)).toEqual(['29. s.m.', '29. s.m.']);
  });

  it('bisættelse med s.å. opløses mod døden i samme udgave', () => {
    const inp = input([
      r18({ person_id: 242, faktatype: 'død', date_raw: '2. jan. 1790' }),
      r18({ person_id: 242, faktatype: 'bisættelse', date_raw: 'bisat 7. febr. s.å.' }),
    ], { udgaveForPersonRaekke: { '242': '1' } });
    expect(linje(byggUdgaveFakta(inp, '1'), 'bisættelse').map((l) => l.vaerdi)).toEqual(['bisat 7. feb. 1790']);
  });

  it('død med s.å. giver aldrig ✓', () => {
    const inp = fixture('relativ død, titel, dekoration', input([
      r18({ person_id: 250, faktatype: 'fødsel', date_raw: '3. maj 1700' }),
      r18({ person_id: 250, faktatype: 'død', date_raw: '9. juni s.å.' }),
      tekst({ person_id: 250, faktatype: 'titel', vaerdi_tekst: 'kammerjunker s.å.' }),
      tekst({ person_id: 250, faktatype: 'dekoration', vaerdi_tekst: 'R. s.d.' }),
      r39({ person_id: 251, faktatype: 'fødsel', date_raw: '3. maj 1700' }),
      r39({ person_id: 251, faktatype: 'død', date_raw: '9. juni s.å.' }),
      tekst({ person_id: 251, faktatype: 'titel', vaerdi_tekst: 'kammerjunker s.å.', source_id: 3, source_label: 'DAA 1939' }),
      tekst({ person_id: 251, faktatype: 'dekoration', vaerdi_tekst: 'R. s.d.', source_id: 3, source_label: 'DAA 1939' }),
    ], { udgaveForPersonRaekke: ext2(250, 251) }));
    // latent (0 på stand-in): en relativ fødsel med ens tekst giver heller ikke ✓
    const foedsel = fixture('relativ fødsel', input([
      r18({ person_id: 252, faktatype: 'fødsel', date_raw: '2. s.m.' }),
      r39({ person_id: 253, faktatype: 'fødsel', date_raw: '2. s.m.' }),
    ], { udgaveForPersonRaekke: ext2(252, 253) }));
    expect(linje(byggUdgaveFakta(foedsel, '1'), 'fødsel').map((l) => l.noter))
      .toEqual([[{ art: 'skriver', udgave: D39, vaerdier: ['2. s.m.'] }]]);
    for (const [valgt, anden] of [['1', D39], ['3', D18]] as const) {
      const v = byggUdgaveFakta(inp, valgt);
      // død opløses ikke (referencen er ikke fødslen)
      expect(linje(v, 'død').map((l) => [l.vaerdi, l.noter])).toEqual([['9. juni s.å.', [{ art: 'skriver', udgave: anden, vaerdier: ['9. juni s.å.'] }]]]);
      // titel/dekoration er flerværdi: ingen note, den andens værdi står under »Kun i«
      expect(linje(v, 'titel').map((l) => [l.vaerdi, l.noter])).toEqual([['kammerjunker s.å.', []]]);
      expect(linje(v, 'dekoration').map((l) => [l.vaerdi, l.noter])).toEqual([['R. s.d.', []]]);
      expect(v.kunI).toEqual([
        { udgave: anden, faktatype: 'titel', vaerdier: ['kammerjunker s.å.'], factIds: expect.any(Array) },
        { udgave: anden, faktatype: 'dekoration', vaerdier: ['R. s.d.'], factIds: expect.any(Array) },
      ]);
    }
  });

  it('dobbelt værdi efter opløsning vises én gang; hver del opløses for sig (spec §5.8)', () => {
    const inp = fixture('relativ dåb, dobbelt værdi', input([
      r18({ person_id: 280, faktatype: 'fødsel', vaerdi_tekst: '12. jan. 1922 i København', date_raw: '12. jan. 1922' }),
      r18({ person_id: 280, faktatype: 'dåb', vaerdi_tekst: 'hjemmedøbt 10. febr. s.å.', date_raw: '10. febr. 1922' }),
      r18({ person_id: 280, faktatype: 'død', date_raw: '22. nov. 1922' }),
      // et relativt datofelt, der står ordret i en tekst med flere datoer (#478)
      r18({ person_id: 280, faktatype: 'begravelse', vaerdi_tekst: 'bisat 27. s.m., begravet 19. sept. 1924', date_raw: '27. s.m.' }),
      r39({ person_id: 281, faktatype: 'fødsel', date_raw: '12. jan. 1922' }),
      r39({ person_id: 281, faktatype: 'dåb', vaerdi_tekst: 'hjemmedøbt 10. febr. 1922', date_raw: null }),
    ], { udgaveForPersonRaekke: ext2(280, 281) }));
    const v = byggUdgaveFakta(inp, '1');
    // afgørelse 13 revideret 2026-11-24: datoen står ordret i teksten → vises én gang
    expect(linje(v, 'fødsel').map((l) => l.vaerdi)).toEqual(['12. jan. 1922 i København']);
    // teksten opløses for sig; derefter er datofeltet dobbelt
    expect(linje(v, 'dåb').map((l) => [l.vaerdi, l.noter])).toEqual([['hjemmedøbt 10. feb. 1922', [{ art: 'enig', udgave: D39 }]]]);
    // datofeltet står ordret i teksten → intet selvstændigt led (#478); teksten opløses for sig
    expect(linje(v, 'begravelse').map((l) => l.vaerdi)).toEqual(['bisat 27. nov. 1922, begravet 19. sept. 1924']);
    // C3: en tekst med en sikker dato og et relativt datofelt — datofeltet kan henvise til tekstens dato
    const tekstDato = input([
      r18({ person_id: 283, faktatype: 'fødsel', date_raw: '12. jan. 1922' }),
      r18({ person_id: 283, faktatype: 'dåb', vaerdi_tekst: 'hjemmedøbt 10. febr. 1922', date_raw: '10. febr. s.å.' }),
    ], { udgaveForPersonRaekke: { '283': '1' } });
    expect(linje(byggUdgaveFakta(tekstDato, '1'), 'dåb').map((l) => l.vaerdi)).toEqual(['hjemmedøbt 10. feb. 1922, 10. febr. s.å.']);
    // kan én del ikke opløses (»s.d.« efter bisættelsen), vises hele værdien som bogens tekst
    const halv = input([
      r18({ person_id: 282, faktatype: 'død', date_raw: '1. april 1928' }),
      r18({ person_id: 282, faktatype: 'begravelse', vaerdi_tekst: 'bisat 6. s.m. og begravet s.d.', date_raw: '6. april s.å.' }),
    ], { udgaveForPersonRaekke: { '282': '1' } });
    // date_raw alene kunne opløses (»6. april 1928«), men det må ikke stå ved siden af det uopløste »s.d.«
    expect(linje(byggUdgaveFakta(halv, '1'), 'begravelse').map((l) => l.vaerdi))
      .toEqual(['bisat 6. s.m. og begravet s.d., 6. april s.å.']);
  });

  it('relativeDatoer (måling): viste relative værdier med udgave, opløsning og reference', () => {
    const inp = input([
      r18({ person_id: 270, faktatype: 'fødsel', date_raw: '21. april 1644' }),
      r18({ person_id: 270, faktatype: 'dåb', date_raw: '29. s.m.' }),
      r18({ person_id: 270, faktatype: 'død', date_raw: '9. juni s.å.' }),
      r39({ person_id: 271, faktatype: 'begravelse', vaerdi_tekst: '6. aug. s.å.', date_raw: null }),
      r39({ person_id: 272, faktatype: 'fødsel', date_raw: '21. april 1644' }),
      r39({ person_id: 272, faktatype: 'fødsel', date_raw: '3. maj 1645' }),
      r39({ person_id: 272, faktatype: 'dåb', date_raw: '29. s.m.' }),
      r39({ person_id: 272, faktatype: 'død', date_raw: '31. marts 1928' }),
      r39({ person_id: 272, faktatype: 'begravelse', vaerdi_tekst: 'bisat 5. april s.å.', date_raw: 's.d.' }),
    ], { udgaveForPersonRaekke: { ...ext2(270, 271), '272': '3' } });
    expect(relativeDatoer(inp).map(({ factId: _f, bogensTekst: _b, vist: _v, foerReference: _r, ...x }) => x)).toEqual([
      { faktatype: 'dåb', udgave: '1', oploest: true, reference: '21. april 1644', referenceFlertydig: false, kaedebrud: false },
      { faktatype: 'dåb', udgave: '3', oploest: false, reference: null, referenceFlertydig: true, kaedebrud: false },
      { faktatype: 'død', udgave: '1', oploest: false, reference: null, referenceFlertydig: false, kaedebrud: false },
      { faktatype: 'begravelse', udgave: '3', oploest: false, reference: null, referenceFlertydig: false, kaedebrud: false },
      { faktatype: 'begravelse', udgave: '3', oploest: false, reference: '31. marts 1928', referenceFlertydig: false, kaedebrud: true },
    ]);
  });

  it('navn med initialer, der ligner en relativ dato, kan stadig give ✓', () => {
    const inp = fixture('navn med initialer', input([
      tekst({ person_id: 260, faktatype: 'navn', vaerdi_tekst: 'Hans s. A. Reventlow' }),
      tekst({ person_id: 261, faktatype: 'navn', vaerdi_tekst: 'Hans s. A. Reventlow', source_id: 3, source_label: 'DAA 1939' }),
    ], { udgaveForPersonRaekke: ext2(260, 261) }));
    expect(linje(byggUdgaveFakta(inp, '1'), 'navn')[0].noter).toEqual([{ art: 'enig', udgave: D39 }]);
  });

  // ---- slutrettelser (final review 6e-1): ved tvivl bogens tekst, aldrig ✓ ----
  it('C1: »?« i datofeltet forsvinder ikke og giver ikke ✓ mod en sikker dato', () => {
    const inp = fixture('dåb med ? i datofeltet', input([
      r18({ person_id: 300, faktatype: 'dåb', vaerdi_tekst: 'døbt 21. april 1644', date_raw: '21. april 1644?' }),
      r39({ person_id: 301, faktatype: 'dåb', vaerdi_tekst: 'døbt 21. april 1644', date_raw: null }),
    ], { udgaveForPersonRaekke: ext2(300, 301) }));
    expect(linje(byggUdgaveFakta(inp, '1'), 'dåb').map((l) => [l.vaerdi, l.noter])).toEqual([
      ['døbt 21. april 1644, 21. april 1644?', [{ art: 'skriver', udgave: D39, vaerdier: ['døbt 21. april 1644'] }]],
    ]);
    expect(linje(byggUdgaveFakta(inp, '3'), 'dåb').map((l) => l.noter)).toEqual([
      [{ art: 'skriver', udgave: D18, vaerdier: ['døbt 21. april 1644, 21. april 1644?'] }],
    ]);
  });

  it('C2: »29. S.M.« med versaler opløses, så forskellige fødsler giver skriver, ikke ✓', () => {
    const inp = fixture('relativ dåb med versaler', input([
      r18({ person_id: 310, faktatype: 'fødsel', date_raw: '21. april 1644' }),
      r18({ person_id: 310, faktatype: 'dåb', date_raw: '29. S.M.' }),
      r39({ person_id: 311, faktatype: 'fødsel', date_raw: '21. april 1645' }),
      r39({ person_id: 311, faktatype: 'dåb', date_raw: '29. S.M.' }),
    ], { udgaveForPersonRaekke: ext2(310, 311) }));
    expect(linje(byggUdgaveFakta(inp, '1'), 'dåb').map((l) => [l.vaerdi, l.noter])).toEqual([
      ['29. april 1644', [{ art: 'skriver', udgave: D39, vaerdier: ['29. april 1645'] }]],
    ]);
  });

  it('C3: et relativt datofelt ved siden af en dato i teksten opløses ikke — hele værdien er bogens tekst', () => {
    const inp = fixture('begravelse, datokæde mellem tekst og datofelt', input([
      r18({ person_id: 320, faktatype: 'død', date_raw: '31. marts 1928' }),
      r18({ person_id: 320, faktatype: 'begravelse', vaerdi_tekst: 'bisat 5. april s.å. og begravet', date_raw: 's.d.' }),
      r39({ person_id: 321, faktatype: 'død', date_raw: '31. marts 1928' }),
      r39({ person_id: 321, faktatype: 'begravelse', vaerdi_tekst: 'bisat 5. april 1928 og begravet', date_raw: '31. marts 1928' }),
    ], { udgaveForPersonRaekke: ext2(320, 321) }));
    expect(linje(byggUdgaveFakta(inp, '1'), 'begravelse').map((l) => [l.vaerdi, l.noter])).toEqual([
      ['bisat 5. april s.å. og begravet, s.d.', [{ art: 'skriver', udgave: D39, vaerdier: ['bisat 5. april 1928 og begravet, 31. marts 1928'] }]],
    ]);
    expect(linje(byggUdgaveFakta(inp, '3'), 'begravelse').map((l) => l.noter)).toEqual([
      [{ art: 'skriver', udgave: D18, vaerdier: ['bisat 5. april s.å. og begravet, s.d.'] }],
    ]);
    // en tekst uden dato bryder ingen kæde → datofeltet opløses stadig
    const sted = input([
      r18({ person_id: 322, faktatype: 'død', date_raw: '21. marts 1928' }),
      r18({ person_id: 322, faktatype: 'begravelse', vaerdi_tekst: 'i Slesvig Domkirke', date_raw: '30. s.m.' }),
    ], { udgaveForPersonRaekke: { '322': '1' } });
    expect(linje(byggUdgaveFakta(sted, '1'), 'begravelse').map((l) => l.vaerdi)).toEqual(['i Slesvig Domkirke, 30. marts 1928']);
    // et datofelt, der ordret gentager tekstens slutning, er ikke et selvstændigt led: teksten opløses for sig
    const gentaget = input([
      r18({ person_id: 323, faktatype: 'fødsel', date_raw: '12. jan. 1922' }),
      r18({ person_id: 323, faktatype: 'dåb', vaerdi_tekst: 'hjemmedøbt 10. febr. s.å.', date_raw: '10. febr. s.å.' }),
    ], { udgaveForPersonRaekke: { '323': '1' } });
    expect(linje(byggUdgaveFakta(gentaget, '1'), 'dåb').map((l) => l.vaerdi)).toEqual(['hjemmedøbt 10. feb. 1922']);
  });

  it('#478: et datofelt, der står ordret INDE i teksten, er intet selvstændigt led — teksten opløses for sig', () => {
    const doebt = input([
      r18({ person_id: 340, faktatype: 'fødsel', date_raw: '2. juli 1858' }),
      r18({ person_id: 340, faktatype: 'dåb', vaerdi_tekst: 'døbt 18. aug. s.å. i Vesterborg Kirke', date_raw: '18. aug. s.å.' }),
    ], { udgaveForPersonRaekke: { '340': '1' } });
    expect(linje(byggUdgaveFakta(doebt, '1'), 'dåb').map((l) => l.vaerdi)).toEqual(['døbt 18. aug. 1858 i Vesterborg Kirke']);
    // to relative led i teksten, datofeltet gentager det sidste (person 406's form)
    const bisat = input([
      r18({ person_id: 341, faktatype: 'død', date_raw: '21. jan. 1923' }),
      r18({ person_id: 341, faktatype: 'begravelse',
        vaerdi_tekst: 'bisat 27. s.m. fra Garnisons Kirke s.st. og begravet 29. s.m. i Theophili Skov', date_raw: '29. s.m.' }),
    ], { udgaveForPersonRaekke: { '341': '1' } });
    expect(linje(byggUdgaveFakta(bisat, '1'), 'begravelse').map((l) => l.vaerdi))
      .toEqual(['bisat 27. jan. 1923 fra Garnisons Kirke s.st. og begravet 29. jan. 1923 i Theophili Skov']);
    // Værnet flytter: et nøgent »s.d.« står nu også »i teksten«. Kæden i teksten (»s.d.« = bisættelsens dag) skal
    // stadig stoppe opløsningen, når den giver en anden dag end dødsdagen.
    const kaede = input([
      r18({ person_id: 342, faktatype: 'død', date_raw: '31. marts 1928' }),
      r18({ person_id: 342, faktatype: 'begravelse', vaerdi_tekst: 'bisat 5. april s.å. og begravet s.d.', date_raw: 's.d.' }),
    ], { udgaveForPersonRaekke: { '342': '1' } });
    expect(linje(byggUdgaveFakta(kaede, '1'), 'begravelse').map((l) => l.vaerdi)).toEqual(['bisat 5. april s.å. og begravet s.d.']);
    expect(relativeDatoer(kaede).map((r) => [r.oploest, r.kaedebrud])).toEqual([[false, false]]);
    // står datofeltet ikke i teksten, består C3 uændret (målingens »kaedebrud«)
    const c3 = input([
      r18({ person_id: 343, faktatype: 'død', date_raw: '31. marts 1928' }),
      r18({ person_id: 343, faktatype: 'begravelse', vaerdi_tekst: 'bisat 5. april s.å. og begravet', date_raw: 's.d.' }),
    ], { udgaveForPersonRaekke: { '343': '1' } });
    expect(relativeDatoer(c3).map((r) => [r.oploest, r.kaedebrud])).toEqual([[false, true]]);
    // er dødsdagen bisættelsens dag, giver kæden og referencen samme dag → opløses
    const sammeDag = input([
      r18({ person_id: 344, faktatype: 'død', date_raw: '5. april 1928' }),
      r18({ person_id: 344, faktatype: 'begravelse', vaerdi_tekst: 'bisat 5. april s.å. og begravet s.d.', date_raw: 's.d.' }),
    ], { udgaveForPersonRaekke: { '344': '1' } });
    expect(linje(byggUdgaveFakta(sammeDag, '1'), 'begravelse').map((l) => l.vaerdi))
      .toEqual(['bisat 5. april 1928 og begravet 5. april 1928']);
  });

  it('C4: flere forskellige eller omstridte referencer opløser intet', () => {
    const flere = fixture('relativ dåb, to fødsler på rækken', input([
      r18({ person_id: 330, faktatype: 'fødsel', date_raw: '21. april 1644' }),
      r18({ person_id: 330, faktatype: 'fødsel', date_raw: '3. maj 1645' }),
      r18({ person_id: 330, faktatype: 'dåb', date_raw: '29. s.m.' }),
      r39({ person_id: 331, faktatype: 'fødsel', date_raw: '21. april 1644' }),
      r39({ person_id: 331, faktatype: 'dåb', date_raw: '29. april 1644' }),
    ], { udgaveForPersonRaekke: ext2(330, 331) }));
    expect(linje(byggUdgaveFakta(flere, '1'), 'dåb').map((l) => [l.vaerdi, l.noter])).toEqual([
      ['29. s.m.', [{ art: 'skriver', udgave: D39, vaerdier: ['29. april 1644'] }]],
    ]);
    // omstridt fødsel, også med en valgt påstand
    const omstridt = fixture('relativ dåb, omstridt fødsel', input([
      r18({ person_id: 332, fact_id: 3320, faktatype: 'fødsel', conclusion_status: 'omstridt', chosen: true, date_raw: '21. april 1644' }),
      r18({ person_id: 332, fact_id: 3320, faktatype: 'fødsel', conclusion_status: 'omstridt', chosen: false, date_raw: '21. maj 1644' }),
      r18({ person_id: 332, faktatype: 'dåb', date_raw: '29. s.m.' }),
      r39({ person_id: 333, faktatype: 'fødsel', date_raw: '21. april 1644' }),
      r39({ person_id: 333, faktatype: 'dåb', date_raw: '29. april 1644' }),
    ], { udgaveForPersonRaekke: ext2(332, 333) }));
    expect(linje(byggUdgaveFakta(omstridt, '1'), 'dåb').map((l) => [l.vaerdi, l.noter])).toEqual([
      ['29. s.m.', [{ art: 'skriver', udgave: D39, vaerdier: ['29. april 1644'] }]],
    ]);
    // omstridt uden valg, efterfulgt af en sikker fødsel: den sikre må ikke genoplive referencen
    const udenValg = fixture('relativ dåb, fødsel uden valg', input([
      r18({ person_id: 334, fact_id: 3340, faktatype: 'fødsel', conclusion_status: 'omstridt', chosen: false, date_raw: '21. maj 1644', date_min: '1644-01-01' }),
      r18({ person_id: 334, fact_id: 3340, faktatype: 'fødsel', conclusion_status: 'omstridt', chosen: false, date_raw: '22. maj 1644', date_min: '1644-01-01' }),
      r18({ person_id: 334, fact_id: 3341, faktatype: 'fødsel', date_raw: '21. april 1644', date_min: '1644-04-21' }),
      r18({ person_id: 334, faktatype: 'dåb', date_raw: '29. s.m.' }),
      r39({ person_id: 335, faktatype: 'dåb', date_raw: '29. april 1644' }),
    ], { udgaveForPersonRaekke: ext2(334, 335) }));
    expect(linje(byggUdgaveFakta(udenValg, '1'), 'dåb').map((l) => l.vaerdi)).toEqual(['29. s.m.']);
    // kontrol: to ens fødsler (samme dato, anden skrivemåde) er én reference
    const ens = input([
      r18({ person_id: 336, faktatype: 'fødsel', date_raw: '21. april 1644' }),
      r18({ person_id: 336, faktatype: 'fødsel', date_raw: '21 April 1644' }),
      r18({ person_id: 336, faktatype: 'dåb', date_raw: '29. s.m.' }),
    ], { udgaveForPersonRaekke: { '336': '1' } });
    expect(linje(byggUdgaveFakta(ens, '1'), 'dåb').map((l) => l.vaerdi)).toEqual(['29. april 1644']);
  });

  it('C5 + C6: flertydige dagnumre og ugyldige kalenderdatoer giver bogens tekst og aldrig ✓', () => {
    const inp = fixture('relativ dåb, flertydig dag og ugyldig dato', input([
      r18({ person_id: 340, faktatype: 'fødsel', date_raw: '21 og 22 april 1644' }),
      r18({ person_id: 340, faktatype: 'dåb', date_raw: 's.d.' }),
      r18({ person_id: 342, faktatype: 'fødsel', date_raw: '21. april 1644' }),
      r18({ person_id: 342, faktatype: 'dåb', date_raw: '31. s.m.' }),
      r39({ person_id: 341, faktatype: 'fødsel', date_raw: '21 og 22 april 1644' }),
      r39({ person_id: 341, faktatype: 'dåb', date_raw: 's.d.' }),
      r39({ person_id: 343, faktatype: 'fødsel', date_raw: '21. april 1644' }),
      r39({ person_id: 343, faktatype: 'dåb', date_raw: '31. s.m.' }),
    ], { udgaveForPersonRaekke: { '340': '1', '342': '1', '341': '3', '343': '3' } }));
    const v = byggUdgaveFakta(inp, '1');
    expect(linje(v, 'dåb').map((l) => l.vaerdi)).toEqual(['s.d.', '31. s.m.']);
    expect(linje(v, 'dåb').flatMap((l) => l.noter).some((n) => n.art === 'enig')).toBe(false);
  });

  // #537: ingift med fødenavn i begge udgaver og i den ene udgave alene (opdigtet) — så invarianterne nedenfor dækker
  // en linje med `fornavne`.
  it('ingift med fødenavn: navnet deles i begge udgaver, noterne sammenligner udelt', () => {
    const inp = fixture('ingift med fødenavn', input([
      tekst({ person_id: 360, faktatype: 'navn', vaerdi_tekst: 'Marie Holm', source_id: 1, source_label: 'DAA 2018-20' }),
      tekst({ person_id: 360, faktatype: 'fødenavn', vaerdi_tekst: 'Holm', source_id: 1, source_label: 'DAA 2018-20' }),
      tekst({ person_id: 361, faktatype: 'navn', vaerdi_tekst: 'Marie Holm', source_id: 3, source_label: 'DAA 1939' }),
      tekst({ person_id: 361, faktatype: 'fødenavn', vaerdi_tekst: 'Holm', source_id: 3, source_label: 'DAA 1939' }),
    ]));
    for (const u of ['1', '3']) {
      const navn = byggUdgaveFakta(inp, u).linjer.find((l) => l.faktatype === 'navn')!;
      expect(navn).toMatchObject({ vaerdi: 'Marie Holm', fornavne: 'Marie' });
      expect(navn.noter.map((n) => n.art)).toEqual(['enig']);
    }
    // slutreview I3: sammenlægning med en omstridt række uden udgave og et fødenavn uden udgave i invarianternes dækning
    const blandet = fixture('ingift, rækker uden udgave', input([
      tekst({ person_id: 362, faktatype: 'navn', vaerdi_tekst: 'Marie Holm', source_id: 1, source_label: 'DAA 2018-20' }),
      tekst({ person_id: 362, faktatype: 'fødenavn', vaerdi_tekst: 'Holm', source_id: 1, source_label: 'DAA 2018-20' }),
      tekst({ person_id: 363, faktatype: 'navn', vaerdi_tekst: 'Marie Holm', source_id: null, source_label: null, conclusion_status: 'omstridt' }),
      tekst({ person_id: 364, faktatype: 'navn', vaerdi_tekst: 'Marie Holm', source_id: 3, source_label: 'DAA 1939' }),
      tekst({ person_id: 365, faktatype: 'fødenavn', vaerdi_tekst: 'Holm', source_id: null, source_label: null }),
    ]));
    for (const u of [null, '1', '3']) {
      expect(byggUdgaveFakta(blandet, u).linjer.filter((l) => l.faktatype === 'navn').every((l) => l.fornavne === undefined)).toBe(true);
    }
    // #521-mønstret (preview-fund 30/11): redaktørens rensede navn er valgt uden kilde, bogens navn med titel er
    // udgavens egen påstand, fødenavnet uden kilde — så invarianterne dækker en linje med `bogensNavn`.
    const navn521 = tekst({ person_id: 366, faktatype: 'navn', vaerdi_tekst: 'Marie komtesse Holm', source_id: 1,
      source_label: 'DAA 2018-20', chosen: false });
    fixture('ingift, #521: renset navn valgt uden kilde', input([
      navn521,
      tekst({ person_id: 366, fact_id: navn521.fact_id, faktatype: 'navn', vaerdi_tekst: 'Marie Holm', source_id: null, source_label: null }),
      tekst({ person_id: 366, faktatype: 'fødenavn', vaerdi_tekst: 'Holm', source_id: null, source_label: null }),
      tekst({ person_id: 367, faktatype: 'navn', vaerdi_tekst: 'Marie Holm', source_id: 3, source_label: 'DAA 1939' }),
    ]), ['Holm@1']); // fødenavnet uden kilde er et redaktørfaktum → aldrig i den anden udgaves noter (§5.2)
  });

  it('egenskab: hvert ✓ bæres af den anden udgaves egne, ens viste værdier', () => {
    let tjekket = 0;
    for (const fx of FIXTURES) {
      const raekkeUdgave = udgaveForRaekker(fx.input);
      for (const valgt of fx.input.udgaver) {
        const vis = byggUdgaveFakta(fx.input, valgt.sourceId);
        for (const l of vis.linjer) {
          for (const n of l.noter) {
            if (n.art !== 'enig') continue;
            const anden = n.udgave;
            expect(anden.sourceId).not.toBe(valgt.sourceId);
            const egne = fx.input.rows.filter((r) => raekkeUdgave[String(r.person_id)] === anden.sourceId);
            const viste = byggUdgaveFakta({ ...fx.input, rows: egne }, anden.sourceId).linjer
              // #541 rest: en dæmpet linje (markeret post) indgår bevidst ikke i puljen (spec 2026-12-01 »Visning«)
              .filter((m) => m.faktatype === l.faktatype && !m.daempet)
              .flatMap((m) => (m.vaerdi === '' ? m.andre.map((a) => ({ v: a.value, kilder: [a.source] })) : [{ v: m.vaerdi, kilder: m.kilder }]))
              .filter((x) => !fx.undtaget?.includes(x.v) && !fx.undtaget?.includes(`${x.v}@${anden.sourceId}`));
            // en relativ dato på en dato-/titeltype kan aldrig bære et ✓ (spec §5.4a)
            const relativ = (x: string) => !RELATIV_FRI.includes(l.faktatype) && erRelativDato(x);
            expect(relativ(l.vaerdi), `relativ ✓-linje: ${l.faktatype}`).toBe(false);
            const ens = (x: { v: string }) => !relativ(x.v) && faktaVaerdierEns(l.faktatype, x.v, l.vaerdi);
            // en ens værdi skal have mindst én kilde, der ikke er den valgte udgave selv
            const egenKilde = (x: { kilder: { label: string }[] }) => x.kilder.some((k) => !k.label.includes(valgt.label));
            const msg = `${fx.navn}: ✓ ${anden.label} på ${l.faktatype} »${l.vaerdi}« set fra ${valgt.label}`;
            expect(viste.length, msg).toBeGreaterThan(0);
            if (ENKELTVAERDI_TYPER.has(l.faktatype)) expect(viste.every(ens), msg).toBe(true);
            expect(viste.some((x) => ens(x) && egenKilde(x)), msg).toBe(true);
            tjekket++;
          }
        }
      }
    }
    expect(tjekket).toBeGreaterThan(10);
  });

  it('invariant: hver anden udgaves viste værdi er i en note eller kunI', () => {
    let tjekket = 0;
    for (const fx of FIXTURES) {
      const raekkeUdgave = udgaveForRaekker(fx.input);
      for (const slukket of [fx.input.slukketEnighed, new Set(['navn', 'titel', 'død', 'fødsel', 'begravelse', 'dekoration', 'dødsårsag', 'overhoved'])]) {
        const inp = { ...fx.input, slukketEnighed: slukket };
        for (const valgt of inp.udgaver) {
          const vis = byggUdgaveFakta(inp, valgt.sourceId);
          for (const anden of inp.udgaver) {
            if (anden.sourceId === valgt.sourceId) continue;
            // den anden udgaves egen visning (kun dens rækker)
            const egne = inp.rows.filter((r) => raekkeUdgave[String(r.person_id)] === anden.sourceId);
            const egenVis = byggUdgaveFakta({ ...inp, rows: egne }, anden.sourceId);
            for (const l of egenVis.linjer) {
              if (l.daempet) continue; // #541 rest: en markeret posts dæmpede linje indgår bevidst ikke i noter/kunI
              const vaerdier = l.vaerdi === '' ? l.andre.map((a) => a.value) : [l.vaerdi];
              for (const v of vaerdier) {
                // undtaget: redaktørfakta o.l. (ikke udgavens ord); »værdi@sourceId« begrænser til én udgave
                if (fx.undtaget?.includes(v) || fx.undtaget?.includes(`${v}@${anden.sourceId}`)) continue;
                const ens = (x: string) => faktaVaerdierEns(l.faktatype, x, v);
                const iNote = vis.linjer.some((m) => m.faktatype === l.faktatype && m.noter.some((n) =>
                  n.udgave.sourceId === anden.sourceId && (n.art !== 'skriver' ? ens(m.vaerdi) : n.vaerdier.some(ens))));
                const iKunI = vis.kunI.some((k) => k.udgave.sourceId === anden.sourceId && k.faktatype === l.faktatype && k.vaerdier.some(ens));
                expect(iNote || iKunI, `${fx.navn}: ${anden.label} ${l.faktatype} »${v}« set fra ${valgt.label}`).toBe(true);
                tjekket++;
              }
            }
          }
        }
      }
    }
    expect(FIXTURES.length).toBeGreaterThanOrEqual(15);
    expect(tjekket).toBeGreaterThan(50);
  });
});


// #537 (projektejeren 30/11, variant B — afløser #401 løsning A): en ingifts navn deles i »Fornavne« + »Fødenavn«, når
// samme visning viser fødenavnet. Linjens `vaerdi` forbliver det hele navn (al sammenligning uændret); den delte tekst
// står i `fornavne`. Fødenavn-linjen vises altid. Opdigtede navne.
describe('byggUdgaveFakta: ingiftes navn deles i Fornavne + Fødenavn (#537)', () => {
  const fn = (v: string, o: Partial<PublicPersonFactRow> = {}) =>
    tekst({ faktatype: 'fødenavn', vaerdi_tekst: v, source_id: null, source_label: null, ...o });
  const nv = (v: string, o: Partial<PublicPersonFactRow> = {}) => tekst({ faktatype: 'navn', vaerdi_tekst: v, ...o });
  const typer = (v: UdgaveFaktaVisning) => v.linjer.map((l) => l.faktatype);
  const navne = (v: UdgaveFaktaVisning) => v.linjer.filter((l) => l.faktatype === 'navn');
  // to personrækker: 2 = DAA 2018-20, 3 = DAA 1939
  const n18 = (v: string) => tekst({ person_id: 2, faktatype: 'navn', vaerdi_tekst: v, source_id: 1, source_label: 'DAA 2018-20' });
  const f18 = (v: string) => tekst({ person_id: 2, faktatype: 'fødenavn', vaerdi_tekst: v, source_id: 1, source_label: 'DAA 2018-20' });
  const n39 = (v: string) => tekst({ person_id: 3, faktatype: 'navn', vaerdi_tekst: v, source_id: 3, source_label: 'DAA 1939' });
  const f39 = (v: string) => tekst({ person_id: 3, faktatype: 'fødenavn', vaerdi_tekst: v, source_id: 3, source_label: 'DAA 1939' });

  it('deler når navnet ender på fødenavnet; fødenavn-linjen vises (uden og med valgt udgave)', () => {
    const inp = input([nv('Anna Hansen'), fn('Hansen')]);
    for (const v of [byggUdgaveFakta(inp, null), byggUdgaveFakta(inp, '1')]) {
      expect(typer(v)).toEqual(['navn', 'fødenavn']);
      expect(v.linjer[0]).toMatchObject({ vaerdi: 'Anna Hansen', fornavne: 'Anna' });
    }
  });
  it('bindestregsvarianter og versaler', () => {
    expect(byggUdgaveFakta(input([nv('Anna Berg‑Holm'), fn('berg-holm')]), null).linjer[0].fornavne).toBe('Anna');
  });
  it('deler ikke: navnet ender ikke på fødenavnet', () => {
    const v = byggUdgaveFakta(input([nv('Anna Berg'), fn('Hansen')]), null);
    expect(typer(v)).toEqual(['navn', 'fødenavn']);
    expect(v.linjer[0].fornavne).toBeUndefined();
    expect('fornavne' in v.linjer[0]).toBe(false); // ingen undefined-nøgle
  });
  it('deler ikke: fødenavnet har en anden påstand', () => {
    const f = fn('Hansen');
    const anden = tekst({ fact_id: f.fact_id, faktatype: 'fødenavn', vaerdi_tekst: 'Jensen', chosen: false });
    const v = byggUdgaveFakta(input([nv('Anna Hansen'), f, anden]), null);
    expect(typer(v)).toContain('fødenavn');
    expect(v.linjer[0].fornavne).toBeUndefined();
  });
  it('deler ikke: navnet har en anden påstand', () => {
    const n = nv('Anna Hansen');
    const anden = tekst({ fact_id: n.fact_id, faktatype: 'navn', vaerdi_tekst: 'Anne Hansen', chosen: false });
    expect(byggUdgaveFakta(input([n, anden, fn('Hansen')]), null).linjer[0].fornavne).toBeUndefined();
  });
  it('deler ikke: omstridt navn', () => {
    expect(byggUdgaveFakta(input([nv('Anna Hansen', { conclusion_status: 'omstridt' }), fn('Hansen')]), null).linjer[0].fornavne)
      .toBeUndefined();
  });
  it('deler ikke: to forskellige fødenavne i samme visning', () => {
    expect(byggUdgaveFakta(input([nv('Anna Hansen'), fn('Hansen'), fn('Berg')]), null).linjer[0].fornavne).toBeUndefined();
  });
  it('deler ikke ved partikelrest', () => {
    expect(byggUdgaveFakta(input([nv('Anna von Holm'), fn('Holm')]), null).linjer[0].fornavne).toBeUndefined();
  });
  it('deles kun i udgave med eget fødenavn', () => {
    const rows = [n18('Anna Hansen'), f18('Hansen'), n39('Anna Hansen')];
    expect(navne(byggUdgaveFakta(input(rows), '1'))[0]).toMatchObject({ vaerdi: 'Anna Hansen', fornavne: 'Anna' });
    const v39 = byggUdgaveFakta(input(rows), '3');
    expect(navne(v39)[0].fornavne).toBeUndefined();
    expect(navne(v39)[0].noter).toEqual([{ art: 'enig', udgave: D18 }]); // sammenlignet udelt
    expect(v39.kunI).toEqual([{ udgave: D18, faktatype: 'fødenavn', vaerdier: ['Hansen'], factIds: expect.any(Array) }]);
  });
  it('sammenligning på udelt værdi: ingen falsk ✓', () => {
    const v18 = byggUdgaveFakta(input([n18('Anna Hansen'), f18('Hansen'), n39('Anna')]), '1');
    expect(navne(v18)[0]).toMatchObject({ fornavne: 'Anna', noter: [{ art: 'skriver', udgave: D39, vaerdier: ['Anna'] }] });
  });
  it('valgt == null: deler kun, når alle viste fødenavne er det samme navn', () => {
    const ens = byggUdgaveFakta(input([n18('Anna Hansen'), f18('Hansen'), n39('Anna Hansen'), f39('hansen')]), null);
    expect(navne(ens).map((l) => l.fornavne)).toEqual(['Anna']);
    const forskellige = input([n18('Anna Hansen'), f18('Hansen'), n39('Anna Berg'), f39('Berg')]);
    expect(navne(byggUdgaveFakta(forskellige, null)).map((l) => l.fornavne)).toEqual([undefined, undefined]);
    // i hver udgaves egen visning deles navnet med udgavens eget fødenavn
    expect(navne(byggUdgaveFakta(forskellige, '1'))[0].fornavne).toBe('Anna');
    expect(navne(byggUdgaveFakta(forskellige, '3'))[0].fornavne).toBe('Anna');
  });
  // række uden udgave (ingen DAA-citation) — vises i alle udgavers visninger
  const n0 = (v: string, o: Partial<PublicPersonFactRow> = {}) =>
    tekst({ person_id: 4, faktatype: 'navn', vaerdi_tekst: v, source_id: null, source_label: null, ...o });
  const f0 = (v: string) => tekst({ person_id: 4, faktatype: 'fødenavn', vaerdi_tekst: v, source_id: null, source_label: null });

  it('slutreview I1: sammenlagt linje med et andet udsagn deles ikke — uanset rækkefølgen', () => {
    const medAndet = () => {
      const n = n0('Anna Hansen');
      return [n, tekst({ person_id: 4, fact_id: n.fact_id, faktatype: 'navn', vaerdi_tekst: 'Anne Hansen', source_id: null,
        source_label: null, chosen: false })];
    };
    const delt = [n18('Anna Hansen'), f18('Hansen')];
    for (const rows of [[...delt, ...medAndet()], [...medAndet(), n18('Anna Hansen'), f18('Hansen')]]) {
      const l = navne(byggUdgaveFakta(input(rows), '1'));
      expect(l).toHaveLength(1);
      expect(l[0].andre.map((a) => a.value)).toEqual(['Anne Hansen']);
      expect(l[0].fornavne).toBeUndefined();
    }
  });
  it('slutreview I1: sammenlagt omstridt linje deles ikke (valgt == null)', () => {
    const rows = [n18('Anna Hansen'), f18('Hansen'), n39('Anna Hansen'), f39('Hansen')];
    rows[2] = { ...rows[2], conclusion_status: 'omstridt' };
    const l = navne(byggUdgaveFakta(input(rows), null));
    expect(l).toHaveLength(1);
    expect(l[0].omstridt).toBe(true);
    expect(l[0].fornavne).toBeUndefined();
  });
  it('slutreview I2: et andet fødenavn uden udgave i samme visning → udelt', () => {
    expect(navne(byggUdgaveFakta(input([n18('Anna Hansen'), f18('Hansen'), f0('Berg')]), '1'))[0].fornavne).toBeUndefined();
  });
  it('slutreview I2: navn uden udgave deles kun med fødenavn uden udgave, og kun når alle fødenavne er samme navn', () => {
    // fødenavnet står kun i 2018 → i 1939-visningen ville »Anna« stå uden fødenavn
    expect(navne(byggUdgaveFakta(input([n0('Anna Hansen'), f18('Hansen'), n39('Anne')]), '3'))[0].fornavne).toBeUndefined();
    // fødenavn uden udgave, men 2018 viser et andet fødenavn → udelt
    const forskellige = input([n0('Anna Hansen'), f0('Hansen'), f18('Berg')]);
    expect(navne(byggUdgaveFakta(forskellige, '1')).find((l) => l.vaerdi === 'Anna Hansen')!.fornavne).toBeUndefined();
    // fødenavn uden udgave og intet andet → deles i alle visninger
    const ens = input([n0('Anna Hansen'), f0('Hansen'), n39('Anne')]);
    for (const u of [null, '1', '3']) {
      expect(navne(byggUdgaveFakta(ens, u)).find((l) => l.vaerdi === 'Anna Hansen')!.fornavne).toBe('Anna');
    }
  });
  it('OCR-punktum giver ikke ny uenighed', () => {
    const v = byggUdgaveFakta(input([n18('Anna Hansen'), f18('Hansen'), n39('Anna Hansen.')]), '1');
    expect(navne(v)[0]).toMatchObject({ fornavne: 'Anna', noter: [{ art: 'enig', udgave: D39 }] });
  });
  it('relativ dato-sti: navnet deles også, når dåben opløses', () => {
    const v = byggUdgaveFakta(input([n18('Anna Hansen'), f18('Hansen'),
      r18({ person_id: 2, faktatype: 'fødsel', date_raw: '* 21. april 1701' }),
      r18({ person_id: 2, faktatype: 'dåb', date_raw: '29. s.m.' })]), '1');
    expect(v.linjer.find((l) => l.faktatype === 'dåb')!.vaerdi).toBe('29. april 1701');
    expect(navne(v)[0].fornavne).toBe('Anna');
  });

  // #521-mønstret (preview-fund 30/11, projektejeren valgte B): bogens navn bærer titlen (»Anna komtesse Hansen«,
  // udgavens egen påstand), redaktørens rensede navn (»Anna Hansen«) er valgt uden kilde. Fornavnene tages fra det
  // valgte navn; bogens tekst står ved siden af (`bogensNavn`) og er stadig det, der sammenlignes.
  describe('#521: renset navn valgt uden kilde', () => {
    const bog = () => n18('Anna komtesse Hansen');
    const rows = (o: { foedenavn?: string; valgt?: string } = {}) => {
      const b = { ...bog(), chosen: false };
      return [
        b,
        tekst({ person_id: 2, fact_id: b.fact_id, faktatype: 'navn', vaerdi_tekst: o.valgt ?? 'Anna Hansen', source_id: null, source_label: null }),
        ...(o.foedenavn === '' ? [] : [fn(o.foedenavn ?? 'Hansen', { person_id: 2 })]),
      ];
    };
    it('fornavne fra det valgte navn, bogens tekst ved siden af — aldrig »Anna komtesse«', () => {
      const l = navne(byggUdgaveFakta(input(rows()), '1'))[0];
      expect(l).toMatchObject({ vaerdi: 'Anna komtesse Hansen', fornavne: 'Anna', bogensNavn: { udgave: D18, vaerdi: 'Anna komtesse Hansen' } });
    });
    it('uden udgaver: det valgte navn med bogens tekst under »Andre udsagn« → udelt (som i dag)', () => {
      const l = navne(byggUdgaveFakta(input(rows()), null))[0];
      expect(l.vaerdi).toBe('Anna Hansen');
      expect(l.andre.map((a) => a.value)).toEqual(['Anna komtesse Hansen']);
      expect('fornavne' in l || 'bogensNavn' in l).toBe(false);
    });
    it('uden fødenavn: uændret (bogens tekst, ingen deling)', () => {
      const l = navne(byggUdgaveFakta(input(rows({ foedenavn: '' })), '1'))[0];
      expect(l.vaerdi).toBe('Anna komtesse Hansen');
      expect('fornavne' in l || 'bogensNavn' in l).toBe(false);
    });
    it('valgt navn ender ikke på fødenavnet: uændret', () => {
      const l = navne(byggUdgaveFakta(input(rows({ valgt: 'Anna Berg' })), '1'))[0];
      expect(l.vaerdi).toBe('Anna komtesse Hansen');
      expect('fornavne' in l || 'bogensNavn' in l).toBe(false);
    });
    it('valgt navn = bogens fornavne (»Anna« mod »Anna Hansen«): delt uden bogensNavn', () => {
      const b = { ...n18('Anna Hansen'), chosen: false };
      const rs = [b, tekst({ person_id: 2, fact_id: b.fact_id, faktatype: 'navn', vaerdi_tekst: 'Anna', source_id: null, source_label: null }),
        fn('Hansen', { person_id: 2 })];
      const l = navne(byggUdgaveFakta(input(rs), '1'))[0];
      expect(l).toMatchObject({ vaerdi: 'Anna Hansen', fornavne: 'Anna' });
      expect('bogensNavn' in l).toBe(false);
    });
    // Opus-review 30/11, fund 1: valgt navn = bogens tekst (fx en dublet uden kilde) → ingen »skriver«-linje om ens tekst
    it('valgt navn ens med bogens tekst: delt uden bogensNavn', () => {
      const l = navne(byggUdgaveFakta(input(rows({ valgt: 'anna komtesse hansen ' })), '1'))[0];
      expect('bogensNavn' in l).toBe(false);
    });
    it('valgt navn = bogens fornavne med andre versaler: delt uden bogensNavn', () => {
      const b = { ...n18('Anna Hansen'), chosen: false };
      const rs = [b, tekst({ person_id: 2, fact_id: b.fact_id, faktatype: 'navn', vaerdi_tekst: 'anna', source_id: null, source_label: null }),
        fn('Hansen', { person_id: 2 })];
      const l = navne(byggUdgaveFakta(input(rs), '1'))[0];
      expect(l).toMatchObject({ vaerdi: 'Anna Hansen', fornavne: 'Anna' });
      expect('bogensNavn' in l).toBe(false);
    });
    // Opus-review 30/11, fund 2: et valgt navn citeret til en ANDEN udgave må ikke give fornavne i denne udgave
    it('valgt navn fra en anden udgave: udelt (som før)', () => {
      const b = { ...n18('Anna komtesse Hansen'), chosen: false };
      const rs = [b, tekst({ person_id: 2, fact_id: b.fact_id, faktatype: 'navn', vaerdi_tekst: 'Anna Sophie Hansen', source_id: 3, source_label: 'DAA 1939' }),
        fn('Hansen', { person_id: 2 })];
      const l = navne(byggUdgaveFakta(input(rs, { udgaveForPersonRaekke: { 2: '1' } }), '1'))[0];
      expect(l.vaerdi).toBe('Anna komtesse Hansen');
      expect('fornavne' in l || 'bogensNavn' in l).toBe(false);
    });
    // #389 (review I5): et valgt navn gemt som »min vurdering« med henvisning til en udgave er ikke den udgaves ord —
    // fornavnene tages stadig fra redaktørens valgte navn.
    it('valgt navn som min vurdering med henvisning til en udgave: fornavne fra det valgte navn', () => {
      const b = { ...n18('Anna komtesse Hansen'), chosen: false };
      const rs = [b, tekst({ person_id: 2, fact_id: b.fact_id, faktatype: 'navn', vaerdi_tekst: 'Anna Sophie Hansen', source_id: 3,
        source_label: 'DAA 1939', udgavens_ord: false }), fn('Hansen', { person_id: 2 })];
      const l = navne(byggUdgaveFakta(input(rs, { udgaveForPersonRaekke: { 2: '1' } }), '1'))[0];
      expect(l).toMatchObject({ vaerdi: 'Anna komtesse Hansen', fornavne: 'Anna Sophie',
        bogensNavn: { udgave: D18, vaerdi: 'Anna komtesse Hansen' } });
    });
    // Opus-review 30/11, fund 3: sammenlægning af to rækker med samme bogtekst
    it('sammenlægning: ens fornavne og bogensNavn bevares; forskellige fornavne → udelt', () => {
      const raekke = (pid: number, valgt: string) => {
        const b = tekst({ person_id: pid, faktatype: 'navn', vaerdi_tekst: 'Anna komtesse Hansen', source_id: 1, source_label: 'DAA 2018-20', chosen: false });
        return [b, tekst({ person_id: pid, fact_id: b.fact_id, faktatype: 'navn', vaerdi_tekst: valgt, source_id: null, source_label: null }),
          fn('Hansen', { person_id: pid })];
      };
      const ens = navne(byggUdgaveFakta(input([...raekke(2, 'Anna Hansen'), ...raekke(5, 'Anna Hansen')]), '1'));
      expect(ens).toHaveLength(1);
      expect(ens[0]).toMatchObject({ fornavne: 'Anna', bogensNavn: { udgave: D18, vaerdi: 'Anna komtesse Hansen' } });
      const forskellige = navne(byggUdgaveFakta(input([...raekke(2, 'Anna Hansen'), ...raekke(5, 'Anna Sophie Hansen')]), '1'));
      expect(forskellige).toHaveLength(1);
      expect('fornavne' in forskellige[0] || 'bogensNavn' in forskellige[0]).toBe(false);
    });
    it('den anden udgave ser stadig bogens tekst i noten', () => {
      const v39 = byggUdgaveFakta(input([...rows(), n39('Anna Hansen')]), '3');
      expect(navne(v39)[0].noter).toEqual([{ art: 'skriver', udgave: D18, vaerdier: ['Anna komtesse Hansen'] }]);
    });
  });

  // #543 (spec 2026-12-02-titel-fornavne-543-design.md): for født i slægten bæres redaktørens rensede navn (valgt, uden
  // kilde) videre som `valgtNavn`, så linjen kan vise det med bogens tekst under. `vaerdi` forbliver bogens tekst.
  // Opdigtede navne.
  describe('#543: renset navn for født i slægten', () => {
    const FOEDT = { foedtISlaegten: true, slaegtsnavn: 'Holm' };
    // bogens påstand (ikke valgt) + redaktørens rensede navn (valgt, uden kilde) på samme faktum
    const renset = (bog: PublicPersonFactRow, valgt: string, o: Partial<PublicPersonFactRow> = {}) => {
      const b = { ...bog, chosen: false, ...o };
      return [b, tekst({ person_id: b.person_id, fact_id: b.fact_id, faktatype: 'navn', vaerdi_tekst: valgt, source_id: null,
        source_label: null, conclusion_status: b.conclusion_status })];
    };
    it('titel renset, slægtsnavn i navnet → valgtNavn med medSlaegtsnavn', () => {
      const l = navne(byggUdgaveFakta(input(renset(n39('Anna Marie Comtesse Holm'), 'Anna Marie Holm'), FOEDT), '3'))[0];
      expect(l).toMatchObject({ vaerdi: 'Anna Marie Comtesse Holm',
        valgtNavn: { vaerdi: 'Anna Marie Holm', udgave: D39, medSlaegtsnavn: true } });
      expect('fornavne' in l || 'bogensNavn' in l).toBe(false);
    });
    it('valgt = rene fornavne → medSlaegtsnavn false', () => {
      const l = navne(byggUdgaveFakta(input(renset(n18('Erik de Holm'), 'Erik'), FOEDT), '1'))[0];
      expect(l).toMatchObject({ vaerdi: 'Erik de Holm', valgtNavn: { vaerdi: 'Erik', udgave: D18, medSlaegtsnavn: false } });
    });
    it('noter og Kun i er uændrede', () => {
      const rows = () => [...renset(n18('Erik de Holm'), 'Erik'), n39('Erik Holm')];
      for (const valgt of ['1', '3']) {
        const med = byggUdgaveFakta(input(rows(), FOEDT), valgt);
        const uden = byggUdgaveFakta(input(rows(), { slaegtsnavn: 'Holm' }), valgt);
        expect(navne(med).map((l) => l.noter)).toEqual(navne(uden).map((l) => l.noter));
        expect(med.kunI).toEqual(uden.kunI);
      }
    });
    it('ikke født i slægten eller uden udgaver → ingen valgtNavn', () => {
      const ingift = navne(byggUdgaveFakta(input(renset(n18('Erik de Holm'), 'Erik'), { slaegtsnavn: 'Holm' }), '1'))[0];
      expect('valgtNavn' in ingift).toBe(false);
      const udenUdgaver = navne(byggUdgaveFakta(input(renset(n18('Erik de Holm'), 'Erik'), FOEDT), null))[0];
      expect('valgtNavn' in udenUdgaver).toBe(false);
    });
    it('omstridt eller andre udsagn → ingen valgtNavn', () => {
      const omstridt = navne(byggUdgaveFakta(input(renset(n18('Erik de Holm'), 'Erik', { conclusion_status: 'omstridt' }), FOEDT), '1'));
      expect(omstridt.some((l) => 'valgtNavn' in l)).toBe(false);
      const rs = renset(n18('Erik de Holm'), 'Erik');
      const andet = tekst({ person_id: 2, fact_id: rs[0].fact_id, faktatype: 'navn', vaerdi_tekst: 'Erich de Holm', chosen: false,
        source_id: 3, source_label: 'DAA 1939' });
      const medAndet = navne(byggUdgaveFakta(input([...rs, andet], FOEDT), '1'));
      expect(medAndet.some((l) => 'valgtNavn' in l)).toBe(false);
    });
    it('tom bogtekst → vist = valgt, ingen valgtNavn', () => {
      const l = navne(byggUdgaveFakta(input(renset(n39(''), 'Erik', { vaerdi_tekst: null }), FOEDT), '3'))[0];
      expect(l.vaerdi).toBe('Erik');
      expect('valgtNavn' in l).toBe(false);
    });
    it('valgt citeret til anden udgave → ingen valgtNavn', () => {
      const b = { ...n18('Erik de Holm'), chosen: false };
      const rs = [b, tekst({ person_id: 2, fact_id: b.fact_id, faktatype: 'navn', vaerdi_tekst: 'Erik', source_id: 3, source_label: 'DAA 1939' })];
      const l = navne(byggUdgaveFakta(input(rs, { ...FOEDT, udgaveForPersonRaekke: { 2: '1' } }), '1'))[0];
      expect(l.vaerdi).toBe('Erik de Holm');
      expect('valgtNavn' in l).toBe(false);
    });
    // final review I2: født i slægten med et fødenavn (#521 gav 11 sådanne) — #537-vejen sætter fornavne/bogensNavn,
    // visningForFoedtISlaegten fjerner dem, og det rensede navn vises med bogens tekst under (ende til ende)
    it('født i slægten med #521-fødenavn: renset navn vises efter visningForFoedtISlaegten', () => {
      const rs = [...renset(n18('Anna Comtesse Holm'), 'Anna Holm'), fn('Holm', { person_id: 2 })];
      const raa = byggUdgaveFakta(input(rs, FOEDT), '1');
      expect(navne(raa)[0]).toMatchObject({ fornavne: 'Anna', valgtNavn: { vaerdi: 'Anna Holm', medSlaegtsnavn: true } });
      const l = navne(visningForFoedtISlaegten(raa))[0];
      expect(faktaLinjeVaerdi(l)).toBe('Anna Holm');
      expect(bogensNavnTekst(l)).toBe('DAA 2018-20 skriver: Anna Comtesse Holm');
      expect(faktaTypeNavn('navn', { foedtISlaegten: true, fornavne: l.fornavne != null, medSlaegtsnavn: l.valgtNavn?.medSlaegtsnavn }))
        .toBe('Navn');
    });
    it('sammenlagte fakta: ens valgt bevares, forskelligt eller manglende valgt → fjernes', () => {
      const raekke = (pid: number, valgt: string | null) => {
        const b = tekst({ person_id: pid, faktatype: 'navn', vaerdi_tekst: 'Erik de Holm', source_id: 1, source_label: 'DAA 2018-20', chosen: valgt == null });
        return valgt == null ? [b] : renset(b, valgt);
      };
      const ens = navne(byggUdgaveFakta(input([...raekke(2, 'Erik'), ...raekke(5, 'Erik')], FOEDT), '1'));
      expect(ens).toHaveLength(1);
      expect(ens[0].valgtNavn).toMatchObject({ vaerdi: 'Erik' });
      for (const anden of ['Erich', null]) {
        const v = navne(byggUdgaveFakta(input([...raekke(2, 'Erik'), ...raekke(5, anden)], FOEDT), '1'));
        expect(v).toHaveLength(1);
        expect('valgtNavn' in v[0]).toBe(false);
      }
    });
  });

  it('udgave med kun fødenavn vises i udgaverMedFakta', () => {
    expect(udgaverMedFakta(input([n18('Anna Hansen'), f39('Hansen')]))).toEqual(['1', '3']);
  });

  it('invariant: fornavne kun hvor samme visning viser et fødenavn, som vaerdi ender på', () => {
    let tjekket = 0;
    for (const fx of FIXTURES) {
      for (const valgt of [null, ...fx.input.udgaver.map((u) => u.sourceId)]) {
        const vis = byggUdgaveFakta(fx.input, valgt);
        for (const l of vis.linjer) {
          if (l.fornavne === undefined) continue;
          expect(l.faktatype).toBe('navn');
          expect(l.omstridt || l.andre.length > 0, `${fx.navn}: delt linje er omstridt eller har andre udsagn`).toBe(false);
          // fornavnene kommer fra bogens tekst, eller — når bogensNavn står ved siden af — fra redaktørens valgte navn;
          // i begge tilfælde står et fødenavn i samme visning, og bogens tekst forsvinder aldrig (= vaerdi)
          if (l.bogensNavn) expect(l.bogensNavn.vaerdi).toBe(l.vaerdi);
          expect(vis.linjer.some((m) => m.faktatype === 'fødenavn'
            && (l.bogensNavn ? fornavneFoerFoedenavn(`${l.fornavne} ${m.vaerdi}`, m.vaerdi) === l.fornavne
              : fornavneFoerFoedenavn(l.vaerdi, m.vaerdi) === l.fornavne)),
            `${fx.navn}: »${l.fornavne}« uden fødenavn i visningen ${valgt}`).toBe(true);
          tjekket++;
        }
      }
    }
    expect(tjekket).toBeGreaterThanOrEqual(2);
  });
});

// #541 (spec 2026-11-30-samme-person-to-gange-design.md): en person med egen post i udgaven OG en omtale i ægtefællens
// post (»(se nr. N)«) — omtalens fakta, som egen post dækker, lægges ind under egen post. Opdigtede navne og datoer.
describe('byggUdgaveFakta: omtale under egen post (#541)', () => {
  const E = 500, O = 501;
  const navn = (pid: number, v: string, o: Partial<PublicPersonFactRow> = {}) =>
    r18({ person_id: pid, faktatype: 'navn', date_raw: null, vaerdi_tekst: v, ...o });
  const dato = (pid: number, faktatype: string, raw: string | null, min: string | null, tekstV: string | null = null) =>
    r18({ person_id: pid, faktatype, vaerdi_tekst: tekstV, date_raw: raw, date_min: min, date_max: min });
  const KORT = { '500': '1' };
  const vis = (rows: PublicPersonFactRow[], o: Partial<UdgaveFaktaInput> = {}) =>
    byggUdgaveFakta(input(rows, { udgaveForPersonRaekke: KORT, ...o }), '1');
  const vaerdier = (v: UdgaveFaktaVisning, t: string) => linje(v, t).map((l) => l.vaerdi);
  // #541 rest 3/12: et udækket navn fra en omtale uden koordinat står som dæmpet note under egen posts navn
  const navnenote = (v: UdgaveFaktaVisning) => linje(v, 'navn').map((l) => [l.vaerdi, ...(l.ogsaaSom ?? []).map((o) => `${o.frase}: ${o.vaerdi}`)]);

  it('navn i ægtefælle-form → én linje (egen posts)', () => {
    expect(vaerdier(vis([navn(E, 'Marie Sophie'), navn(O, 'Marie Sophie komtesse af Lund')], { slaegtsnavn: 'Lund' }), 'navn'))
      .toEqual(['Marie Sophie']);
  });
  it('dato uden sted i omtalen → én linje med stedet', () => {
    const v = vis([dato(E, 'fødsel', '3. maj 1801', '1801-05-03', '3. maj 1801 i Tønder'), dato(O, 'fødsel', '3. maj 1801', '1801-05-03')]);
    expect(vaerdier(v, 'fødsel')).toEqual(['3. maj 1801 i Tønder']);
  });
  it('samme titel → én linje', () => {
    const t = (pid: number) => r18({ person_id: pid, faktatype: 'titel', date_raw: null, vaerdi_tekst: 'komtesse' });
    expect(vaerdier(vis([t(E), t(O)]), 'titel')).toEqual(['komtesse']);
  });
  it('anden dato → to linjer', () => {
    const v = vis([dato(E, 'fødsel', '3. maj 1801', '1801-05-03'), dato(O, 'fødsel', '3. maj 1802', '1802-05-03')]);
    expect(vaerdier(v, 'fødsel')).toEqual(['3. maj 1801', '3. maj 1802']);
  });
  it('navnevariant (Margrethe/Margarethe) → én linje + note med omtalens tekst', () => {
    const v = vis([navn(E, 'Anna Margrethe'), navn(O, 'Anna Margarethe komtesse af Lund')]);
    expect(navnenote(v)).toEqual([['Anna Margrethe', 'et andet sted: Anna Margarethe komtesse af Lund']]);
  });
  it('omtale med en type, egen post mangler → vises', () => {
    const v = vis([navn(E, 'Anna'), dato(O, 'død', '9. juni 1870', '1870-06-09')]);
    expect(vaerdier(v, 'død')).toEqual(['9. juni 1870']);
  });
  it('egen posts navn er et redaktørfaktum → omtalen vises', () => {
    const v = vis([navn(E, 'Anna', { source_id: null, source_label: null }), navn(O, 'Anna komtesse af Lund')]);
    expect(vaerdier(v, 'navn')).toEqual(['Anna', 'Anna komtesse af Lund']);
  });
  it('omstridt → vises', () => {
    const v = vis([navn(E, 'Anna'), navn(O, 'Anna komtesse af Lund', { conclusion_status: 'omstridt' })]);
    expect(linje(v, 'navn')).toHaveLength(2);
  });
  it('0 egne poster → uændret', () => {
    const v = vis([navn(E, 'Anna'), navn(O, 'Anna komtesse af Lund')], { udgaveForPersonRaekke: {} });
    expect(linje(v, 'navn')).toHaveLength(2);
  });
  it('2 egne poster → uændret', () => {
    const v = vis([navn(E, 'Anna'), navn(O, 'Anna komtesse af Lund'), dato(502, 'død', '9. juni 1870', '1870-06-09')],
      { udgaveForPersonRaekke: { '500': '1', '502': '1' } });
    expect(linje(v, 'navn')).toHaveLength(2);
  });
  it('valgt null → uændret', () => {
    const v = byggUdgaveFakta(input([navn(E, 'Anna'), navn(O, 'Anna komtesse af Lund')], { udgaveForPersonRaekke: KORT }), null);
    expect(linje(v, 'navn')).toHaveLength(2);
  });
  it('date_min null og kun dato → ikke dækket', () => {
    const v = vis([dato(E, 'fødsel', null, null, 'omkr. 1801 i Tønder'), dato(O, 'fødsel', 'omkr. 1802', null)]);
    expect(linje(v, 'fødsel')).toHaveLength(2);
  });
  it('uopløst relativ dåb → vises', () => {
    const v = vis([dato(E, 'fødsel', '3. maj 1801', '1801-05-03'), dato(E, 'dåb', '5. maj 1801', '1801-05-05'),
      dato(O, 'dåb', 's.d.', null)]);
    expect(linje(v, 'dåb')).toHaveLength(2);
  });
  it('ekstra fornavn efter → én linje + note', () => {
    const v = vis([navn(E, 'Anna'), navn(O, 'Anna Marie komtesse af Lund')], { slaegtsnavn: 'Lund' });
    expect(navnenote(v)).toEqual([['Anna', 'et andet sted: Anna Marie komtesse af Lund']]);
  });
  it('ekstra fornavn før → én linje + note', () => {
    const v = vis([navn(E, 'Anna'), navn(O, 'Marie Anna Lund')], { slaegtsnavn: 'Lund' });
    expect(navnenote(v)).toEqual([['Anna', 'et andet sted: Marie Anna Lund']]);
  });
  it('rangtitel foran (ikke adelstitel) → én linje + note med titlen', () => {
    const v = vis([navn(E, 'Carl'), navn(O, 'Etatsraad Carl Greve Lund')], { slaegtsnavn: 'Lund' });
    expect(navnenote(v)).toEqual([['Carl', 'et andet sted: Etatsraad Carl Greve Lund']]);
  });
  it('1939-form: titel + slægtsnavn → én linje', () => {
    const v = vis([navn(E, 'Marie Sophie'), navn(O, 'Marie Sophie Comtesse Lund')], { slaegtsnavn: 'Lund' });
    expect(vaerdier(v, 'navn')).toEqual(['Marie Sophie']);
  });
  it('slægtsnavn alene: dækket med slaegtsnavn, ikke uden', () => {
    const rows = [navn(E, 'Anna'), navn(O, 'Anna Lund')];
    expect(vaerdier(vis(rows, { slaegtsnavn: 'Lund' }), 'navn')).toEqual(['Anna']);
    expect(navnenote(vis(rows))).toEqual([['Anna', 'et andet sted: Anna Lund']]);
  });
  it('slægtsnavn fra fødenavn-faktum', () => {
    const v = vis([navn(E, 'Anna'), navn(O, 'Anna Lund'), r18({ person_id: O, faktatype: 'fødenavn', date_raw: null, vaerdi_tekst: 'Lund' })]);
    expect(vaerdier(v, 'navn')).toEqual(['Anna']);
  });
  it('slægtsnavn + til <gods> → én linje', () => {
    const v = vis([navn(E, 'Carl'), navn(O, 'Carl Lund til Holmgaard')], { slaegtsnavn: 'Lund' });
    expect(vaerdier(v, 'navn')).toEqual(['Carl']);
  });
  it('store og små bogstaver skal være ens (ellers note)', () => {
    const v = vis([navn(E, 'anna'), navn(O, 'Anna komtesse af Lund')]);
    expect(navnenote(v)).toEqual([['anna', 'et andet sted: Anna komtesse af Lund']]);
  });
  // ---- #541 restmåling 2/12: kaldenavn i parentes i egen post (opdigtede navne) ----
  it('kaldenavn i parentes i egen post, omtalen uden → én linje (egen posts)', () => {
    const v = vis([navn(E, 'Marie (Mimi) Sophie'), navn(O, 'Marie Sophie Comtesse Lund')], { slaegtsnavn: 'Lund' });
    expect(vaerdier(v, 'navn')).toEqual(['Marie (Mimi) Sophie']);
  });
  it('omtalen bruger kaldenavnet i stedet for navnet foran parentesen → én linje', () => {
    const v = vis([navn(E, 'Hinrich (Henrik) Carl'), navn(O, 'Henrik Carl Greve Lund')], { slaegtsnavn: 'Lund' });
    expect(vaerdier(v, 'navn')).toEqual(['Hinrich (Henrik) Carl']);
  });
  it('kaldenavnet står kun i omtalen → ikke dækket, omtalen som note (siger noget nyt)', () => {
    const v = vis([navn(E, 'Marie Sophie'), navn(O, 'Marie (Mimi) Sophie Comtesse Lund')], { slaegtsnavn: 'Lund' });
    expect(navnenote(v)).toEqual([['Marie Sophie', 'et andet sted: Marie (Mimi) Sophie Comtesse Lund']]);
  });
  it('parentes i egen post, men omtalen har et andet ekstra fornavn → note', () => {
    const v = vis([navn(E, 'Marie (Mimi) Sophie'), navn(O, 'Marie Sophie Louise Comtesse Lund')], { slaegtsnavn: 'Lund' });
    expect(navnenote(v)).toEqual([['Marie (Mimi) Sophie', 'et andet sted: Marie Sophie Louise Comtesse Lund']]);
  });
  it('parentes i egen post og stavevariant i omtalen → note', () => {
    const v = vis([navn(E, 'Anna (Lilli) Margrethe'), navn(O, 'Anna Margarethe Comtesse Lund')], { slaegtsnavn: 'Lund' });
    expect(navnenote(v)).toEqual([['Anna (Lilli) Margrethe', 'et andet sted: Anna Margarethe Comtesse Lund']]);
  });
  it('kaldenavn i stedet for et ord, der ikke står foran parentesen → note', () => {
    const v = vis([navn(E, 'Hinrich (Henrik) Carl'), navn(O, 'Hinrich Henrik Greve Lund')], { slaegtsnavn: 'Lund' });
    expect(navnenote(v)).toEqual([['Hinrich (Henrik) Carl', 'et andet sted: Hinrich Henrik Greve Lund']]);
  });
  // ---- #541 rest 3/12: afgrænsningen af noten ----
  it('noten bærer omtalens side', () => {
    const v = vis([navn(E, 'Anna Margrethe'), navn(O, 'Anna (Lilli) Margarethe Comtesse Lund', { side: '70' })]);
    expect(navnenote(v)).toEqual([['Anna Margrethe', 'på s. 70: Anna (Lilli) Margarethe Comtesse Lund']]);
  });
  it('kun navn: en anden dato i omtalen står stadig som egen linje', () => {
    const v = vis([dato(E, 'fødsel', '3. maj 1801', '1801-05-03'), dato(O, 'fødsel', '3. maj 1802', '1802-05-03')]);
    expect(linje(v, 'fødsel').map((l) => [l.vaerdi, l.ogsaaSom ?? []])).toEqual([['3. maj 1801', []], ['3. maj 1802', []]]);
  });
  it('omtale med egen koordinat (anden egen post) → to linjer som før', () => {
    const v = vis([navn(E, 'Anna Margrethe'), navn(O, 'Anna Margarethe Lund')], { udgaveForPersonRaekke: { '500': '1', '501': '1' } });
    expect(navnenote(v)).toEqual([['Anna Margrethe'], ['Anna Margarethe Lund']]);
  });
  it('egen post uden navn → omtalens navn står som i dag', () => {
    const v = vis([dato(E, 'fødsel', '3. maj 1801', '1801-05-03'), navn(O, 'Anna Margarethe Lund')]);
    expect(navnenote(v)).toEqual([['Anna Margarethe Lund']]);
  });
  it('omtalens navnenote tæller stadig i den anden udgaves »skriver« (intet falsk ✓)', () => {
    const r39 = (pid: number, v: string) => tekst({ person_id: pid, faktatype: 'navn', vaerdi_tekst: v, source_id: 3, source_label: 'DAA 1939' });
    const rows = [r39(E, 'Anna Margrethe'), r39(O, 'Anna (Lilli) Margarethe'), navn(502, 'Anna Margrethe')];
    const inp = input(rows, { udgaveForPersonRaekke: { '500': '3', '502': '1' } });
    expect(linje(byggUdgaveFakta(inp, '1'), 'navn').map((l) => l.noter))
      .toEqual([[{ art: 'skriver', udgave: D39, vaerdier: ['Anna Margrethe', 'Anna (Lilli) Margarethe'] }]]);
    expect(navnenote(byggUdgaveFakta(inp, '3'))).toEqual([['Anna Margrethe', 'et andet sted: Anna (Lilli) Margarethe']]);
  });
  // ---- slutreview 30/11 ----
  it('I1: omtalens opløste dåb (s.d.) afviger fra egen posts → to linjer, selv med ens date_min', () => {
    const v = vis([dato(E, 'fødsel', '3. maj 1801', '1801-05-03'), dato(E, 'dåb', '3. maj 1801', '1801-05-03'),
      dato(O, 'fødsel', '4. maj 1801', '1801-05-04'), dato(O, 'dåb', 's.d.', '1801-05-03')]);
    expect(linje(v, 'dåb')).toHaveLength(2);
  });
  it('I1: omtalens opløste dåb (s.d.) er ens med egen posts → én linje', () => {
    const v = vis([dato(E, 'fødsel', '3. maj 1801', '1801-05-03'), dato(E, 'dåb', '3. maj 1801', '1801-05-03'),
      dato(O, 'fødsel', '3. maj 1801', '1801-05-03'), dato(O, 'dåb', 's.d.', '1801-05-03')]);
    expect(vaerdier(v, 'dåb')).toEqual(['3. maj 1801']);
  });
  it('I1: »omkr. 1801« mod »1801« med ens date_min → to linjer', () => {
    const aar = (pid: number, raw: string) => r18({ person_id: pid, faktatype: 'fødsel', date_raw: raw, date_min: '1801-01-01', date_max: '1801-12-31' });
    expect(linje(vis([aar(E, '1801'), aar(O, 'omkr. 1801')]), 'fødsel')).toHaveLength(2);
  });
  it('I2: fremmed slægt efter »von«/»af« → ikke dækket (note) og intet falsk ✓ fra den anden udgave', () => {
    for (const omt of ['Marie von Holstein', 'Marie Comtesse af Holstein']) {
      const inp = input([navn(E, 'Marie'), navn(O, omt), r39({ person_id: 600, faktatype: 'navn', date_raw: null, vaerdi_tekst: 'Marie' })],
        { udgaveForPersonRaekke: { '500': '1', '600': '3' }, slaegtsnavn: 'Lund' });
      // #541 rest 3/12: ikke dækket → omtalen står som note (ikke skjult) og tæller stadig i 1939's sammenligning
      expect(navnenote(byggUdgaveFakta(inp, '1')), omt).toEqual([['Marie', `et andet sted: ${omt}`]]);
      expect(linje(byggUdgaveFakta(inp, '3'), 'navn')[0].noter.some((n) => n.art === 'enig'), omt).toBe(false);
    }
  });
  it('M2: et fødenavn fra en anden udgave eller fra redaktøren frigiver intet fornavn', () => {
    const f39 = r39({ person_id: 600, faktatype: 'fødenavn', date_raw: null, vaerdi_tekst: 'Marie Lund' });
    // ikke dækket → omtalen står som note (#541 rest 3/12), aldrig skjult
    expect(navnenote(vis([navn(E, 'Anna'), navn(O, 'Anna Marie Lund'), f39], { udgaveForPersonRaekke: { '500': '1', '600': '3' }, slaegtsnavn: 'Lund' })))
      .toEqual([['Anna', 'et andet sted: Anna Marie Lund']]);
    const red = r18({ person_id: O, faktatype: 'fødenavn', date_raw: null, vaerdi_tekst: 'Bille', source_id: null, source_label: null });
    expect(navnenote(vis([navn(E, 'Anna'), navn(O, 'Anna Bille Lund'), red], { slaegtsnavn: 'Lund' })))
      .toEqual([['Anna', 'et andet sted: Anna Bille Lund']]);
  });
  it('M3: tilnavn eller OCR-fejl med lille forbogstav → ikke dækket (note, #541 rest 3/12)', () => {
    for (const omt of ['Carl den yngre', 'Carl d. y.', 'Anna marie Lund']) {
      const e = omt.startsWith('Carl') ? 'Carl' : 'Anna';
      expect(navnenote(vis([navn(E, e), navn(O, omt)], { slaegtsnavn: 'Lund' })), omt).toEqual([[e, `et andet sted: ${omt}`]]);
    }
  });
  it('RF3: to egne poster i 2018-20, én i 1939 → kun 1939 filtreres', () => {
    const inp = input([navn(E, 'Anna'), navn(O, 'Anna komtesse af Lund'), dato(502, 'død', '9. juni 1870', '1870-06-09'),
      n39(600, 'Anna'), n39(601, 'Anna Comtesse Lund')], { udgaveForPersonRaekke: { '500': '1', '502': '1', '600': '3' }, slaegtsnavn: 'Lund' });
    expect(linje(byggUdgaveFakta(inp, '1'), 'navn')).toHaveLength(2);
    expect(vaerdier(byggUdgaveFakta(inp, '3'), 'navn')).toEqual(['Anna']);
  });

  // prod-tjek 30/11: web og mobil giver HELE modellens koordinatkort med (alle personer), ikke kun personens rækker —
  // egen post tælles derfor kun blandt personens egne rækker
  it('koordinatkortet rummer andre personer (hele modellen) → stadig dækket', () => {
    const v = vis([navn(E, 'Anna'), navn(O, 'Anna komtesse af Lund')],
      { udgaveForPersonRaekke: { '500': '1', '998': '1', '999': '1', '997': '3' }, slaegtsnavn: 'Lund' });
    expect(vaerdier(v, 'navn')).toEqual(['Anna']);
  });

  // ---- noter fra den anden udgave og invariant på rå rækker ----
  const n39 = (pid: number, v: string) => r39({ person_id: pid, faktatype: 'navn', date_raw: null, vaerdi_tekst: v });
  const begge = (navn39: string, omt39: string) => input([
    navn(E, 'Marie Sophie'), navn(O, 'Marie Sophie komtesse af Lund'),
    dato(E, 'fødsel', '3. maj 1801', '1801-05-03', '3. maj 1801 i Tønder'), dato(O, 'fødsel', '3. maj 1801', '1801-05-03'),
    n39(600, navn39), n39(601, omt39),
    r39({ person_id: 600, faktatype: 'fødsel', date_raw: '3 Maj 1801', date_min: '1801-05-03', date_max: '1801-05-03' }),
    r39({ person_id: 601, faktatype: 'fødsel', date_raw: '3 Maj 1801', date_min: '1801-05-03', date_max: '1801-05-03' }),
  ], { udgaveForPersonRaekke: { '500': '1', '600': '3' }, slaegtsnavn: 'Lund' });
  // undækket navnevariant i 1939's omtale → indgår i invarianterne (✓-egenskab, »note eller kunI«, #541-invarianten)
  const fx541 = fixture('#541: egen post + omtale i begge udgaver', begge('Marie Sophie', 'Marie Sophia Comtesse Lund'));
  fixture('#541: dækket omtale i begge udgaver', begge('Marie Sophie', 'Marie Sophie Comtesse Lund'));
  // ekstra fornavn og fremmed slægt i omtalen — må aldrig skjules (oraklet fanger det, hvis reglen løsnes)
  fixture('#541: ekstra fornavn og fremmed slægt i omtalen', begge('Marie', 'Marie Anna von Holstein'));

  const navneNoter = (inp: UdgaveFaktaInput) => linje(byggUdgaveFakta(inp, '1'), 'navn').flatMap((l) => l.noter);
  it('dækket omtale i den anden udgave giver ingen ekstra skriver-værdi', () => {
    expect(navneNoter(begge('Marie Sophie', 'Marie Sophie Comtesse Lund'))).toEqual([{ art: 'enig', udgave: D39 }]);
    expect(navneNoter(begge('Marie Sofie', 'Marie Sofie Comtesse Lund')))
      .toEqual([{ art: 'skriver', udgave: D39, vaerdier: ['Marie Sofie'] }]);
  });
  it('udækket omtale i den anden udgave står i noten', () => {
    const noter = navneNoter(fx541);
    expect(noter).toHaveLength(1);
    expect(noter[0]).toMatchObject({ art: 'skriver', vaerdier: ['Marie Sophie', 'Marie Sophia Comtesse Lund'] });
  });
  it('✓ kun ved ens hovedopslag', () => {
    expect(navneNoter(begge('Marie Sophie', 'Marie Sophie Comtesse Lund'))[0].art).toBe('enig');
    expect(navneNoter(begge('Marie Sofie', 'Marie Sophie Comtesse Lund'))[0].art).toBe('skriver');
  });
  it('fødslen står én gang og får ✓ fra 1939', () => {
    const l = linje(byggUdgaveFakta(fx541, '1'), 'fødsel');
    expect(l.map((x) => x.vaerdi)).toEqual(['3. maj 1801 i Tønder']);
  });

  // V1 (Opus-review 3): oraklet bygges af input-rækkerne, ikke af byggUdgaveFakta. Et omtalefaktum, der ikke står som
  // linje, skal have hver af sine ikke-tomme værdier dækket af en række på egen post af samme type: ens, eller den ene
  // står i den anden, og for datotyper samme date_min/date_max.
  it('invariant #541: et skjult omtalefaktum er dækket af egen post (rå rækker)', () => {
    let tjekket = 0;
    for (const fx of FIXTURES) {
      const raekkeUdgave = udgaveForRaekker(fx.input);
      for (const u of fx.input.udgaver) {
        const egne = [...new Set(fx.input.rows.map((r) => String(r.person_id)))]
          .filter((p) => fx.input.udgaveForPersonRaekke[p] === u.sourceId);
        if (egne.length !== 1) continue;
        const vis = byggUdgaveFakta(fx.input, u.sourceId);
        const viste = new Set(vis.linjer.flatMap((l) => l.noegle.slice(l.noegle.indexOf(':') + 1).split('+')));
        // #541 rest 3/12: en omtales navn, der står som dæmpet note, er vist (ikke skjult)
        const somNote = new Set(vis.linjer.flatMap((l) => [...(l.ogsaaSom ?? []), ...(l.daempet ? [l.daempet] : [])]
          .map((o) => `${l.faktatype}|${o.vaerdi}`)));
        const omtaler = new Map<string, PublicPersonFactRow[]>();
        for (const r of fx.input.rows) {
          if (raekkeUdgave[String(r.person_id)] !== u.sourceId || String(r.person_id) === egne[0]) continue;
          if (FAKTA_UDELADT.includes(r.faktatype)) continue;
          omtaler.set(String(r.fact_id), [...(omtaler.get(String(r.fact_id)) ?? []), r]);
        }
        for (const [fid, rs] of omtaler) {
          if (viste.has(fid)) continue;
          for (const o of rs) {
            const vo = factValue(o);
            if (vo === '—') continue;
            if (somNote.has(`${o.faktatype}|${vo}`)) { tjekket++; continue; }
            // O selv: ikke omstridt og ingen relativ dato — ellers må den aldrig skjules
            const oOk = o.conclusion_status !== 'omstridt' && (RELATIV_FRI.includes(o.faktatype) || !erRelativDato(vo));
            const daekket = oOk && fx.input.rows.some((e) => {
              // E: udgavens egne ord på egen post (kilde i udgaven), ikke omstridt
              if (String(e.person_id) !== egne[0] || e.faktatype !== o.faktatype || e.conclusion_status === 'omstridt'
                || String(e.source_id) !== u.sourceId) return false;
              const ve = factValue(e);
              if (o.faktatype === 'navn') {
                // groft, uafhængigt af koden: E står i O med ordgrænse og ens versaler, og hvert ekstra ord med stort
                // forbogstav er en adelstitel eller et slægtsord (slægtens navn / sidste ord i et fødenavn i udgaven)
                const i = vo.indexOf(ve);
                if (i === -1 || /\p{L}/u.test(vo[i - 1] ?? '') || /\p{L}/u.test(vo[i + ve.length] ?? '')) return false;
                const slaegt = new Set([...(fx.input.slaegtsnavn ?? '').split(' '), ...fx.input.rows
                  .filter((r) => r.faktatype === 'fødenavn' && String(r.source_id) === u.sourceId)
                  .map((r) => (r.vaerdi_tekst ?? '').split(' ').pop() ?? '')]);
                const ekstra = (vo.slice(0, i) + ' ' + vo.slice(i + ve.length)).split(/\s+/u).filter((w) => /^\p{Lu}/u.test(w));
                return ekstra.every((w) => ['greve', 'grevinde', 'komtesse', 'comtesse', 'baron', 'baronesse', 'lensgreve']
                  .includes(w.toLowerCase()) || slaegt.has(w) || vo.includes(`til ${w}`));
              }
              if (['fødsel', 'dåb', 'død', 'begravelse'].includes(o.faktatype)) {
                const ordret = (hel: string, del: string) => {
                  const i = hel.indexOf(del);
                  return i !== -1 && !/[\p{L}\p{N}]/u.test(hel[i - 1] ?? '') && !/[\p{L}\p{N}]/u.test(hel[i + del.length] ?? '');
                };
                return e.date_min != null && e.date_min === o.date_min && e.date_max === o.date_max
                  && (e.date_qualifier ?? 'exact') === (o.date_qualifier ?? 'exact')
                  && (e.date_certainty ?? 'certain') === (o.date_certainty ?? 'certain')
                  && (faktaVaerdierEns(o.faktatype, ve, vo) || ordret(ve, vo));
              }
              return faktaVaerdierEns(o.faktatype, ve, vo);
            });
            expect(daekket, `${fx.navn}: skjult ${o.faktatype} »${vo}« i ${u.label}`).toBe(true);
            tjekket++;
          }
        }
      }
    }
    expect(tjekket).toBeGreaterThanOrEqual(4);
  });
});

// #541 rest (spec 2026-12-01-henvisningsposter-design.md »Visning«): bogens henvisningspost og redaktionens fejlpost er
// markeret som data (postMarkeringer, rå række-id'er); 1939's oversigtsomtaler udledes af koordinatens herkomst. En
// markeret posts fakta, som hovedopslaget dækker, vises ikke; de udækkede står som dæmpet note og indgår aldrig i
// puljen. Opdigtede navne, datoer og numre.
describe('byggUdgaveFakta: henvisnings- og fejlposter (#541 rest)', () => {
  const Y = 600, X = 601;
  const kd = (sourceId: string, o: Partial<Koordinat> = {}): Koordinat =>
    ({ sourceId, nr: null, side: null, provenance: 'placement', ...o });
  const t18 = (pid: number, faktatype: string, v: string, o: Partial<PublicPersonFactRow> = {}) =>
    r18({ person_id: pid, faktatype, date_raw: null, vaerdi_tekst: v, ...o });
  const t39 = (pid: number, faktatype: string, v: string, o: Partial<PublicPersonFactRow> = {}) =>
    r39({ person_id: pid, faktatype, date_raw: null, vaerdi_tekst: v, ...o });
  const d18 = (pid: number, faktatype: string, raw: string, min: string | null) =>
    r18({ person_id: pid, faktatype, date_raw: raw, date_min: min, date_max: min });
  const d39 = (pid: number, faktatype: string, raw: string, min: string | null) =>
    r39({ person_id: pid, faktatype, date_raw: raw, date_min: min, date_max: min });
  const HENVIS: PostMarkering[] = [{ fra: '601', til: '600', rolle: 'henviser_til' }];
  const FEJL: PostMarkering[] = [{ fra: '601', til: '600', rolle: 'fejlpost_af' }];
  // henvisningspost i 2018-20: Y = II-13 (hovedopslaget), X = II-14 (henvisningen)
  const i18 = (rows: PublicPersonFactRow[], o: Partial<UdgaveFaktaInput> = {}) => input(rows, {
    udgaveForPersonRaekke: { '600': '1', '601': '1', '610': '3' },
    koordinatForPersonRaekke: { '600': kd('1', { nr: 'II-13' }), '601': kd('1', { nr: 'II-14' }), '610': kd('3', { side: '40' }) },
    postMarkeringer: HENVIS,
    ...o,
  });
  // fejlpost i 1939: Y = s. 11 (den rigtige), X = s. 12 (fejlen); 602 = 2018-20's post
  const i39 = (rows: PublicPersonFactRow[], o: Partial<UdgaveFaktaInput> = {}) => input(rows, {
    udgaveForPersonRaekke: { '600': '3', '601': '3', '602': '1' },
    koordinatForPersonRaekke: { '600': kd('3', { side: '11' }), '601': kd('3', { side: '12' }), '602': kd('1', { nr: 'II-12' }) },
    postMarkeringer: FEJL,
    ...o,
  });
  const ogsaa = (v: UdgaveFaktaVisning) => v.linjer.flatMap((l) => l.ogsaaSom ?? []);

  // #543: en markeret posts rensede navn bliver aldrig `valgtNavn` — den dæmpede note er uændret
  it('#543: markeret post med renset navn → ingen valgtNavn, samme dæmpede note', () => {
    const rows = () => {
      const bog = t18(X, 'navn', 'Erik Christian lensgreve de Holm', { chosen: false });
      return [t18(Y, 'navn', 'Erik'), bog,
        t18(X, 'navn', 'Erik Christian de Holm', { fact_id: bog.fact_id, source_id: null, source_label: null })];
    };
    const med = byggUdgaveFakta(i18(rows(), { foedtISlaegten: true, slaegtsnavn: 'Holm' }), '1');
    const uden = byggUdgaveFakta(i18(rows(), { slaegtsnavn: 'Holm' }), '1');
    expect(ogsaa(med)).toHaveLength(1);
    const udenIder = (v: UdgaveFaktaVisning) => ogsaa(v).map(({ factIds: _f, ...o }) => o); // hvert kald har nye fakta
    expect(udenIder(med)).toEqual(udenIder(uden));
    expect(med.linjer.some((l) => 'valgtNavn' in l)).toBe(false);
  });
  // #543 final review I1 (prod-formen hos 298): hovedopslaget har selv et renset navn, og den markerede post står som
  // dæmpet note — linjen bærer hovedopslagets `valgtNavn`, `vaerdi` er bogens tekst, og noten står én gang.
  it('#543: hovedopslag med renset navn + markeret post → valgtNavn på linjen og én dæmpet note', () => {
    const rows = () => {
      const bogY = t18(Y, 'navn', 'Erik de Holm', { chosen: false });
      return [bogY, t18(Y, 'navn', 'Erik', { fact_id: bogY.fact_id, source_id: null, source_label: null }),
        t18(X, 'navn', 'Erik Christian lensgreve de Holm')];
    };
    const v = byggUdgaveFakta(i18(rows(), { foedtISlaegten: true, slaegtsnavn: 'Holm' }), '1');
    const navnelinjer = v.linjer.filter((l) => l.faktatype === 'navn');
    expect(navnelinjer).toHaveLength(1);
    expect(navnelinjer[0]).toMatchObject({ vaerdi: 'Erik de Holm', valgtNavn: { vaerdi: 'Erik', medSlaegtsnavn: false } });
    expect(ogsaa(v)).toHaveLength(1);
    expect(ogsaa(v)[0].vaerdi).toBe('Erik Christian lensgreve de Holm');
  });

  // ---- fixtures (på describe-niveau, så invarianterne i første describe også ser dem) ----
  const fxHenvis = fixture('#541 rest: henvisningspost med navn i anden form', i18([
    t18(Y, 'navn', 'Anna af Lund'), t18(X, 'navn', 'Anna komtesse af Lund'),
    d18(Y, 'fødsel', '3. maj 1801', '1801-05-03'), d18(X, 'fødsel', '3. maj 1801', '1801-05-03'),
    t39(610, 'navn', 'Anna af Lund'), d39(610, 'fødsel', '3 Maj 1801', '1801-05-03'),
  ]));
  const fxFejl = fixture('#541 rest: fejlpost med anden fødsel og samme død', i39([
    d39(Y, 'fødsel', '7. marts 1688', '1688-03-07'), d39(Y, 'død', '12 juni 1742', '1742-06-12'),
    d39(X, 'fødsel', '1699', null), d39(X, 'død', '12 Juni 1742', null),
    d18(602, 'fødsel', '7. marts 1688', '1688-03-07'), d18(602, 'død', '12. juni 1742', '1742-06-12'),
  ]));
  const fxDaempet = fixture('#541 rest: hovedopslaget mangler typen', i18([
    t18(Y, 'navn', 'Anna'), t18(X, 'navn', 'Anna'), t18(X, 'titel', 'kammerjunker'),
    t18(X, 'forældrefamilie', 'Familie 12'),
    t39(610, 'navn', 'Anna'), t39(610, 'titel', 'kammerjunker'),
  ]));
  const fxOversigt = fixture('#541 rest: oversigt (legacy) + én placement', input([
    t39(Y, 'navn', 'Anna'), t39(X, 'navn', 'Anna Comtesse Lund'), d39(X, 'død', '9 Juni 1870', '1870-06-09'),
    t18(602, 'navn', 'Anna'),
  ], {
    udgaveForPersonRaekke: { '600': '3', '601': '3', '602': '1' },
    koordinatForPersonRaekke: { '600': kd('3', { side: '11' }), '601': kd('3', { provenance: 'legacy_external_id' }), '602': kd('1') },
    slaegtsnavn: 'Lund',
  }));

  it('henvisningspost med navn i anden form → én navnelinje + ogsaaSom; dato, hovedopslaget har → én linje', () => {
    const v = byggUdgaveFakta(fxHenvis, '1');
    expect(linje(v, 'navn').map((l) => l.vaerdi)).toEqual(['Anna af Lund']);
    expect(linje(v, 'navn')[0].ogsaaSom).toEqual([{ udgave: D18, frase: 'som II-14', vaerdi: 'Anna komtesse af Lund', fejl: false, factIds: expect.any(Array) }]);
    expect(linje(v, 'fødsel').map((l) => [l.vaerdi, l.ogsaaSom])).toEqual([['3. maj 1801', undefined]]);
    // 1939's navn er ens med hovedopslaget → ✓, og henvisningens form er ingen »skriver«-værdi
    expect(linje(v, 'navn')[0].noter).toEqual([{ art: 'enig', udgave: D39 }]);
    // set fra 1939: henvisningens navn står hverken i noten eller under »Kun i …«
    const w = byggUdgaveFakta(fxHenvis, '3');
    expect(linje(w, 'navn')[0].noter).toEqual([{ art: 'enig', udgave: D18 }]);
    expect(w.kunI).toEqual([]);
  });

  it('fejlpost med anden fødsel og samme død', () => {
    const v = byggUdgaveFakta(fxFejl, '3');
    const f = linje(v, 'fødsel');
    expect(f.map((l) => l.vaerdi)).toEqual(['7. marts 1688']);
    expect(f[0].ogsaaSom).toEqual([{ udgave: D39, frase: 'på s. 12', vaerdi: '1699', fejl: true, factIds: expect.any(Array) }]);
    const d = linje(v, 'død');
    expect(d.map((l) => l.vaerdi)).toEqual(['12. juni 1742']);
    expect(d[0].ogsaaSom).toBeUndefined();
    expect(v.linjer.some((l) => l.daempet)).toBe(false);
  });

  it('markeret værdi indgår ikke i anden udgaves note', () => {
    const v = byggUdgaveFakta(fxFejl, '1');
    expect(linje(v, 'fødsel').map((l) => l.noter)).toEqual([[{ art: 'enig', udgave: D39 }]]);
    expect(linje(v, 'død').map((l) => l.noter)).toEqual([[{ art: 'enig', udgave: D39 }]]);
    expect(v.kunI).toEqual([]);
    expect(ogsaa(v)).toEqual([]);
  });

  it('hovedopslaget mangler typen → daempet linje (aldrig en udeladt type, aldrig ✓)', () => {
    const v = byggUdgaveFakta(fxDaempet, '1');
    const t = linje(v, 'titel');
    expect(t).toHaveLength(1);
    expect(t[0].daempet).toEqual({ udgave: D18, frase: 'som II-14', vaerdi: 'kammerjunker', fejl: false, factIds: expect.any(Array) });
    expect(t[0].vaerdi).toBe('kammerjunker');
    expect(t[0].noter).toEqual([]);
    // 1939's titel kan ikke parres med en dæmpet note → »Kun i DAA 1939«
    expect(v.kunI).toEqual([{ udgave: D39, faktatype: 'titel', vaerdier: ['kammerjunker'], factIds: expect.any(Array) }]);
    expect(linje(v, 'navn').map((l) => [l.vaerdi, l.ogsaaSom])).toEqual([['Anna', undefined]]);
    expect(v.linjer.some((l) => l.faktatype === 'forældrefamilie')).toBe(false);
    // set fra 1939: den markerede titel er ingen ✓-kilde og ingen »Kun i …«
    const w = byggUdgaveFakta(fxDaempet, '3');
    expect(linje(w, 'titel')[0].noter).toEqual([]);
    expect(w.kunI).toEqual([]);
  });

  it('omstridt faktum, faktum uden valg og redaktørfaktum på markeret række vises som i dag', () => {
    const rows = [
      t18(Y, 'navn', 'Anna'),
      t18(X, 'titel', 'kammerjunker', { fact_id: 6010, assertion_id: 60100, conclusion_status: 'omstridt' }),
      t18(X, 'titel', 'kammerherre', { fact_id: 6010, assertion_id: 60101, conclusion_status: 'omstridt', chosen: false }),
      d18(X, 'død', '9. juni 1870', '1870-06-09'),
      { ...d18(X, 'død', '9. juni 1871', '1871-06-09'), chosen: false },
      t18(X, 'dekoration', 'R.', { source_id: null, source_label: null }),
    ];
    // de to dødsudsagn på samme faktum, ingen valgt
    rows[3] = { ...rows[3], chosen: false, conclusion_status: 'omstridt' };
    rows[4] = { ...rows[4], fact_id: rows[3].fact_id, conclusion_status: 'omstridt' };
    const v = byggUdgaveFakta(i18(rows), '1');
    const t = linje(v, 'titel');
    expect(t.map((l) => [l.vaerdi, l.omstridt, l.andre.map((a) => a.value), l.daempet])).toEqual([['kammerjunker', true, ['kammerherre'], undefined]]);
    const d = linje(v, 'død');
    expect(d.map((l) => [l.vaerdi, l.andre.map((a) => a.value).sort(), l.daempet])).toEqual([['', ['9. juni 1870', '9. juni 1871'], undefined]]);
    expect(linje(v, 'dekoration').map((l) => [l.vaerdi, l.daempet])).toEqual([['R.', undefined]]);
    expect(ogsaa(v)).toEqual([]);
  });

  // Kontrollerens afgørelse (fix-runde 1): en oversigtsrække foldes som en markeret post under den ene placement —
  // dækket → væk, udækket → dæmpet note uden »(formentlig fejl i bogen)«. Opdigtede værdier.
  it('oversigt (legacy) + én placement: dækket navn væk, udækket type som dæmpet linje', () => {
    const v = byggUdgaveFakta(fxOversigt, '3');
    expect(linje(v, 'navn').map((l) => [l.vaerdi, l.ogsaaSom])).toEqual([['Anna', undefined]]);
    expect(linje(v, 'død').map((l) => [l.vaerdi, l.daempet])).toEqual([
      ['9. juni 1870', { udgave: D39, frase: 'i oversigten', vaerdi: '9. juni 1870', fejl: false, factIds: expect.any(Array) }],
    ]);
    expect(linje(byggUdgaveFakta(fxOversigt, '1'), 'navn')[0].noter).toEqual([{ art: 'enig', udgave: D39 }]);
  });

  const ov = (rows: PublicPersonFactRow[]) => byggUdgaveFakta(input(rows, {
    udgaveForPersonRaekke: { '620': '3', '621': '3' },
    koordinatForPersonRaekke: { '620': kd('3', { side: '8' }), '621': kd('3', { side: '9', provenance: 'legacy_external_id' }) },
  }), '3');
  // også i invarianterne (V1 udvidet dækker oversigtsrækker): grov dato, kortform af navnet, type hovedopslaget mangler
  fixture('#541 rest: oversigt med grov dato og kortform', input([
    t39(620, 'navn', 'Joachim'), d39(620, 'død', '3. maj 1650', '1650-05-03'),
    t39(621, 'navn', 'Achim'), d39(621, 'død', '1650', '1650-01-01'), t39(621, 'titel', 'kammerjunker'),
    t18(622, 'navn', 'Joachim'), d18(622, 'død', '3. maj 1650', '1650-05-03'),
  ], {
    udgaveForPersonRaekke: { '620': '3', '621': '3', '622': '1' },
    koordinatForPersonRaekke: { '620': kd('3', { side: '8' }), '621': kd('3', { side: '9', provenance: 'legacy_external_id' }), '622': kd('1') },
  }));
  it('oversigt: grov dato under hovedopslagets → én linje + note', () => {
    const v = ov([t39(620, 'navn', 'Joachim'), d39(620, 'død', '3. maj 1650', '1650-05-03'), d39(621, 'død', '1650', '1650-01-01')]);
    const d = linje(v, 'død');
    expect(d.map((l) => l.vaerdi)).toEqual(['3. maj 1650']);
    expect(d[0].ogsaaSom).toEqual([{ udgave: D39, frase: 'på s. 9', vaerdi: '1650', fejl: false, factIds: expect.any(Array) }]);
    expect(ogsaaSomTekst(d[0].ogsaaSom![0], 'mand')).toBe('DAA 1939 nævner ham også på s. 9: 1650');
  });
  // kontrollerens afgørelse: en oversigtsrækkes nr er et internt id (fx »1939-7«), ikke noget læseren kan slå op →
  // »på s. N« med trykt side, ellers »i oversigten«
  it('oversigt: frasen er siden eller »i oversigten«, aldrig nr', () => {
    for (const [k, tekst] of [
      [{ nr: '1939-7', side: null }, 'DAA 1939 nævner ham også i oversigten: 1650'],
      [{ nr: '1939-7', side: '9' }, 'DAA 1939 nævner ham også på s. 9: 1650'],
    ] as [Partial<Koordinat>, string][]) {
      const v = byggUdgaveFakta(input([t39(620, 'navn', 'Joachim'), d39(620, 'død', '3. maj 1650', '1650-05-03'),
        d39(621, 'død', '1650', '1650-01-01')], {
        udgaveForPersonRaekke: { '620': '3', '621': '3' },
        koordinatForPersonRaekke: { '620': kd('3', { side: '8' }), '621': kd('3', { ...k, provenance: 'legacy_external_id' }) },
      }), '3');
      expect(ogsaa(v).map((o) => ogsaaSomTekst(o, 'mand'))).toEqual([tekst]);
    }
  });
  it('oversigt: navneform (Achim / Joachim) → én navnelinje + note', () => {
    const v = ov([t39(620, 'navn', 'Joachim'), t39(621, 'navn', 'Achim')]);
    expect(linje(v, 'navn').map((l) => [l.vaerdi, l.ogsaaSom])).toEqual([
      ['Joachim', [{ udgave: D39, frase: 'på s. 9', vaerdi: 'Achim', fejl: false, factIds: expect.any(Array) }]],
    ]);
  });
  it('oversigt: type hovedopslaget mangler → dæmpet linje; omstridt → almindelig linje', () => {
    const v = ov([t39(620, 'navn', 'Joachim'), t39(621, 'titel', 'kammerjunker'),
      t39(621, 'dekoration', 'R.', { fact_id: 6211, assertion_id: 62110, conclusion_status: 'omstridt' }),
      t39(621, 'dekoration', 'K.', { fact_id: 6211, assertion_id: 62111, conclusion_status: 'omstridt', chosen: false })]);
    expect(linje(v, 'titel').map((l) => l.daempet)).toEqual([{ udgave: D39, frase: 'på s. 9', vaerdi: 'kammerjunker', fejl: false, factIds: expect.any(Array) }]);
    expect(linje(v, 'dekoration').map((l) => [l.vaerdi, l.omstridt, l.daempet])).toEqual([['R.', true, undefined]]);
  });
  it('oversigt: person uden koordinater → uændret', () => {
    const v = byggUdgaveFakta(input([t39(620, 'navn', 'Joachim'), t39(621, 'navn', 'Achim')],
      { udgaveForPersonRaekke: { '620': '3', '621': '3' } }), '3');
    expect(linje(v, 'navn').map((l) => l.vaerdi)).toEqual(['Joachim', 'Achim']);
    expect(ogsaa(v)).toEqual([]);
  });
  it('oversigt: datoer uden struktur — ens tekst dækker; »?«, »omkr.« og andet år giver en note', () => {
    const fx = (y: string, yMin: string | null, x: string) => byggUdgaveFakta({
      ...fxOversigt, rows: [t39(Y, 'navn', 'Anna'), d39(Y, 'død', y, yMin), d39(X, 'død', x, null)],
    }, '3');
    for (const yMin of [null, '1870-06-09']) {
      const v = fx('9 Juni 1870', yMin, '9. juni 1870');
      expect(linje(v, 'død').map((l) => l.vaerdi)).toEqual(['9. juni 1870']);
      expect(ogsaa(v)).toEqual([]);
    }
    for (const [y, x] of [['1870', '1871'], ['1870', '1870?'], ['1870', 'omkr. 1870'], ['omkr. 1870', '1870']]) {
      const v = fx(y, null, x);
      expect(linje(v, 'død').map((l) => l.vaerdi), `${y} / ${x}`).toEqual([y.replace('omkr.', 'ca.')]);
      expect(ogsaa(v).map((o) => o.vaerdi), `${y} / ${x}`).toEqual([x.replace('omkr.', 'ca.')]);
    }
  });

  // Task-review (fix-runde 1): hovedopslagets faktum er ikke `klar` (andre udsagn), men den markerede værdi er ens med
  // linjen → lagt sammen med linjen, ingen note, der gentager linjens værdi som »formentlig fejl«
  const fxIkkeKlar = fixture('#541 rest: fejlpost med værdi ens med et ikke-klart hovedopslag', i39([
    { ...d39(Y, 'død', '1742', null), fact_id: 6001, assertion_id: 60010 },
    { ...d39(Y, 'død', '1743', null), fact_id: 6001, assertion_id: 60011, chosen: false },
    d39(X, 'død', '1742', null),
  ]));
  it('markeret værdi ens med en ikke-klar linje → lagt sammen, ingen note', () => {
    const v = byggUdgaveFakta(fxIkkeKlar, '3');
    const d = linje(v, 'død');
    expect(d.map((l) => [l.vaerdi, l.andre.map((a) => a.value), l.ogsaaSom])).toEqual([['1742', ['1743'], undefined]]);
    expect(d[0].noegle.split(':')[1].split('+')).toHaveLength(2);
    expect(ogsaa(v)).toEqual([]);
  });

  it('fødenavn alene på den markerede post deler ikke hovedopslagets navn (Fornavne)', () => {
    const fn = (pid: number, v: string) => t18(pid, 'fødenavn', v);
    // kun X har fødenavnet → dæmpet linje; navnet deles ikke på grundlag af en dæmpet note
    const kunX = byggUdgaveFakta(i18([t18(Y, 'navn', 'Anna Lund'), fn(X, 'Lund')]), '1');
    expect(linje(kunX, 'navn').map((l) => [l.vaerdi, l.fornavne])).toEqual([['Anna Lund', undefined]]);
    expect(linje(kunX, 'fødenavn').map((l) => l.daempet?.vaerdi)).toEqual(['Lund']);
    // Y har selv fødenavnet, X's ens fødenavn er dækket → deles som i dag
    const begge = byggUdgaveFakta(i18([t18(Y, 'navn', 'Anna Lund'), fn(Y, 'Lund'), fn(X, 'Lund')]), '1');
    expect(linje(begge, 'navn').map((l) => l.fornavne)).toEqual(['Anna']);
    expect(ogsaa(begge)).toEqual([]);
    // X's afvigende fødenavn står som note og spærrer delingen (konservativt)
    const afv = byggUdgaveFakta(i18([t18(Y, 'navn', 'Anna Lund'), fn(Y, 'Lund'), fn(X, 'Holm')]), '1');
    expect(linje(afv, 'navn').map((l) => l.fornavne)).toEqual([undefined]);
    expect(ogsaa(afv).map((o) => o.vaerdi)).toEqual(['Holm']);
  });

  it('to placements uden markering → uændret (to linjer); oversigt ved to placements → uændret', () => {
    const to = { ...fxOversigt, koordinatForPersonRaekke: { '600': kd('3', { side: '11' }), '601': kd('3', { side: '18' }) } };
    expect(linje(byggUdgaveFakta(to, '3'), 'navn')).toHaveLength(2);
    const tre: UdgaveFaktaInput = {
      ...fxOversigt,
      rows: [...fxOversigt.rows, t39(603, 'navn', 'Anna Lund')],
      udgaveForPersonRaekke: { ...fxOversigt.udgaveForPersonRaekke, '603': '3' },
      koordinatForPersonRaekke: { ...fxOversigt.koordinatForPersonRaekke, '603': kd('3', { side: '90' }) },
    };
    expect(linje(byggUdgaveFakta(tre, '3'), 'navn')).toHaveLength(3);
    // uden koordinatkort: som før (#545 tæller to egne poster → ingen foldning)
    expect(linje(byggUdgaveFakta({ ...fxOversigt, koordinatForPersonRaekke: undefined }, '3'), 'navn')).toHaveLength(2);
  });

  it('henviser_til til række uden for personens rækker (eller i en anden udgave) → ignoreres', () => {
    for (const m of [
      [{ fra: '601', til: '999', rolle: 'henviser_til' }],
      [{ fra: '601', til: '610', rolle: 'henviser_til' }], // 610 er personens række, men i 1939
      [{ fra: '601', til: '600', rolle: 'henviser_til' }, { fra: '601', til: '603', rolle: 'henviser_til' }], // to mål
      [{ fra: '601', til: '600', rolle: 'henviser_til' }, { fra: '600', til: '603', rolle: 'henviser_til' }], // kæde
    ] as PostMarkering[][]) {
      const inp = { ...fxHenvis, postMarkeringer: m,
        rows: [...fxHenvis.rows, t18(603, 'død', '1850')],
        udgaveForPersonRaekke: { ...fxHenvis.udgaveForPersonRaekke, '603': '1' } };
      const v = byggUdgaveFakta(inp, '1');
      expect(linje(v, 'navn').map((l) => l.vaerdi), JSON.stringify(m)).toEqual(['Anna af Lund', 'Anna komtesse af Lund']);
      expect(ogsaa(v), JSON.stringify(m)).toEqual([]);
    }
  });

  it('valgt == null → uændret', () => {
    const v = byggUdgaveFakta(fxHenvis, null);
    expect(linje(v, 'navn').map((l) => l.vaerdi)).toEqual(['Anna af Lund', 'Anna komtesse af Lund']);
    expect(v.linjer.some((l) => l.ogsaaSom || l.daempet)).toBe(false);
    expect(linje(byggUdgaveFakta(fxDaempet, null), 'titel').map((l) => l.daempet)).toEqual([undefined]);
  });

  it('datoer uden struktur: ens tekst dækker, afvigende tekst, »?« og »omkr.« gør ikke', () => {
    const fx = (y: string, yMin: string | null, x: string) =>
      byggUdgaveFakta(i39([d39(Y, 'fødsel', y, yMin), d39(X, 'fødsel', x, null)]), '3');
    expect(ogsaa(fx('7. marts 1688', '1688-03-07', '7 Marts 1688'))).toEqual([]);
    expect(linje(fx('7. marts 1688', '1688-03-07', '7 Marts 1688'), 'fødsel')).toHaveLength(1);
    for (const [y, x] of [['1688', '1689'], ['1688', '1688?'], ['1688', 'omkr. 1688'], ['omkr. 1688', '1688'], ['1688?', '1688']]) {
      for (const yMin of [null, '1688-01-01']) {
        const v = fx(y, yMin, x);
        expect(linje(v, 'fødsel').map((l) => l.vaerdi), `${y} / ${x}`).toEqual([y.replace('omkr.', 'ca.')]);
        expect(ogsaa(v).map((o) => o.vaerdi), `${y} / ${x}`).toEqual([x.replace('omkr.', 'ca.')]);
      }
    }
  });

  it('manglende koordinat → »et andet sted«', () => {
    const rows = [d39(Y, 'fødsel', '1688', null), d39(X, 'fødsel', '1699', null)];
    for (const k of [{ '600': kd('3', { side: '11' }) }, { '600': kd('3', { side: '11' }), '601': kd('3') }] as Record<string, Koordinat>[]) {
      expect(ogsaa(byggUdgaveFakta(i39(rows, { koordinatForPersonRaekke: k }), '3')))
        .toEqual([{ udgave: D39, frase: 'et andet sted', vaerdi: '1699', fejl: true, factIds: expect.any(Array) }]);
    }
  });

  // frasen kommer kun fra en koordinat i den viste udgave; en anden udgaves side eller nr ville pege forkert. (En
  // oversigtsrække er pr. definition en legacy-koordinat i den viste udgave, så dens side er altid udgavens egen.)
  it('markeret række med koordinat i en anden udgave → »et andet sted«', () => {
    const rows = [d39(Y, 'fødsel', '1688', null), d39(X, 'fødsel', '1699', null)];
    for (const kx of [kd('1', { side: '12' }), kd('1', { nr: 'II-14' })]) {
      expect(ogsaa(byggUdgaveFakta(i39(rows, { koordinatForPersonRaekke: { '600': kd('3', { side: '11' }), '601': kx } }), '3')))
        .toEqual([{ udgave: D39, frase: 'et andet sted', vaerdi: '1699', fejl: true, factIds: expect.any(Array) }]);
    }
    // kontrol: samme koordinat i den viste udgave giver siden
    expect(ogsaa(byggUdgaveFakta(i39(rows, { koordinatForPersonRaekke: { '600': kd('3', { side: '11' }), '601': kd('3', { side: '12' }) } }), '3')))
      .toEqual([{ udgave: D39, frase: 'på s. 12', vaerdi: '1699', fejl: true, factIds: expect.any(Array) }]);
  });

  it('ogsaaSomTekst', () => {
    expect(ogsaaSomTekst({ udgave: D39, frase: 'på s. 12', vaerdi: '1699', fejl: true }, 'kvinde'))
      .toBe('DAA 1939 nævner hende også på s. 12: 1699 (formentlig fejl i bogen)');
    expect(ogsaaSomTekst({ udgave: D18, frase: 'som II-14', vaerdi: 'X', fejl: false }, 'mand'))
      .toBe('DAA 2018-20 nævner ham også som II-14: X');
    for (const k of [null, undefined, 'ukendt']) {
      expect(ogsaaSomTekst({ udgave: D18, frase: 'et andet sted', vaerdi: 'X', fejl: false }, k))
        .toBe('DAA 2018-20 nævner personen også et andet sted: X');
    }
  });

  // V1 udvidet (spec »Tests«): oraklet bygges af input-rækkerne, ikke af byggUdgaveFakta. Hvert faktum fra en entydigt
  // markeret række X i U står enten som almindelig linje, er dækket af en række på Y (udgavens egne ord, samme type),
  // eller står i en `ogsaaSom`/`daempet` med X's koordinat og markeringens rolle.
  it('invariant (V1 udvidet): et markeret faktum er dækket af hovedopslaget eller står som dæmpet note', () => {
    const ordret = (hel: string, del: string) => {
      const i = hel.indexOf(del);
      return i !== -1 && !/[\p{L}\p{N}]/u.test(hel[i - 1] ?? '') && !/[\p{L}\p{N}]/u.test(hel[i + del.length] ?? '');
    };
    let tjekket = 0;
    for (const fx of FIXTURES) {
      const ms = fx.input.postMarkeringer ?? [];
      const pids = new Set(fx.input.rows.map((r) => String(r.person_id)));
      for (const u of fx.input.udgaver) {
        const iU = (p: string) => pids.has(p) && fx.input.udgaveForPersonRaekke[p] === u.sourceId;
        const iUms = ms.filter((m) => iU(m.fra) && iU(m.til));
        const folds = iUms
          .filter((m) => iUms.filter((n) => n.fra === m.fra).length === 1 && !iUms.some((n) => n.fra === m.til))
          .map((m) => ({ fra: m.fra, til: m.til, fejl: m.rolle === 'fejlpost_af', oversigt: false }));
        // oversigt (kontrollerens afgørelse, fix-runde 1): legacy-række under udgavens eneste placement, uden »fejl»
        const kort = fx.input.koordinatForPersonRaekke ?? {};
        const iUpids = [...pids].filter(iU);
        const pl = iUpids.filter((p) => kort[p]?.provenance === 'placement');
        if (pl.length === 1 && !iUms.some((n) => n.fra === pl[0])) {
          for (const p of iUpids) {
            if (kort[p]?.provenance === 'legacy_external_id' && !iUms.some((n) => n.fra === p || n.til === p)) folds.push({ fra: p, til: pl[0], fejl: false, oversigt: true });
          }
        }
        for (const m of folds) {
          const vis = byggUdgaveFakta(fx.input, u.sourceId);
          const viste = new Set(vis.linjer.filter((l) => !l.daempet).flatMap((l) => l.noegle.slice(l.noegle.indexOf(':') + 1).split('+')));
          const noter = vis.linjer.flatMap((l) => [...(l.ogsaaSom ?? []), ...(l.daempet ? [l.daempet] : [])]);
          const k = fx.input.koordinatForPersonRaekke?.[m.fra];
          const frase = k?.side != null ? `på s. ${k.side}` : m.oversigt ? 'i oversigten' : k?.nr != null ? `som ${k.nr}` : 'et andet sted';
          const xFakta = new Map<string, PublicPersonFactRow[]>();
          for (const r of fx.input.rows) {
            if (String(r.person_id) !== m.fra || FAKTA_UDELADT.includes(r.faktatype)) continue;
            xFakta.set(String(r.fact_id), [...(xFakta.get(String(r.fact_id)) ?? []), r]);
          }
          for (const [fid, rs] of xFakta) {
            if (viste.has(fid)) { tjekket++; continue; }
            for (const o of rs) {
              const vo = factValue(o);
              if (vo === '—' || String(o.source_id) !== u.sourceId) continue; // kun udgavens egne ord
              const iNote = noter.some((n) => n.udgave.sourceId === u.sourceId && n.frase === frase
                && n.fejl === m.fejl && n.vaerdi === vo);
              const oOk = o.conclusion_status !== 'omstridt' && (RELATIV_FRI.includes(o.faktatype) || !erRelativDato(vo));
              const daekket = oOk && fx.input.rows.some((e) => {
                if (String(e.person_id) !== m.til || e.faktatype !== o.faktatype || e.conclusion_status === 'omstridt'
                  || String(e.source_id) !== u.sourceId) return false;
                const ve = factValue(e);
                if (o.faktatype === 'navn') {
                  const i = vo.indexOf(ve);
                  if (i === -1 || /\p{L}/u.test(vo[i - 1] ?? '') || /\p{L}/u.test(vo[i + ve.length] ?? '')) return false;
                  const slaegt = new Set((fx.input.slaegtsnavn ?? '').split(' '));
                  const ekstra = (vo.slice(0, i) + ' ' + vo.slice(i + ve.length)).split(/\s+/u).filter((w) => /^\p{Lu}/u.test(w));
                  return ekstra.every((w) => ['greve', 'grevinde', 'komtesse', 'comtesse', 'baron', 'baronesse', 'lensgreve']
                    .includes(w.toLowerCase()) || slaegt.has(w) || vo.includes(`til ${w}`));
                }
                if (['fødsel', 'dåb', 'død', 'begravelse'].includes(o.faktatype)) {
                  // én side uden struktur: kun ens tekst; ellers samme struktur og ens eller ordret
                  if ((e.date_min == null) !== (o.date_min == null)) return faktaVaerdierEns(o.faktatype, ve, vo);
                  return e.date_min === o.date_min && e.date_max === o.date_max
                    && (e.date_qualifier ?? 'exact') === (o.date_qualifier ?? 'exact')
                    && (e.date_certainty ?? 'certain') === (o.date_certainty ?? 'certain')
                    && (faktaVaerdierEns(o.faktatype, ve, vo) || ordret(ve, vo));
                }
                return faktaVaerdierEns(o.faktatype, ve, vo);
              });
              expect(iNote || daekket, `${fx.navn}: markeret ${o.faktatype} »${vo}« i ${u.label}`).toBe(true);
              // en dæmpet note må ikke stå for en værdi, hovedopslaget dækker (ellers står den to gange)
              if (daekket) expect(iNote, `${fx.navn}: dækket ${o.faktatype} »${vo}« også som note`).toBe(false);
              tjekket++;
            }
          }
          // og omvendt: hver note bærer en værdi fra en foldet række i udgaven
          for (const n of noter) {
            expect(fx.input.rows.some((r) => folds.some((f) => f.fra === String(r.person_id)) && factValue(r) === n.vaerdi),
              `${fx.navn}: note »${n.vaerdi}«`).toBe(true);
          }
        }
      }
    }
    expect(tjekket).toBeGreaterThanOrEqual(6);
  });
});

// Datoer vises ens (spec 2026-12-21-ensartede-datoer-design.md). Lighed gælder, når de viste ELLER kildens former er ens,
// så ingen enighed går tabt ved omskrivningen. Opdigtede datoer.
describe('byggUdgaveFakta: datoer skrives ens på tværs af udgaver', () => {
  const A = 700, B = 701, O = 702; // A = post i 2018-20, B = post i 1939, O = omtale i 2018-20
  const a = (faktatype: string, vaerdi_tekst: string | null, date_raw: string | null, o: Partial<PublicPersonFactRow> = {}) =>
    r18({ person_id: A, faktatype, vaerdi_tekst, date_raw, ...o });
  const b = (faktatype: string, vaerdi_tekst: string | null, date_raw: string | null, o: Partial<PublicPersonFactRow> = {}) =>
    r39({ person_id: B, faktatype, vaerdi_tekst, date_raw, ...o });
  const vis = (rows: PublicPersonFactRow[], valgt = '1') =>
    byggUdgaveFakta(input(rows, { udgaveForPersonRaekke: { '700': '1', '701': '3' } }), valgt);
  const kort = (v: UdgaveFaktaVisning) => v.linjer.map((l) => [l.vaerdi,
    l.noter.map((n) => (n.art === 'skriver' ? `skriver ${n.vaerdier.join(' | ')}` : n.art))]);
  const kunI = (v: UdgaveFaktaVisning) => v.kunI.map((k) => k.vaerdier);

  it('»3 Juni 1977« og »3. juni 1977«, 1939 valgt → ens skrivemåde og ✓', () => {
    const v = vis([b('fødsel', null, '3 Juni 1977'), a('fødsel', null, '3. juni 1977')], '3');
    expect(kort(v)).toEqual([['3. juni 1977', ['enig']]]);
    expect(kunI(v)).toEqual([]);
  });
  it('»03 JUN 1977« og »3. juni 1977« → ✓, ikke »skriver«', () => {
    const v = vis([a('fødsel', null, '3. juni 1977'), b('fødsel', null, '03 JUN 1977')]);
    expect(kort(v)).toEqual([['3. juni 1977', ['enig']]]);
    expect(kunI(v)).toEqual([]);
  });

  // datoen står i teksten i den ene udgave og i datofeltet i den anden: ens i kildens form, ikke i den viste
  describe.each([
    ['1712 (25. marts)', 'Kammerherre, 25. marts 1712'],
    ['JUN 1977', 'Kammerherre, juni 1977'],
    ['o. 1767', 'Kammerherre, ca. 1767'],
  ])('titel med datoen »%s« i teksten hhv. datofeltet', (dato, vistDelt) => {
    const samlet = `Kammerherre ${dato}`;
    it('tekstformen valgt → ✓ og intet under »Kun i …«', () => {
      const v = vis([a('titel', samlet, null), b('titel', 'Kammerherre', dato)]);
      expect(kort(v)).toEqual([[samlet, ['enig']]]);
      expect(kunI(v)).toEqual([]);
    });
    it('den delte form valgt → ✓ og intet under »Kun i …«', () => {
      const v = vis([a('titel', samlet, null), b('titel', 'Kammerherre', dato)], '3');
      expect(kort(v)).toEqual([[vistDelt, ['enig']]]);
      expect(kunI(v)).toEqual([]);
    });
    it('begge i samme udgave → én linje', () => {
      expect(kort(vis([a('titel', samlet, null), a('titel', 'Kammerherre', dato)]))).toEqual([[samlet, []]]);
    });
    it('begge i den anden udgave → værdien én gang i »Kun i …«', () => {
      expect(kunI(vis([b('titel', samlet, null), b('titel', 'Kammerherre', dato)]))).toEqual([[samlet]]);
    });
  });

  // linjen er lagt sammen på den viste form; den anden udgave passer på det ANDET faktums kildeform
  it('»ABT 1767« og »o. 1767« i samme udgave → én linje, og alle kildeformer tæller', () => {
    const v = vis([a('titel', 'Kammerherre', 'ABT 1767'), a('titel', 'Kammerherre', 'o. 1767'), b('titel', 'Kammerherre o. 1767', null)]);
    expect(kort(v)).toEqual([['Kammerherre, ca. 1767', ['enig']]]);
    expect(kunI(v)).toEqual([]);
  });

  it('dåb »døbt 1712 (25. marts)« mod »døbt« + datofelt → ✓', () => {
    const v = vis([a('dåb', 'døbt 1712 (25. marts)', null), b('dåb', 'døbt', '1712 (25. marts)')]);
    expect(kort(v)).toEqual([['døbt 1712 (25. marts)', ['enig']]]);
  });
  it('fødsel »1712 (25. marts)« mod »1712, 25. marts« → ✓', () => {
    const v = vis([a('fødsel', null, '1712 (25. marts)'), b('fødsel', null, '1712, 25. marts')]);
    expect(kort(v)).toEqual([['25. marts 1712', ['enig']]]);
  });
  it('forbeholdet er en reel forskel: »skriver: ca. 1767«', () => {
    const v = vis([a('fødsel', null, '1767'), b('fødsel', null, 'ABT 1767')]);
    expect(kort(v)).toEqual([['1767', ['skriver ca. 1767']]]);
  });

  it.each([
    ['12 Aug. 1708', '29. s.m.', '29. aug. 1708'],
    ['ABT 1767', 's.å.', 's.å.'],
    ['1712 (25. marts)', 's.d.', '25. marts 1712'],
  ])('død »%s« + begravelse »%s« → »%s«', (doed, begravet, vist) => {
    const v = vis([a('død', null, doed), a('begravelse', null, begravet)]);
    expect(linje(v, 'begravelse').map((l) => l.vaerdi)).toEqual([vist]);
  });
  it('uopløst »s.å.« i begge udgaver giver aldrig ✓', () => {
    const v = vis([a('død', null, 'ABT 1767'), a('begravelse', null, 's.å.'), b('død', null, 'ABT 1767'), b('begravelse', null, 's.å.')]);
    expect(linje(v, 'begravelse').map((l) => l.noter.map((n) => n.art))).toEqual([['skriver']]);
  });

  // #541: omtalens dato er dækket af egen posts tekst — i kildens form, ikke i den viste
  it('omtalens dato står i egen posts tekst → ingen ekstra linje', () => {
    const g = { date_min: '1767-01-01', date_max: '1767-12-31' };
    const v = byggUdgaveFakta(input([a('dåb', 'døbt omkr. 1767 i X Kirke', null, g), a('dåb', null, 'omkr. 1767', { person_id: O, ...g })],
      { udgaveForPersonRaekke: { '700': '1' } }), '1');
    expect(kort(v)).toEqual([['døbt omkr. 1767 i X Kirke', []]]);
  });
  it.each([
    ['omkr. 1767', 'omkr. 1767', 'ca. 1767'],
    ['1712 (25. marts)', '1712, 25. marts', '25. marts 1712'],
  ])('markeret post uden grænser: »%s« dækker »%s«', (egen, omtale, vist) => {
    const v = byggUdgaveFakta(input([
      a('dåb', null, egen, { date_min: '1601-03-17', date_max: '1601-03-17' }), a('dåb', null, omtale, { person_id: O }),
    ], {
      udgaveForPersonRaekke: { '700': '1', '702': '1' },
      koordinatForPersonRaekke: {
        '700': { sourceId: '1', nr: 'II-13', side: null, provenance: 'placement' },
        '702': { sourceId: '1', nr: 'II-14', side: null, provenance: 'placement' },
      },
      postMarkeringer: [{ fra: '702', til: '700', rolle: 'henviser_til' }],
    }), '1');
    expect(kort(v)).toEqual([[vist, []]]);
    expect(v.linjer[0].ogsaaSom).toBeUndefined();
  });

  // En omtale dækkes kun efter kildens egen ordlyd: den viste form »3. juni 1712« må ikke få den til at forsvinde
  describe('omtale under egen post dækkes ikke af den omskrevne ordlyd', () => {
    const g = { date_min: '1712-06-03', date_max: '1712-06-03' };
    const omtalt = (rows: PublicPersonFactRow[]) =>
      byggUdgaveFakta(input(rows, { udgaveForPersonRaekke: { '700': '1', '701': '3' } }), '1');
    it('datoen står omskrevet i egen posts tekst → omtalen står stadig, med ✓ fra den anden udgave', () => {
      const v = omtalt([a('dåb', 'døbt 3. juni 1712 i X Kirke', null, g), a('dåb', null, '3 juni 1712', { person_id: O, ...g }),
        b('dåb', null, '3 Juni 1712', g)]);
      expect(kort(v)).toEqual([['døbt 3. juni 1712 i X Kirke', ['skriver 3. juni 1712']], ['3. juni 1712', ['enig']]]);
    });
    it.each([
      ['efter 3 juni 1712', '3. juni 1712', 'efter 3. juni 1712', '3. juni 1712'],
      ['3 Juni 1712', 'JUN 1712', '3. juni 1712', 'juni 1712'],
    ])('egen »%s« og omtale »%s« uden grænser → begge vises', (egen, omtale, vistEgen, vistOmtale) => {
      const v = omtalt([a('dåb', null, egen), a('dåb', null, omtale, { person_id: O })]);
      expect(linje(v, 'dåb').map((l) => l.vaerdi)).toEqual([vistEgen, vistOmtale]);
    });
  });

  // grupperne i »Kun i …« samler alle kildeformer, så resultatet ikke afhænger af rækkefølgen
  describe('»Kun i …« samler alle gruppens kildeformer', () => {
    const tre = () => [b('titel', 'Kammerherre', 'ABT 1712'), b('titel', 'Kammerherre', 'o. 1712'), b('titel', 'Kammerherre o. 1712', null)];
    it('to titler i datofeltet og én i teksten → én værdi', () => {
      expect(kunI(vis(tre()))).toEqual([['Kammerherre, ca. 1712']]);
    });
    it('stedet på den sidste følger med i gruppen', () => {
      const rows = tre();
      const v = byggUdgaveFakta(input(rows, {
        udgaveForPersonRaekke: { '700': '1', '701': '3' },
        stedForFakta: { [String(rows[2].fact_id)]: { stedId: 1, navn: 'Prøveholm Slot', detalje: null } },
      }), '1');
      expect(v.kunI).toEqual([{ udgave: D39, faktatype: 'titel', vaerdier: ['Kammerherre, ca. 1712'], steder: ['Prøveholm Slot'], factIds: expect.any(Array) }]);
    });
  });

  it('kildeformerne er interne: ingen steder i resultatet', () => {
    const noegler = (x: unknown): string[] => (x == null || typeof x !== 'object' ? []
      : Object.entries(x).flatMap(([k, v]) => [k, ...noegler(v)]));
    // et resultat med »Kun i …«, noter og en dæmpet note (ogsaaSom), plus filens øvrige fixtures
    const rig = input([
      a('dåb', null, '03 JUN 1712'), a('dåb', null, '04 JUN 1712', { person_id: O }),
      b('dåb', null, '5 Juni 1712'), b('titel', 'Kammerherre', 'ABT 1712'),
    ], {
      udgaveForPersonRaekke: { '700': '1', '701': '3', '702': '1' },
      koordinatForPersonRaekke: {
        '700': { sourceId: '1', nr: 'II-13', side: null, provenance: 'placement' },
        '702': { sourceId: '1', nr: 'II-14', side: null, provenance: 'placement' },
      },
      postMarkeringer: [{ fra: '702', til: '700', rolle: 'henviser_til' }],
    });
    const v = byggUdgaveFakta(rig, '1');
    expect(v.kunI.length).toBeGreaterThan(0);
    expect(v.linjer.some((l) => l.ogsaaSom?.length)).toBe(true);
    expect(v.linjer.some((l) => l.noter.length)).toBe(true);
    for (const inp of [rig, ...FIXTURES.map((f) => f.input)]) {
      for (const valgt of [null, ...inp.udgaver.map((u) => u.sourceId)]) {
        const fundet = noegler(byggUdgaveFakta(inp, valgt)).filter((k) => ['kildeVaerdi', 'kildeVaerdier', 'poster'].includes(k));
        expect(fundet).toEqual([]);
      }
    }
  });
});

// #552: de nye felter er valgfri og findes kun, hvor redaktionen har valgt en oplysning.
describe('redaktionens oplysning', () => {
  // de tidligere trins resultat uden deres interne felter
  const INTERNE: ReadonlySet<string> = new Set(['egen', 'norm', 'kildeVaerdier', 'egneIder', 'egenIder', 'stedSomVaerdi', 'kunSted', 'fakta', 'optagneIder', 'noteIder']);
  const foerTrinnet = (inp: UdgaveFaktaInput, valgt: string | null) => {
    const { linjer, kunI } = byggOp(inp, valgt);
    return {
      linjer: linjer.map((l) => ({ ...Object.fromEntries(Object.entries(l).filter(([k]) => !INTERNE.has(k))), factIds: [...new Set(l.fakta.map((f) => f.factId))] })),
      kunI: kunI.map(({ udgave, faktatype, poster }) => ({ udgave, faktatype, vaerdier: poster.map((x) => x.vaerdi),
        ...(poster.some((x) => x.sted != null) ? { steder: poster.map((x) => x.sted) } : {}),
        factIds: [...new Set(poster.flatMap((x) => x.medlemmer.map((m) => m.factId)))] })),
    };
  };
  it('uden_redaktionelt_uaendret: værdier, noter, rækkefølge og felter er de tidligere trins', () => {
    for (const { navn, input: inp } of FIXTURES) {
      for (const valgt of ['1', '3', null]) {
        expect(byggUdgaveFakta(inp, valgt), navn).toStrictEqual(foerTrinnet(inp, valgt));
      }
    }
  });
});

// #552 etape 2d (spec 2026-12-23 §6.2): linjerne bærer id'erne på deres egne fakta, så »Ret« kan finde dem.
describe('byggUdgaveFakta: id\'er på læserens linjer (#552)', () => {
  const fid = (r: PublicPersonFactRow) => String(r.fact_id);
  const paa18 = (o: Partial<PublicPersonFactRow>) => r18({ person_id: 10, ...o });
  const paa39 = (o: Partial<PublicPersonFactRow>) => r39({ person_id: 20, ...o });
  const to = (rows: PublicPersonFactRow[], o: Partial<UdgaveFaktaInput> = {}) =>
    input(rows, { udgaveForPersonRaekke: { '10': '1', '11': '1', '12': '1', '20': '3' }, ...o });
  // redaktørens valgte oplysning på samme faktum som bogens (som da ikke er valgt)
  const redaktoer = (bog: PublicPersonFactRow, o: Partial<PublicPersonFactRow>) =>
    row({ ...bog, assertion_id: next++, chosen: true, source_id: 9, source_label: 'Eksempel Kirkebog', udgavens_ord: false, ...o });
  const markeringer: PostMarkering[] = [{ fra: '11', til: '10', rolle: 'henviser_til' }, { fra: '12', til: '10', rolle: 'henviser_til' }];

  it('linje_samlet_af_to', () => {
    const a = paa18({ date_raw: '1741' }), b = paa18({ date_raw: '1741' });
    const [l, ...resten] = byggUdgaveFakta(to([b, a, a]), '1').linjer;
    expect(resten).toEqual([]);
    expect(l.factIds).toEqual([fid(a), fid(b)]); // strenge, uden gentagelser, i fakta-orden
    expect(byggUdgaveFakta(to([a, b]), null).linjer[0].factIds).toEqual([fid(a), fid(b)]);
  });

  it('daempet_note_har_egne', () => {
    const a = paa18({ date_raw: '1741' }), m = paa18({ person_id: 11, date_raw: '1742' }), n = paa18({ person_id: 12, date_raw: '1742' });
    const [l, ...resten] = byggUdgaveFakta(to([a, m, n], { postMarkeringer: markeringer }), '1').linjer;
    expect(resten).toEqual([]);
    expect(l.factIds).toEqual([fid(a)]);
    expect(l.ogsaaSom?.map((o) => o.factIds)).toEqual([[fid(m), fid(n)]]);
  });

  it('daempet_linje_har_egne', () => {
    const a = paa18({ faktatype: 'navn', vaerdi_tekst: 'Eksempel', date_raw: null });
    const m = paa18({ person_id: 11, date_raw: '1742' }), n = paa18({ person_id: 12, date_raw: '1742' });
    const l = linje(byggUdgaveFakta(to([a, m, n], { postMarkeringer: markeringer }), '1'), 'død');
    expect(l.map((x) => [x.factIds, x.daempet?.factIds])).toEqual([[[fid(m), fid(n)], [fid(m), fid(n)]]]);
  });

  it('markeret post med hovedlinjens værdi er ikke linjens faktum', () => {
    const a = paa18({ date_raw: '1741' }), andet = row({ ...a, assertion_id: next++, chosen: false, date_raw: '1748' });
    const m = paa18({ person_id: 11, date_raw: '1741' });
    const [l] = byggUdgaveFakta(to([a, andet, m], { postMarkeringer: markeringer }), '1').linjer;
    expect(l.factIds).toEqual([fid(a)]);
  });

  it('redaktionens_har_sit_faktum', () => {
    const bog = paa18({ chosen: false, date_raw: '1741' }), red = redaktoer(bog, { date_raw: '1747' });
    const [l] = byggUdgaveFakta(to([bog, red]), '1').linjer;
    expect(l.factIds).toEqual([fid(bog)]);
    expect(l.redaktionens?.map((o) => o.factIds)).toEqual([[fid(bog)]]);
  });

  it('redaktionens_har_sit_faktum, også på en anden udgaves række', () => {
    const a = paa18({ date_raw: '1741' }), b = paa39({ chosen: false, date_raw: '1741' });
    const red = redaktoer(b, { date_raw: '1747' }), red2 = redaktoer(paa39({ chosen: false, date_raw: '1741' }), { date_raw: '1747' });
    const [l] = byggUdgaveFakta(to([a, b, red, red2]), '1').linjer;
    expect(l.factIds).toEqual([fid(a)]);
    expect(l.redaktionens?.map((o) => o.factIds)).toEqual([[fid(b), fid(red2)]]);
    // uden en bogværdi i udgaven er oplysningen sin egen linje
    const navn = paa18({ faktatype: 'navn', vaerdi_tekst: 'Eksempel', date_raw: null });
    const alene = paa39({ date_raw: '1747', udgavens_ord: false });
    expect(linje(byggUdgaveFakta(to([navn, alene]), '1'), 'død').map((x) => x.factIds)).toEqual([[fid(alene)]]);
  });

  it('er linjens egen værdi redaktionens, hører et ens faktum, der giver linjen en kilde, med', () => {
    const a = paa18({ date_raw: '1747', udgavens_ord: false }), b = paa39({ date_raw: '1747', udgavens_ord: false });
    const [l, ...resten] = byggUdgaveFakta(to([a, b]), '1').linjer;
    expect(resten).toEqual([]);
    expect(l.erRedaktionens).toHaveLength(2);
    expect(l.factIds).toEqual([fid(a), fid(b)]);
  });

  it('kun_i_har_id', () => {
    const a = paa18({ date_raw: '1741' }), t = paa39({ faktatype: 'titel', vaerdi_tekst: 'greve', date_raw: null, chosen: false, conclusion_status: 'omstridt' });
    const u = row({ ...t, assertion_id: next++, vaerdi_tekst: 'baron' });
    const v = byggUdgaveFakta(to([a, t, u]), '1');
    expect(v.kunI.map((k) => [k.vaerdier, k.factIds])).toEqual([[['greve', 'baron'], [fid(t)]]]);
  });

  it('skriver_har_ikke_den_andens', () => {
    const a = paa18({ date_raw: '1747' }), b = paa39({ date_raw: '1741' });
    const [l] = byggUdgaveFakta(to([a, b]), '1').linjer;
    expect(l.noter.map((n) => n.art)).toEqual(['skriver']);
    expect(l.factIds).toEqual([fid(a)]);
    const c = paa39({ date_raw: '1747' });
    const [enig] = byggUdgaveFakta(to([a, c]), '1').linjer;
    expect(enig.noter.map((n) => n.art)).toEqual(['enig']);
    expect(enig.factIds).toEqual([fid(a)]);
  });
});
