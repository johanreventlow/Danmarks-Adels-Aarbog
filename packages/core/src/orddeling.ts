// #600: orddelinger fra 2018-20-PDF'ens linjeskift står i nogle tekster som en blød bindestreg (U+00AD) efterfulgt af
// et mellemrum eller et enkelt linjeskift: »Christians­ sæde«. Den bløde bindestreg er usynlig, så læseren ser
// »Christians sæde«. Visningen samler ordet igen; data rettes senere (#600, del 2).
//
// Fjerner den bløde bindestreg og vandret luft samt højst ÉT linjeskift efter den. Et afsnitsskift (tom linje) efter
// bindestregen bevares, så afsnitsopdelingen ikke ændres. En blød bindestreg uden luft efter (en ren delingsanvisning)
// fjernes også; den er usynlig og bærer intet indhold.
const BLOED_ORDDELING = /­[ \t]*(?:\r?\n(?![ \t]*\r?\n)[ \t]*)?/g;

export function rensOrddeling(tekst: string): string {
  return tekst.includes('­') ? tekst.replace(BLOED_ORDDELING, '') : tekst;
}
