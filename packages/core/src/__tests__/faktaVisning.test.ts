import { describe, expect, it } from 'vitest';
import { bogensNavnTekst, faktaLinjeVaerdi, faktaTypeNavn, grupperKunI, udgaveNoteTekst, visningForFoedtISlaegten } from '../faktaVisning';
import type { UdgaveFaktaLinje } from '../editionFacts';

const U20 = { sourceId: '20', label: 'DAA 2018-20', aar: 2018 };
const U10 = { sourceId: '10', label: 'DAA 1939', aar: 1939 };

describe('faktaVisning (flyttet fra web PersonFakta, batch 7)', () => {
  it('faktanavne på dansk; ukendte typer med stort begyndelsesbogstav', () => {
    expect(['fødsel', 'dåb', 'død', 'begravelse', 'floruit', 'embede'].map((t) => faktaTypeNavn(t)))
      .toEqual(['Født', 'Døbt', 'Død', 'Begravet', 'Nævnt', 'Embede']);
  });
  // Projektejeren 30/11: for ingifte rummer navne-faktummet også pigenavnet (»Anna Hansen«), så »Fornavne« passer kun
  // til dem, der er født i slægten (slægtsnavnet kommer fra linjen). Ukendt → »Navn«.
  it('navn hedder Fornavne for født i slægten, ellers Navn', () => {
    expect(faktaTypeNavn('navn', { foedtISlaegten: true })).toBe('Fornavne');
    expect(faktaTypeNavn('navn', { foedtISlaegten: false })).toBe('Navn');
    expect(faktaTypeNavn('navn')).toBe('Navn');
    expect(faktaTypeNavn('fødsel', { foedtISlaegten: true })).toBe('Født');
  });
  // #537: en ingifts navne-linje med udskilte fornavne hedder også »Fornavne« og viser kun fornavnene (opdigtet navn).
  it('navn hedder Fornavne, når linjen har udskilte fornavne; linjens tekst er da fornavnene', () => {
    expect(faktaTypeNavn('navn', { fornavne: true })).toBe('Fornavne');
    expect(faktaTypeNavn('navn', { fornavne: false })).toBe('Navn');
    expect(faktaTypeNavn('fødenavn', { fornavne: true })).toBe('Fødenavn');
    expect(faktaLinjeVaerdi({ vaerdi: 'Anna Hansen', fornavne: 'Anna' })).toBe('Anna');
    expect(faktaLinjeVaerdi({ vaerdi: 'Anna Hansen' })).toBe('Anna Hansen');
  });
  // #537, projektejeren 30/11 (variant B af M1): under »Fornavne: Anna« må »DAA 1939 skriver: Anna« ikke ligne en
  // uenighed mellem ens tekster — den anden udgave skriver fornavnene uden fødenavn (opdigtede navne).
  it('notetekst under delt navn: en værdi lig fornavnene får »(uden fødenavn)«', () => {
    const delt = { faktatype: 'navn', fornavne: 'Anna' };
    expect(udgaveNoteTekst({ art: 'skriver', udgave: U10, vaerdier: ['anna', 'Anna Sophie'] }, delt))
      .toBe('DAA 1939 skriver: anna (uden fødenavn); Anna Sophie');
    expect(udgaveNoteTekst({ art: 'skriver', udgave: U10, vaerdier: ['Anna'] }, { faktatype: 'navn' }))
      .toBe('DAA 1939 skriver: Anna');
    expect(udgaveNoteTekst({ art: 'enig', udgave: U10 }, delt)).toBe('✓ også i DAA 1939');
  });
  // #537/#521 (preview-fund 30/11): fornavnene er taget fra det rensede navn; bogens tekst står ved siden af.
  it('bogens navn ved siden af delte fornavne', () => {
    expect(bogensNavnTekst({ bogensNavn: { udgave: U20, vaerdi: 'Anna komtesse Hansen' } }))
      .toBe('DAA 2018-20 skriver: Anna komtesse Hansen');
    expect(bogensNavnTekst({})).toBeNull();
  });
  // Projektejeren 30/11 (variant A for født i slægten): slægtsnavnet kommer fra linjen, aldrig fra et fødenavn → ingen
  // deling og ingen Fødenavn-række (#521 gav fejlagtigt fødenavn til 11 rækker født i slægten; opdigtede navne).
  it('født i slægten: fødenavn-rækker og deling fjernes; alt andet urørt', () => {
    const l = (o: Partial<UdgaveFaktaLinje>): UdgaveFaktaLinje =>
      ({ noegle: o.faktatype ?? '', faktatype: 'navn', vaerdi: '', kilder: [], omstridt: false, andre: [], noter: [], ...o });
    const navn = l({ faktatype: 'navn', vaerdi: 'Anna komtesse Holm', fornavne: 'Anna',
      bogensNavn: { udgave: U20, vaerdi: 'Anna komtesse Holm' }, noter: [{ art: 'skriver', udgave: U10, vaerdier: ['Anna'] }] });
    const v = { linjer: [navn, l({ faktatype: 'fødenavn', vaerdi: 'Holm' }), l({ faktatype: 'fødsel', vaerdi: '1850' })],
      kunI: [{ udgave: U10, faktatype: 'fødenavn', vaerdier: ['Holm'] }, { udgave: U10, faktatype: 'titel', vaerdier: ['Komtesse'] }] };
    const ud = visningForFoedtISlaegten(v);
    expect(ud.linjer.map((x) => x.faktatype)).toEqual(['navn', 'fødsel']);
    expect(ud.linjer[0]).toEqual({ ...navn, fornavne: undefined, bogensNavn: undefined });
    expect('fornavne' in ud.linjer[0] || 'bogensNavn' in ud.linjer[0]).toBe(false);
    expect(ud.kunI).toEqual([{ udgave: U10, faktatype: 'titel', vaerdier: ['Komtesse'] }]);
    expect(v.linjer).toHaveLength(3); // input urørt
  });
  it('notetekst for enighed og uenighed', () => {
    expect(udgaveNoteTekst({ art: 'enig', udgave: U10 })).toBe('✓ også i DAA 1939');
    expect(udgaveNoteTekst({ art: 'skriver', udgave: U10, vaerdier: ['1701', 'ca. 1700'] })).toBe('DAA 1939 skriver: 1701; ca. 1700');
  });
  it('»Kun i …« grupperet pr. udgave i indgangsrækkefølgen', () => {
    const g = grupperKunI([
      { udgave: U20, faktatype: 'dåb', vaerdier: ['a'] },
      { udgave: U10, faktatype: 'titel', vaerdier: ['b'] },
      { udgave: U20, faktatype: 'død', vaerdier: ['c'] },
    ]);
    expect(g.map((x) => [x.udgave.sourceId, x.raekker.map((r) => r.faktatype)])).toEqual([['20', ['dåb', 'død']], ['10', ['titel']]]);
  });
});
