import type { ImageSourcePropType } from 'react-native';

const STANDARD_SLAEGT = 'reventlow';

// vaaben: slægtens våben som filer i appen, samme tegning som web (web/src/data/nav.ts, web/public/vaaben/).
// stor er tegningen på slægtens side, maerke den brunlige lille gengivelse (topbjælken, Dine slægter).
// Bevidst ikke databasens første coat_of_arms: de rækker er linjernes våben, ikke hele slægtens.
export type SlaegtsVaaben = { stor: ImageSourcePropType; maerke: ImageSourcePropType };

export type Slaegt = {
  slug: string;
  navn: string;
  tilgaengelig?: boolean;
  udgave?: string;
  vaaben?: SlaegtsVaaben;
};

// I denne fase deler mobilens læserdata ét datasæt. Listen erstattes af slægtsdata i fase 4.
// Kun slægter, der er i appen; ingen pladsholdere for kommende udtræk (projektejeren 5/12).
export const SLAEGTER: readonly Slaegt[] = [
  {
    slug: STANDARD_SLAEGT, navn: 'Reventlow', tilgaengelig: true, udgave: 'DAA 2018-20',
    vaaben: {
      stor: require('../../assets/vaaben/reventlow-krone.png'),
      maerke: require('../../assets/vaaben/reventlow-krone-sepia.png'),
    },
  },
];

export function findSlaegt(slug: string): Slaegt | undefined {
  return SLAEGTER.find((slaegt) => slaegt.slug === slug && slaegt.tilgaengelig);
}
