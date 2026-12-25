import { describe, expect, it } from 'vitest';
import { kildefeltTekst, laesereKanSe, redaktionensMaerke, redaktionensTekst, bogensNavnTekst, faktaLinjeVaerdi, faktaTypeNavn, grupperKunI, udgaveNoteTekst, vaerdierMedSted, visningForFoedtISlaegten } from '../faktaVisning';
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
  // #543 (spec 2026-12-02-titel-fornavne-543-design.md): født i slægten med renset navn — det valgte navn vises, bogens
  // tekst står under, og etiketten er »Navn«, når navnet rummer slægtsnavnet (opdigtede navne).
  describe('#543: renset navn for født i slægten', () => {
    const med = { vaerdi: 'Anna Comtesse Holm', valgtNavn: { vaerdi: 'Anna Holm', udgave: U20, medSlaegtsnavn: true } };
    const uden = { vaerdi: 'Erik de Holm', valgtNavn: { vaerdi: 'Erik', udgave: U20, medSlaegtsnavn: false } };
    it('etiket: Navn når navnet rummer slægtsnavnet, ellers Fornavne; kun for navn', () => {
      expect(faktaTypeNavn('navn', { foedtISlaegten: true, medSlaegtsnavn: true })).toBe('Navn');
      expect(faktaTypeNavn('navn', { foedtISlaegten: true, medSlaegtsnavn: false })).toBe('Fornavne');
      expect(faktaTypeNavn('titel', { medSlaegtsnavn: true })).toBe('Titel');
    });
    it('linjens tekst er det valgte navn; bogens tekst står under', () => {
      expect(faktaLinjeVaerdi(uden)).toBe('Erik');
      expect(faktaLinjeVaerdi(med)).toBe('Anna Holm');
      expect(bogensNavnTekst(med)).toBe('DAA 2018-20 skriver: Anna Comtesse Holm');
      expect(bogensNavnTekst({ vaerdi: '', valgtNavn: uden.valgtNavn })).toBeNull();
    });
    it('visningForFoedtISlaegten bevarer valgtNavn; note lig det valgte navn får ikke »(uden fødenavn)«', () => {
      const linje: UdgaveFaktaLinje = { noegle: 'navn:1', faktatype: 'navn', kilder: [], omstridt: false, andre: [], noter: [],
        ...med, fornavne: 'Anna', bogensNavn: { udgave: U20, vaerdi: 'Anna Comtesse Holm' } };
      const ud = visningForFoedtISlaegten({ linjer: [linje], kunI: [] }).linjer[0];
      expect(ud.valgtNavn).toEqual(med.valgtNavn);
      expect('fornavne' in ud || 'bogensNavn' in ud).toBe(false);
      expect(udgaveNoteTekst({ art: 'skriver', udgave: U10, vaerdier: ['Anna Holm'] }, ud)).toBe('DAA 1939 skriver: Anna Holm');
    });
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
  // #731: stednoter og »V · X« (ordlyden er bindende)
  it('notetekst for stednote: med og uden samme dato, og flere steder', () => {
    expect(udgaveNoteTekst({ art: 'sted', udgave: U10, steder: ['Testrup'], sammeDato: true }))
      .toBe('DAA 1939 har samme dato, men angiver stedet: Testrup');
    expect(udgaveNoteTekst({ art: 'sted', udgave: U10, steder: ['Testrup'], sammeDato: false }))
      .toBe('DAA 1939 angiver stedet: Testrup');
    expect(udgaveNoteTekst({ art: 'sted', udgave: U10, steder: ['A', 'B'], sammeDato: true }))
      .toBe('DAA 1939 har samme dato, men angiver stedet: A; B');
  });
  it('»skriver« med steder: »V · X«, værdier uden sted står uændret', () => {
    expect(udgaveNoteTekst({ art: 'skriver', udgave: U10, vaerdier: ['1700', '1701'], steder: ['Prøveholm', null] }))
      .toBe('DAA 1939 skriver: 1700 · Prøveholm; 1701');
    expect(udgaveNoteTekst({ art: 'skriver', udgave: U10, vaerdier: ['1701', 'ca. 1700'] })).toBe('DAA 1939 skriver: 1701; ca. 1700');
  });
  it('»(uden fødenavn)« er uændret, og stedet limes på efter det', () => {
    const delt = { faktatype: 'navn', fornavne: 'Anna' };
    expect(udgaveNoteTekst({ art: 'skriver', udgave: U10, vaerdier: ['anna', 'Anna Sophie'] }, delt))
      .toBe('DAA 1939 skriver: anna (uden fødenavn); Anna Sophie');
    expect(udgaveNoteTekst({ art: 'skriver', udgave: U10, vaerdier: ['anna'], steder: ['Testrup'] }, delt))
      .toBe('DAA 1939 skriver: anna (uden fødenavn) · Testrup');
  });
  it('vaerdierMedSted', () => {
    expect(vaerdierMedSted(['1700', '1701'], ['X', null])).toEqual(['1700 · X', '1701']);
    expect(vaerdierMedSted(['1700', '1701'])).toEqual(['1700', '1701']);
    expect(vaerdierMedSted(['1700'], [null])).toEqual(['1700']);
  });
});

describe('redaktionens oplysning (#552)', () => {
  const kilde = { tekst: 'Kilde: kirkebogen for Eksempelby', vurdering: false };
  it('teksten under bogens ord, med og uden »til«', () => {
    expect(redaktionensTekst({ vaerdi: '1747', kilder: [kilde] })).toBe('Redaktionens oplysning: 1747');
    expect(redaktionensTekst({ vaerdi: 'lensgreve', ved: 'greve', kilder: [kilde] })).toBe('Redaktionens oplysning til »greve«: lensgreve');
  });
  it('mærket på en linje, der selv er redaktionens: foran den første kilde', () => {
    expect(redaktionensMaerke([kilde, { tekst: 'jf. DAA 1939', vurdering: true }])).toEqual([
      { tekst: 'Redaktionens oplysning. Kilde: kirkebogen for Eksempelby', vurdering: false },
      { tekst: 'jf. DAA 1939', vurdering: true },
    ]);
  });
  it('mærke_uden_punktum: uden kilde står mærket alene', () => {
    expect(redaktionensMaerke([])).toEqual([{ tekst: 'Redaktionens oplysning', vurdering: false }]);
  });
  it('to_tekster_ved_kildefelt', () => {
    expect(kildefeltTekst({ faktatype: 'død', kilde: 'anden' })).toBe('Læserne ser kilden, når oplysningen står som redaktionens');
    expect(kildefeltTekst({ faktatype: 'død', kilde: 'vurdering' })).toBe('Læserne ser kilden, når oplysningen står som redaktionens');
    expect(kildefeltTekst({ faktatype: 'død', kilde: 'ingen' })).toBe('Læserne ser oplysningen. Noten vises ikke på siden — skriv intet fortroligt.');
  });
  it('laesereKanSe: levende, private og ikke-publicerede kan ikke ses, og en ukendt levende-status er ikke »kan ses«', () => {
    const p = { levende: false, privat: null, staged: null };
    expect(laesereKanSe(p)).toBe(true);
    expect(laesereKanSe({ ...p, privat: false, staged: false })).toBe(true);
    for (const over of [{ levende: true }, { levende: null }, { privat: true }, { staged: true }]) expect(laesereKanSe({ ...p, ...over })).toBe(false);
    expect(laesereKanSe(null)).toBe(false);
  });
  it('advarslen gentages ikke, når den står i feltets etiket', () => {
    expect(kildefeltTekst({ faktatype: 'død', kilde: 'ingen', etiketAdvarer: true })).toBe('Læserne ser oplysningen. Noten vises ikke på siden.');
    expect(kildefeltTekst({ faktatype: 'navn', kilde: 'ingen', etiketAdvarer: true })).toBe('Noten vises ikke på siden.');
  });
  it('kildefeltet lover ikke et mærke, hvor læserne ikke ser et', () => {
    for (const faktatype of ['navn', 'fødenavn', 'tilnavn']) {
      for (const kilde of ['ingen', 'anden', 'vurdering'] as const) expect(kildefeltTekst({ faktatype, kilde })).toBe('Noten vises ikke på siden — skriv intet fortroligt.');
    }
    expect(kildefeltTekst({ faktatype: 'død', kilde: 'bogens-ord' })).toBe('Noten vises ikke på siden — skriv intet fortroligt.');
    expect(kildefeltTekst({ faktatype: 'død', kilde: 'anden', skjult: true })).toBe('Noten vises ikke på siden — skriv intet fortroligt.');
    // stamtræet viser den bundne bog ved »forældre ukendt«, hvis ord det end er
    expect(kildefeltTekst({ faktatype: 'forældre_ukendt', kilde: 'bogens-ord' })).toBe('Læserne ser kilden, når oplysningen står som redaktionens');
  });
  it('født i slægten bevarer redaktionens felter på linjer og »Kun i …«', () => {
    const l: UdgaveFaktaLinje = { noegle: '1', faktatype: 'død', vaerdi: '1741', kilder: [], omstridt: false, andre: [], noter: [],
      redaktionens: [{ vaerdi: '1747', kilder: [kilde] }], erRedaktionens: [kilde] };
    const k = { udgave: U10, faktatype: 'dåb', vaerdier: ['1701'], redaktionens: [{ vaerdi: '1702', kilder: [kilde] }] };
    expect(visningForFoedtISlaegten({ linjer: [l], kunI: [k] })).toEqual({ linjer: [l], kunI: [k] });
  });
});
