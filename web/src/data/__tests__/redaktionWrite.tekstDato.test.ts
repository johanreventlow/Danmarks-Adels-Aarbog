// #558: de fem tidligere usynlige faktatyper kan skrives; tekst-dato-felter sender teksten som værdi og datoen
// separat, og opret/tilføj/redigering sender datogrænser (#564), så datoen tæller med i fx »på denne dag«.
import { describe, expect, it, vi } from 'vitest';
import { buildRpcCall, FELT_FAKTATYPE, TEKST_DATO_FELT, type Change } from '../redaktionWrite';

vi.mock('../../supabase', () => ({ supabase: { rpc: vi.fn(), auth: { onAuthStateChange: vi.fn() } } }));
vi.mock('../mediaUpload', () => ({ performUpload: vi.fn() }));

const ch = (c: Partial<Change> & Pick<Change, 'art'>): Change => ({ subjektType: 'person', subjektId: '7', ...c }) as Change;

describe('#558 felter', () => {
  it('mapper til databasens faktatyper', () => {
    expect(FELT_FAKTATYPE).toMatchObject({ dekoration: 'dekoration', doedsaarsag: 'dødsårsag', klosterindgang: 'klosterindgang', tilnavn: 'tilnavn', adling: 'adling' });
    expect(TEKST_DATO_FELT.has('tilnavn')).toBe(false);
  });

  it('opretFakta for en orden: tekst som værdi, dato separat med grænser', () => {
    const kald = buildRpcCall(ch({ art: 'opretFakta', felt: 'dekoration', vaerdi: 'R.', payload: { dateRaw: ' 1801 (3. maj) ' } }));
    expect(kald?.fn).toBe('red_opret_fakta');
    expect(kald?.args).toMatchObject({ p_faktatype: 'dekoration', p_vaerdi: 'R.', p_date_raw: '1801 (3. maj)', p_date_min: '1801-05-03', p_date_max: '1801-05-03' });
  });

  it('uden dato sendes ingen datofelter; en ulæselig dato sendes uden grænser', () => {
    expect(buildRpcCall(ch({ art: 'fakta', felt: 'dekoration', vaerdi: 'DM.', payload: { dateRaw: '' } }))?.args).not.toHaveProperty('p_date_raw');
    const args = buildRpcCall(ch({ art: 'fakta', felt: 'adling', vaerdi: 'adlet', payload: { dateRaw: 'engang' } }))?.args;
    expect(args).toMatchObject({ p_date_raw: 'engang' });
    expect(args).not.toHaveProperty('p_date_min');
  });

  it('tilnavn er et rent tekstfelt', () => {
    expect(buildRpcCall(ch({ art: 'fakta', felt: 'tilnavn', vaerdi: 'den Lange', payload: { dateRaw: '1800' } }))?.args)
      .toEqual({ p_subjekt_type: 'person', p_subjekt_id: 7, p_faktatype: 'tilnavn', p_vaerdi: 'den Lange' });
  });

  it('redigering sender datoen med grænser (red_edit_oplysning, #564); tomt datofelt sender ingen dato', () => {
    const args = buildRpcCall(ch({ art: 'redigerOplysning', assertionId: '55', felt: 'klosterindgang', vaerdi: 'Vallø', payload: { dateRaw: '1790' } }))?.args;
    expect(args).toEqual({ p_assertion_id: 55, p_vaerdi: 'Vallø', p_date_raw: '1790',
      p_date_min: '1790-01-01', p_date_max: '1790-12-31', p_date_qualifier: null });
    expect(buildRpcCall(ch({ art: 'redigerOplysning', assertionId: '55', felt: 'dekoration', vaerdi: 'R.', payload: { dateRaw: ' ' } }))?.args)
      .toEqual({ p_assertion_id: 55, p_vaerdi: 'R.' });
    const ulaeselig = buildRpcCall(ch({ art: 'redigerOplysning', assertionId: '55', felt: 'adling', vaerdi: 'adlet', payload: { dateRaw: 'engang' } }))?.args;
    expect(ulaeselig).toEqual({ p_assertion_id: 55, p_vaerdi: 'adlet', p_date_raw: 'engang' });
  });
});
