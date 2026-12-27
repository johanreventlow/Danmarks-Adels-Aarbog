// #622 trin 4, opgave 6: låser hele modellen for et lille opdigtet rækkesæt, også rækkefølgen af nøgler, Sets og lister (statuslinjens »1°, 2°« og
// børnelisten afhænger af den). Skrevet mod loadModel, før hentning og opbygning blev delt; øjebliksbilledet må ikke ændre sig.
import { afterEach, describe, expect, it, vi } from 'vitest';
import { attrapBase, type Raekke } from '@daa/core/test/attrapBase';
import { slaegtSvar } from '@daa/core/test/slaegtSvar';
import type { AppModel } from '../types';

const base = vi.hoisted(() => ({ nu: null as unknown as ReturnType<typeof attrapBase> }));
vi.mock('../../supabase', () => ({ supabase: { from: (t: string) => base.nu.from(t), rpc: (f: string, a: Raekke) => base.nu.rpc(f, a) } }));
vi.mock('../genforsoeg', async (orig) => {
  const m = await orig<typeof import('../genforsoeg')>();
  return { ...m, medGenforsoeg: <T,>(hvad: string, _ventMs: number, kald: () => Promise<T>, igen?: (e: unknown) => boolean) => m.medGenforsoeg(hvad, 0, kald, igen) };
});
const { loadModel } = await import('../model');

const person = (id: number, navn: string | null, koen: string | null, foedt: string | null, doed: string | null, mere: Raekke = {}): Raekke => ({
  id, visning_navn: navn, visning_fuldt_navn: navn && `${navn} Prøvesen`, visning_foedt: foedt, visning_doed: doed, visning_floruit: null, visning_titel: null, koen, privat: false, levende: false, ...mere });
const medlem = (family_id: number, person_id: number, rolle: string, ordinal: number | null = null, konfidens: string | null = null) => ({ family_id, person_id, rolle, ordinal, konfidens });
const koord = (person_id: number, source_id: number, legacy_line_code: string | null, printed_number: number | null, generation_local: number | null, printed_page: string | null = null) => ({
  person_id, source_id, legacy_line_code, printed_number, printed_number_label: printed_number == null ? null : String(printed_number), generation_local, generation_global: null,
  kuld_label: null, provenance_kind: 'legacy_external_id', printed_page });
const fakta = (id: number, subjekt_type: string, subjekt_id: number, faktatype: string) => ({ id, subjekt_type, subjekt_id, faktatype });
const konklusion = (target_type: string, target_id: number, valgt_assertion_id: number | null) => ({ target_type, target_id, valgt_assertion_id, status: 'afklaret' });
const paastand = (id: number, vaerdi_tekst: string | null, date_min: string | null = null, date_max: string | null = null) => ({ id, vaerdi_tekst, date_min, date_max });
const relation = (id: number, subjekt_id: number, objekt_id: number, rolle: string) => ({ id, subjekt_type: 'person', objekt_type: 'person', subjekt_id, objekt_id, rolle });

// 1 og 2 er samme mand i to udgaver; gift to gange (familie 9 og 12, talorden og ikke tekstorden). 7 og 8 kan ikke være samme person (karantæne).
const TABELLER: Record<string, Raekke[]> = {
  person: [
    person(1, 'Aksel', 'mand', '1800', '1870', { visning_titel: 'Greve' }), person(2, 'Axel', 'mand', '1800', null), person(3, 'Berta', 'kvinde', 'ca. 1805', null),
    person(4, 'Clara', 'kvinde', null, '† ung', { visning_floruit: '1840' }), person(5, 'David', null, '1830', null), person(6, null, null, '1841', null),
    person(7, 'Eva', 'kvinde', '1700', null), person(8, 'Evald', 'mand', '1700', null, { privat: true }), person(9, 'Frida', 'kvinde', '1775', null, { levende: true }),
  ],
  family: [],
  family_member: [
    medlem(9, 1, 'partner', 1), medlem(9, 3, 'partner', 1), medlem(9, 5, 'barn', 1, 'sikker'), medlem(9, 6, 'adopteret_barn', 2),
    medlem(10, 9, 'partner', 1), medlem(10, 1, 'barn', 1, 'formodet'), medlem(12, 1, 'partner', 2), medlem(12, 4, 'partner', 1), medlem(12, 6, 'barn', 1),
    medlem(13, 2, 'partner', 1), medlem(13, 3, 'partner', 1),
  ],
  lineage: [
    { id: 1, source_id: null, kode: null, navn: 'Prøvesen', canonical_label: null, slaegt_id: 1, slaegtsnavn: 'Prøvesen', parent_lineage_id: null },
    { id: 2, source_id: 2, kode: 'I', navn: 'Første linje', canonical_label: null, slaegt_id: 1, slaegtsnavn: null, parent_lineage_id: 1 },
  ],
  lineage_scheme: [{ id: 1, slaegt_id: 1, source_id: 1, kind: 'stamtavle' }, { id: 2, slaegt_id: 1, source_id: 2, kind: 'stamtavle' }],
  lineage_scheme_entry: [{ id: 1, scheme_id: 1, code: 'II', label: 'Anden linje' }, { id: 2, scheme_id: 2, code: 'I', label: 'Første linje' }],
  lineage_scheme_entry_lineage: [{ entry_id: 1, lineage_id: 2, relation_kind: 'canonical' }, { entry_id: 2, lineage_id: 2, relation_kind: 'canonical' }],
  source: [
    { id: 1, slags: 'DAA-udgave', titel: 'Prøvebog', udgave: 'Prøve 1901', aar: 1901, ekstern: false },
    { id: 2, slags: 'DAA-udgave', titel: 'Prøvebog', udgave: 'Prøve 2001', aar: 2001, ekstern: false },
  ],
  estate: [],
  relation: [relation(1, 2, 1, 'samme_som'), relation(2, 8, 7, 'samme_som'), relation(3, 7, 1, 'fejlpost_af')],
  fact: [fakta(1, 'person', 9, 'forældre_ukendt'), fakta(2, 'family', 13, 'skilsmisse'), fakta(3, 'person', 3, 'fødenavn'), fakta(4, 'lineage', 2, 'adelsnavn')],
  conclusion: [konklusion('relation', 1, null), konklusion('relation', 2, null), konklusion('fact', 1, 11), konklusion('fact', 2, 12), konklusion('fact', 3, 13), konklusion('fact', 4, 14)],
  assertion: [paastand(11, 'ukendt'), paastand(12, null, '1835-01-01', '1835-12-31'), paastand(13, 'Prøvebæk'), paastand(14, 'af Prøvesen')],
  citation: [{ assertion_id: 11, citat_tekst: 'Forældrene kendes ikke.', source_id: 2, side_trykt: '7', source: { udgave: 'Prøve 2001', titel: 'Prøvebog' } }],
};
const KOORDINATER = { public_person_source_coordinates_samlet: () => ({ data: [koord(1, 2, 'I', 1, 1), koord(2, 1, 'II', 4, 1, '12'), koord(5, 2, 'I', 2, 2), koord(7, 1, 'II', 5, 2)], error: null }) };

// Begge veje til rækkerne skal give øjebliksbilledet: de to samlede kald og, når databasen ikke har dem, tabellerne.
const mangler = () => ({ data: null, error: { code: 'PGRST202', message: 'opdigtet' } });
const SVAR = slaegtSvar(TABELLER);
const VEJE = {
  samlet: { ...KOORDINATER, public_slaegt_personer: () => ({ data: SVAR.public_slaegt_personer, error: null }), public_slaegt_familier: () => ({ data: SVAR.public_slaegt_familier, error: null }) },
  tabeller: { ...KOORDINATER, public_slaegt_personer: mangler, public_slaegt_familier: mangler },
};
const TABELVEJ_ADVARSEL = '[loadModel] henter slægten fra tabellerne:';

// Én linje pr. felt (og pr. person), så en forskel kan læses. Nøglernes og Sets' egen orden bevares; kun modellens yderste felter sorteres.
const json = (v: unknown) => JSON.stringify(v, (_k, x) => (x instanceof Set ? { set: [...x] } : typeof x === 'function' ? '[funktion]' : x === undefined ? '[undefined]' : x));
const ordret = (m: object) => Object.entries(m).sort(([a], [b]) => (a < b ? -1 : 1)).flatMap(([felt, v]) => {
  if (felt === 'indexes' || felt === 'grundlagDb') return Object.entries(v as object).map(([k, x]) => `${felt}.${k}: ${json(x)}`);
  return felt === 'persons' ? (v as unknown[]).map((p) => `person: ${json(p)}`) : [`${felt}: ${json(v)}`];
}).join('\n');

afterEach(() => vi.restoreAllMocks());

// Øjebliksbilledet er fra før delingen; den anden vej holdes op mod den første, så begge er bundet til det.
async function beggeVeje(opts?: { collapse: boolean }, fejl: Record<string, unknown> = {}) {
  const ud: Record<string, { model: AppModel; advarsler: unknown[][] }> = {};
  for (const [vej, rpcer] of Object.entries(VEJE)) {
    const advarsel = vi.spyOn(console, 'warn').mockImplementation(() => {});
    base.nu = attrapBase(TABELLER, rpcer, fejl);
    const model = await loadModel(opts);
    ud[vej] = { model, advarsler: advarsel.mock.calls.filter(([t]) => t !== TABELVEJ_ADVARSEL) };
    expect(advarsel.mock.calls.some(([t]) => t === TABELVEJ_ADVARSEL), vej).toBe(vej === 'tabeller');
    advarsel.mockRestore();
  }
  expect(ordret(ud.samlet.model)).toBe(ordret(ud.tabeller.model));
  return ud;
}

describe('loadModel giver præcis samme model som før delingen (#622)', () => {
  it('læserens model (foldet)', async () => {
    const { samlet, tabeller } = await beggeVeje();
    expect(ordret(samlet.model)).toMatchSnapshot();
    for (const v of [samlet, tabeller]) {
      expect(v.advarsler).toEqual([['[samme_som] karantæne (foldes ikke):', [{ members: ['8', '7'], reason: 'kendt-forskelligt køn (mand,kvinde)' }]]]);
    }
  });

  it('redaktionens model (ufoldet, med det rå grundlag)', async () => {
    expect(ordret((await beggeVeje({ collapse: false })).samlet.model)).toMatchSnapshot();
  });

  it('en midlertidig fejl i et tolerant kald: samme model uden de rækker, mærket ufuldstændig', async () => {
    const { samlet, tabeller } = await beggeVeje(undefined, { source: { code: '57014', message: 'tidsudløb' } });
    expect([samlet.model.ufuldstaendig, tabeller.model.ufuldstaendig]).toEqual([true, true]);
    expect(ordret(samlet.model)).toMatchSnapshot();
  });
});

describe('slægtens medlemmer uden linje', () => {
  const model = async (medlem_uden_linje?: Raekke[]) => {
    const svar = slaegtSvar(medlem_uden_linje ? { ...TABELLER, medlem_uden_linje } : TABELLER);
    vi.spyOn(console, 'warn').mockImplementation(() => {});
    base.nu = attrapBase(TABELLER, { ...VEJE.samlet, public_slaegt_personer: () => ({ data: svar.public_slaegt_personer, error: null }) });
    return loadModel();
  };

  it('står i deres eget felt; linjerne, linjetallene og resten af modellen er uændret', async () => {
    const { lineage, ...rest } = await model([{ person_id: 2, slaegt_id: 1 }, { person_id: 4, slaegt_id: 1 }]);
    const { lineage: foer, ...restFoer } = await model();
    expect(lineage).toEqual({ ...foer, udenLinje: { 4: ['1'] } }); // 2 er en post for 1, der har linjen
    expect(lineage!.byPerson['4']).toBeUndefined();
    expect(ordret(rest)).toBe(ordret(restFoer));
  });

  it('mangler feltet, eller er det tomt, er modellen som før', async () => {
    const foer = await model();
    expect('udenLinje' in foer.lineage!).toBe(false);
    expect(ordret(await model([]))).toBe(ordret(foer));
  });
});
