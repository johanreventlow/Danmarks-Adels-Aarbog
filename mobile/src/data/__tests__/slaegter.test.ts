// Flere slægter på telefonen: hvem ser hvad, og hvad hører til en slægts sider. Opdigtede navne.
import { buildLineage, buildModel, slaegtsnavnePrSlaegt, type RawExtId, type RawLineageContext, type SlaegtRaekke } from '@daa/core';
import { gaaTilForslag } from '../gaaTilForslag';
import { aarOgSlaegt, feedVaaben, findSlaegt, linjensSlug, linjerMedSlaegt, SLAEGTER, slaegtensBesiddelser, slaegtslag, slaegtsmodel, vaabenSlug } from '../slaegter';

const LINJER = [
  { id: 10, source_id: 5, kode: null, navn: 'Reventlow', slaegt_id: 1, slaegtsnavn: 'Reventlow' },
  { id: 11, source_id: 5, kode: 'I', navn: 'Den gamle linje', slaegt_id: 1, parent_lineage_id: 10 },
  { id: 20, source_id: 6, kode: null, navn: 'Ask', slaegt_id: 2, slaegtsnavn: 'Ask' },
  { id: 21, source_id: 6, kode: 'S9', navn: 'Ask', slaegt_id: 2, parent_lineage_id: 20 },
] as unknown as RawLineageContext[];
const EXT = [
  { person_id: 'r', source_id: 5, linje: 'I', nr: 1 }, { person_id: 'a', source_id: 6, linje: 'S9', nr: 1 },
  { person_id: 'ra', source_id: 5, linje: 'I', nr: 2 }, { person_id: 'ra', source_id: 6, linje: 'S9', nr: 2 },
] as unknown as RawExtId[];
const P = (id: string) => ({ id, name: `Person ${id}`, born: null, died: null, years: '', title: '', bio: '', privat: false });
const raa = {
  ...buildModel({
    persons: ['r', 'a', 'ra', 'g'].map(P),
    unions: [{ id: 'f1', p1: 'a', p2: 'g', p2_name: null, year: null }], parentChild: [],
  }),
  lineage: buildLineage(EXT, LINJER), slaegtsnavne: slaegtsnavnePrSlaegt(LINJER), canonicalIdById: {},
};
const raekker = (status: string): SlaegtRaekke[] => [
  { id: 1, slug: 'reventlow', navn: 'Reventlow', status: 'active' }, { id: 2, slug: 'ask', navn: 'Ask', status },
];
const linjer = (m: { lineage?: { byPerson: Record<string, string[]> } }) => Object.keys(m.lineage!.byPerson).sort();

test.each([['inactive', 'medlem'], ['afventer', 'medlem'], ['afventer', 'redaktion']] as const)('%s set af %s: den nye slægt findes ikke', (status, rolle) => {
  const { model, slaegter, slaegterFejl } = slaegtslag(raa, { slaegter: raekker(status) }, rolle);
  expect(slaegter.map((s) => s.slug)).toEqual(['reventlow']);
  expect(slaegterFejl).toBe(false);
  expect(linjer(model)).toEqual(['r', 'ra']);
  expect(JSON.stringify([model.lineage!.list, model.slaegtsnavne])).not.toMatch(/Ask|S9/);
  expect(slaegtsmodel(model, slaegter, 'reventlow')).toBe(model); // én slægt: intet opdeles
});

test('redaktøren ser den med mærke; bliver rollen kendt senere, kommer den frem, og ved logud er den væk igen', () => {
  const aux = { slaegter: raekker('inactive') };
  const laeser = slaegtslag(raa, aux, 'medlem');
  const redaktoer = slaegtslag({ ...laeser.model }, aux, 'redaktion'); // kopien: biografierne stemples i en ny model
  expect(redaktoer.slaegter).toEqual([
    { id: '2', slug: 'ask', navn: 'Ask', ikkeUdgivet: true }, { id: '1', slug: 'reventlow', navn: 'Reventlow' },
  ]);
  expect(linjer(redaktoer.model)).toEqual(['a', 'r', 'ra']);
  expect(linjer(slaegtslag(redaktoer.model, aux, 'medlem').model)).toEqual(['r', 'ra']);
});

test('udgivet: hver slægt har sine egne personer og linjer', () => {
  const { model, slaegter } = slaegtslag(raa, { slaegter: raekker('historical') }, 'medlem');
  expect(slaegter[0]).toEqual({ id: '2', slug: 'ask', navn: 'Ask' });
  expect(slaegtsmodel(model, slaegter, 'ask').persons.map((p) => p.id)).toEqual(['a', 'ra', 'g']);
  expect(slaegtsmodel(model, slaegter, 'reventlow').persons.map((p) => p.id)).toEqual(['r', 'ra']);
  expect(linjerMedSlaegt(model.lineage!.list, slaegter).map((l) => l.navn)).toEqual(['Reventlow · Den gamle linje']); // Asks eneste linje er slægten selv
  expect(['r', 'a', 'ra', 'g'].map((id) => vaabenSlug(model, id, slaegter))).toEqual(['reventlow', 'ask', null, null]);
  expect(['11', '21', 'x', null].map((id) => linjensSlug(model, id, slaegter))).toEqual(['reventlow', 'ask', null, null]);
  expect(aarOgSlaegt({ id: 'a', years: '1700–1750' }, model, slaegter)).toBe('1700–1750 · Ask');
  expect(aarOgSlaegt({ id: 'r', years: '1700' }, model, SLAEGTER)).toBe('1700'); // én slægt: som før
  const godser = [{ id: 'A', ejerIds: ['a'] }, { id: 'R', ejerIds: ['r'] }, { id: 'U', ejerIds: [] }];
  expect(slaegtensBesiddelser(godser, model, slaegter, 'ask').map((g) => g.id)).toEqual(['A']);
  expect(slaegtensBesiddelser(godser, model, slaegter, 'reventlow').map((g) => g.id)).toEqual(['R', 'U']);
});

test('»Gå til« i Dit stamtræ siger slægten ved hver linje, når der er flere', () => {
  const { model, slaegter } = slaegtslag(raa, { slaegter: raekker('historical') }, 'medlem');
  const grupper = (s: typeof slaegter) => gaaTilForslag(model, { hjem: null, rootId: null, senestSet: [], slaegter: s }).map((f) => f.gruppe);
  expect(grupper(slaegter)).toEqual(['Ask', 'Reventlow · Den gamle linje']);
});

test('våbenkort: et skjult våben er ikke med, og et kort går til sin egen slægt', () => {
  const vaaben = ['r1', 'a1', 'fri'].map((id) => ({ id, blasonering: '', note: '' }));
  const aux = {
    vaaben, vaabenListe: ['r1', 'a1', 'fri'].map((id) => ({ id, blasonering: '', note: '' })), vaabenLinjer: [],
    vaabenKoblinger: [{ ejerType: 'slaegt' as const, ejerId: '1', vaabenId: 'r1' }, { ejerType: 'slaegt' as const, ejerId: '2', vaabenId: 'a1' }],
  };
  const kort = (status: string) => { const l = slaegtslag(raa, { slaegter: raekker(status) }, 'medlem'); return feedVaaben(aux, l.model, l.slaegter); };
  expect(kort('inactive')).toEqual([{ id: 'r1', slug: 'reventlow' }, { id: 'fri', slug: 'reventlow' }]);
  expect(kort('historical')).toEqual([{ id: 'r1', slug: 'reventlow' }, { id: 'a1', slug: 'ask' }, { id: 'fri', slug: 'reventlow' }]);
});

test('våbenkort: et våben på en linje, der ikke er hentet, står ikke hos Reventlow', () => {
  const vaaben = [{ id: 'a1', blasonering: '', note: '' }];
  const { model, slaegter } = slaegtslag(raa, { slaegter: raekker('inactive') }, 'medlem');
  expect(feedVaaben({ vaaben, vaabenListe: vaaben, vaabenLinjer: [], vaabenKoblinger: [{ ejerType: 'lineage', ejerId: '21', vaabenId: 'a1' }] }, model, slaegter)).toEqual([]);
});

test.each([[[]], [[{ id: 2, slug: 'ask', navn: 'Ask', status: 'historical' }]], [undefined]])('listen er tom, mangler standardslægten eller blev ikke hentet: kun Reventlow', (slaegter) => {
  const lag = slaegtslag(raa, { slaegter }, 'redaktion');
  expect(lag.slaegter).toBe(SLAEGTER);
  expect(lag.slaegterFejl).toBe(true);
  expect(linjer(lag.model)).toEqual(['r', 'ra']);
  expect(findSlaegt('ask', lag.slaegter)).toBeUndefined();
});
