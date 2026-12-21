import { describe, expect, it } from 'vitest';
import { eksisterendeMedierTilValg, foretrukketMedieSlags } from '../mediaVisning';

const m = (id: string, over: Partial<{ titel: string | null; kunstner: string | null; slags: string; uploadStatus: string; mimeType: string | null }> = {}) => ({
  id, titel: `Billede ${id}`, kunstner: null, slags: 'portræt', uploadStatus: 'klar', mimeType: 'image/jpeg', ...over,
});

describe('eksisterendeMedierTilValg', () => {
  it('tager kun færdige billeder, som subjektet ikke allerede har', () => {
    const alle = [
      m('1'), m('2', { uploadStatus: 'fjernet' }), m('3', { uploadStatus: 'kladde' }),
      m('4', { mimeType: 'application/pdf' }), m('5'),
    ];
    expect(eksisterendeMedierTilValg(alle, new Set(['5']), '').map((x) => x.id)).toEqual(['1']);
  });

  it('søger i titel, kunstner og motiv uden hensyn til store bogstaver', () => {
    const alle = [m('1', { titel: 'Våbenskjold' }), m('2', { kunstner: 'Opdigtet Maler' }), m('3', { slags: 'segl', titel: null }), m('4')];
    expect(eksisterendeMedierTilValg(alle, new Set(), 'VÅBEN').map((x) => x.id)).toEqual(['1']);
    expect(eksisterendeMedierTilValg(alle, new Set(), 'maler').map((x) => x.id)).toEqual(['2']);
    expect(eksisterendeMedierTilValg(alle, new Set(), 'segl').map((x) => x.id)).toEqual(['3']);
  });

  it('sætter det foretrukne motiv først og ellers nyeste først', () => {
    const alle = [m('2'), m('10'), m('7', { slags: 'våben' }), m('3', { slags: 'våben' })];
    expect(eksisterendeMedierTilValg(alle, new Set(), '', 'våben').map((x) => x.id)).toEqual(['7', '3', '10', '2']);
    expect(eksisterendeMedierTilValg(alle, new Set(), '').map((x) => x.id)).toEqual(['10', '7', '3', '2']);
  });

  it('begrænser antallet', () => {
    const alle = Array.from({ length: 80 }, (_, i) => m(String(i + 1)));
    expect(eksisterendeMedierTilValg(alle, new Set(), '')).toHaveLength(60);
    expect(eksisterendeMedierTilValg(alle, new Set(), '', undefined, 5)).toHaveLength(5);
  });
});

describe('foretrukketMedieSlags', () => {
  it('giver motivet, der passer til målet', () => {
    expect(foretrukketMedieSlags('coat_of_arms')).toBe('våben');
    expect(foretrukketMedieSlags('lineage')).toBe('våben');
    expect(foretrukketMedieSlags('estate')).toBe('gods');
    expect(foretrukketMedieSlags('person')).toBe('portræt');
    expect(foretrukketMedieSlags('ukendt')).toBeUndefined();
  });
});
