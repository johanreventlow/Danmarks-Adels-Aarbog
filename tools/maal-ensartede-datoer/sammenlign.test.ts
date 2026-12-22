// Alle navne, datoer og kilder her er opdigtede.
import { describe, expect, it } from 'vitest';
import { medlemsForskel, sammenlignVisninger, tekstAendret, type Fund, type Visning } from './sammenlign';

type Linje = Visning['linjer'][number];
const UDG = { sourceId: 'u1', label: 'Udgave A', aar: 1900 };

const kilde = (ref: string) => ({ kind: 'bundet' as const, label: `Udgave A · ${ref}`, recordRef: ref });
const linje = (ids: string, vaerdi: string, mere: Partial<Linje> = {}): Linje => ({
  noegle: `fødsel:${ids}`, faktatype: 'fødsel', vaerdi, omstridt: false, andre: [], noter: [],
  kilder: ids.split('+').map(kilde), ...mere,
});
const visning = (linjer: Linje[], kunI: Visning['kunI'] = []): Visning => ({ linjer, kunI });
const enig = [{ art: 'enig' as const, udgave: UDG }];

const relativ = (v: string) => v.includes('s.å.');
const forskel = (a: Visning, b: Visning, relativeFakta: string[] = []) =>
  sammenlignVisninger(a, b, { erRelativFoer: relativ, erRelativEfter: relativ, relativeFakta: new Set(relativeFakta) });
const uventede = (f: { fund: Fund[] }) => f.fund.filter((x) => !x.tilsigtet).map((x) => x.art);

describe('sammenlignVisninger', () => {
  it('ren omskrivning giver ingen forskel, men tjekker værdien', () => {
    const r = forskel(visning([linje('1', '3 Juni 1601')]), visning([linje('1', '3. juni 1601')]));
    expect(r).toEqual({ fund: [], tjekket: 1 });
  });

  it.each<[string, Visning, Visning, string]>([
    ['tabt ✓', visning([linje('1', '1601', { noter: enig })]), visning([linje('1', '1601')]), '✓ mistet'],
    ['✓ blevet til stednote', visning([linje('1', '1601', { noter: enig })]),
      visning([linje('1', '1601', { noter: [{ art: 'sted', udgave: UDG, steder: ['X'], sammeDato: true }] })]), '✓ blevet til stednote'],
    ['tabt sted', visning([linje('1', '1601', { sted: 'X Kirke' })]), visning([linje('1', '1601')]), 'd: linje viste et sted, men gør ikke efter'],
    ['tabt linje', visning([linje('1', '1601'), linje('2', '1602')]), visning([linje('1', '1601')]), 'faktum forsvundet fra linjerne'],
    ['ny linje', visning([linje('1', '1601')]), visning([linje('1', '1601'), linje('2', '1602')]), 'faktum nyt på linjerne'],
    ['tabt kilde', visning([linje('1', '1601', { kilder: [kilde('a'), kilde('b')] })]),
      visning([linje('1', '1601', { kilder: [kilde('a')] })]), 'tabt kilde'],
    ['tabt ord', visning([linje('1', 'døbt 3 Juni 1601 i X Kirke')]), visning([linje('1', 'døbt 3. juni 1601 i Kirke')]), 'linjeværdi: tekst uden for datoen ændret'],
    ['ændret dag', visning([linje('1', '3 Juni 1601')]), visning([linje('1', '4. juni 1601')]), 'linjeværdi: dato ændret'],
    ['ny »skriver«', visning([linje('1', '1601')]),
      visning([linje('1', '1601', { noter: [{ art: 'skriver', udgave: UDG, vaerdier: ['1602'] }] })]), '»skriver« ny'],
    ['»skriver« væk uden ✓', visning([linje('1', '1601', { noter: [{ art: 'skriver', udgave: UDG, vaerdier: ['1602'] }] })]),
      visning([linje('1', '1601')]), '»skriver« væk'],
    ['ny »Kun i …«', visning([]), visning([], [{ udgave: UDG, faktatype: 'død', vaerdier: ['1650'] }]), '»Kun i« ny'],
    ['»Kun i …« væk', visning([], [{ udgave: UDG, faktatype: 'død', vaerdier: ['1650'] }]), visning([]), '»Kun i« væk'],
    ['uforklaret relativ dato', visning([linje('1', 's.å.')]), visning([linje('1', '1601')]), 'linjeværdi: relativ dato uden forklaring'],
  ])('%s er en uventet forskel', (_navn, a, b, art) => {
    expect(uventede(forskel(a, b))).toContain(art);
  });

  const toLinjer = visning([
    linje('1', '3 Juni 1601', { noter: [{ art: 'skriver', udgave: UDG, vaerdier: ['03.06.1601'] }] }),
    linje('2', '03.06.1601', { noter: [{ art: 'skriver', udgave: UDG, vaerdier: ['3 Juni 1601'] }] }),
  ]);

  it('sammenlagt linje med begge facts og deres kilder er tilsigtet', () => {
    const r = forskel(toLinjer, visning([linje('1+2', '3. juni 1601', { noter: enig })]));
    expect(uventede(r)).toEqual([]);
    expect(r.fund.filter((f) => f.art === 'linjer lagt sammen').map((f) => f.tilsigtet)).toEqual(['sammenlagt linje']);
    expect(r.fund.filter((f) => f.art === '»skriver« væk').map((f) => f.tilsigtet)).toEqual(['»skriver« afløst af ✓', '»skriver« afløst af ✓']);
  });

  describe('nyt ✓', () => {
    const skriver = (v: string) => visning([linje('1', '3. maj 1730', { noter: [{ art: 'skriver', udgave: UDG, vaerdier: [v] }] })]);
    const medEnig = visning([linje('1', '3. maj 1730', { noter: enig })]);

    it('er tilsigtet, når udgavens »skriver« havde samme dato og tekst', () => {
      const r = forskel(skriver('3 Maj 1730'), medEnig);
      expect(uventede(r)).toEqual([]);
      expect(r.fund.map((f) => [f.art, f.tilsigtet])).toEqual([['✓ nyt', '»skriver« afløst af ✓'], ['»skriver« væk', '»skriver« afløst af ✓']]);
    });

    it.each([
      ['en anden dag', '4 Maj 1730'],
      ['et forbehold', 'ca. 3 Maj 1730'],
      ['et ekstra ord', '3 Maj 1730 i X Kirke'],
    ])('er uventet, når »skriver« havde %s', (_navn, v) => {
      expect(uventede(forskel(skriver(v), medEnig))).toEqual(['✓ nyt', '»skriver« væk']);
    });

    it('er uventet, når blot én af flere »skriver«-værdier afviger', () => {
      const a = visning([linje('1', '3. maj 1730', { noter: [{ art: 'skriver', udgave: UDG, vaerdier: ['3 Maj 1730', '4 Maj 1730'] }] })]);
      expect(uventede(forskel(a, medEnig))).toEqual(['✓ nyt', '»skriver« væk']);
    });

    it('er uventet uden en tidligere »skriver«', () => {
      expect(uventede(forskel(visning([linje('1', '3. maj 1730')]), medEnig))).toEqual(['✓ nyt']);
    });
  });

  it('sammenlægning, der taber en kilde, er uventet', () => {
    const r = forskel(toLinjer, visning([linje('1+2', '3. juni 1601', { noter: enig, kilder: [kilde('1')] })]));
    expect(uventede(r)).toContain('tabt kilde');
    expect(uventede(r)).toContain('linjer lagt sammen');
    expect(uventede(r)).toContain('linjeregnskab');
  });

  it('sammenlægning, der taber tekst, er uventet', () => {
    const r = forskel(
      visning([linje('1', '3 Juni 1601 i X Kirke'), linje('2', '03.06.1601')]),
      visning([linje('1+2', '3. juni 1601')]),
    );
    expect(uventede(r)).toContain('linjer lagt sammen');
  });

  it('følge af en forklaret relativ dato er tilsigtet', () => {
    const r = forskel(visning([linje('1', 's.å.', { noter: enig })]), visning([linje('1', '1601')]), ['1']);
    expect(uventede(r)).toEqual([]);
    expect(r.fund.map((f) => f.tilsigtet)).toContain('relativ dato');
  });

  it('en relativ dato undskylder ikke en tabt kilde', () => {
    const r = forskel(visning([linje('1', 's.å.')]), visning([linje('1', '1601', { kilder: [] })]), ['1']);
    expect(uventede(r)).toEqual(['tabt kilde']);
  });
});

describe('tekstAendret', () => {
  it('et tabt ord tæller, også når resten står i samme rækkefølge', () => {
    expect(tekstAendret('døbt 3 Juni 1601 i X Kirke', 'døbt 3. juni 1601 i Kirke')).toBe(true);
  });

  it('en datoomskrivning og et udeladt, gentaget datofelt tæller ikke', () => {
    expect(tekstAendret('døbt 3 Juni 1601, 3 JUN 1601', 'døbt 3. juni 1601')).toBe(false);
    expect(tekstAendret('ABT 1667', 'ca. 1667')).toBe(false);
  });
});

describe('medlemsForskel', () => {
  it('foreningen af medlemmerne svarer til rækkerne', () => {
    expect(medlemsForskel(['1', '2', '3'], [['1', '2'], ['3']])).toEqual({ mangler: [], fremmede: [] });
  });

  it('en række uden person og et medlem uden række meldes', () => {
    expect(medlemsForskel(['1', '2', '3'], [['1'], ['3', '4']])).toEqual({ mangler: ['2'], fremmede: ['4'] });
  });
});
