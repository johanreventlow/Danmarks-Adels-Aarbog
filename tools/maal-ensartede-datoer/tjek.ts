// Uafhængigt tjek af omskrivningen »kilde → vist« (spec 2026-12-21-ensartede-datoer-design.md, færdigbevis 3).
// Egen datolæsning: importerer hverken visDato, maanedNummer eller ocrKvalitet, så en fejl i dem ikke kan skjule sig.
//
// Kravet, begge strenge læst med samme læser:
//  - samme MÆNGDE af årstal, måneder, dage (alle 1-2-cifrede tal) og forbehold (ca./efter/før/senest/tidligst);
//  - samme antal »?«;
//  - ikke flere årstal og ikke flere datoer end før (færre er i orden: et datofelt, der står i teksten, udelades);
//  - samme mængde af datoer (dag, måned, år), så to datoer ikke kan bytte dag eller måned.

const MAANED_ORD: Record<string, number> = {};
[
  ['jan', 'januar', 'january'], ['feb', 'febr', 'februar', 'february'], ['mar', 'mart', 'marts', 'march'], ['apr', 'april'],
  ['maj', 'mai', 'may'], ['jun', 'juni', 'june'], ['jul', 'juli', 'july'], ['aug', 'august'],
  ['sep', 'sept', 'septbr', 'september'], ['okt', 'oct', 'oktbr', 'octbr', 'oktober', 'october'],
  ['nov', 'novbr', 'november'], ['dec', 'decbr', 'december'],
].forEach((former, i) => former.forEach((f) => { MAANED_ORD[f] = i + 1; }));

const maaned = (ord: string): number | null => MAANED_ORD[ord.toLowerCase()] ?? null;

const FORBEHOLD = /(?<![\p{L}])(o\.|(?:ca|abt|circa|omkring|omkr|efter|eft|aft|før|bef|senest|tidligst)(?![\p{L}]))/giu;
const KLASSE: Record<string, string> = {
  'o.': 'ca.', ca: 'ca.', abt: 'ca.', circa: 'ca.', omkring: 'ca.', omkr: 'ca.',
  efter: 'efter', eft: 'efter', aft: 'efter', 'før': 'før', bef: 'før', senest: 'senest', tidligst: 'tidligst',
};

type Laest = {
  aar: string[]; maaneder: Set<number>; dage: Set<number>; forbehold: Set<string>; datoer: string[]; spoergsmaal: number;
};

export function laes(tekst: string): Laest {
  // Linjeskift og dobbelte mellemrum er skrivemåde (spec »Hele teksten er en dato«): »3 Juni⏎1700« er én dato.
  tekst = tekst.replace(/\s+/g, ' ');
  const datoer: string[] = [];
  const maaneder = new Set<number>();
  const dato = (d: string | undefined, m: number, aar: string) => {
    maaneder.add(m);
    datoer.push(`${d == null ? '-' : Number(d)}.${m}.${aar}`);
  };
  // Hvert mønster fjerner det, det har læst, så en dato kun tælles én gang (»3 juni 1700« er ikke også »juni 1700«).
  let rest = tekst.replace(/(?<!\d)(\d{1,2})\.(\d{1,2})\.(\d{4})(?!\d)/g, (_f, d: string, m: string, a: string) => {
    dato(d, Number(m), a);
    return ` ${d} ${a} `;
  });
  const tal = rest;
  rest = rest.replace(/(?<!\d)(\d{4}) ?\( ?(?:(\d{1,2})\.? ?)?(\p{L}+)\.? ?\)/gu, (f, a: string, d: string | undefined, ord: string) => {
    const m = maaned(ord);
    if (m == null) return f;
    dato(d, m, a);
    return ' ';
  });
  rest = rest.replace(/(?<![\d\p{L}])(\d{1,2})\.? ?(\p{L}+)\.? ?(\d{4})(?!\d)/gu, (f, d: string, ord: string, a: string) => {
    const m = maaned(ord);
    if (m == null) return f;
    dato(d, m, a);
    return ' ';
  });
  rest = rest.replace(/(?<![\p{L}])(\p{L}+)\.? ?(\d{4})(?!\d)/gu, (f, ord: string, a: string) => {
    const m = maaned(ord);
    if (m == null) return f;
    dato(undefined, m, a);
    return ' ';
  });
  // måneder uden år (»3. juni«, »juni s.å.«)
  for (const x of rest.matchAll(/\p{L}+/gu)) {
    const m = maaned(x[0]);
    if (m != null) maaneder.add(m);
  }
  return {
    aar: tal.match(/(?<!\d)\d{3,4}(?!\d)/g) ?? [],
    maaneder,
    dage: new Set((tal.match(/(?<!\d)\d{1,2}(?!\d)/g) ?? []).map(Number)),
    forbehold: new Set([...tekst.matchAll(FORBEHOLD)].map((x) => KLASSE[x[1].toLowerCase()])),
    datoer,
    spoergsmaal: tekst.split('?').length - 1,
  };
}

const ensMaengde = <T>(a: Iterable<T>, b: Iterable<T>): boolean => {
  const x = new Set(a), y = new Set(b);
  return x.size === y.size && [...x].every((v) => y.has(v));
};

// Tom liste = i orden. `kunAarOgForbehold`: korte leveår for sammenlagte personer, hvor dag og måned udelades med vilje.
export function tjekVist(kilde: string, vist: string, valg: { kunAarOgForbehold?: boolean } = {}): string[] {
  const k = laes(kilde), v = laes(vist);
  const fejl: string[] = [];
  if (!ensMaengde(k.aar, v.aar)) fejl.push('årstal');
  if (!ensMaengde(k.forbehold, v.forbehold)) fejl.push('forbehold');
  if (v.aar.length > k.aar.length) fejl.push('flere årstal');
  if (valg.kunAarOgForbehold) return fejl;
  if (!ensMaengde(k.maaneder, v.maaneder)) fejl.push('måneder');
  if (!ensMaengde(k.dage, v.dage)) fejl.push('dage');
  if (k.spoergsmaal !== v.spoergsmaal) fejl.push('spørgsmålstegn');
  if (v.datoer.length > k.datoer.length) fejl.push('flere datoer');
  if (!ensMaengde(k.datoer, v.datoer)) fejl.push('datoer');
  return fejl;
}

// Det, tjekket ovenfor ikke ser: ordene uden for datoerne og tegnene mellem dem (skråstreg og streger). Månedsord,
// forbehold og al øvrig tegnsætning udelades, for de er netop skrivemåden.
export function andreOrdOgTegn(tekst: string): string[] {
  return (tekst.replace(FORBEHOLD, ' ').match(/\p{L}+|[/\-–—]/gu) ?? []).filter((t) => maaned(t) == null);
}
