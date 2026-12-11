import { buildModel } from '@daa/core';
import { gaaTilForslag } from '../gaaTilForslag';

const model = buildModel({
  persons: [
    { id: '1', name: 'Alma Prøvesen', born: 1700 },
    { id: '2', name: 'Bertel Eksempelsen', born: 1750 },
    { id: '3', name: 'Carl Papirsen', born: 1720 },
  ].map((p) => ({ ...p, died: null, years: '', title: '', bio: '', privat: false })),
  unions: [],
  parentChild: [],
});
const foerste = 'slaegt:1:lineage:1:scheme:canonical';
const anden = 'slaegt:1:lineage:2:scheme:canonical';
const valg = { meId: '2', meRolle: 'forfar', trae: 'dit', rootId: '1', senestSet: ['3', '1'] } as const;

test('foreslår min forfar, linjernes ender og senest sete i rækkefølge', () => {
  const forslag = gaaTilForslag({
    ...model,
    lineage: {
      byPerson: { '1': [foerste], '2': [foerste], '3': [anden] },
      navn: {},
      list: [
        { linje: foerste, navn: 'Første linje', count: 2, headId: '1' },
        { linje: anden, navn: 'Anden linje', count: 1, headId: '3' },
      ],
    },
  }, valg);
  expect(forslag).toEqual([
    { id: '2', etiket: '★ Min forfar', undertekst: 'Bertel Eksempelsen' },
    { id: '1', gruppe: 'Første linje', etiket: '▲ Stamfader', undertekst: 'Alma Prøvesen' },
    { id: '2', gruppe: 'Første linje', etiket: '▼ Yngste', undertekst: 'Bertel Eksempelsen' },
    { id: '3', gruppe: 'Anden linje', etiket: '▲ Stamfader', undertekst: 'Carl Papirsen' },
    { id: '3', gruppe: 'Senest set', etiket: 'Carl Papirsen' },
    { id: '1', gruppe: 'Senest set', etiket: 'Alma Prøvesen' },
  ]);
});

test('foreslår slægtens stamfader uden linjer', () => {
  expect(gaaTilForslag(model, { ...valg, meId: null, senestSet: [] })).toEqual([
    { id: '1', etiket: '▲ Slægtens stamfader', undertekst: 'Alma Prøvesen' },
  ]);
});
