import { fokusRulY, naboSoeskende } from '../fokusRul';

test.each([
  [{ foraeldreY: 120, generationY: 300, fokusBund: 500 }, 112],
  [{ foraeldreY: null, generationY: 40, fokusBund: 300 }, 32],
  [{ foraeldreY: 4, generationY: 9, fokusBund: 200 }, 0],
  [{ foraeldreY: 100, generationY: 400, fokusBund: 800 }, 208],
] as const)('beregner rullepositionen for %o', (maal, y) => {
  expect(fokusRulY({ ...maal, viewportH: 700, bundlinjeH: 100 })).toBe(y);
});

test.each([
  [['1', '2', '3'], '1', null, '2'],
  [['1', '2', '3'], '2', '1', '3'],
  [['1', '2', '3'], '3', '2', null],
  [['1'], '1', null, null],
  [['1', '2'], 'ukendt', null, null],
] as const)('finder naboerne til %s i %s', (ids, id, forrige, naeste) => {
  expect(naboSoeskende(ids, id)).toEqual({ forrige, naeste });
});
