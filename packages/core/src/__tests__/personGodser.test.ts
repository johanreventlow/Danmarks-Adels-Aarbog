// Personens godser: udgave-reglen fra godserIUdgave, samme gods samlet med alle perioder (flyttet fra mobil).
import { describe, expect, it } from 'vitest';
import { godserTilVisning, type GodsRef } from '../personGodser';
import type { UdgaveFaktaInput } from '../editionFacts';

const udgaver = [{ sourceId: '1', label: 'DAA 1939', aar: 1939 }, { sourceId: '2', label: 'DAA 2018-20', aar: 2018 }];
// Personen er foldet af to rækker: 80 fra 2018-20 og 81 fra 1939 (eksterne nøgler).
const input: UdgaveFaktaInput = { rows: [], udgaver, udgaveForPersonRaekke: { '80': '2', '81': '1' }, fritekstKilde: {} };
const e = (id: string, navn: string, period: string, personId: string): GodsRef => ({ id, navn, period, personId });
const estates: GodsRef[] = [
  e('1', 'Christianssæde', '1700-10', '80'),
  e('1', 'Christianssæde', '1720-30', '80'),
  e('2', 'Pederstrup', '', '80'),
  e('3', 'Brahetrolleborg', '1730', '81'),
  e('1', 'Christianssæde', '1700-10', '81'),
];

describe('godserTilVisning', () => {
  it('samler relationernes id\'er for alle rækker i linjen, også dem hvis periode allerede står der', () => {
    const g = [
      { ...e('9', 'Eksempelgård', '1712–38', '80'), relationIds: ['-1'] },
      { ...e('9', 'Eksempelgård', '1712-1738', '80'), relationIds: ['-2', '-1'] },
      e('9', 'Eksempelgård', '1755–', '80'),
    ];
    expect(godserTilVisning(g, null, [], null)).toEqual([{ id: '9', navn: 'Eksempelgård', perioder: '1712–38, 1755–', relationIds: ['-1', '-2'] }]);
  });
  it('valgt udgave: kun dens godser; samme gods én gang med alle perioder', () => {
    expect(godserTilVisning(estates, input, udgaver, '2')).toEqual([
      { id: '1', navn: 'Christianssæde', perioder: '1700-10, 1720-30' },
      { id: '2', navn: 'Pederstrup', perioder: '' },
    ]);
    expect(godserTilVisning(estates, input, udgaver, '1').map((g) => g.navn)).toEqual(['Brahetrolleborg', 'Christianssæde']);
  });
  it('uden valgt udgave: alle godser, perioder samlet uden dubletter', () => {
    expect(godserTilVisning(estates, input, udgaver, null)).toEqual([
      { id: '1', navn: 'Christianssæde', perioder: '1700-10, 1720-30' },
      { id: '2', navn: 'Pederstrup', perioder: '' },
      { id: '3', navn: 'Brahetrolleborg', perioder: '1730' },
    ]);
  });
  it('samme periode i bogens korte og lange form samles (første form vises); forskellige perioder bevares', () => {
    const g = [
      e('9', 'Lillegård', '1712–38', '80'),
      e('9', 'Lillegård', '1712-1738', '80'),
      e('9', 'Lillegård', '1755–', '80'),
    ];
    expect(godserTilVisning(g, null, [], null)).toEqual([{ id: '9', navn: 'Lillegård', perioder: '1712–38, 1755–' }]);
  });
  it('bogens ydre parentes giver ikke en ekstra periode', () => {
    const g = [e('9', 'Lillegård', '1708-1750', '80'), e('9', 'Lillegård', '(1708-1750)', '81')];
    expect(godserTilVisning(g, null, [], null)).toEqual([{ id: '9', navn: 'Lillegård', perioder: '1708-1750' }]);
  });
  it('samme ejerperiode fra to udgaver vises én gang; uenige slutår begge (valg B, som godssiden)', () => {
    const g = [
      e('9', 'Lillegård', '1708', '81'), e('9', 'Lillegård', '1708-†', '80'),
      e('9', 'Lillegård', '1712–38', '81'), e('9', 'Lillegård', '1712-1744', '80'),
    ];
    expect(godserTilVisning(g, null, [], null)).toEqual([{ id: '9', navn: 'Lillegård', perioder: '1708-†, 1712–38, 1712-1744' }]);
  });
});
