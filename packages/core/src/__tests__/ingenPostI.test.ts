import { describe, expect, it } from 'vitest';
import { buildModel, ingenPostI, type BogNr } from '../index';
import type { AppPerson, Model } from '../types';

const N = (sourceId: string, stamtavle = true): BogNr => ({ sourceId, linje: 'V', nr: 1, nrLabel: null, stamtavle });
const P = (id: string, born: number | null, levende = false) => ({ id, name: id, born, died: null, levende }) as unknown as AppPerson;

// F står i begge udgaver. NY og NY2 kun i 2018, BEGGE i begge (foldet fra BEGGE39), GAMMEL kun i 1939.
const base = buildModel({
  persons: [P('F', 1660), P('NY', 1690), P('NY2', null), P('BEGGE', 1691), P('GAMMEL', 1692), P('LEV', 1930, true), P('SEN', 1939), P('UKENDT', 1693)],
  unions: [],
  parentChild: ['NY', 'NY2', 'BEGGE', 'GAMMEL', 'LEV', 'SEN', 'UKENDT'].map((child) => ({ child, parent: 'F', union: 'f1' })),
});
const model: Model = {
  ...base,
  udgaver: [{ sourceId: '20', aar: 2018, label: 'DAA 2018-20' }, { sourceId: '10', aar: 1939, label: 'DAA 1939' }],
  canonicalIdById: { BEGGE: 'BEGGE', BEGGE39: 'BEGGE' },
  udgaveForPersonRaekke: { F: '20', NY: '20', NY2: '20', BEGGE: '20', BEGGE39: '10', GAMMEL: '10', LEV: '20', SEN: '20' },
  bogNrBy: { F: [N('20'), N('10')], NY: [N('20')], GAMMEL: [N('10')] },
};
const boern = (...ider: string[]) => ider.map((id) => model.byId[id]);
const noter = (m: Model, udgave: string | null, ...ider: string[]) => {
  const r = ingenPostI(m, 'F', boern(...ider), udgave);
  return r && { tekst: r.tekst, ider: [...r.ider], alle: r.alle };
};

describe('ingenPostI', () => {
  it('hele flokken mangler i den valgte udgave', () => {
    expect(noter(model, '10', 'NY', 'NY2')).toEqual({ tekst: 'Ingen post i DAA 1939', ider: ['NY', 'NY2'], alle: true });
  });

  it('kun nogle af børnene mangler; et foldet barn med en række i udgaven tæller som nævnt, også uden bognummer', () => {
    expect(noter(model, '10', 'NY', 'BEGGE')).toEqual({ tekst: 'Ingen post i DAA 1939', ider: ['NY'], alle: false });
  });

  it('intet i barnets egen udgave, uden valgt udgave eller ved en ukendt udgave', () => {
    for (const u of ['20', null, '99']) expect(noter(model, u, 'NY')).toBeNull();
  });

  it('nulevende, født i eller efter udgivelsesåret og børn uden kendt udgave får ingen note', () => {
    expect(noter(model, '10', 'LEV', 'SEN', 'UKENDT')).toBeNull();
  });

  it('et foldet barn, hvor én række ikke har nogen kendt udgave, får ingen note', () => {
    expect(noter({ ...model, canonicalIdById: { NYX: 'NY' } }, '10', 'NY')).toBeNull();
  });

  it('»Kun i DAA 1939« står allerede på barnet, så noten gentager det ikke', () => {
    expect(noter(model, '20', 'GAMMEL')).toBeNull();
  });

  it('forælderen skal selv stå i den valgte udgaves stamtavle (en præsensliste tæller ikke)', () => {
    for (const F of [[N('20')], [N('20'), N('10', false)]]) expect(noter({ ...model, bogNrBy: { ...model.bogNrBy, F } }, '10', 'NY')).toBeNull();
  });
});
