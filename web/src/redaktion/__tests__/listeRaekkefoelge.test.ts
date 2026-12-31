// @vitest-environment jsdom
import { beforeEach, expect, it } from 'vitest';
import { huskListe, plads } from '../listeRaekkefoelge';

const TILBAGE = '/redaktion/person?q=eksempel';
beforeEach(() => { window.sessionStorage.clear(); huskListe({ entity: 'person', ids: ['-1', '-2', '-3', '-4', '-5', '-6', '-7'], tilbage: TILBAGE, rul: 0 }); });

it('to_af_syv', () => expect(plads('person', '-2')).toEqual({ nr: 2, af: 7, forrige: '-1', naeste: '-3', tilbage: TILBAGE }));
it('foerste_og_sidste', () => {
  expect(plads('person', '-1')!.forrige).toBeNull();
  expect(plads('person', '-7')!.naeste).toBeNull();
});
it('en post uden for listen eller af en anden slags har ingen plads', () => {
  expect(plads('person', '-8')).toBeNull();
  expect(plads('estate', '-2')).toBeNull();
});
it('ødelagt indhold er som ingen liste', () => {
  window.sessionStorage.setItem('redaktion.liste', '{');
  expect(plads('person', '-2')).toBeNull();
});
