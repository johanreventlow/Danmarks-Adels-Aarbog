// #564: rene datofelter (fødsel, død, dåb, begravelse, floruit, naturalisering) sender datogrænser ved opret/tilføj/sæt
// og redigering,
// så en redaktørs dato tæller med i fx »på denne dag«. Datoerne her er opdigtede.
import { describe, expect, it, vi } from 'vitest';
import { buildRpcCall, type Change } from '../redaktionWrite';

vi.mock('../../supabase', () => ({ supabase: { rpc: vi.fn(), auth: { onAuthStateChange: vi.fn() } } }));
vi.mock('../mediaUpload', () => ({ performUpload: vi.fn() }));

const ch = (c: Partial<Change> & Pick<Change, 'art'>): Change => ({ subjektType: 'person', subjektId: '7', ...c }) as Change;

describe('#564 datogrænser på rene datofelter', () => {
  it('fakta (red_upsert_fakta): en dag giver ens grænser', () => {
    const kald = buildRpcCall(ch({ art: 'fakta', felt: 'foedt', vaerdi: '1777 (9. okt.)' }));
    expect(kald?.fn).toBe('red_upsert_fakta');
    expect(kald?.args).toMatchObject({ p_faktatype: 'fødsel', p_date_raw: '1777 (9. okt.)', p_date_min: '1777-10-09', p_date_max: '1777-10-09' });
  });

  it('tilfoejOplysning (red_tilfoej_oplysning) og opretFakta (red_opret_fakta) sender også grænser', () => {
    const tilfoej = buildRpcCall(ch({ art: 'tilfoejOplysning', factId: '31', felt: 'doed', vaerdi: '1777' }));
    expect(tilfoej?.fn).toBe('red_tilfoej_oplysning');
    expect(tilfoej?.args).toMatchObject({ p_fact_id: 31, p_date_raw: '1777', p_date_min: '1777-01-01', p_date_max: '1777-12-31' });
    const opret = buildRpcCall(ch({ art: 'opretFakta', felt: 'daab', vaerdi: '1777/1778' }));
    expect(opret?.fn).toBe('red_opret_fakta');
    expect(opret?.args).toMatchObject({ p_faktatype: 'dåb', p_date_min: '1777-01-01', p_date_max: '1778-12-31' });
  });

  it('floruit får kvalifikatoren floruit (et aktivt spænd, ikke en levetid)', () => {
    const args = buildRpcCall(ch({ art: 'fakta', felt: 'floruit', vaerdi: 'nævnes 1601–1609' }))?.args;
    expect(args).toMatchObject({ p_date_min: '1601-01-01', p_date_max: '1609-12-31', p_date_qualifier: 'floruit' });
  });

  it('en dato, læseren ikke forstår (fx »s.å.«), sendes uden grænser', () => {
    const args = buildRpcCall(ch({ art: 'fakta', felt: 'daab', vaerdi: '3. maj s.å.' }))?.args;
    expect(args).toMatchObject({ p_date_raw: '3. maj s.å.' });
    expect(args).not.toHaveProperty('p_date_min');
    expect(args).not.toHaveProperty('p_date_max');
    expect(args).not.toHaveProperty('p_date_qualifier');
  });

  it('redigering (red_edit_oplysning) sender grænser; databasen afgør, om de bruges (#564)', () => {
    const args = buildRpcCall(ch({ art: 'redigerOplysning', assertionId: '55', felt: 'doed', vaerdi: '1777' }))?.args;
    expect(args).toEqual({ p_assertion_id: 55, p_vaerdi: '1777', p_date_raw: '1777',
      p_date_min: '1777-01-01', p_date_max: '1777-12-31', p_date_qualifier: null });
  });

  it('redigering af en dato, læseren ikke forstår, sender teksten uden grænser (databasen nulstiller dem ved ny tekst)', () => {
    const args = buildRpcCall(ch({ art: 'redigerOplysning', assertionId: '55', felt: 'daab', vaerdi: '3. maj s.å.' }))?.args;
    expect(args).toEqual({ p_assertion_id: 55, p_vaerdi: '3. maj s.å.', p_date_raw: '3. maj s.å.' });
  });

  it('redigering med eget datofelt: datoteksten og grænserne kommer fra feltet, ikke fra værdien; tomt felt sender ingen dato', () => {
    const med = buildRpcCall(ch({ art: 'redigerOplysning', assertionId: '55', felt: 'foedt', vaerdi: '1777 på Opdigtetgaard', payload: { dateRaw: ' 1777 (9. okt.) ' } }))?.args;
    expect(med).toEqual({ p_assertion_id: 55, p_vaerdi: '1777 på Opdigtetgaard', p_date_raw: '1777 (9. okt.)',
      p_date_min: '1777-10-09', p_date_max: '1777-10-09', p_date_qualifier: null });
    const tom = buildRpcCall(ch({ art: 'redigerOplysning', assertionId: '55', felt: 'foedt', vaerdi: 'Opdigtetgaard', payload: { dateRaw: '' } }))?.args;
    expect(tom).toEqual({ p_assertion_id: 55, p_vaerdi: 'Opdigtetgaard' });
  });

  it('redigering af floruit sender kvalifikatoren floruit', () => {
    const args = buildRpcCall(ch({ art: 'redigerOplysning', assertionId: '55', felt: 'floruit', vaerdi: 'nævnes 1601–1609' }))?.args;
    expect(args).toMatchObject({ p_date_min: '1601-01-01', p_date_max: '1609-12-31', p_date_qualifier: 'floruit' });
  });

  it('vielse/skilsmisse (#556): datoen i p_date_raw med grænser, p_vaerdi NULL som i prod, og subjektet er familien', () => {
    const fam = (c: Partial<Change> & Pick<Change, 'art'>) => ({ subjektType: 'family', subjektId: '12', ...c }) as Change;
    const opret = buildRpcCall(fam({ art: 'opretFakta', felt: 'vielse', vaerdi: '1777' }));
    expect(opret?.fn).toBe('red_opret_fakta');
    expect(opret?.args).toMatchObject({ p_subjekt_type: 'family', p_subjekt_id: 12, p_faktatype: 'vielse', p_vaerdi: null,
      p_date_raw: '1777', p_date_min: '1777-01-01', p_date_max: '1777-12-31' });
    const tilfoej = buildRpcCall(fam({ art: 'tilfoejOplysning', factId: '31', felt: 'skilsmisse', vaerdi: '1777 (9. okt.)' }));
    expect(tilfoej?.fn).toBe('red_tilfoej_oplysning');
    expect(tilfoej?.args).toMatchObject({ p_fact_id: 31, p_vaerdi: null, p_date_raw: '1777 (9. okt.)', p_date_min: '1777-10-09' });
    const ret = buildRpcCall(fam({ art: 'redigerOplysning', assertionId: '55', felt: 'vielse', vaerdi: '3. maj s.å.' }))?.args;
    expect(ret).toEqual({ p_assertion_id: 55, p_vaerdi: null, p_date_raw: '3. maj s.å.' });
  });

  it('ikke-datofelter får ingen datoargumenter', () => {
    const args = buildRpcCall(ch({ art: 'fakta', felt: 'titel', vaerdi: 'Kammerherre 1777' }))?.args;
    expect(args).not.toHaveProperty('p_date_raw');
    expect(args).not.toHaveProperty('p_date_min');
  });
});
