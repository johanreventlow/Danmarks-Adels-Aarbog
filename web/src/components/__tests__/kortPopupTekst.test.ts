import { describe, expect, it } from 'vitest';
import type { KortStedSamlet } from '@daa/core';
import type { GeoPoint } from '../../data/types';
import { kortPopupTekst, kortStedPopupTekst } from '../kortPopupTekst';

const punkt = (personId: string, omtrentlig = false): GeoPoint => ({
  placeId: 'p' + personId, navn: 'Vesterby', lat: 55, lon: 12, kind: 'fødsel', personId, estateId: null, unionId: null,
  year: null, stedType: 'by', omtrentlig, laantFra: null, aar: [], aarUfuldstaendig: false,
});
const sted = (punkter: GeoPoint[], antal: number, omtrentlig: KortStedSamlet['omtrentlig'] = 'ingen'): KortStedSamlet => ({
  noegle: '55.00000,12.00000', lat: 55, lon: 12, navn: 'Vesterby', ogsaa: [], lag: ['foedsel'], antal, omtrentlig, punkter,
});

describe('kortStedPopupTekst', () => {
  it('ét punkt giver samme tekst som kortPopupTekst', () => {
    const p = punkt('1');
    expect(kortStedPopupTekst(sted([p], 1))).toBe(kortPopupTekst(p));
  });

  it('flere personer: navn og antal', () => {
    expect(kortStedPopupTekst(sted([punkt('1'), punkt('2'), punkt('3')], 3))).toBe('Vesterby · 3 personer/godser');
  });

  it('et enkelt antal på flere punkter bruger ental', () => {
    expect(kortStedPopupTekst(sted([punkt('1'), { ...punkt('1'), kind: 'død' }], 1))).toBe('Vesterby · 1 person/gods');
  });

  it('usikkert sted får »omtrentlig placering«', () => {
    expect(kortStedPopupTekst(sted([punkt('1', true), punkt('2')], 2, 'nogle'))).toBe('Vesterby · 2 personer/godser · omtrentlig placering');
  });
});
