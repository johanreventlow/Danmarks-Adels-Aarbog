export const STANDARD_SLAEGT = 'reventlow';

export type Slaegt = {
  slug: string;
  navn: string;
  tilgaengelig?: boolean;
  udgave?: string;
};

// I denne fase deler mobilens læserdata ét datasæt. Listen erstattes af slægtsdata i fase 4.
// Kun slægter, der er i appen; ingen pladsholdere for kommende udtræk (projektejeren 5/12).
export const SLAEGTER: readonly Slaegt[] = [
  {
    slug: STANDARD_SLAEGT, navn: 'Reventlow', tilgaengelig: true, udgave: 'DAA 2018-20',
  },
];

export function findSlaegt(slug: string): Slaegt | undefined {
  return SLAEGTER.find((slaegt) => slaegt.slug === slug && slaegt.tilgaengelig);
}
