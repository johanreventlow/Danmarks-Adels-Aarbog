import { beforeEach, describe, expect, it, vi } from 'vitest';

const rel = { data: [] as unknown[], error: null as unknown };
const paastande = { data: [] as unknown, error: null as unknown, kast: false };
const assertionIn = vi.fn();
const assertionSelect = vi.fn();
const tabeller = vi.fn();
let factRows: unknown[] = [];
let orgVent: Promise<void> | null = null;

function table(name: string) {
  const res = () => (name === 'assertion' ? { data: paastande.data, error: paastande.error } : name === 'relation' ? rel : name === 'organisation' ? { data: [{ id: 7, navn: 'greve' }], error: null } : { data: [], error: null });
  const q: Record<string, unknown> = {};
  const chain = () => q;
  for (const m of ['select', 'eq', 'is', 'not', 'order', 'range', 'limit']) q[m] = chain;
  q.in = (...a: unknown[]) => { if (name === 'assertion') assertionIn(...a); return q; };
  if (name === 'assertion') q.select = (s: string) => { assertionSelect(s); if (paastande.kast) throw new Error('netfejl'); return q; };
  q.then = (ok: (v: unknown) => unknown, ko: (e: unknown) => unknown) =>
    (name === 'organisation' && orgVent ? orgVent.then(res) : Promise.resolve(res())).then(ok, ko);
  return q;
}
vi.mock('../../supabase', () => ({
  supabase: {
    from: (n: string) => { tabeller(n); return table(n); },
    rpc: (n: string) => {
      if (n === 'narrative_record_contract_version') return Promise.resolve({ data: 2, error: null });
      if (n === 'public_person_facts') return Promise.resolve({ data: factRows, error: null });
      return Promise.resolve({ data: [], error: null });
    },
  },
}));
vi.mock('../media', () => ({ fetchPersonMedia: async () => [], fetchObjectMedia: async () => [] }));
const { fetchPersonDetail } = await import('../public');
const { lavPersonDetaljeCache } = await import('../personDetaljeCache');
const { byggFaktaInput } = await import('../../components/personVisning');

const row = (o: Record<string, unknown>) => ({ person_id: 1, fact_id: 1, faktatype: 'fødsel', conclusion_status: 'afklaret', assertion_id: 10, chosen: true, vaerdi_tekst: 'x', date_raw: null, date_min: null, date_max: null, date_qualifier: null, date_certainty: null, source_id: null, source_label: null, side: null, record_ref: null, record_label: null, citation_label: null, ...o });

beforeEach(() => {
  rel.data = []; rel.error = null; factRows = []; orgVent = null;
  paastande.data = []; paastande.error = null; paastande.kast = false; assertionIn.mockReset(); assertionSelect.mockReset(); tabeller.mockReset();
});

const egen = (id: number, citation: unknown[] = []) => ({ id, uforanderlig: false, citation });
const importeret = (id: number, citation: unknown[] = []) => ({ id, uforanderlig: true, citation });
const note = (citat_tekst: string | null, source_id: number | null = null) => ({ citat_tekst, source_id });
const hent = async () => (await fetchPersonDetail('1', undefined, false, { udgaver: [], udgaveForPersonRaekke: {} })).faktaInput!;
const kaldMod = (tabel: string) => tabeller.mock.calls.filter((c) => c[0] === tabel).length;

// #552 (spec 2026-12-23 §6.1): ét opslag siger, hvem der har skrevet de påstande, der hverken har kilde eller bogpost.
describe('fetchPersonDetail: hvem har skrevet en oplysning', () => {
  it('uforanderlig_false_er_egen', async () => {
    factRows = [row({ assertion_id: 10 }), row({ assertion_id: 11, source_id: 5, fact_id: 2 }), row({ assertion_id: 12, record_ref: 'r1', fact_id: 3 })];
    // En note på en registreret kilde og tom tekst er ikke kildetekst.
    paastande.data = [egen(10, [note('Redaktørens tekst'), note('  '), note(null), note('Note til redaktionen', 5)])];
    const input = await hent();
    expect(assertionSelect).toHaveBeenCalledWith('id,uforanderlig,citation(citat_tekst,source_id)');
    expect(assertionIn).toHaveBeenCalledWith('id', [10]);
    expect(input.fritekstKilde).toEqual({ '10': ['Redaktørens tekst'] });
    expect([...input.egneUdenKilde!]).toEqual(['10']);
    expect('kildeopslagFejlet' in input).toBe(false);
  });
  it('import_er_ikke_egen', async () => {
    factRows = [row({ assertion_id: 10 }), row({ assertion_id: 11, fact_id: 2 })];
    paastande.data = [importeret(10, [note('Importens tekst')]), { id: 11, uforanderlig: null, citation: null }];
    const input = await hent();
    expect([...input.egneUdenKilde!]).toEqual([]);
    expect(input.fritekstKilde).toEqual({ '10': ['Importens tekst'] });
  });
  it('ikke_valgt_med', async () => {
    factRows = [row({ assertion_id: 10, chosen: false }), row({ assertion_id: 11, chosen: false })];
    paastande.data = [egen(10, [note('Kirkebogen')]), importeret(11, [note('Importens tekst')])];
    const input = await hent();
    expect(assertionIn).toHaveBeenCalledWith('id', [10, 11]);
    expect([...input.egneUdenKilde!]).toEqual(['10']);
    // En ikke-valgt importeret påstand får ingen kildetekst.
    expect(input.fritekstKilde).toEqual({ '10': ['Kirkebogen'] });
  });
  it('ikke_valgt_navn_ikke_med', async () => {
    factRows = ['navn', 'fødenavn', 'tilnavn'].map((faktatype, i) => row({ assertion_id: 10 + i, fact_id: i + 1, faktatype, chosen: false }))
      .concat(row({ assertion_id: 20, fact_id: 9, faktatype: 'navn' }));
    paastande.data = [10, 11, 12, 20].map((id) => egen(id, [note('Kirkebogen')]));
    const input = await hent();
    expect(input.fritekstKilde).toEqual({ '20': ['Kirkebogen'] });
    expect([...input.egneUdenKilde!]).toEqual(['10', '11', '12', '20']);
  });
  it('paastand_uden_citation er stadig egen', async () => {
    factRows = [row({ assertion_id: 10 })];
    paastande.data = [egen(10)];
    const input = await hent();
    expect([...input.egneUdenKilde!]).toEqual(['10']);
    expect(input.fritekstKilde).toEqual({});
  });
  it('ingen_uden_kilde_intet_opslag (heller ikke forældrefamilie/forældre_ukendt, O-I1)', async () => {
    factRows = [row({ source_id: 5 }), row({ assertion_id: 11, record_ref: 'r1' }),
      row({ assertion_id: 20, fact_id: 2, faktatype: 'forældrefamilie' }), row({ assertion_id: 21, fact_id: 3, faktatype: 'forældre_ukendt' })];
    const input = await hent();
    expect(kaldMod('assertion')).toBe(0);
    expect(input.fritekstKilde).toEqual({});
    expect([...input.egneUdenKilde!]).toEqual([]);
    expect('kildeopslagFejlet' in input).toBe(false);
  });
  it.each(['fejlsvar', 'kast', 'ikke en liste'])('fejl_giver_flag, ikke faktafejl (%s)', async (art) => {
    factRows = [row({})];
    paastande.data = art === 'ikke en liste' ? null : [egen(10, [note('x')])];
    paastande.error = art === 'fejlsvar' ? { message: 'boom' } : null;
    paastande.kast = art === 'kast';
    const d = await fetchPersonDetail('1');
    expect(d.factsError).toBe(false);
    expect(d.faktaInput?.rows).toHaveLength(1);
    expect(d.faktaInput?.fritekstKilde).toEqual({});
    expect([...d.faktaInput!.egneUdenKilde!]).toEqual([]);
    expect(d.faktaInput?.kildeopslagFejlet).toBe(true);
  });
  it('fejl_gemmes_ikke: næste besøg henter igen, og et lykket svar gemmes med sit Set', async () => {
    factRows = [row({})];
    paastande.error = { message: 'boom' };
    const cache = lavPersonDetaljeCache();
    const kontekst = { udgaver: [], udgaveForPersonRaekke: {} };
    expect((await cache.hent('1', ['1'], false, kontekst, false)).faktaInput?.kildeopslagFejlet).toBe(true);
    expect(cache.slaaOp('1', ['1'], false, false, kontekst)).toBeNull();
    paastande.error = null; paastande.data = [egen(10)];
    await cache.hent('1', ['1'], false, kontekst, false);
    expect(cache.slaaOp('1', ['1'], false, false, kontekst)?.faktaInput?.egneUdenKilde?.has('10')).toBe(true);
    expect(kaldMod('assertion')).toBe(2);
  });
  it('aldrig_mere_end_et_opslag, også med mange påstande og flere medlemmer', async () => {
    factRows = Array.from({ length: 450 }, (_, i) => row({ assertion_id: i + 1, fact_id: i + 1, person_id: (i % 2) + 1, chosen: i % 3 === 0 }));
    await fetchPersonDetail('1', ['1', '2']);
    expect(kaldMod('assertion')).toBe(1);
    expect(kaldMod('citation')).toBe(0);
  });
  it('byggFaktaInput (personsiden og redaktionen) fører felterne videre', async () => {
    factRows = [row({})];
    paastande.error = { message: 'boom' };
    const d = await fetchPersonDetail('1');
    const model = { byId: {}, indexes: { parentsBy: {} } } as never;
    const input = byggFaktaInput(model, '1', d)!;
    expect(input.kildeopslagFejlet).toBe(true);
    expect(input.egneUdenKilde).toBe(d.faktaInput!.egneUdenKilde);
  });
  it('opslaget venter ikke på embeds- og godsnavnene (O-I1)', async () => {
    factRows = [row({ assertion_id: 10 })];
    rel.data = [{ subjekt_id: 1, objekt_type: 'organisation', objekt_id: 7, rolle: 'Greve', periode_raw: null }];
    let slip!: () => void;
    orgVent = new Promise<void>((r) => { slip = r; });
    const svar = fetchPersonDetail('1');
    try {
      await vi.waitFor(() => expect(assertionIn).toHaveBeenCalledWith('id', [10]), { timeout: 500 });
    } finally {
      slip();
    }
    expect((await svar).offices[0].label).toBe('Greve');
  });
});

describe('fetchPersonDetail udgaveoplysninger', () => {
  it('#530: et embede med period_type floruit vises som »nævnt som …«; perioden står urørt', async () => {
    rel.data = [
      { subjekt_id: 1, objekt_type: 'organisation', objekt_id: 7, rolle: 'Greve', periode_raw: '1333 (7. aug.)', period_type: 'floruit' },
      { subjekt_id: 1, objekt_type: 'organisation', objekt_id: 8, rolle: 'Kammerherre', periode_raw: '1700', period_type: null },
    ];
    const d = await fetchPersonDetail('1');
    expect(d.offices.map((o) => [o.label, o.period])).toEqual([
      ['nævnt som Greve', '1333 (7. aug.)'],
      ['Kammerherre', '1700'],
    ]);
  });
  it('#444: embederne står kronologisk efter periodens første år; uden periode står efter embedet lige før i samme post', async () => {
    // To medlemsposter (1939 og 2018-20) giver rækkerne i blandet orden; gæsten så kammerherre 1774 før kammerjunker 1766.
    rel.data = [
      { subjekt_id: 2, objekt_type: 'organisation', objekt_id: 7, rolle: 'Kammerherre', periode_raw: '1774' },
      { subjekt_id: 2, objekt_type: 'organisation', objekt_id: 7, rolle: 'Hofmarskal', periode_raw: null },
      { subjekt_id: 1, objekt_type: 'organisation', objekt_id: 7, rolle: 'Kammerjunker', periode_raw: '1766 (16. dec.)-' },
      { subjekt_id: 1, objekt_type: 'organisation', objekt_id: 7, rolle: 'Gehejmeråd', periode_raw: '1790-1801' },
      { subjekt_id: 1, objekt_type: 'organisation', objekt_id: 7, rolle: 'Page', periode_raw: null },
    ];
    const d = await fetchPersonDetail('1');
    expect(d.offices.map((o) => o.rolle)).toEqual(['Kammerjunker', 'Kammerherre', 'Hofmarskal', 'Gehejmeråd', 'Page']);
  });
  it('#444: »s.å.« og tom periode arver årstallet fra embedet lige før i samme post; »s.å.-1847« står ikke ved 1847', async () => {
    rel.data = [
      { subjekt_id: 2, objekt_type: 'organisation', objekt_id: 7, rolle: 'Amtmand', periode_raw: '1840' },
      { subjekt_id: 1, objekt_type: 'organisation', objekt_id: 7, rolle: 'Amtmand', periode_raw: '1762 (17. maj)-1768' },
      { subjekt_id: 1, objekt_type: 'organisation', objekt_id: 7, rolle: 'Gehejmeråd', periode_raw: 's.å. (14. dec.)' },
      { subjekt_id: 1, objekt_type: 'organisation', objekt_id: 7, rolle: 'Kaptajn', periode_raw: null },
      { subjekt_id: 1, objekt_type: 'organisation', objekt_id: 7, rolle: '2. råd', periode_raw: '1833 (19. marts)' },
      { subjekt_id: 1, objekt_type: 'organisation', objekt_id: 7, rolle: 'Klosterprovst', periode_raw: 's.å.-1847' },
      { subjekt_id: 1, objekt_type: 'organisation', objekt_id: 7, rolle: 'Landråd', periode_raw: '1835' },
    ];
    const d = await fetchPersonDetail('1');
    expect(d.offices.map((o) => o.rolle)).toEqual(['Amtmand', 'Gehejmeråd', 'Kaptajn', '2. råd', 'Klosterprovst', 'Landråd', 'Amtmand']);
    expect(d.offices[0]).toEqual({ label: 'Amtmand · greve', period: '1762 (17. maj)-1768', rolle: 'Amtmand' });
  });
  it('embede uden organisationsnavn ud over rollen vises kun som rollen', async () => {
    rel.data = [{ subjekt_id: 1, objekt_type: 'organisation', objekt_id: 7, rolle: 'Greve', periode_raw: null }];
    const d = await fetchPersonDetail('1');
    expect(d.offices[0].label).toBe('Greve');
  });
  it('samme gods fra to medlemmer i hver sin udgave bevares som to rækker med hver sin personId', async () => {
    rel.data = [
      { subjekt_id: 1, objekt_type: 'estate', objekt_id: 3, rolle: 'ejer', periode_raw: null },
      { subjekt_id: 2, objekt_type: 'estate', objekt_id: 3, rolle: 'ejer', periode_raw: null },
      { subjekt_id: 2, objekt_type: 'estate', objekt_id: 3, rolle: 'ejer', periode_raw: null },
    ];
    const d = await fetchPersonDetail('1', ['1', '2']);
    expect(d.estates.map((e) => e.personId).sort()).toEqual(['1', '2']);
  });
});
