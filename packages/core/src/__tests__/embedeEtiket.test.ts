import { describe, expect, it } from 'vitest';
import { embedeEtiket } from '../embedeEtiket';

// #530: et embede, hvis dato kun er et belæg (»var 1675 ritmester«, »1333 beseglede som landstingshører«), er markeret
// med relation.period_type = 'floruit' og vises som »nævnt som …«. Bogens konvention »<dato> <embede>« er uændret.
describe('embedeEtiket', () => {
  it('floruit giver »nævnt som …«', () => {
    expect(embedeEtiket('landstingshører', 'floruit')).toBe('nævnt som landstingshører');
    expect(embedeEtiket('ritmester · Holstenske gevorbne Rytterreg.', 'floruit'))
      .toBe('nævnt som ritmester · Holstenske gevorbne Rytterreg.');
  });
  it('alle andre periodetyper og manglende type: uændret', () => {
    for (const t of [null, undefined, '', 'closed', 'open_end', 'ongoing']) {
      expect(embedeEtiket('kammerjunker', t)).toBe('kammerjunker');
    }
  });
  it('tom etiket forbliver tom (kalderen viser sin egen reserve)', () => {
    expect(embedeEtiket('', 'floruit')).toBe('');
  });
});
