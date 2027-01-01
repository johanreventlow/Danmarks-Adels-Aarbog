import { expect, test } from 'vitest';
import { laesAdresse, skrivAdresse, type RedAdresse } from '../adresse';
import { SLAGS } from '../slags';

const TOM = { visning: null, q: '', filter: null, sortering: null, linje: null, bogstav: null };
const laes = (adresse: string) => { const u = new URL(adresse, 'https://eksempel.invalid'); return laesAdresse(u.pathname, u.search); };

test('gammel_adresse_giver_samme_post', () => {
  for (const { key } of SLAGS) {
    expect(laes(`/redaktion/${key}`)).toEqual({ ...TOM, entity: key, recordId: null });
    expect(laes(`/redaktion/${key}/-7`)).toEqual({ ...TOM, entity: key, recordId: '-7' });
  }
  expect(laes('/redaktion')).toEqual({ ...TOM, entity: 'overblik', recordId: null });
  expect(laes('/redaktion/person/12/samlet')).toEqual({ ...TOM, entity: 'person', recordId: '12', visning: 'samlet' });
});

test('samlet_kun_for_person', () => {
  expect(laes('/redaktion/estate/12/samlet').visning).toBeNull();
  expect(skrivAdresse({ entity: 'person', recordId: '12', visning: 'samlet' })).toBe('/redaktion/person/12/samlet');
});

test('ukendt_filter_ignoreres', () => {
  expect(laes('/redaktion/person?filter=vrøvl&sortering=vrøvl&visning=vrøvl')).toEqual({ ...TOM, entity: 'person', recordId: null });
  expect(laes('/redaktion/estate?filter=levende&linje=I&bogstav=A')).toEqual({ ...TOM, entity: 'estate', recordId: null });
  expect(laes('/redaktion/estate?filter=uden-sted').filter).toBe('uden-sted');
  expect(laes('/redaktion/media?filter=rettigheder').filter).toBe('rettigheder');
  expect(laes('/redaktion/kildepersonaer?filter=unresolved').filter).toBe('unresolved');
  expect(laes('/redaktion/foraeldre-konflikter?filter=alle').filter).toBe('alle');
});

test('tur_retur', () => {
  const adresser: RedAdresse[] = [
    { ...TOM, entity: 'person', recordId: null, q: 'Åse Ærø & Øst 1710', filter: 'privat', sortering: 'aar', linje: '3:II', bogstav: 'Å' },
    { ...TOM, entity: 'person', recordId: '-4', visning: 'samlet', q: 'a=b?c#d ' },
    { ...TOM, entity: 'person', recordId: null, visning: 'kvalitetsark' },
    { ...TOM, entity: 'steder', recordId: '9', q: 'Prøvested' },
  ];
  for (const a of adresser) expect(laes(skrivAdresse(a))).toEqual(a);
});

test('tomme værdier og standardværdier udelades', () => {
  expect(skrivAdresse({ entity: 'person', q: '  ', sortering: 'navn' })).toBe('/redaktion/person');
  expect(skrivAdresse({ entity: 'foraeldre-konflikter', filter: 'mangler' })).toBe('/redaktion/foraeldre-konflikter');
});

test('kvalitetsark_kun_uden_id', () => {
  expect(laes('/redaktion/person?visning=kvalitetsark').visning).toBe('kvalitetsark');
  expect(laes('/redaktion/person/12?visning=kvalitetsark').visning).toBeNull();
  expect(laes('/redaktion/estate?visning=kvalitetsark').visning).toBeNull();
  expect(skrivAdresse({ entity: 'person', recordId: '12', visning: 'kvalitetsark' })).toBe('/redaktion/person/12');
});
