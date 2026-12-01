// Godsredigering (#555 / #554 trin 2): de fire arter bygger kald til #471-funktionerne, kan aldrig blive forslag,
// og databasens »ESTATE_…: forklaring« vises som forklaringen alene.
import { describe, expect, it, vi } from 'vitest';
import { buildRpcCall, oversaetFejl, planCall, submitChange, type Change } from '../redaktionWrite';

vi.mock('../../supabase', () => ({
  supabase: { rpc: vi.fn(), auth: { onAuthStateChange: vi.fn() } },
}));
vi.mock('../mediaUpload', () => ({ performUpload: vi.fn() }));

const ch = (c: Partial<Change> & Pick<Change, 'art'>): Change => ({ subjektType: 'estate', subjektId: '', ...c }) as Change;

describe('buildRpcCall for godser', () => {
  it('opretEstate: navn trimmes, art kun når valgt', () => {
    expect(buildRpcCall(ch({ art: 'opretEstate', payload: { navn: '  Prøvegård ', slags: 'gård' } })))
      .toEqual({ fn: 'red_opret_estate', args: { p_navn: 'Prøvegård', p_slags: 'gård' } });
    expect(buildRpcCall(ch({ art: 'opretEstate', payload: { navn: 'Prøvegård', slags: '' } })))
      .toEqual({ fn: 'red_opret_estate', args: { p_navn: 'Prøvegård' } });
    expect(buildRpcCall(ch({ art: 'opretEstate', payload: { navn: '   ' } }))).toBeNull();
  });

  it('saetEstate: id, navn og art (tom art = ukendt)', () => {
    expect(buildRpcCall(ch({ art: 'saetEstate', subjektId: '12', payload: { navn: 'Prøvegård', slags: 'stamhus' } })))
      .toEqual({ fn: 'red_saet_estate', args: { p_estate_id: 12, p_navn: 'Prøvegård', p_slags: 'stamhus' } });
    expect(buildRpcCall(ch({ art: 'saetEstate', subjektId: '12', payload: { navn: 'Prøvegård', slags: '' } })))
      .toEqual({ fn: 'red_saet_estate', args: { p_estate_id: 12, p_navn: 'Prøvegård', p_slags: null } });
    expect(buildRpcCall(ch({ art: 'saetEstate', subjektId: '12', payload: { navn: '' } }))).toBeNull();
  });

  it('sammenlaegEstate: fra = subjektet, til = payload; aldrig i sig selv', () => {
    expect(buildRpcCall(ch({ art: 'sammenlaegEstate', subjektId: '12', payload: { tilId: '30' } })))
      .toEqual({ fn: 'red_sammenlaeg_estate', args: { p_fra: 12, p_til: 30 } });
    expect(buildRpcCall(ch({ art: 'sammenlaegEstate', subjektId: '12', payload: { tilId: '12' } }))).toBeNull();
    expect(buildRpcCall(ch({ art: 'sammenlaegEstate', subjektId: '12', payload: {} }))).toBeNull();
  });

  it('hoererUnder: kræver gård, majorat, kilde og citat; tom periode sendes som null', () => {
    const payload = { gaardId: '5', majoratId: '9', sourceId: 3, citat: ' under grevskabet ', periodeRaw: ' 1700-1800 ' };
    expect(buildRpcCall(ch({ art: 'hoererUnder', payload })))
      .toEqual({ fn: 'red_hoerer_under', args: { p_gaard: 5, p_majorat: 9, p_periode_raw: '1700-1800', p_source_id: 3, p_citat: 'under grevskabet' } });
    expect(buildRpcCall(ch({ art: 'hoererUnder', payload: { ...payload, periodeRaw: '' } }))?.args)
      .toMatchObject({ p_periode_raw: null });
    expect(buildRpcCall(ch({ art: 'hoererUnder', payload: { ...payload, citat: '  ' } }))).toBeNull();
    expect(buildRpcCall(ch({ art: 'hoererUnder', payload: { ...payload, sourceId: null } }))).toBeNull();
  });
});

describe('godsredigering bliver aldrig et forslag', () => {
  it('et ufuldstændigt kald afvises i stedet for at falde igennem til red_suggest', () => {
    expect(() => planCall(ch({ art: 'saetEstate', subjektId: '12', payload: { navn: '' } }), 'redaktion')).toThrow();
  });
  it('en ikke-redaktør kan ikke sende det som forslag', async () => {
    await expect(submitChange(ch({ art: 'saetEstate', subjektId: '12', payload: { navn: 'Prøvegård' } }), { dryRun: true, role: 'medlem' }))
      .rejects.toThrow(/Godsredigering kræver redaktør-rettigheder/);
  });
});

describe('oversaetFejl for godsfunktionerne', () => {
  it('viser databasens forklaring uden koden', () => {
    expect(oversaetFejl('ESTATE_HAR_ANDRE_KOBLINGER: gods 12 har et narrativ, som ikke kan flyttes ved en sammenlægning; flyt eller fjern den først'))
      .toBe('Gods 12 har et narrativ, som ikke kan flyttes ved en sammenlægning; flyt eller fjern den først.');
    expect(oversaetFejl('KILDE_FINDES_IKKE: kilde 99 findes ikke')).toBe('Kilde 99 findes ikke.');
  });
});
