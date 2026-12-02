import { describe, expect, it, vi } from 'vitest';
import { buildRpcCall, type Change } from '../redaktionWrite';

vi.mock('../../supabase', () => ({
  supabase: { rpc: vi.fn(), auth: { onAuthStateChange: vi.fn() } },
}));
vi.mock('../mediaUpload', () => ({ performUpload: vi.fn() }));

describe('buildRpcCall — bundet kilde, trykt side og bogens ord (#389)', () => {
  const kilde = { kildeSourceId: 12, kildeSideTrykt: '55', kildeBogensOrd: true };
  const nye = { p_source_id: 12, p_side_trykt: '55', p_bogens_ord: true };
  const faelles = { subjektType: 'person', subjektId: '7', vaerdi: 'Ole' } as const;
  const arter: [string, Record<string, unknown>][] = [
    ['redigerOplysning', { art: 'redigerOplysning', assertionId: '9', felt: 'navn' }],
    ['tilfoejOplysning', { art: 'tilfoejOplysning', factId: '4', felt: 'navn' }],
    ['opretFakta', { art: 'opretFakta', felt: 'titel' }],
    ['fakta', { art: 'fakta', felt: 'navn' }],
    ['markerForaeldreUkendt', { art: 'markerForaeldreUkendt', vaerdi: 'forælder ukendt' }],
  ];
  const FN: Record<string, string> = {
    redigerOplysning: 'red_edit_oplysning', tilfoejOplysning: 'red_tilfoej_oplysning',
    opretFakta: 'red_opret_fakta', fakta: 'red_upsert_fakta', markerForaeldreUkendt: 'red_upsert_fakta',
  };

  it.each(arter)('%s sender de tre argumenter, når de er sat', (art, base) => {
    const call = buildRpcCall({ ...faelles, ...base, ...kilde } as unknown as Change);
    expect(call?.fn).toBe(FN[art]);
    expect(call?.args).toMatchObject(nye);
  });

  it.each(arter)('%s udelader dem, når de ikke er sat', (_art, base) => {
    const args = buildRpcCall({ ...faelles, ...base } as unknown as Change)?.args ?? {};
    expect(args).not.toHaveProperty('p_source_id');
    expect(args).not.toHaveProperty('p_side_trykt');
    expect(args).not.toHaveProperty('p_bogens_ord');
  });

  it.each(['', '   '])('tom side %j sendes aldrig (hverken som tom streng eller mellemrum)', (side) => {
    for (const [, base] of arter) {
      const c = { ...faelles, ...base, kildeSourceId: 12, kildeSideTrykt: side, kildeBogensOrd: false } as unknown as Change;
      const args = buildRpcCall(c)?.args ?? {};
      expect(args).not.toHaveProperty('p_side_trykt');
      expect(args).toMatchObject({ p_source_id: 12, p_bogens_ord: false });
    }
  });

  it('en side trimmes', () => {
    const c = { ...faelles, art: 'fakta', felt: 'navn', kildeSourceId: 12, kildeSideTrykt: ' 55 ', kildeBogensOrd: true } as Change;
    expect(buildRpcCall(c)?.args).toMatchObject({ p_side_trykt: '55' });
  });
});
