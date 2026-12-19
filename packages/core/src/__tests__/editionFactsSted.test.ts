// #687: stedet på faktumlinjen (spec 2026-12-17-sted-i-faktumlinjen-design.md). Alle navne, steder og datoer er opdigtede.
import { describe, it, expect } from 'vitest';
import type { PublicPersonFactRow } from '../personFacts';
import { byggUdgaveVaelger } from '../editionSelector';
import type { Koordinat, PostMarkering } from '../postMarkeringer';
import {
  byggUdgaveFakta,
  stedForFaktaFraRaekker,
  udgaverKunMedStedfakta,
  udgaverMedFakta,
  type StedForFakta,
  type Udgave,
  type UdgaveFaktaInput,
} from '../editionFacts';

let next = 90000;
const row = (o: Partial<PublicPersonFactRow> = {}): PublicPersonFactRow => {
  const id = next++;
  return {
    person_id: 10, fact_id: id, faktatype: 'begravelse', conclusion_status: 'afklaret', assertion_id: id, chosen: true,
    vaerdi_tekst: null, date_raw: null, date_min: null, date_max: null, date_qualifier: null, date_certainty: null,
    source_id: 1, source_label: 'DAA 2018-20', side: null, record_ref: null, record_label: null, citation_label: null,
    ...o,
  };
};
const D18: Udgave = { sourceId: '1', label: 'DAA 2018-20', aar: 2018 };
const D39: Udgave = { sourceId: '3', label: 'DAA 1939', aar: 1939 };
const r18 = (o: Partial<PublicPersonFactRow>) => row({ person_id: 10, source_id: 1, source_label: 'DAA 2018-20', ...o });
const r39 = (o: Partial<PublicPersonFactRow>) => row({ person_id: 20, source_id: 3, source_label: 'DAA 1939', ...o });
const input = (rows: PublicPersonFactRow[], steder: [PublicPersonFactRow, StedForFakta[string]][], o: Partial<UdgaveFaktaInput> = {}): UdgaveFaktaInput => ({
  rows, udgaver: [D39, D18], udgaveForPersonRaekke: { '10': '1', '20': '3' }, fritekstKilde: {},
  stedForFakta: Object.fromEntries(steder.map(([r, s]) => [String(r.fact_id), s])), ...o,
});
const KIRKE = { stedId: 1, navn: 'Testrup Kirke', detalje: null };
const KIRKE_KORET = { ...KIRKE, detalje: 'koret' };
const SLOT = { stedId: 2, navn: 'Prøveholm Slot', detalje: null };
const linje = (v: ReturnType<typeof byggUdgaveFakta>, type: string) => v.linjer.filter((l) => l.faktatype === type);

describe('stedForFaktaFraRaekker', () => {
  it('omsætter rækker og detaljer; tåler manglende place/sted_id og array-form', () => {
    const k = stedForFaktaFraRaekker([
      { id: 1, sted_id: 5, place: { navn: ' Testrup Kirke ', type: 'kirke' } },
      { id: 2, sted_id: 5, place: [{ navn: 'Testrup Kirke', type: 'kirke' }] },
      { id: 3, sted_id: 6, place: { navn: 'Et sted', type: 'relativ_henvisning' } },
      { id: 4, sted_id: 7, place: { navn: '  ', type: 'by' } },
      { id: 5, sted_id: 8 },
      { id: 6, place: { navn: 'Uden id', type: 'by' } },
      { id: 7, sted_id: null, place: null },
    ], { '1': ' koret ', '3': 'x' });
    expect(k).toEqual({
      '1': { stedId: 5, navn: 'Testrup Kirke', detalje: 'koret' },
      '2': { stedId: 5, navn: 'Testrup Kirke', detalje: null },
    });
  });

  it('#731: faktatype og parentId sættes, når rækken har dem (også null og streng)', () => {
    const k = stedForFaktaFraRaekker([
      { id: 1, sted_id: 5, faktatype: 'død', place: { navn: 'Testrup', type: 'by', parent_id: '9' } },
      { id: 2, sted_id: 6, faktatype: 'død', place: { navn: 'Overby', type: 'by', parent_id: null } },
      { id: 3, sted_id: 7, place: { navn: 'Nedby', type: 'by' } },
    ]);
    expect(k['1']).toEqual({ stedId: 5, navn: 'Testrup', detalje: null, faktatype: 'død', parentId: 9 });
    expect(k['2']).toEqual({ stedId: 6, navn: 'Overby', detalje: null, faktatype: 'død', parentId: null });
    expect(k['3']).toEqual({ stedId: 7, navn: 'Nedby', detalje: null });
  });
});

describe('byggUdgaveFakta: stedet på linjen (#687, V2)', () => {
  it('linje får sted, og detaljen står i parentes', () => {
    const f = r18({ date_raw: '29. juni 1700' });
    const inp = input([f], [[f, KIRKE_KORET]]);
    expect(linje(byggUdgaveFakta(inp, '1'), 'begravelse')[0]).toMatchObject({ vaerdi: '29. juni 1700', sted: 'Testrup Kirke (koret)' });
    expect(linje(byggUdgaveFakta(inp, null), 'begravelse')[0].sted).toBe('Testrup Kirke (koret)');
  });

  it('uden stedForFakta er output uden sted', () => {
    const f = r18({ date_raw: '29. juni 1700' });
    const v = byggUdgaveFakta({ ...input([f], []), stedForFakta: undefined }, '1');
    expect('sted' in v.linjer[0]).toBe(false);
  });

  it('M1: samme sted med forskellig detalje på sammenlagte fakta giver kun navnet', () => {
    const a = r18({ date_raw: '29. juni 1700' }), b = r18({ date_raw: '29. juni 1700' });
    const v = byggUdgaveFakta(input([a, b], [[a, KIRKE_KORET], [b, { ...KIRKE, detalje: 'skibet' }]]), '1');
    expect(linje(v, 'begravelse')).toHaveLength(1);
    expect(linje(v, 'begravelse')[0].sted).toBe('Testrup Kirke');
  });

  it('ingen gentagelse: navnet i værdien udelader stedet, også uanset store/små bogstaver', () => {
    const a = r18({ vaerdi_tekst: 'bisat i Testrup Kirke' }), b = r18({ faktatype: 'død', vaerdi_tekst: 'døde i TESTRUP KIRKE' });
    const v = byggUdgaveFakta(input([a, b], [[a, KIRKE_KORET], [b, KIRKE]]), '1');
    expect(linje(v, 'begravelse')[0].sted).toBeUndefined();
    expect(linje(v, 'død')[0].sted).toBeUndefined();
  });

  it('står kun detaljen i værdien, vises kun navnet', () => {
    const a = r18({ vaerdi_tekst: 'bisat i koret' });
    const v = byggUdgaveFakta(input([a], [[a, KIRKE_KORET]]), '1');
    expect(linje(v, 'begravelse')[0].sted).toBe('Testrup Kirke');
  });

  it('stavevariant fanges ikke: »i Kbhvn. · København«', () => {
    const a = r18({ vaerdi_tekst: 'døbt i Kbhvn.' });
    const v = byggUdgaveFakta(input([a], [[a, { stedId: 3, navn: 'København', detalje: null }]]), '1');
    expect(linje(v, 'begravelse')[0]).toMatchObject({ vaerdi: 'døbt i Kbhvn.', sted: 'København' });
  });

  it('to forskellige steder blandt egne fakta giver intet sted', () => {
    const a = r18({ date_raw: '29. juni 1700' }), b = r18({ date_raw: '29. juni 1700' });
    const v = byggUdgaveFakta(input([a, b], [[a, KIRKE], [b, SLOT]]), '1');
    expect(linje(v, 'begravelse')[0].sted).toBeUndefined();
  });

  it('et faktum uden sted blandt kandidaterne ignoreres', () => {
    const a = r18({ date_raw: '29. juni 1700' }), b = r18({ date_raw: '29. juni 1700' });
    const v = byggUdgaveFakta(input([a, b], [[a, KIRKE]]), '1');
    expect(linje(v, 'begravelse')[0].sted).toBe('Testrup Kirke');
  });

  it('✓-udgave med andet sted giver intet sted; med samme sted bidrager den; uden valgt udgave kun egne id\'er', () => {
    const a = r18({ date_raw: '29. juni 1700' }), b = r39({ date_raw: '29 Juni 1700' });
    const andet = input([a, b], [[a, KIRKE], [b, SLOT]]);
    expect(byggUdgaveFakta(andet, '1').linjer[0]).toMatchObject({ noter: [{ art: 'enig', udgave: D39 }] });
    expect(linje(byggUdgaveFakta(andet, '1'), 'begravelse')[0].sted).toBeUndefined();
    // uden valgt udgave sammenlægges de to (ens dato); to forskellige steder blandt egne id'er → intet sted
    expect(linje(byggUdgaveFakta(andet, null), 'begravelse').map((l) => l.sted)).toEqual([undefined]);
    const ens = input([a, b], [[a, KIRKE], [b, KIRKE_KORET]]);
    // detaljen er forskellig mellem udgaverne → kun navnet (M1)
    expect(linje(byggUdgaveFakta(ens, '1'), 'begravelse')[0].sted).toBe('Testrup Kirke');
    // den anden udgave har stedet, den valgte har ingen → ✓-faktummet leverer stedet
    const kunAnden = input([a, b], [[b, KIRKE_KORET]]);
    expect(linje(byggUdgaveFakta(kunAnden, '1'), 'begravelse')[0].sted).toBe('Testrup Kirke (koret)');
    // uden valgt udgave er begge fakta linjens egne (sammenlagt) og bidrager begge
    expect(linje(byggUdgaveFakta(kunAnden, null), 'begravelse')[0].sted).toBe('Testrup Kirke (koret)');
    // en udgave-forskel i *ikke-sammenlagte* linjer: valgt 1939 giver 1939's eget sted
    expect(linje(byggUdgaveFakta(kunAnden, '3'), 'begravelse')[0].sted).toBe('Testrup Kirke (koret)');
  });

  it('en anden udgave med en ANDEN værdi (skriver) bidrager ikke med sted', () => {
    const a = r18({ date_raw: '29. juni 1700' }), b = r39({ date_raw: '30 Juni 1700' });
    const v = byggUdgaveFakta(input([a, b], [[b, SLOT]]), '1');
    expect(linje(v, 'begravelse')[0].noter[0]).toMatchObject({ art: 'skriver' });
    expect(linje(v, 'begravelse')[0].sted).toBeUndefined();
  });

  describe('markerede fakta', () => {
    const Y = 600, X = 601;
    const kd = (sourceId: string, o: Partial<Koordinat> = {}): Koordinat => ({ sourceId, nr: null, side: null, provenance: 'placement', ...o });
    const d = (pid: number, raw: string, min: string | null) => r39({ person_id: pid, faktatype: 'fødsel', date_raw: raw, date_min: min, date_max: min });
    const mk = (rolle: PostMarkering['rolle']) => ({
      udgaveForPersonRaekke: { '600': '3', '601': '3' },
      koordinatForPersonRaekke: { '600': kd('3', { side: '11' }), '601': kd('3', { side: '12' }) },
      postMarkeringer: [{ fra: '601', til: '600', rolle }] as PostMarkering[],
    });
    it.each(['fejlpost_af', 'henviser_til'] as const)('et markeret faktum (%s) bidrager ikke med sted', (rolle) => {
      const y = d(Y, '7. marts 1688', '1688-03-07'), x = d(X, '1699', null);
      const v = byggUdgaveFakta(input([y, x], [[y, KIRKE], [x, SLOT]], mk(rolle)), '3');
      expect(linje(v, 'fødsel')[0]).toMatchObject({ vaerdi: '7. marts 1688', sted: 'Testrup Kirke' });
    });
    it('hovedopslaget uden sted: markeret faktums sted bruges ikke', () => {
      const y = d(Y, '7. marts 1688', '1688-03-07'), x = d(X, '1699', null);
      const v = byggUdgaveFakta(input([y, x], [[x, SLOT]], mk('fejlpost_af')), '3');
      expect(linje(v, 'fødsel')[0].sted).toBeUndefined();
    });
  });

  it('aldrig sted på dæmpede linjer eller linjer med tom værdi', () => {
    // hovedopslaget mangler typen → den markerede posts faktum bliver en dæmpet linje
    const Y = 600, X = 601;
    const kd = (sourceId: string, o: Partial<Koordinat> = {}): Koordinat => ({ sourceId, nr: null, side: null, provenance: 'placement', ...o });
    const navn = r39({ person_id: Y, faktatype: 'navn', vaerdi_tekst: 'Anna' });
    const titel = r39({ person_id: X, faktatype: 'titel', vaerdi_tekst: 'kammerjunker' });
    const v = byggUdgaveFakta(input([navn, titel], [[titel, KIRKE]], {
      udgaveForPersonRaekke: { '600': '3', '601': '3' },
      koordinatForPersonRaekke: { '600': kd('3', { side: '11' }), '601': kd('3', { side: '12' }) },
      postMarkeringer: [{ fra: '601', til: '600', rolle: 'henviser_til' }],
    }), '3');
    const l = linje(v, 'titel');
    expect(l).toHaveLength(1);
    expect(l[0].daempet).toBeTruthy();
    expect('sted' in l[0]).toBe(false);
  });

  it('M2: et faktum med tomt valgt udsagn, et andet udsagn og et sted: linjen med vaerdi === \'\' har ikke sted', () => {
    const id = 95000;
    const valgt = r18({ fact_id: id, assertion_id: id, chosen: true, date_raw: null });
    const andet = r18({ fact_id: id, assertion_id: id + 1, chosen: false, date_raw: '1700' });
    const v = byggUdgaveFakta(input([valgt, andet], [[valgt, KIRKE]]), '1');
    const l = linje(v, 'begravelse');
    expect(l.length).toBeGreaterThan(0);
    for (const x of l) {
      expect(x.vaerdi).toBe('');
      expect('sted' in x).toBe(false);
    }
    expect(JSON.stringify(v.linjer)).not.toContain('Testrup Kirke');
  });

  it('V2 flerværdi: den parrede værdi viser stedet, selv om en uparret værdi i den anden udgave har et andet sted', () => {
    const a = r18({ faktatype: 'titel', vaerdi_tekst: 'greve' });
    const b = r39({ faktatype: 'titel', vaerdi_tekst: 'greve' });
    const c = r39({ faktatype: 'titel', vaerdi_tekst: 'baron' });
    const v = byggUdgaveFakta(input([a, b, c], [[a, KIRKE], [b, KIRKE], [c, SLOT]]), '1');
    expect(linje(v, 'titel')[0]).toMatchObject({ vaerdi: 'greve', sted: 'Testrup Kirke', noter: [{ art: 'enig', udgave: D39 }] });
    // en parret værdi med ANDET sted blokerer derimod
    const w = byggUdgaveFakta(input([a, b, c], [[a, KIRKE], [b, SLOT]]), '1');
    expect(linje(w, 'titel')[0].sted).toBeUndefined();
  });

  it('aldrig sted på »Kun i …« eller »skriver«-påskrifter', () => {
    const a = r18({ date_raw: '29. juni 1700' }), b = r39({ date_raw: '30 Juni 1700' });
    const v = byggUdgaveFakta(input([a, b], [[a, KIRKE], [b, SLOT]]), '1');
    expect(JSON.stringify(v.kunI)).not.toContain('Prøveholm');
    expect(JSON.stringify(linje(v, 'begravelse')[0].noter)).not.toContain('Prøveholm');
  });
});

describe('byggUdgaveFakta: stedet som værdi (#687, V3)', () => {
  it('faktum uden værdi med sted giver en linje med stedet som værdi (og ikke også sted)', () => {
    const f = r18({});
    const v = byggUdgaveFakta(input([f], [[f, KIRKE_KORET]]), '1');
    expect(linje(v, 'begravelse')).toHaveLength(1);
    expect(linje(v, 'begravelse')[0].vaerdi).toBe('Testrup Kirke (koret)');
    expect('sted' in linje(v, 'begravelse')[0]).toBe(false);
    expect(byggUdgaveFakta(input([f], [[f, KIRKE]]), null).linjer[0].vaerdi).toBe('Testrup Kirke');
  });

  it('uden gyldigt sted ingen linje', () => {
    const f = r18({});
    expect(byggUdgaveFakta(input([f], []), '1').linjer).toEqual([]);
    expect(byggUdgaveFakta({ ...input([f], []), stedForFakta: undefined }, '1').linjer).toEqual([]);
  });

  it('samme sted i to udgaver giver én linje med ✓', () => {
    const a = r18({}), b = r39({});
    const v = byggUdgaveFakta(input([a, b], [[a, KIRKE], [b, KIRKE]]), '1');
    expect(linje(v, 'begravelse')).toHaveLength(1);
    expect(linje(v, 'begravelse')[0]).toMatchObject({ vaerdi: 'Testrup Kirke', noter: [{ art: 'enig', udgave: D39 }] });
    expect(v.kunI).toEqual([]);
  });

  it('samme sted med forskellig detalje i to udgaver giver kun navnet som værdi (M1)', () => {
    const a = r18({}), b = r39({});
    const v = byggUdgaveFakta(input([a, b], [[a, KIRKE_KORET], [b, KIRKE]]), '1');
    expect(linje(v, 'begravelse')[0]).toMatchObject({ vaerdi: 'Testrup Kirke', noter: [{ art: 'enig', udgave: D39 }] });
  });

  it('har en anden medlemsrække en værdi af samme type, kommer der ingen ny linje', () => {
    const tom = r18({}), dateret = r39({ date_raw: '3 Maj 1700' });
    const inp = input([tom, dateret], [[tom, KIRKE]]);
    // uden valgt udgave: kun den daterede linje
    expect(linje(byggUdgaveFakta(inp, null), 'begravelse').map((l) => l.vaerdi)).toEqual(['3 Maj 1700']);
    // valgt 1939 (dateret): ingen »skriver«, ingen sted-linje fra 2018-20
    const v39 = byggUdgaveFakta(inp, '3');
    expect(linje(v39, 'begravelse').map((l) => l.vaerdi)).toEqual(['3 Maj 1700']);
    expect(linje(v39, 'begravelse')[0].noter).toEqual([]);
    expect(v39.kunI).toEqual([]);
    // valgt 2018-20 (tom): som i dag — ingen linje for den
    expect(linje(byggUdgaveFakta(inp, '1'), 'begravelse')).toEqual([]);
  });

  it('to forskellige steder i to udgaver: ægte uenighed vises som »skriver«/»Kun i …« med stedet som værdi (M6)', () => {
    const a = r18({}), b = r39({});
    const v = byggUdgaveFakta(input([a, b], [[a, KIRKE], [b, SLOT]]), '1');
    expect(linje(v, 'begravelse')[0]).toMatchObject({ vaerdi: 'Testrup Kirke', noter: [{ art: 'skriver', udgave: D39, vaerdier: ['Prøveholm Slot'] }] });
    // flerværdi-type: »Kun i …«
    const c = r18({ faktatype: 'titel' }), d = r39({ faktatype: 'titel' });
    const w = byggUdgaveFakta(input([c, d], [[c, KIRKE], [d, SLOT]]), '1');
    expect(w.kunI).toEqual([{ udgave: D39, faktatype: 'titel', vaerdier: ['Prøveholm Slot'] }]);
  });

  it('en død med kun sted bliver aldrig reference for relative datoer', () => {
    // et opdigtet stednavn med årstal: uden vagten i `referencer` ville »s.å.« opløses til 1864
    const aar = { stedId: 9, navn: 'Mindelund 1864', detalje: null };
    const doed = r18({ faktatype: 'død' }), bisat = r18({ faktatype: 'begravelse', date_raw: 's.å.' });
    const v = byggUdgaveFakta(input([doed, bisat], [[doed, aar]]), '1');
    expect(linje(v, 'død')[0].vaerdi).toBe('Mindelund 1864');
    expect(linje(v, 'begravelse')[0].vaerdi).toBe('s.å.');
  });

  it('markeret post: et sted alene giver ingen ny dæmpet note', () => {
    const kd = (sourceId: string, o: Partial<Koordinat> = {}): Koordinat => ({ sourceId, nr: null, side: null, provenance: 'placement', ...o });
    const hoved = r39({ person_id: 600, faktatype: 'navn', vaerdi_tekst: 'Anna' });
    const markeret = r39({ person_id: 601, faktatype: 'begravelse' });
    const v = byggUdgaveFakta(input([hoved, markeret], [[markeret, KIRKE]], {
      udgaveForPersonRaekke: { '600': '3', '601': '3' },
      koordinatForPersonRaekke: { '600': kd('3', { side: '11' }), '601': kd('3', { side: '12' }) },
      postMarkeringer: [{ fra: '601', til: '600', rolle: 'henviser_til' }],
    }), '3');
    expect(v.linjer.some((l) => l.daempet)).toBe(false);
    expect(linje(v, 'begravelse')).toEqual([]);
  });

  it('en udgave, hvis eneste fakta er stedfakta, får en chip', () => {
    const f = r39({});
    expect(udgaverMedFakta(input([f], []))).toEqual([]);
    expect(udgaverMedFakta(input([f], [[f, KIRKE]]))).toEqual(['3']);
    expect(udgaverKunMedStedfakta(input([f], [[f, KIRKE]]))).toEqual(['3']);
  });

  describe('standardudgaven ændres ikke af stedfakta (#687, fix runde 2)', () => {
    const vaelger = (inp: UdgaveFaktaInput) =>
      byggUdgaveVaelger([], [D39, D18], udgaverMedFakta(inp), udgaverKunMedStedfakta(inp));
    it('(a) daterede fakta i 1939 og kun et sted i 2018-20: begge chips, standard er 1939', () => {
      const f39 = r39({ faktatype: 'fødsel', date_raw: '1 Maj 1700' }), sted18 = r18({ faktatype: 'begravelse' });
      const v = vaelger(input([f39, sted18], [[sted18, KIRKE]]));
      expect(v.chips.map((c) => c.sourceId)).toEqual(['1', '3']);
      expect(v.chips[v.standard].sourceId).toBe('3');
      expect(udgaverKunMedStedfakta(input([f39, sted18], [[sted18, KIRKE]]))).toEqual(['1']);
    });
    it('(b) uden stedfakta er standarden som før (nyeste udgave med fakta)', () => {
      const f39 = r39({ faktatype: 'fødsel', date_raw: '1 Maj 1700' }), f18 = r18({ faktatype: 'død', date_raw: '1790' });
      const v = vaelger(input([f39, f18], []));
      expect(v.chips.map((c) => c.sourceId)).toEqual(['1', '3']);
      expect(v.chips[v.standard].sourceId).toBe('1');
      // også med stedfakta på de udgaver, der har almindelige fakta
      const g = r39({ faktatype: 'begravelse' });
      expect(vaelger(input([f39, f18, g], [[g, KIRKE]])).chips[0].sourceId).toBe('1');
    });
  });
});
