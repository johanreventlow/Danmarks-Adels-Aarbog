// Adressen, »Ret« på læsersiden peger på (#552, etape 2d). Opdigtede id'er.
import { describe, expect, test } from 'vitest';
import { laesRetMaal, retAdresse, retVejForAfsnit, tilbageSti, udenRetIder, type RetMaal } from '../retAdresse';

const soeg = (sti: string) => sti.slice(sti.indexOf('?'));

describe('retAdresse', () => {
  test('adressen har udgave og id', () => {
    expect(retAdresse('900001', { udgave: '2', fakta: ['900011', '900012'] })).toBe('/redaktion/person/900001/samlet?udgave=2&fakta=900011,900012');
    expect(retAdresse('900001', { udgave: null, relation: ['900021'] })).toBe('/redaktion/person/900001/samlet?relation=900021');
  });
  test.each<[string, RetMaal]>([
    ['fakta med udgave', { udgave: '2', fakta: ['900011', '900012'] }],
    ['relation uden udgave', { udgave: null, relation: ['900021'] }],
    ['begge slags', { udgave: '7', fakta: ['900011'], relation: ['900021'] }],
  ])('frem_og_tilbage: %s', (_navn, maal) => {
    expect(laesRetMaal(soeg(retAdresse('900001', maal)))).toEqual(maal);
  });
  test.each([
    ['tekst', '?fakta=abc'], ['negative', '?fakta=-3'], ['decimaltal', '?fakta=1.5'], ['ét forkert blandt rigtige', '?fakta=900011,x'],
    ['21 stk.', `?fakta=${Array.from({ length: 21 }, (_, i) => 900011 + i).join(',')}`],
    ['tom', '?fakta='], ['tomt led', '?fakta=900011,'], ['uden id', '?udgave=2'], ['ingenting', ''],
  ])('ugyldige_id_afvises: %s', (_navn, s) => {
    expect(laesRetMaal(s)).toBeNull();
  });
  test('20 id er tilladt, og en udgave, der ikke er et tal, ses der bort fra', () => {
    const ider = Array.from({ length: 20 }, (_, i) => String(900011 + i));
    expect(laesRetMaal(`?udgave=x&fakta=${ider.join(',')}`)).toEqual({ udgave: null, fakta: ider });
  });
  const mange = (n: number, fra = 900011) => Array.from({ length: n }, (_, i) => String(fra + i));
  test.each<[string, RetMaal]>([
    ['25 fakta', { udgave: '8', fakta: mange(25) }],
    ['15 fakta og 15 relationer', { udgave: null, fakta: mange(15), relation: mange(15, 900201) }],
    ['noget, der ikke er et tal', { udgave: 'x', fakta: ['900011', 'abc'] }],
  ])('det, retAdresse bygger, kan altid læses: %s', (_navn, maal) => {
    const laest = laesRetMaal(soeg(retAdresse('900001', maal)))!;
    const ind = [...(maal.fakta ?? []), ...(maal.relation ?? [])].filter((id) => /^\d+$/.test(id));
    expect([...(laest.fakta ?? []), ...(laest.relation ?? [])]).toEqual(ind.slice(0, 20));
  });
  test('vejen tilbage og adressen uden id', () => {
    expect(tilbageSti('900001', '2')).toBe('/person/900001?udgave=2');
    expect(tilbageSti('900001', null)).toBe('/person/900001');
    expect(udenRetIder('900001', '?udgave=2&fakta=900011')).toBe('/redaktion/person/900001/samlet?udgave=2');
    expect(udenRetIder('900001', '?relation=900021')).toBe('/redaktion/person/900001/samlet');
    expect(udenRetIder('900001', '?udgave=2')).toBeNull();
  });
  test('vejen for de afsnit, arbejdsbordet ikke har en formular til', () => {
    expect(retVejForAfsnit('familie', '900031')).toEqual({ vej: 'gammel', href: '/redaktion/family/900031' });
    expect(retVejForAfsnit('biografi', '900001')).toEqual({ vej: 'gammel', href: '/redaktion/person/900001' });
    expect(retVejForAfsnit('billeder', '900001')).toEqual({ vej: 'gammel', href: '/redaktion/person/900001' });
    expect(retVejForAfsnit('anden-faktatype', '900001')).toEqual({ vej: 'gammel', href: '/redaktion/person/900001' });
    expect(retVejForAfsnit('livsrejse', '900001')).toEqual({ vej: 'gammel', href: '/redaktion/steder' });
    expect(retVejForAfsnit('organisation', '900060')).toEqual({ vej: 'ikke-endnu' });
  });
});
