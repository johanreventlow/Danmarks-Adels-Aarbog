import { describe, expect, it } from 'vitest';
import { placer, spalteAntal } from '../murvaerk';

const kort = [
  { id: 'a', hoejde: 100 },
  { id: 'b', hoejde: 60 },
  { id: 'c', hoejde: 25 },
  { id: 'd', hoejde: 45 },
];

describe('spalteAntal', () => {
  it.each([[0, 1], [300, 1], [690, 1], [700, 2], [1052, 2], [2400, 2]])(
    'bruger %i px bredde til at vælge %i spalter',
    (bredde, antal) => expect(spalteAntal(bredde)).toBe(antal),
  );
});

describe('placer', () => {
  it('vælger den korteste spalte og ved lighed den yderst til venstre', () => {
    const tildelt = new Map<string, number>();
    expect(placer(kort, tildelt, 2, 18)).toEqual({
      placering: [
        { id: 'a', spalte: 0, top: 0 },
        { id: 'b', spalte: 1, top: 0 },
        { id: 'c', spalte: 1, top: 78 },
        { id: 'd', spalte: 0, top: 118 },
      ],
      hoejde: 163,
    });
    expect([...tildelt]).toEqual([['a', 0], ['b', 1], ['c', 1], ['d', 0]]);
  });

  it('bevarer stående kort, når der kommer nye', () => {
    const tildelt = new Map<string, number>();
    const foer = placer(kort, tildelt, 2, 18);
    const efter = placer([...kort, { id: 'e', hoejde: 20 }], tildelt, 2, 18);
    expect(efter.placering.slice(0, 4)).toEqual(foer.placering);
    expect(efter.placering[4]).toEqual({ id: 'e', spalte: 1, top: 121 });
  });

  it('skubber kun kort længere nede i den spalte, hvor højden ændres', () => {
    const tildelt = new Map<string, number>();
    placer(kort, tildelt, 2, 18);
    const hoejere = [{ ...kort[0], hoejde: 140 }, ...kort.slice(1)];
    expect(placer(hoejere, tildelt, 2, 18)).toEqual({
      placering: [
        { id: 'a', spalte: 0, top: 0 },
        { id: 'b', spalte: 1, top: 0 },
        { id: 'c', spalte: 1, top: 78 },
        { id: 'd', spalte: 0, top: 158 },
      ],
      hoejde: 203,
    });
  });

  it('placerer alle kort forfra efter nulstilling ved ændret spalteantal', () => {
    const tildelt = new Map<string, number>();
    placer(kort, tildelt, 2, 18);
    tildelt.clear();
    expect(placer(kort, tildelt, 3, 18)).toEqual({
      placering: [
        { id: 'a', spalte: 0, top: 0 },
        { id: 'b', spalte: 1, top: 0 },
        { id: 'c', spalte: 2, top: 0 },
        { id: 'd', spalte: 2, top: 43 },
      ],
      hoejde: 100,
    });
  });

  it('giver en tom placering med højde nul, når der ingen kort er', () => {
    expect(placer([], new Map(), 3, 18)).toEqual({ placering: [], hoejde: 0 });
  });
});
