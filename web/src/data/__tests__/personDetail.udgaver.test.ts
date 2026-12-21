import { beforeEach, describe, expect, it, vi } from 'vitest';

const rel = { data: [] as unknown[], error: null as unknown };
const citation = { data: [] as unknown[], error: null as unknown };
const citationIn = vi.fn();
let factRows: unknown[] = [];
let orgVent: Promise<void> | null = null;

function table(name: string) {
  const res = () => (name === 'citation' ? citation : name === 'relation' ? rel : name === 'organisation' ? { data: [{ id: 7, navn: 'greve' }], error: null } : { data: [], error: null });
  const q: Record<string, unknown> = {};
  const chain = () => q;
  for (const m of ['select', 'eq', 'is', 'order', 'range', 'limit']) q[m] = chain;
  q.in = (...a: unknown[]) => { if (name === 'citation') citationIn(...a); return q; };
  q.then = (ok: (v: unknown) => unknown, ko: (e: unknown) => unknown) =>
    (name === 'organisation' && orgVent ? orgVent.then(res) : Promise.resolve(res())).then(ok, ko);
  return q;
}
vi.mock('../../supabase', () => ({
  supabase: {
    from: (n: string) => table(n),
    rpc: (n: string) => {
      if (n === 'narrative_record_contract_version') return Promise.resolve({ data: 2, error: null });
      if (n === 'public_person_facts') return Promise.resolve({ data: factRows, error: null });
      return Promise.resolve({ data: [], error: null });
    },
  },
}));
vi.mock('../media', () => ({ fetchPersonMedia: async () => [], fetchObjectMedia: async () => [] }));
const { fetchPersonDetail } = await import('../public');

const row = (o: Record<string, unknown>) => ({ person_id: 1, fact_id: 1, faktatype: 'fødsel', conclusion_status: 'afklaret', assertion_id: 10, chosen: true, vaerdi_tekst: 'x', date_raw: null, date_min: null, date_max: null, date_qualifier: null, date_certainty: null, source_id: null, source_label: null, side: null, record_ref: null, record_label: null, citation_label: null, ...o });

beforeEach(() => {
  rel.data = []; rel.error = null; citation.data = []; citation.error = null; citationIn.mockReset(); factRows = []; orgVent = null;
});

describe('fetchPersonDetail udgaveoplysninger', () => {
  it('henter citat_tekst kun for valgte påstande uden source_id', async () => {
    factRows = [row({ assertion_id: 10 }), row({ assertion_id: 11, source_id: 5, fact_id: 2 })];
    citation.data = [{ assertion_id: 10, citat_tekst: 'Redaktørens tekst' }, { assertion_id: 10, citat_tekst: '  ' }];
    const d = await fetchPersonDetail('1', undefined, false, { udgaver: [], udgaveForPersonRaekke: {} });
    expect(citationIn).toHaveBeenCalledTimes(1);
    expect(citationIn).toHaveBeenCalledWith('assertion_id', [10]);
    expect(d.faktaInput?.fritekstKilde).toEqual({ '10': ['Redaktørens tekst'] });
  });
  it('forældrefamilie/forældre_ukendt udløser intet citat-opslag (O-I1)', async () => {
    factRows = [row({ assertion_id: 20, faktatype: 'forældrefamilie' }), row({ assertion_id: 21, fact_id: 2, faktatype: 'forældre_ukendt' })];
    const d = await fetchPersonDetail('1');
    expect(citationIn).not.toHaveBeenCalled();
    expect(d.faktaInput?.fritekstKilde).toEqual({});
  });
  it('citat-opslaget venter ikke på embeds- og godsnavnene (O-I1)', async () => {
    factRows = [row({ assertion_id: 10 })];
    rel.data = [{ subjekt_id: 1, objekt_type: 'organisation', objekt_id: 7, rolle: 'Greve', periode_raw: null }];
    let slip!: () => void;
    orgVent = new Promise<void>((r) => { slip = r; });
    const svar = fetchPersonDetail('1');
    try {
      await vi.waitFor(() => expect(citationIn).toHaveBeenCalledWith('assertion_id', [10]), { timeout: 500 });
    } finally {
      slip();
    }
    expect((await svar).offices[0].label).toBe('Greve');
  });
  it('fejl i citation-opslaget giver tom fritekstKilde, ikke faktafejl', async () => {
    factRows = [row({})];
    citation.error = { message: 'boom' };
    const d = await fetchPersonDetail('1');
    expect(d.factsError).toBe(false);
    expect(d.faktaInput?.fritekstKilde).toEqual({});
    expect(d.faktaInput?.rows).toHaveLength(1);
  });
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
