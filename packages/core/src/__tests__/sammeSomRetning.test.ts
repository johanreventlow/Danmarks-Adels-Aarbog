import { describe, expect, test } from 'vitest';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { egenPostOpslag, sammeSomFejlTekst, sammeSomRetning, udgaveAarOpslag } from '../sammeSomRetning';

describe('sammeSomRetning', () => {
  const aar = new Map<string, number | null>([['a39', 1939], ['c39', 1939], ['b18', 2018], ['ukendt', null]]);
  const udgaveAar = (id: string) => aar.get(id) ?? null;
  const alle = () => true;

  test('den ældre udgaves person er alias, uanset hvilken side redaktøren står på', () => {
    expect(sammeSomRetning('b18', 'a39', udgaveAar, alle)).toEqual({ aliasId: 'a39', objektId: 'b18' });
    expect(sammeSomRetning('a39', 'b18', udgaveAar, alle)).toEqual({ aliasId: 'a39', objektId: 'b18' });
  });

  test('ukendt eller samme udgave → redaktørens side (a) er alias som før', () => {
    expect(sammeSomRetning('ukendt', 'a39', udgaveAar, alle)).toEqual({ aliasId: 'ukendt', objektId: 'a39' });
    expect(sammeSomRetning('b18', 'ukendt', udgaveAar, alle)).toEqual({ aliasId: 'b18', objektId: 'ukendt' });
    expect(sammeSomRetning('a39', 'c39', udgaveAar, alle)).toEqual({ aliasId: 'a39', objektId: 'c39' });
  });

  test('egen post går forud for en nyere bog, der kun nævner personen (R39-20)', () => {
    const egen = egenPostOpslag([{ id: 'a39', bogReferencer: [{}] }, { id: 'b18', bogReferencer: [] }, { id: 'c39', bogReferencer: [] }]);
    const forventet = { aliasId: 'b18', objektId: 'a39' };
    expect(sammeSomRetning('b18', 'a39', udgaveAar, egen)).toEqual(forventet);
    expect(sammeSomRetning('a39', 'b18', udgaveAar, egen)).toEqual(forventet);
    // uden egen post i nogen af bøgerne vinder den nyeste som før
    expect(sammeSomRetning('b18', 'c39', udgaveAar, egen)).toEqual({ aliasId: 'c39', objektId: 'b18' });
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

describe('sammeSomFejlTekst', () => {
  const schema = readFileSync(fileURLToPath(new URL('../../../../schema.sql', import.meta.url)), 'utf-8');
  const blok = (navn: string) => {
    const fra = schema.lastIndexOf(`CREATE OR REPLACE FUNCTION ${navn}(`);
    return schema.slice(fra, schema.indexOf('END $$;', fra));
  };
  test('hver afvisning, en redaktør kan møde, har en tekst uden databasens ord', () => {
    const raa = ['enforce_samme_som_invariants', 'red_samme_som', 'red_ikke_samme_som']
      .flatMap((f) => [...blok(f).matchAll(/RAISE EXCEPTION '([^']+)'/g)].map((m) => m[1]))
      // Kan ikke nås fra en skærm: rollen er tjekket, og ingen skærm opdaterer et link.
      .filter((t) => !/^Kun redaktion$|uforanderlige|PRELOCK/.test(t));
    expect(raa.length).toBeGreaterThanOrEqual(8);
    for (const t of raa) {
      const tekst = sammeSomFejlTekst(t.replace(/%/g, '12'));
      expect(tekst, t).toBeTruthy();
      expect(tekst).not.toMatch(/samme_som|alias|kanonisk|sink/);
    }
  });
  test('andre fejl røres ikke', () => expect(sammeSomFejlTekst('noget andet')).toBeNull());
});
