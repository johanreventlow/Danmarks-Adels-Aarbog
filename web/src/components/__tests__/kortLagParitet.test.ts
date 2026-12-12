// Kortpakkens SeglLag er en bevidst kopi af kernens KortLag (pakken må ikke importere @daa/core). Her, hvor begge
// må importeres, vogter vi, at de ikke driver fra hinanden — både som typer og som værdier.
import { expect, it } from 'vitest';
import { KORT_LAG, type KortLag } from '@daa/core';
import { SEGL_ARTER, minitegnId, seglId, type SeglLag } from '@daa/map-style/tegn';

// Typeniveau: hver type skal kunne tildeles den anden (kompilerer kun, hvis unionerne er ens).
type Ens<A, B> = [A] extends [B] ? ([B] extends [A] ? true : false) : false;
const ensTyper: Ens<SeglLag, KortLag> = true;

it('SeglLag og KortLag er den samme mængde af lag', () => {
  expect(ensTyper).toBe(true);
  // SEGL_ARTER = lagene + »samlet«
  expect([...SEGL_ARTER].filter((a) => a !== 'samlet').sort()).toEqual([...KORT_LAG].sort());
});

it('hvert kernelag har et segl- og minitegn-id', () => {
  for (const lag of KORT_LAG) {
    expect(seglId(lag, 'fuld')).toBe(`segl-${lag}-fuld`);
    expect(minitegnId(lag)).toBe(`minitegn-${lag}`);
  }
});
