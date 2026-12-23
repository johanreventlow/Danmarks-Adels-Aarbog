import { describe, expect, test } from 'vitest';
import { sammeSomRetning, udgaveAarOpslag } from '../sammeSomRetning';

describe('sammeSomRetning', () => {
  const aar = new Map<string, number | null>([['a39', 1939], ['c39', 1939], ['b18', 2018], ['ukendt', null]]);
  const udgaveAar = (id: string) => aar.get(id) ?? null;

  test('den ældre udgaves person er alias, uanset hvilken side redaktøren står på', () => {
    expect(sammeSomRetning('b18', 'a39', udgaveAar)).toEqual({ aliasId: 'a39', objektId: 'b18' });
    expect(sammeSomRetning('a39', 'b18', udgaveAar)).toEqual({ aliasId: 'a39', objektId: 'b18' });
  });

  test('ukendt eller samme udgave → redaktørens side (a) er alias som før', () => {
    expect(sammeSomRetning('ukendt', 'a39', udgaveAar)).toEqual({ aliasId: 'ukendt', objektId: 'a39' });
    expect(sammeSomRetning('b18', 'ukendt', udgaveAar)).toEqual({ aliasId: 'b18', objektId: 'ukendt' });
    expect(sammeSomRetning('a39', 'c39', udgaveAar)).toEqual({ aliasId: 'a39', objektId: 'c39' });
  });
});

describe('udgaveAarOpslag', () => {
  const kilder = [{ id: 1, aar: 1939 }, { id: 2, aar: 2018 }, { id: 3, aar: null }];
  const opslag = udgaveAarOpslag([
    { id: 'gammel', sourceIds: [1] }, { id: 'begge', sourceIds: [2, 1] }, { id: 'udenAar', sourceIds: [3] },
    { id: 'udenKilde', sourceIds: [] }, { id: 7, sourceIds: [2] },
  ], kilder);
  test('den nyeste udgave gælder', () => {
    expect(opslag('gammel')).toBe(1939);
    expect(opslag('begge')).toBe(2018);
    expect(opslag('7')).toBe(2018); // tal-id slås op som tekst
  });
  test('uden udgave eller årstal: ukendt', () => {
    for (const id of ['udenAar', 'udenKilde', 'findesIkke']) expect(opslag(id)).toBeNull();
  });
});
