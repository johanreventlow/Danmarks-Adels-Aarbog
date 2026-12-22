// Kortredaktøren (#602, ruling R9): en fortrydelse, der ville slette et sted i brug, afvises ved commit med
// PLACE_I_BRUG (23503). Fejlen skal nå redaktøren som læsbar tekst gennem det eksisterende fortryd-flow.
import { describe, expect, it, vi } from 'vitest';
import { oversaetFejl, submitChange } from '../redaktionWrite';
import { supabase } from '../../supabase';

import { rpcSvar } from '../../test/rpcSvar';
vi.mock('../../supabase', () => ({
  supabase: { rpc: vi.fn(), auth: { onAuthStateChange: vi.fn() } },
}));
vi.mock('../mediaUpload', () => ({ performUpload: vi.fn() }));

describe('PLACE_I_BRUG fra fortryd', () => {
  it('oversaetFejl viser forklaringen uden koden', () => {
    expect(oversaetFejl('PLACE_I_BRUG: sted 12 er stadig i brug (fact.sted_id=2)'))
      .toBe('Sted 12 er stadig i brug (fact.sted_id=2)');
  });

  it('en rpc-fejl ved fortryd når redaktøren læsbart (samme sti som Redaktion.fortrydChangeSet)', async () => {
    vi.mocked(supabase.rpc).mockReturnValue(rpcSvar({
      data: null, error: { message: 'PLACE_I_BRUG: sted 12 er stadig i brug (fact.sted_id=2)', code: '23503' },
    }) as never);
    const fejl = await submitChange({ art: 'fortryd', subjektType: 'estate', subjektId: '', payload: { changeSetId: 5, force: false } },
      { dryRun: false, role: 'redaktion' }).catch((e: Error) => e);
    expect(fejl).toBeInstanceOf(Error);
    const tekst = oversaetFejl(String((fejl as Error).message));
    expect(tekst).toBe('Sted 12 er stadig i brug (fact.sted_id=2)');
    expect(tekst).not.toContain('PLACE_I_BRUG');
  });
});
