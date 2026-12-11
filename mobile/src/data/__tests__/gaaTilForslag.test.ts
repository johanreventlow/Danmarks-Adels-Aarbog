import { buildModel } from '@daa/core';
import { gaaTilForslag } from '../gaaTilForslag';
import { hjemForslag } from '../hjem';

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
const hjem = { id: '1', etiket: '★ Til dig', undertekst: 'Alma Prøvesen' };
const valg = { hjem, rootId: '1', senestSet: ['3', '1'] } as const;

test('foreslår hjem, linjernes ender og senest sete i rækkefølge', () => {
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
    hjem,
    { id: '1', gruppe: 'Første linje', etiket: '▲ Stamfader', undertekst: 'Alma Prøvesen' },
    { id: '2', gruppe: 'Første linje', etiket: '▼ Yngste', undertekst: 'Bertel Eksempelsen' },
    { id: '3', gruppe: 'Anden linje', etiket: '▲ Stamfader', undertekst: 'Carl Papirsen' },
    { id: '3', gruppe: 'Senest set', etiket: 'Carl Papirsen' },
    { id: '1', gruppe: 'Senest set', etiket: 'Alma Prøvesen' },
  ]);
});

test('foreslår slægtens stamfader uden linjer', () => {
  expect(gaaTilForslag(model, { ...valg, hjem: null, senestSet: [] })).toEqual([
    { id: '1', etiket: '▲ Slægtens stamfader', undertekst: 'Alma Prøvesen' },
  ]);
});

test('hjem står først med hele forslaget og erstatter forslaget med samme stamfader-id', () => {
  const deaktiveretHjem = { ...hjem, undertekst: 'Du står allerede her', deaktiveret: true } as const;
  const forslag = gaaTilForslag(model, { ...valg, hjem: deaktiveretHjem });
  expect(forslag[0]).toEqual(deaktiveretHjem);
  expect(forslag.some(({ etiket }) => etiket === '▲ Slægtens stamfader')).toBe(false);
});

test('en liste uden hjem har intet forslag med stjerne', () => {
  const forslag = gaaTilForslag(model, { ...valg, hjem: null });
  expect(forslag.some(({ etiket }) => etiket.startsWith('★'))).toBe(false);
});

const grundlag = {
  model, rootId: '1', meId: '2', meRolle: 'forfar', source: 'live', harGemtMe: true, canonicalIdById: {},
} as const;

test('hjemforslaget bruger rollen og forklarer, når fokus allerede er på hjemmålet', () => {
  expect(hjemForslag(grundlag, 'dit', '3')).toEqual({
    id: '2', etiket: '★ Til din forfar', undertekst: 'Bertel Eksempelsen', deaktiveret: false,
  });
  expect(hjemForslag(grundlag, 'dit', '2')).toEqual({
    id: '2', etiket: '★ Til din forfar', undertekst: 'Du står allerede her', deaktiveret: true,
  });
});

test('hjemforslaget forklarer en gemt identitet, der mangler i eksempeltræet', () => {
  const offline = { ...grundlag, source: 'seed' } as const;
  const forslag = { etiket: '★ Til dig – du findes ikke i eksemplet', deaktiveret: true };
  expect(hjemForslag({ ...offline, meId: 'mangler' }, 'dit', '1')).toEqual(forslag);
  expect(hjemForslag({ ...offline, meId: null }, 'dit', '1')).toEqual(forslag);
  expect(hjemForslag({ ...grundlag, meId: null, harGemtMe: false }, 'dit', '1')).toBeNull();
});

test('Slægtens stamtræ foreslår sin stamfader uafhængigt af identiteten', () => {
  expect(hjemForslag(grundlag, 'slaegt', '2')).toEqual({
    id: '1', etiket: 'Til stamfaderen', undertekst: 'Alma Prøvesen', deaktiveret: false,
  });
  expect(hjemForslag(grundlag, 'slaegt', '1')).toMatchObject({
    id: '1', deaktiveret: true, undertekst: 'Du står allerede her',
  });
});
