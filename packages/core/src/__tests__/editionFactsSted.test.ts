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

  it('✓-udgave med andet sted giver eget sted og stednote; med samme sted bidrager den; uden valgt udgave kun egne id\'er', () => {
    const a = r18({ date_raw: '29. juni 1700' }), b = r39({ date_raw: '29 Juni 1700' });
    const andet = input([a, b], [[a, KIRKE], [b, SLOT]]);
    // #731: valgt 2018-20 viser sit eget sted og en note om 1939's modsigende sted (før: intet sted og et ✓)
    expect(byggUdgaveFakta(andet, '1').linjer[0]).toMatchObject({ sted: 'Testrup Kirke',
      noter: [{ art: 'sted', udgave: D39, steder: ['Prøveholm Slot'], sammeDato: true }] });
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
    // #731: en parret værdi med ANDET sted giver stednote (tekst uden dato), og linjen beholder sit eget sted
    const w = byggUdgaveFakta(input([a, b, c], [[a, KIRKE], [b, SLOT]]), '1');
    expect(linje(w, 'titel')[0]).toMatchObject({ sted: 'Testrup Kirke',
      noter: [{ art: 'sted', udgave: D39, steder: ['Prøveholm Slot'], sammeDato: false }] });
  });

  it('en »skriver«-note bærer den anden udgaves sted i et særskilt felt, aldrig i værdien (#731)', () => {
    const a = r18({ date_raw: '29. juni 1700' }), b = r39({ date_raw: '30 Juni 1700' });
    const v = byggUdgaveFakta(input([a, b], [[a, KIRKE], [b, SLOT]]), '1');
    expect(v.kunI).toEqual([]);
    expect(linje(v, 'begravelse')[0].noter).toEqual([{ art: 'skriver', udgave: D39, vaerdier: ['30. juni 1700'], steder: ['Prøveholm Slot'] }]);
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
    expect(linje(byggUdgaveFakta(inp, null), 'begravelse').map((l) => l.vaerdi)).toEqual(['3. maj 1700']);
    // valgt 1939 (dateret): ingen »skriver«, ingen sted-linje fra 2018-20
    const v39 = byggUdgaveFakta(inp, '3');
    expect(linje(v39, 'begravelse').map((l) => l.vaerdi)).toEqual(['3. maj 1700']);
    expect(linje(v39, 'begravelse')[0].noter).toEqual([]);
    expect(v39.kunI).toEqual([]);
    // valgt 2018-20 (kun sted): #731 stedet er linjens værdi, og 1939's dato står under »Kun i …« (uden sted, den har intet)
    const v18 = byggUdgaveFakta(inp, '1');
    expect(linje(v18, 'begravelse').map((l) => l.vaerdi)).toEqual(['Testrup Kirke']);
    expect(v18.kunI).toEqual([{ udgave: D39, faktatype: 'begravelse', vaerdier: ['3. maj 1700'], factIds: expect.any(Array) }]);
  });

  it('to forskellige steder i to udgaver: ægte uenighed vises som »skriver«/»Kun i …« med stedet som værdi (M6)', () => {
    const a = r18({}), b = r39({});
    const v = byggUdgaveFakta(input([a, b], [[a, KIRKE], [b, SLOT]]), '1');
    expect(linje(v, 'begravelse')[0]).toMatchObject({ vaerdi: 'Testrup Kirke', noter: [{ art: 'skriver', udgave: D39, vaerdier: ['Prøveholm Slot'] }] });
    // flerværdi-type: »Kun i …«
    const c = r18({ faktatype: 'titel' }), d = r39({ faktatype: 'titel' });
    const w = byggUdgaveFakta(input([c, d], [[c, KIRKE], [d, SLOT]]), '1');
    expect(w.kunI).toEqual([{ udgave: D39, faktatype: 'titel', vaerdier: ['Prøveholm Slot'], factIds: expect.any(Array) }]);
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


// #731 (spec 2026-12-19-steduenighed-design.md, Design 2): stednoter, når begge udgaver har en værdi. Opdigtede data.
describe('byggUdgaveFakta: stednoter (#731, Task 3)', () => {
  const SLOT_KORET = { ...SLOT, detalje: 'koret' };
  const dato = (raw: string) => ({ date_raw: raw });
  const begrav = (v: ReturnType<typeof byggUdgaveFakta>) => linje(v, 'begravelse')[0];

  it('#731: samme dato, modsigende sted → eget sted og stednote', () => {
    const a = r18({ date_raw: '29. juni 1700' }), b = r39({ date_raw: '29 Juni 1700' });
    const l = linje(byggUdgaveFakta(input([a, b], [[a, KIRKE], [b, SLOT]]), '1'), 'begravelse')[0];
    expect(l.sted).toBe('Testrup Kirke');
    expect(l.noter).toEqual([{ art: 'sted', udgave: D39, steder: ['Prøveholm Slot'], sammeDato: true }]);
  });

  it('valgt 1939: eget sted »Prøveholm Slot« og note fra DAA 2018-20 om »Testrup Kirke«', () => {
    const a = r18({ date_raw: '29. juni 1700' }), b = r39({ date_raw: '29 Juni 1700' });
    const l = begrav(byggUdgaveFakta(input([a, b], [[a, KIRKE], [b, SLOT]]), '3'));
    expect(l.sted).toBe('Prøveholm Slot');
    expect(l.noter).toEqual([{ art: 'sted', udgave: D18, steder: ['Testrup Kirke'], sammeDato: true }]);
  });

  it('modsigende sted med detalje: noten bærer etiketten med detalje', () => {
    const a = r18({ date_raw: '29. juni 1700' }), b = r39({ date_raw: '29 Juni 1700' });
    const l = begrav(byggUdgaveFakta(input([a, b], [[a, KIRKE], [b, SLOT_KORET]]), '1'));
    expect(l.noter).toEqual([{ art: 'sted', udgave: D39, steder: ['Prøveholm Slot (koret)'], sammeDato: true }]);
  });

  it.each([
    ['fælles forfader i to led', { stedId: 11, navn: 'Egen', detalje: null, forfaedre: [21, 22] }, { stedId: 22, navn: 'Ovenover', detalje: null }, 'Egen'],
    ['navn i navn', { stedId: 31, navn: 'Lund', detalje: null }, { stedId: 32, navn: 'Lund Kirke', detalje: null }, 'Lund'],
    ['samme sted med forskellig detalje', KIRKE_KORET, { ...KIRKE, detalje: 'skibet' }, 'Testrup Kirke'],
    ['ukendt forælderkæde', KIRKE, { ...SLOT, kaedeUkendt: true as const }, 'Testrup Kirke'],
  ])('forenelige steder (%s) → enig, eget sted vises', (_n, sa, sb, forventet) => {
    const a = r18({ date_raw: '29. juni 1700' }), b = r39({ date_raw: '29 Juni 1700' });
    const l = begrav(byggUdgaveFakta(input([a, b], [[a, sa], [b, sb]]), '1'));
    expect(l.noter).toEqual([{ art: 'enig', udgave: D39 }]);
    expect(l.sted).toBe(forventet);
  });

  it('den ens værdi nævner et af stederne → enig', () => {
    const a = r18({ vaerdi_tekst: 'bisat i Testrup Kirke' }), b = r39({ vaerdi_tekst: 'bisat i Testrup Kirke' });
    const l = begrav(byggUdgaveFakta(input([a, b], [[a, KIRKE], [b, SLOT]]), '1'));
    expect(l.noter).toEqual([{ art: 'enig', udgave: D39 }]);
    const c = r18({ vaerdi_tekst: 'bisat paa Prøveholm Slot' }), d = r39({ vaerdi_tekst: 'bisat paa Prøveholm Slot' });
    const m = begrav(byggUdgaveFakta(input([c, d], [[c, KIRKE], [d, SLOT]]), '1'));
    expect(m.noter).toEqual([{ art: 'enig', udgave: D39 }]);
    expect(m.sted).toBe('Testrup Kirke');
  });

  it('værdien er tekst uden dato → sammeDato: false', () => {
    const a = r18({ vaerdi_tekst: 'bisat i familiegraven' }), b = r39({ vaerdi_tekst: 'bisat i familiegraven' });
    const l = begrav(byggUdgaveFakta(input([a, b], [[a, KIRKE], [b, SLOT]]), '1'));
    expect(l.noter).toEqual([{ art: 'sted', udgave: D39, steder: ['Prøveholm Slot'], sammeDato: false }]);
  });

  it('den anden udgave har to fakta med samme dato, ét foreneligt og ét ikke → enig', () => {
    const a = r18(dato('29. juni 1700')), b1 = r39(dato('29 Juni 1700')), b2 = r39(dato('29 Juni 1700'));
    const l = begrav(byggUdgaveFakta(input([a, b1, b2], [[a, KIRKE], [b1, SLOT], [b2, KIRKE]]), '1'));
    expect(l.noter).toEqual([{ art: 'enig', udgave: D39 }]);
  });

  it('to forskellige egne steder på linjen → intet sted og ingen stednote', () => {
    const a1 = r18(dato('29. juni 1700')), a2 = r18(dato('29. juni 1700')), b = r39(dato('29 Juni 1700'));
    const v = byggUdgaveFakta(input([a1, a2, b], [[a1, KIRKE], [a2, SLOT], [b, KIRKE]]), '1');
    expect(linje(v, 'begravelse')).toHaveLength(1);
    expect(begrav(v).sted).toBeUndefined();
    expect(begrav(v).noter.some((n) => n.art === 'sted')).toBe(false);
  });

  it('redaktørens faktum er det eneste med sted på linjen → ingen stednote', () => {
    const redaktoer = row({ person_id: 30, source_id: null, source_label: null, date_raw: '29. juni 1700' });
    const a = r18(dato('29. juni 1700')), b = r39(dato('29 Juni 1700'));
    const v = byggUdgaveFakta(input([redaktoer, a, b], [[redaktoer, KIRKE], [b, SLOT]]), '1');
    expect(linje(v, 'begravelse')).toHaveLength(1);
    expect(begrav(v).noter.some((n) => n.art === 'sted')).toBe(false);
    expect(begrav(v).noter).toEqual([{ art: 'enig', udgave: D39 }]);
  });

  it('linjen uden sted, ✓-udgaven med sted → stedet udfyldes og ingen stednote; anden dato udfylder ikke', () => {
    const a = r18(dato('29. juni 1700')), b = r39(dato('29 Juni 1700'));
    const v = begrav(byggUdgaveFakta(input([a, b], [[b, SLOT]]), '1'));
    expect(v.sted).toBe('Prøveholm Slot');
    expect(v.noter).toEqual([{ art: 'enig', udgave: D39 }]);
    const c = r39(dato('30 Juni 1700'));
    expect(begrav(byggUdgaveFakta(input([a, c], [[c, SLOT]]), '1')).sted).toBeUndefined();
  });

  describe('»skriver« med sted (D2.6)', () => {
    it('anden dato og modsigende sted → steder', () => {
      const a = r18(dato('29. juni 1700')), b = r39(dato('30 Juni 1700'));
      expect(begrav(byggUdgaveFakta(input([a, b], [[a, KIRKE], [b, SLOT]]), '1')).noter)
        .toEqual([{ art: 'skriver', udgave: D39, vaerdier: ['30. juni 1700'], steder: ['Prøveholm Slot'] }]);
    });
    it('linjen uden sted: den andens sted vises, men linjen får intet sted', () => {
      const a = r18(dato('29. juni 1700')), b = r39(dato('30 Juni 1700'));
      const l = begrav(byggUdgaveFakta(input([a, b], [[b, SLOT]]), '1'));
      expect(l.noter).toEqual([{ art: 'skriver', udgave: D39, vaerdier: ['30. juni 1700'], steder: ['Prøveholm Slot'] }]);
      expect(l.sted).toBeUndefined();
    });
    it('steder[i] hører til vaerdier[i]; værdi uden sted giver null', () => {
      const a = r18(dato('29. juni 1700')), b1 = r39(dato('30 Juni 1700')), b2 = r39(dato('1 Juli 1700'));
      expect(begrav(byggUdgaveFakta(input([a, b1, b2], [[a, KIRKE], [b1, SLOT]]), '1')).noter)
        .toEqual([{ art: 'skriver', udgave: D39, vaerdier: ['30. juni 1700', '1. juli 1700'], steder: ['Prøveholm Slot', null] }]);
    });
    it('modsigende sted med detalje', () => {
      const a = r18(dato('29. juni 1700')), b = r39(dato('30 Juni 1700'));
      expect(begrav(byggUdgaveFakta(input([a, b], [[a, KIRKE], [b, SLOT_KORET]]), '1')).noter[0])
        .toMatchObject({ steder: ['Prøveholm Slot (koret)'] });
    });
    it('foreneligt sted → uden steder', () => {
      const a = r18(dato('29. juni 1700')), b = r39(dato('30 Juni 1700'));
      const n = begrav(byggUdgaveFakta(input([a, b], [[a, KIRKE], [b, KIRKE_KORET]]), '1')).noter[0];
      expect(n).toEqual({ art: 'skriver', udgave: D39, vaerdier: ['30. juni 1700'] });
    });
    it('stedet står i værdien → uden steder', () => {
      const a = r18({ vaerdi_tekst: 'bisat i Testrup Kirke' }), b = r39({ vaerdi_tekst: 'bisat paa Prøveholm Slot' });
      const n = begrav(byggUdgaveFakta(input([a, b], [[a, KIRKE], [b, SLOT]]), '1')).noter[0];
      expect(n).toEqual({ art: 'skriver', udgave: D39, vaerdier: ['bisat paa Prøveholm Slot'] });
    });
    it('usikkert udsagn (omstridt uden valg) → uden steder', () => {
      const a = r18(dato('29. juni 1700'));
      const id = 77000;
      const b1 = r39({ fact_id: id, assertion_id: id, chosen: false, conclusion_status: 'omstridt', date_raw: '30 Juni 1700' });
      const b2 = r39({ fact_id: id, assertion_id: id + 1, chosen: false, conclusion_status: 'omstridt', date_raw: '1 Juli 1700' });
      const n = begrav(byggUdgaveFakta(input([a, b1, b2], [[a, KIRKE], [b1, SLOT]]), '1')).noter[0];
      expect(n).toMatchObject({ art: 'skriver', udgave: D39, vaerdier: ['30. juni 1700', '1. juli 1700'] });
      expect('steder' in n).toBe(false);
    });
  });

  describe('»Kun i …« med sted', () => {
    it('bisættelse 12. juli (Slot) i 1939 mod 13. juli (Kirke) → kunI med steder', () => {
      const a = r18({ faktatype: 'bisættelse', date_raw: '13. juli 1700' }), b = r39({ faktatype: 'bisættelse', date_raw: '12. juli 1700' });
      const v = byggUdgaveFakta(input([a, b], [[a, KIRKE], [b, SLOT]]), '1');
      expect(v.kunI).toEqual([{ udgave: D39, faktatype: 'bisættelse', vaerdier: ['12. juli 1700'], steder: ['Prøveholm Slot'], factIds: expect.any(Array) }]);
    });
    it('modsigende sted med detalje', () => {
      const a = r18({ faktatype: 'bisættelse', date_raw: '13. juli 1700' }), b = r39({ faktatype: 'bisættelse', date_raw: '12. juli 1700' });
      expect(byggUdgaveFakta(input([a, b], [[a, KIRKE], [b, SLOT_KORET]]), '1').kunI[0].steder).toEqual(['Prøveholm Slot (koret)']);
    });
    it('uden sted på værdien → ingen steder-felt', () => {
      const a = r18({ faktatype: 'bisættelse', date_raw: '13. juli 1700' }), b = r39({ faktatype: 'bisættelse', date_raw: '12. juli 1700' });
      expect(byggUdgaveFakta(input([a, b], [[a, KIRKE]]), '1').kunI).toEqual([{ udgave: D39, faktatype: 'bisættelse', vaerdier: ['12. juli 1700'], factIds: expect.any(Array) }]);
    });
    it('N-2: to bisættelser i 1939, kun den ene har linjens dato og et modsigende sted → stednote', () => {
      const a = r18({ faktatype: 'bisættelse', date_raw: '13. juli 1700' });
      const b1 = r39({ faktatype: 'bisættelse', date_raw: '13 Juli 1700' }), b2 = r39({ faktatype: 'bisættelse', date_raw: '14. juli 1700' });
      const v = byggUdgaveFakta(input([a, b1, b2], [[a, KIRKE], [b1, SLOT], [b2, KIRKE]]), '1');
      expect(linje(v, 'bisættelse')[0].noter).toEqual([{ art: 'sted', udgave: D39, steder: ['Prøveholm Slot'], sammeDato: true }]);
      expect(v.kunI).toEqual([{ udgave: D39, faktatype: 'bisættelse', vaerdier: ['14. juli 1700'], steder: ['Testrup Kirke'], factIds: expect.any(Array) }]);
    });
  });

  it('markeret post med andet sted giver ingen stednote', () => {
    const kd = (sourceId: string, o: Partial<Koordinat> = {}): Koordinat => ({ sourceId, nr: null, side: null, provenance: 'placement', ...o });
    const a = r18({ faktatype: 'fødsel', date_raw: '7. marts 1688' });
    const y = r39({ person_id: 600, faktatype: 'fødsel', date_raw: '7. marts 1688' });
    const x = r39({ person_id: 601, faktatype: 'fødsel', date_raw: '7. marts 1688' });
    const v = byggUdgaveFakta(input([a, y, x], [[a, KIRKE], [x, SLOT]], {
      udgaveForPersonRaekke: { '10': '1', '600': '3', '601': '3' },
      koordinatForPersonRaekke: { '600': kd('3', { side: '11' }), '601': kd('3', { side: '12' }) },
      postMarkeringer: [{ fra: '601', til: '600', rolle: 'henviser_til' }],
    }), '1');
    expect(linje(v, 'fødsel')[0].noter.some((n) => n.art === 'sted')).toBe(false);
    expect(linje(v, 'fødsel')[0].sted).toBe('Testrup Kirke');
  });

  it('valgt = null og uden stedForFakta: som før (ingen stednoter, ingen steder-felter)', () => {
    const a = r18({ date_raw: '29. juni 1700' }), b = r39({ date_raw: '29 Juni 1700' });
    const alle = byggUdgaveFakta(input([a, b], [[a, KIRKE], [b, SLOT]]), null);
    expect(alle.linjer).toHaveLength(1);
    expect(alle.linjer[0].noter).toEqual([]);
    expect(alle.linjer[0].sted).toBeUndefined();
    const uden = byggUdgaveFakta({ ...input([a, b], []), stedForFakta: undefined }, '1');
    expect(uden.linjer[0].noter).toEqual([{ art: 'enig', udgave: D39 }]);
    expect(JSON.stringify(uden)).not.toContain('steder');
    const c = r18({ date_raw: '29. juni 1700' }), d = r39({ date_raw: '30 Juni 1700' });
    expect(JSON.stringify(byggUdgaveFakta({ ...input([c, d], []), stedForFakta: undefined }, '1'))).not.toContain('steder');
  });
});

// #731 (Task 4, forarbejde): kanttilfælde ved stednoterne, som allerede virker efter Task 3. Opdigtede data.
describe('byggUdgaveFakta: stednoternes kanttilfælde (#731)', () => {
  const D00: Udgave = { sourceId: '4', label: 'DAA 1900', aar: 1900 };
  const r00 = (o: Partial<PublicPersonFactRow>) => row({ person_id: 40, source_id: 4, source_label: 'DAA 1900', ...o });
  const tre = (rows: PublicPersonFactRow[], steder: [PublicPersonFactRow, StedForFakta[string]][], o: Partial<UdgaveFaktaInput> = {}) =>
    input(rows, steder, { udgaver: [D39, D18, D00], udgaveForPersonRaekke: { '10': '1', '20': '3', '40': '4' }, ...o });
  const MOELLE = { stedId: 3, navn: 'Vestby Mølle', detalje: null };
  const begrav = (v: ReturnType<typeof byggUdgaveFakta>) => linje(v, 'begravelse')[0];

  it('(a) tre udgaver: en tredje med ✓ og andet sted giver intet sted og ingen stednote', () => {
    const a = r18({ date_raw: '29. juni 1700' }), b = r39({ date_raw: '29 Juni 1700' }), c = r00({ date_raw: '29 juni 1700' });
    const l = begrav(byggUdgaveFakta(tre([a, b, c], [[b, SLOT], [c, KIRKE]]), '1'));
    expect(l.sted).toBeUndefined();
    expect(l.noter.some((n) => n.art === 'sted')).toBe(false);
  });

  it('(a) tre udgaver: en tredje med anden dato og samme sted giver »skriver« uden steder', () => {
    const a = r18({ date_raw: '29. juni 1700' }), b = r39({ date_raw: '29 Juni 1700' }), c = r00({ date_raw: '30 juni 1700' });
    const l = begrav(byggUdgaveFakta(tre([a, b, c], [[b, SLOT], [c, SLOT]]), '1'));
    expect(l.sted).toBe('Prøveholm Slot');
    const n = l.noter.find((x) => x.udgave.sourceId === '4')!;
    expect(n).toEqual({ art: 'skriver', udgave: D00, vaerdier: ['30. juni 1700'] });
    expect('steder' in n).toBe(false);
  });

  it('(b) redaktørens faktum med andet sted sammen med et udgaveeget: det egne vinder', () => {
    const redaktoer = row({ person_id: 30, source_id: null, source_label: null, date_raw: '29. juni 1700' });
    const a = r18({ date_raw: '29. juni 1700' }), b = r39({ date_raw: '29 Juni 1700' });
    const l = begrav(byggUdgaveFakta(input([redaktoer, a, b], [[redaktoer, SLOT], [a, KIRKE], [b, KIRKE]]), '1'));
    expect(l.sted).toBe('Testrup Kirke');
    expect(l.noter).toEqual([{ art: 'enig', udgave: D39 }]);
  });

  it('(c) slukketEnighed med modsigende sted giver »skriver« med steder, aldrig en stednote', () => {
    const a = r18({ date_raw: '29. juni 1700' }), b = r39({ date_raw: '29 Juni 1700' });
    const l = begrav(byggUdgaveFakta(input([a, b], [[a, KIRKE], [b, SLOT]], { slukketEnighed: new Set(['begravelse']) }), '1'));
    expect(l.noter).toEqual([{ art: 'skriver', udgave: D39, vaerdier: ['29. juni 1700'], steder: ['Prøveholm Slot'] }]);
  });

  it('(d) to modsigende steder fra samme udgave står i én note', () => {
    const a = r18({ date_raw: '29. juni 1700' }), b1 = r39({ date_raw: '29 Juni 1700' }), b2 = r39({ date_raw: '29 Juni 1700' });
    const l = begrav(byggUdgaveFakta(input([a, b1, b2], [[a, KIRKE], [b1, SLOT], [b2, MOELLE]]), '1'));
    expect(l.noter).toEqual([{ art: 'sted', udgave: D39, steder: ['Prøveholm Slot', 'Vestby Mølle'], sammeDato: true }]);
  });

  it('(e) enkeltværdi med én ens og én forskellig værdi: »skriver« med begge værdier og sted pr. værdi', () => {
    const a = r18({ date_raw: '29. juni 1700' });
    const b1 = r39({ date_raw: '29 Juni 1700' }), b2 = r39({ date_raw: '30 Juni 1700' });
    const l = begrav(byggUdgaveFakta(input([a, b1, b2], [[a, KIRKE], [b1, SLOT], [b2, MOELLE]]), '1'));
    expect(l.noter).toEqual([{ art: 'skriver', udgave: D39, vaerdier: ['29. juni 1700', '30. juni 1700'], steder: ['Prøveholm Slot', 'Vestby Mølle'] }]);
  });
});

// #731 (spec 2026-12-19-steduenighed-design.md, D2.5; Task 4): udgaver, der kun nævner et sted. »Dateret« = date_raw
// '3. maj 1700'; »kun sted« = hverken dato eller tekst. Opdigtede data.
describe('byggUdgaveFakta: udgaver, der kun nævner et sted (#731, Task 4)', () => {
  const D00: Udgave = { sourceId: '4', label: 'DAA 1900', aar: 1900 };
  const r00 = (o: Partial<PublicPersonFactRow>) => row({ person_id: 40, source_id: 4, source_label: 'DAA 1900', ...o });
  const tre = (rows: PublicPersonFactRow[], steder: [PublicPersonFactRow, StedForFakta[string]][]) =>
    input(rows, steder, { udgaver: [D39, D18, D00], udgaveForPersonRaekke: { '10': '1', '20': '3', '40': '4' } });
  const MOELLE = { stedId: 3, navn: 'Vestby Mølle', detalje: null };
  const HUSUM = { stedId: 5, navn: 'Nordby', detalje: null };
  const HUSUM_SLOT = { stedId: 6, navn: 'Nordby Slot', detalje: null };
  const D = '3. maj 1700';
  const stedNoter = (l: { noter: { art: string }[] }) => l.noter.filter((n) => n.art === 'sted');

  it('valgt dateret (Kirke), den anden kun sted Kirke → ingen noter og ingen kunI', () => {
    const a = r18({ date_raw: D }), b = r39({});
    const v = byggUdgaveFakta(input([a, b], [[a, KIRKE], [b, KIRKE]]), '1');
    expect(linje(v, 'begravelse')).toHaveLength(1);
    expect(linje(v, 'begravelse')[0]).toMatchObject({ vaerdi: D, sted: 'Testrup Kirke', noter: [] });
    expect(v.kunI).toEqual([]);
  });

  it('valgt dateret (Kirke), den anden kun sted Slot → stednote uden samme dato', () => {
    const a = r18({ date_raw: D }), b = r39({});
    const v = byggUdgaveFakta(input([a, b], [[a, KIRKE], [b, SLOT]]), '1');
    expect(linje(v, 'begravelse')).toHaveLength(1);
    expect(linje(v, 'begravelse')[0].sted).toBe('Testrup Kirke');
    expect(linje(v, 'begravelse')[0].noter).toEqual([{ art: 'sted', udgave: D39, steder: ['Prøveholm Slot'], sammeDato: false }]);
    expect(v.kunI).toEqual([]);
  });

  it('valgt dateret uden sted, den anden kun sted Slot → linjen får stedet, ingen note', () => {
    const a = r18({ date_raw: D }), b = r39({});
    const v = byggUdgaveFakta(input([a, b], [[b, SLOT]]), '1');
    expect(linje(v, 'begravelse')).toHaveLength(1);
    expect(linje(v, 'begravelse')[0]).toMatchObject({ vaerdi: D, sted: 'Prøveholm Slot', noter: [] });
    expect(v.kunI).toEqual([]);
  });

  it('valgt kun sted Kirke, den anden dateret (Kirke) → stedet er værdien, datoen står under kunI med sted', () => {
    const a = r18({}), b = r39({ date_raw: D });
    const v = byggUdgaveFakta(input([a, b], [[a, KIRKE], [b, KIRKE]]), '1');
    expect(linje(v, 'begravelse')).toHaveLength(1);
    expect(linje(v, 'begravelse')[0]).toMatchObject({ vaerdi: 'Testrup Kirke', noter: [] });
    expect(v.kunI).toEqual([{ udgave: D39, faktatype: 'begravelse', vaerdier: [D], steder: ['Testrup Kirke'], factIds: expect.any(Array) }]);
  });

  it('valgt kun sted Kirke, den anden dateret uden sted → kunI uden steder', () => {
    const a = r18({}), b = r39({ date_raw: D });
    const v = byggUdgaveFakta(input([a, b], [[a, KIRKE]]), '1');
    expect(linje(v, 'begravelse')[0].vaerdi).toBe('Testrup Kirke');
    expect(v.kunI).toEqual([{ udgave: D39, faktatype: 'begravelse', vaerdier: [D], factIds: expect.any(Array) }]);
  });

  it('valgt kun sted Kirke, den anden dateret (Slot) → »skriver« med sted', () => {
    const a = r18({}), b = r39({ date_raw: D });
    const v = byggUdgaveFakta(input([a, b], [[a, KIRKE], [b, SLOT]]), '1');
    expect(linje(v, 'begravelse')[0].vaerdi).toBe('Testrup Kirke');
    expect(linje(v, 'begravelse')[0].noter).toEqual([{ art: 'skriver', udgave: D39, vaerdier: [D], steder: ['Prøveholm Slot'] }]);
    expect(v.kunI).toEqual([]);
  });

  it('N-4: samme, men med ukendt forælderkæde → kunI med sted, ikke »skriver«', () => {
    const a = r18({}), b = r39({ date_raw: D });
    const v = byggUdgaveFakta(input([a, b], [[a, KIRKE], [b, { ...SLOT, kaedeUkendt: true as const }]]), '1');
    expect(linje(v, 'begravelse')[0].noter).toEqual([]);
    expect(v.kunI).toEqual([{ udgave: D39, faktatype: 'begravelse', vaerdier: [D], steder: ['Prøveholm Slot'], factIds: expect.any(Array) }]);
  });

  it('valgt har to kun-sted-linjer (Kirke, Slot), den anden dateret (Kirke) → datoen står én gang, under kunI', () => {
    const a1 = r18({}), a2 = r18({}), b = r39({ date_raw: D });
    const v = byggUdgaveFakta(input([a1, a2, b], [[a1, KIRKE], [a2, SLOT], [b, KIRKE]]), '1');
    expect(linje(v, 'begravelse').map((l) => l.vaerdi)).toEqual(['Testrup Kirke', 'Prøveholm Slot']);
    expect(linje(v, 'begravelse').every((l) => l.noter.length === 0)).toBe(true);
    expect(v.kunI).toEqual([{ udgave: D39, faktatype: 'begravelse', vaerdier: [D], steder: ['Testrup Kirke'], factIds: expect.any(Array) }]);
  });

  it('den anden har samme dato med Slot og et kun-sted-faktum med et tredje sted → én stednote med begge, sammeDato false', () => {
    const a = r18({ date_raw: D }), b1 = r39({ date_raw: D }), b2 = r39({});
    const v = byggUdgaveFakta(input([a, b1, b2], [[a, KIRKE], [b1, SLOT], [b2, MOELLE]]), '1');
    expect(linje(v, 'begravelse')[0].noter).toEqual([{ art: 'sted', udgave: D39, steder: ['Prøveholm Slot', 'Vestby Mølle'], sammeDato: false }]);
  });

  it('er begge steder ens, nævnes det én gang', () => {
    const a = r18({ date_raw: D }), b1 = r39({ date_raw: D }), b2 = r39({});
    const v = byggUdgaveFakta(input([a, b1, b2], [[a, KIRKE], [b1, SLOT], [b2, SLOT]]), '1');
    expect(linje(v, 'begravelse')[0].noter).toEqual([{ art: 'sted', udgave: D39, steder: ['Prøveholm Slot'], sammeDato: false }]);
  });

  it('en udgave med et kun-sted-faktum får en chip, men ændrer ikke standardudgaven', () => {
    const f39 = r39({ date_raw: D }), sted18 = r18({});
    const inp = input([f39, sted18], [[sted18, KIRKE]]);
    expect(udgaverMedFakta(inp)).toEqual(['1', '3']);
    expect(udgaverKunMedStedfakta(inp)).toEqual(['1']);
    const v = byggUdgaveVaelger([], [D39, D18], udgaverMedFakta(inp), udgaverKunMedStedfakta(inp));
    expect(v.chips.map((c) => c.sourceId)).toEqual(['1', '3']);
    expect(v.chips[v.standard].sourceId).toBe('3');
  });

  it('samme udgave har både en dateret og en kun-sted-række → én linje, og den andens ✓ ødelægges ikke', () => {
    const a = r18({ date_raw: D }), aSted = r18({}), b = r39({ date_raw: D });
    const v = byggUdgaveFakta(input([a, aSted, b], [[aSted, KIRKE]]), '1');
    expect(linje(v, 'begravelse')).toHaveLength(1);
    expect(linje(v, 'begravelse')[0]).toMatchObject({ vaerdi: D, sted: 'Testrup Kirke', noter: [{ art: 'enig', udgave: D39 }] });
    // også når den anden udgave selv har både dateret og kun-sted
    const bSted = r39({});
    const w = byggUdgaveFakta(input([a, aSted, b, bSted], [[aSted, KIRKE], [bSted, KIRKE]]), '1');
    expect(linje(w, 'begravelse')).toHaveLength(1);
    expect(linje(w, 'begravelse')[0].noter).toEqual([{ art: 'enig', udgave: D39 }]);
    expect(w.kunI).toEqual([]);
  });

  it('N-1: dateret række uden sted og egen kun-sted-række Kirke, den anden samme dato og Slot → eget sted og stednote', () => {
    const a = r18({ date_raw: D }), aSted = r18({}), b = r39({ date_raw: D });
    const v = byggUdgaveFakta(input([a, aSted, b], [[aSted, KIRKE], [b, SLOT]]), '1');
    expect(linje(v, 'begravelse')).toHaveLength(1);
    expect(linje(v, 'begravelse')[0].sted).toBe('Testrup Kirke');
    expect(linje(v, 'begravelse')[0].noter).toEqual([{ art: 'sted', udgave: D39, steder: ['Prøveholm Slot'], sammeDato: true }]);
  });

  it('egne kun-sted-rækker, der er uenige, giver intet sted', () => {
    const a = r18({ date_raw: D }), s1 = r18({}), s2 = r18({});
    const v = byggUdgaveFakta(input([a, s1, s2], [[s1, KIRKE], [s2, SLOT]]), '1');
    expect(linje(v, 'begravelse')).toHaveLength(1);
    expect(linje(v, 'begravelse')[0].sted).toBeUndefined();
  });

  it('N-2: to linjer (Kirke, Slot), den anden kun sted Kirke → ingen note; et tredje sted → note kun på første linje', () => {
    const a1 = r18({ date_raw: '13. juli 1700' }), a2 = r18({ date_raw: '14. juli 1700' }), b = r39({});
    const forenelig = byggUdgaveFakta(input([a1, a2, b], [[a1, KIRKE], [a2, SLOT], [b, KIRKE]]), '1');
    expect(linje(forenelig, 'begravelse').flatMap(stedNoter)).toEqual([]);
    const uforenelig = byggUdgaveFakta(input([a1, a2, b], [[a1, KIRKE], [a2, SLOT], [b, MOELLE]]), '1');
    const [l1, l2] = linje(uforenelig, 'begravelse');
    expect(l1.noter).toEqual([{ art: 'sted', udgave: D39, steder: ['Vestby Mølle'], sammeDato: false }]);
    expect(l2.noter).toEqual([]);
  });

  it('ingen linje uden egen værdi at sammenligne med: stedet udfylder ikke, når typen har to linjer uden sted', () => {
    const a1 = r18({ date_raw: '13. juli 1700' }), a2 = r18({ date_raw: '14. juli 1700' }), b = r39({});
    const v = byggUdgaveFakta(input([a1, a2, b], [[b, SLOT]]), '1');
    expect(linje(v, 'begravelse').every((l) => l.sted === undefined && l.noter.length === 0)).toBe(true);
  });

  it('rækken med værdi er uden udgave → ingen ekstra linje for den valgte udgaves kun-sted-faktum', () => {
    const redaktoer = row({ person_id: 30, source_id: null, source_label: null, date_raw: D });
    const a = r18({});
    const v = byggUdgaveFakta(input([redaktoer, a], [[a, KIRKE]]), '1');
    expect(linje(v, 'begravelse').map((l) => l.vaerdi)).toEqual([D]);
  });

  it('begge kun sted: forenelige → enig (Nordby mod Nordby Slot); uforenelige → »skriver« som i dag (M6)', () => {
    const a = r18({}), b = r39({});
    const ok = byggUdgaveFakta(input([a, b], [[a, HUSUM], [b, HUSUM_SLOT]]), '1');
    expect(linje(ok, 'begravelse')[0]).toMatchObject({ vaerdi: 'Nordby', noter: [{ art: 'enig', udgave: D39 }] });
    expect(ok.kunI).toEqual([]);
    const ikke = byggUdgaveFakta(input([a, b], [[a, KIRKE], [b, SLOT]]), '1');
    expect(linje(ikke, 'begravelse')[0].noter).toEqual([{ art: 'skriver', udgave: D39, vaerdier: ['Prøveholm Slot'] }]);
  });

  it('kun-sted-død er stadig ikke reference for relative datoer', () => {
    const aar = { stedId: 9, navn: 'Mindelund 1864', detalje: null };
    const doed = r18({ faktatype: 'død' }), bisat = r18({ faktatype: 'begravelse', date_raw: 's.å.' });
    const andenDoed = r39({ faktatype: 'død', date_raw: '1 Maj 1700' });
    const v = byggUdgaveFakta(input([doed, bisat, andenDoed], [[doed, aar]]), '1');
    expect(linje(v, 'død')[0].vaerdi).toBe('Mindelund 1864');
    expect(linje(v, 'begravelse')[0].vaerdi).toBe('s.å.');
  });

  it('valgt = null er uændret: kun den daterede linje, ingen kun-sted-linje', () => {
    const a = r18({}), b = r39({ date_raw: D });
    const v = byggUdgaveFakta(input([a, b], [[a, KIRKE]]), null);
    expect(linje(v, 'begravelse').map((l) => l.vaerdi)).toEqual([D]);
    expect(v.kunI).toEqual([]);
  });

  it('uden stedForFakta er output uændret', () => {
    const a = r18({}), b = r39({ date_raw: D });
    const v = byggUdgaveFakta({ ...input([a, b], []), stedForFakta: undefined }, '1');
    expect(v.linjer).toEqual([]);
    expect(v.kunI).toEqual([{ udgave: D39, faktatype: 'begravelse', vaerdier: [D], factIds: expect.any(Array) }]);
  });

  it('tre udgaver: valgt kun sted Kirke, en anden kun sted Slot, en tredje dateret → stednote og kunI', () => {
    const a = r18({}), b = r39({}), c = r00({ date_raw: D });
    const v = byggUdgaveFakta(tre([a, b, c], [[a, KIRKE], [b, SLOT]]), '1');
    expect(linje(v, 'begravelse')[0].vaerdi).toBe('Testrup Kirke');
    expect(linje(v, 'begravelse')[0].noter).toEqual([{ art: 'sted', udgave: D39, steder: ['Prøveholm Slot'], sammeDato: false }]);
    expect(v.kunI).toEqual([{ udgave: D00, faktatype: 'begravelse', vaerdier: [D], factIds: expect.any(Array) }]);
  });
});

// #731 (Task 4, rettelse efter review; spec Design 2 pkt. 8-9): kun-sted-fakta tilskrives rette udgave og dato.
describe('byggUdgaveFakta: kun-sted-fakta tilskrives rette udgave og dato (#731, Task 4 rettelse)', () => {
  const D00: Udgave = { sourceId: '4', label: 'DAA 1900', aar: 1900 };
  const r00 = (o: Partial<PublicPersonFactRow>) => row({ person_id: 40, source_id: 4, source_label: 'DAA 1900', ...o });
  const tre = (rows: PublicPersonFactRow[], steder: [PublicPersonFactRow, StedForFakta[string]][]) =>
    input(rows, steder, { udgaver: [D39, D18, D00], udgaveForPersonRaekke: { '10': '1', '20': '3', '40': '4' } });
  const MOELLE = { stedId: 3, navn: 'Vestby Mølle', detalje: null };
  const D = '3. maj 1700';
  const redaktoer = (o: Partial<PublicPersonFactRow>) => row({ person_id: 30, source_id: null, source_label: null, ...o });
  const ikkeEgen = { udgavens_ord: false };
  const stedNoter = (l: { noter: { art: string }[] }) => l.noter.filter((n) => n.art === 'sted');
  const begrav = (v: ReturnType<typeof byggUdgaveFakta>) => linje(v, 'begravelse')[0];

  it('I1: en anden udgaves kun-sted-faktum, der ikke er dens egen, giver ingen note og udfylder ikke', () => {
    const a = r18({ date_raw: D }), b = r39({ ...ikkeEgen });
    const med = byggUdgaveFakta(input([a, b], [[a, KIRKE], [b, SLOT]]), '1');
    expect(stedNoter(begrav(med))).toEqual([]);
    const uden = byggUdgaveFakta(input([a, b], [[b, SLOT]]), '1');
    expect(begrav(uden).sted).toBeUndefined();
  });

  it('I2: en udgaveløs kun-sted-linje og redaktørens linje får ingen stednote', () => {
    const red = redaktoer({}), b = r39({}), c = r00({ date_raw: D });
    const v = byggUdgaveFakta(tre([red, b, c], [[red, KIRKE], [b, SLOT]]), '1');
    expect(linje(v, 'begravelse').flatMap(stedNoter)).toEqual([]);
    const red2 = redaktoer({ date_raw: D }), b2 = r39({});
    const w = byggUdgaveFakta(input([red2, b2], [[red2, KIRKE], [b2, SLOT]]), '1');
    expect(linje(w, 'begravelse').flatMap(stedNoter)).toEqual([]);
  });

  it('I3: den andens kun-sted udfylder ikke, når dens værdi ikke giver ✓ (også bisættelse); uden værdi udfylder den', () => {
    const a = r18({ date_raw: D }), b1 = r39({ date_raw: '4. juni 1701' }), b2 = r39({});
    expect(begrav(byggUdgaveFakta(input([a, b1, b2], [[b1, KIRKE], [b2, SLOT]]), '1')).sted).toBeUndefined();
    const c = r18({ faktatype: 'bisættelse', date_raw: D }), d1 = r39({ faktatype: 'bisættelse', date_raw: '4. juni 1701' }), d2 = r39({ faktatype: 'bisættelse' });
    expect(linje(byggUdgaveFakta(input([c, d1, d2], [[d1, KIRKE], [d2, SLOT]]), '1'), 'bisættelse')[0].sted).toBeUndefined();
    expect(begrav(byggUdgaveFakta(input([a, b2], [[b2, SLOT]]), '1')).sted).toBe('Prøveholm Slot');
  });

  it('I4: kun-sted-fakta bruges ikke, når linjens umarkerede fakta (også redaktørens) har et sted', () => {
    const red = redaktoer({ date_raw: D }), a = r18({}), b = r39({});
    expect(begrav(byggUdgaveFakta(input([red, a], [[red, SLOT], [a, KIRKE]]), '1')).sted).toBe('Prøveholm Slot');
    expect(begrav(byggUdgaveFakta(input([red, b], [[red, SLOT], [b, KIRKE]]), '1')).sted).toBe('Prøveholm Slot');
  });

  it('I5: begge kun sted, ukendt kæde, forskelligt sted og forskellige navne → hverken enig eller skriver; kunI', () => {
    const a = r18({}), b = r39({});
    const ukendt = (id: number, navn: string) => ({ stedId: id, navn, detalje: null, kaedeUkendt: true as const });
    const v = byggUdgaveFakta(input([a, b], [[a, ukendt(5, 'Nordby')], [b, ukendt(7, 'Lundby')]]), '1');
    expect(begrav(v).noter).toEqual([]);
    expect(v.kunI).toEqual([{ udgave: D39, faktatype: 'begravelse', vaerdier: ['Lundby'], factIds: expect.any(Array) }]);
    // navn i navn er stadig foreneligt, og en kendt kæde er uændret
    const w = byggUdgaveFakta(input([a, b], [[a, ukendt(5, 'Nordby')], [b, ukendt(7, 'Nordby Slot')]]), '1');
    expect(begrav(w).noter).toEqual([{ art: 'enig', udgave: D39 }]);
    const x = byggUdgaveFakta(input([a, b], [[a, { stedId: 11, navn: 'Egen', detalje: null, forfaedre: [22] }], [b, { stedId: 22, navn: 'Ovenover', detalje: null }]]), '1');
    expect(begrav(x).noter).toEqual([{ art: 'enig', udgave: D39 }]);
    const y = byggUdgaveFakta(input([a, b], [[a, KIRKE], [b, SLOT]]), '1');
    expect(begrav(y).noter).toEqual([{ art: 'skriver', udgave: D39, vaerdier: ['Prøveholm Slot'] }]);
  });

  it('I6: den valgtes egne kun-sted-fakta tæller som forenelige', () => {
    const a = r18({ date_raw: D }), aSted = r18({}), b = r39({});
    const ens = byggUdgaveFakta(input([a, aSted, b], [[a, KIRKE], [aSted, SLOT], [b, SLOT]]), '1');
    expect(linje(ens, 'begravelse')).toHaveLength(1);
    expect(stedNoter(begrav(ens))).toEqual([]);
    const tredje = byggUdgaveFakta(input([a, aSted, b], [[a, KIRKE], [aSted, SLOT], [b, MOELLE]]), '1');
    expect(begrav(tredje).noter).toEqual([{ art: 'sted', udgave: D39, steder: ['Vestby Mølle'], sammeDato: false }]);
  });

  it('M1: et sted, som samme udgaves »skriver« allerede viser, gentages ikke i en stednote', () => {
    const a = r18({ date_raw: D }), b1 = r39({ date_raw: '4 Juni 1700' }), b2 = r39({});
    const v = byggUdgaveFakta(input([a, b1, b2], [[a, KIRKE], [b1, SLOT], [b2, SLOT]]), '1');
    expect(begrav(v).noter).toEqual([{ art: 'skriver', udgave: D39, vaerdier: ['4. juni 1700'], steder: ['Prøveholm Slot'] }]);
  });

  it('M2: står stedet i værdien af en af den valgtes linjer af typen, også uden eget sted, gives ingen note', () => {
    const a1 = r18({ date_raw: '13. juli 1700' }), a2 = r18({ vaerdi_tekst: 'bisat paa Prøveholm Slot' }), b = r39({});
    const v = byggUdgaveFakta(input([a1, a2, b], [[a1, KIRKE], [b, SLOT]]), '1');
    expect(linje(v, 'begravelse').flatMap(stedNoter)).toEqual([]);
  });

  it('M5: ✓ med foreneligt sted plus modsigende kun-sted giver enig og en stednote; eget modsigende kun-sted giver ingen ekstra linje', () => {
    const a = r18({ date_raw: D }), b = r39({ date_raw: D }), bSted = r39({});
    const v = byggUdgaveFakta(input([a, b, bSted], [[a, KIRKE], [b, KIRKE], [bSted, SLOT]]), '1');
    expect(begrav(v).noter).toEqual([{ art: 'enig', udgave: D39 }, { art: 'sted', udgave: D39, steder: ['Prøveholm Slot'], sammeDato: false }]);
    const aSted = r18({});
    const w = byggUdgaveFakta(input([a, aSted], [[a, KIRKE], [aSted, SLOT]]), '1');
    expect(linje(w, 'begravelse')).toHaveLength(1);
  });
});

// #731 (Task 4, runde 2; spec Design 2 pkt. 9): den valgte udgaves eget sted og fælles steder bevares.
describe('byggUdgaveFakta: eget sted og fælles steder bevares (#731, Task 4 runde 2)', () => {
  const MOELLE = { stedId: 3, navn: 'Vestby Mølle', detalje: null };
  const D = '3. maj 1700';
  const redaktoer = (o: Partial<PublicPersonFactRow>) => row({ person_id: 30, source_id: null, source_label: null, ...o });
  const ukendt = (stedId: number, navn: string) => ({ stedId, navn, detalje: null, kaedeUkendt: true as const });
  const stedNoter = (l: { noter: { art: string }[] }) => l.noter.filter((n) => n.art === 'sted');
  const begrav = (v: ReturnType<typeof byggUdgaveFakta>) => linje(v, 'begravelse')[0];

  it('N1: den valgtes egne kun-sted-fakta sætter stedet på en linje, hvis dato kommer fra redaktøren eller en række uden udgave', () => {
    const red = redaktoer({ date_raw: D }), aSted = r18({}), bSted = r39({});
    expect(begrav(byggUdgaveFakta(input([red, aSted], [[aSted, KIRKE]]), '1')).sted).toBe('Testrup Kirke');
    const v = byggUdgaveFakta(input([red, aSted, bSted], [[aSted, KIRKE], [bSted, SLOT]]), '1');
    expect(begrav(v).sted).toBe('Testrup Kirke');
    expect(stedNoter(begrav(v))).toEqual([]);
    // redaktørens dato i den valgtes egen post (udgavens_ord falsk)
    const a = r18({ date_raw: D, udgavens_ord: false });
    expect(begrav(byggUdgaveFakta(input([a, aSted], [[aSted, KIRKE]]), '1')).sted).toBe('Testrup Kirke');
  });

  it.each(['begravelse', 'bisættelse'])('N2 (%s): ukendt kæde, A{K,S} mod B{K,S} og A{K,S} mod B{S} giver ingen kunI; K mod S er uændret', (t) => {
    const k = ukendt(1, 'Testrup Kirke'), sl = ukendt(2, 'Prøveholm Slot');
    const a1 = r18({ faktatype: t }), a2 = r18({ faktatype: t }), b1 = r39({ faktatype: t }), b2 = r39({ faktatype: t });
    expect(byggUdgaveFakta(input([a1, a2, b1, b2], [[a1, k], [a2, sl], [b1, k], [b2, sl]]), '1').kunI).toEqual([]);
    expect(byggUdgaveFakta(input([a1, a2, b2], [[a1, k], [a2, sl], [b2, sl]]), '1').kunI).toEqual([]);
    expect(byggUdgaveFakta(input([a1, b2], [[a1, ukendt(1, 'Nordby')], [b2, ukendt(2, 'Lundby')]]), '1').kunI)
      .toEqual([{ udgave: D39, faktatype: t, vaerdier: ['Lundby'], factIds: expect.any(Array) }]);
  });

  it('spec: den valgtes egne kun-sted-fakta undertrykker ikke noter fra den andens daterede fakta', () => {
    const a = r18({ date_raw: D }), aSted = r18({}), b = r39({ date_raw: D });
    const v = byggUdgaveFakta(input([a, aSted, b], [[a, KIRKE], [aSted, SLOT], [b, SLOT]]), '1');
    expect(begrav(v).noter).toEqual([{ art: 'sted', udgave: D39, steder: ['Prøveholm Slot'], sammeDato: true }]);
    const bSted = r39({});
    const w = byggUdgaveFakta(input([a, aSted, bSted], [[a, KIRKE], [aSted, SLOT], [bSted, SLOT]]), '1');
    expect(stedNoter(begrav(w))).toEqual([]);
  });

  it('N3: ingen stednote for et sted, hvis navn står i værdien på samme udgaves »skriver«-note', () => {
    const a = r18({ date_raw: D }), b = r39({ vaerdi_tekst: 'begravet i Prøveholm Slot' }), bSted = r39({});
    const v = byggUdgaveFakta(input([a, b, bSted], [[a, KIRKE], [bSted, SLOT]]), '1');
    expect(begrav(v).noter).toEqual([{ art: 'skriver', udgave: D39, vaerdier: ['begravet i Prøveholm Slot'] }]);
  });

  it('N3: et stednavn med parentes forkortes ikke, når noten sammenlignes med »skriver«-værdien (#731)', () => {
    const a = r18({ date_raw: D }), b = r39({ vaerdi_tekst: 'begravet i Testrup' }), bSted = r39({});
    const NOERRE = { stedId: 7, navn: 'Testrup (Nørre)', detalje: null };
    const v = byggUdgaveFakta(input([a, b, bSted], [[a, KIRKE], [bSted, NOERRE]]), '1');
    expect(stedNoter(begrav(v))).toEqual([{ art: 'sted', udgave: D39, steder: ['Testrup (Nørre)'], sammeDato: false }]);
  });

  it('samme sted nævnes kun én gang, også når kun den ene række har detalje (#731)', () => {
    const a = r18({ date_raw: D }), b = r39({ date_raw: '3. juli 1701' }), bSted = r39({});
    const KAPEL = { ...SLOT, detalje: 'kapellet' };
    const v = byggUdgaveFakta(input([a, b, bSted], [[a, KIRKE], [b, KAPEL], [bSted, SLOT]]), '1');
    expect(begrav(v).noter).toEqual([{ art: 'skriver', udgave: D39, vaerdier: ['3. juli 1701'], steder: ['Prøveholm Slot (kapellet)'] }]);
  });

  it('et ægte andet sted får fortsat sin stednote ved siden af »skriver« (#731)', () => {
    const a = r18({ date_raw: D }), b = r39({ date_raw: '3. juli 1701' }), bSted = r39({});
    const KAPEL = { ...SLOT, detalje: 'kapellet' };
    const v = byggUdgaveFakta(input([a, b, bSted], [[a, KIRKE], [b, KAPEL], [bSted, MOELLE]]), '1');
    expect(begrav(v).noter).toEqual([
      { art: 'skriver', udgave: D39, vaerdier: ['3. juli 1701'], steder: ['Prøveholm Slot (kapellet)'] },
      { art: 'sted', udgave: D39, steder: ['Vestby Mølle'], sammeDato: false },
    ]);
  });

  it('N4: den andens kun-sted udfylder, selv om dens eneste værdier er redaktørens (som-i-dag) eller en markeret posts', () => {
    const a = r18({ date_raw: D }), bVaerdi = r39({ date_raw: '4. juni 1701', udgavens_ord: false }), bSted = r39({});
    expect(begrav(byggUdgaveFakta(input([a, bVaerdi, bSted], [[bSted, SLOT]]), '1')).sted).toBe('Prøveholm Slot');
    const kd = (sourceId: string, o: Partial<Koordinat> = {}): Koordinat => ({ sourceId, nr: null, side: null, provenance: 'placement', ...o });
    const hoved = r39({ person_id: 600 }), markeret = r39({ person_id: 601, date_raw: '4. juni 1701' });
    const v = byggUdgaveFakta(input([a, hoved, markeret], [[hoved, SLOT]], {
      udgaveForPersonRaekke: { '10': '1', '600': '3', '601': '3' },
      koordinatForPersonRaekke: { '600': kd('3', { side: '11' }), '601': kd('3', { side: '12' }) },
      postMarkeringer: [{ fra: '601', til: '600', rolle: 'henviser_til' }] as PostMarkering[],
    }), '1');
    expect(begrav(v).sted).toBe('Prøveholm Slot');
  });

  it('N5: højst én »Kun i …«-post pr. udgave og faktatype, også ved blandet kendt og ukendt kæde', () => {
    const a = r18({ faktatype: 'bisættelse' }), bY = r39({ faktatype: 'bisættelse' }), bX = r39({ faktatype: 'bisættelse' });
    const v = byggUdgaveFakta(input([a, bY, bX], [[a, KIRKE], [bY, ukendt(9, 'Ukendtby')], [bX, { stedId: 10, navn: 'Andetsted', detalje: null }]]), '1');
    const poster = v.kunI.filter((k) => k.udgave.sourceId === '3' && k.faktatype === 'bisættelse');
    expect(poster).toHaveLength(1);
    expect([...poster[0].vaerdier].sort()).toEqual(['Andetsted', 'Ukendtby']);
  });
});
