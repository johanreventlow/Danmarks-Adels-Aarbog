// Ensartet skrivemåde for datoer i faktafelterne: »3 Juni 1977«, »03 JUN 1977« og »03.06.1977« bliver alle til
// »3. juni 1977«. Konservativt: kun skrivemåden ændres, aldrig indholdet. Kan teksten ikke læses sikkert, vises den
// ordret (kun mellemrum og linjeskift samles). Relative imports og ingen Date: filen indgår i Edge-funktionens graf,
// og en tidszone må aldrig kunne flytte dagen.
import { MAANED_KORT, maanedNummer } from './factEquality';
import { gyldigDag } from './relativeDates';

// Et livsdatotegn siger det samme som feltets etiket og udelades, når datoen forstås. Kun ét: står der to (»*†«),
// ved vi ikke, hvad datoen gælder.
const TEGN = /^[*†⚭]\s*/u;

// Kildens forbehold oversættes, men fjernes aldrig. Lange former står før korte, og »o« kræver punktum.
const LEDENDE_FORBEHOLD = /^(?:(omkring|omkr|circa|ca|abt|efter|eft|aft|bef|før|senest|tidligst)(?!\p{L})\.?|(o)\.)\s*/iu;
const FORBEHOLD_VIST: Record<string, string> = {
  abt: 'ca.', ca: 'ca.', circa: 'ca.', omkr: 'ca.', omkring: 'ca.', o: 'ca.',
  aft: 'efter', eft: 'efter', efter: 'efter', bef: 'før', før: 'før', senest: 'senest', tidligst: 'tidligst',
};

// Dag, måned og år hver for sig; null, når måneden er ukendt, eller dagen ikke findes i kalenderen. Uden år gælder
// skudårets kalender, for 29. februar kan være rigtig.
function dato(dag: string | null, maaned: string | number | null, aar: string | null): string | null {
  if (maaned == null) return aar;
  const m = typeof maaned === 'number' ? maaned : maanedNummer(maaned);
  if (m == null || m < 1 || m > 12) return null;
  if (dag == null) return `${MAANED_KORT[m - 1]} ${aar}`;
  if (!gyldigDag(aar == null ? 4 : Number(aar), m, Number(dag))) return null;
  return `${Number(dag)}. ${MAANED_KORT[m - 1]}${aar == null ? '' : ` ${aar}`}`;
}

const KERNER: readonly [RegExp, (m: RegExpExecArray) => string | null][] = [
  [/^(\d{1,2})\.? ?(\p{L}+)\.? ?(\d{4})$/u, (m) => dato(m[1], m[2], m[3])],
  [/^(\d{2})\.(\d{2})\.(\d{4})$/u, (m) => dato(m[1], Number(m[2]), m[3])],
  [/^(\d{4}) ?\( ?(\d{1,2})\.? ?(\p{L}+)\.? ?\)$/u, (m) => dato(m[2], m[3], m[1])],
  [/^(\d{4}) ?\( ?(\p{L}+)\.? ?\)$/u, (m) => dato(null, m[2], m[1])],
  [/^(\p{L}+)\.? ?(\d{4})$/u, (m) => dato(null, m[1], m[2])],
  [/^(\d{4})$/u, (m) => dato(null, null, m[1])],
  [/^(\d{1,2})\.? ?(\p{L}+)\.?$/u, (m) => dato(m[1], m[2], null)],
];

function helDato(tekst: string): string | null {
  const f = LEDENDE_FORBEHOLD.exec(tekst);
  // »iu« lader fx »ſ« passe til »s«, så mønstret kan fange et ord, tabellen ikke kender; så vises teksten ordret.
  const forbehold = f ? FORBEHOLD_VIST[(f[1] ?? f[2]).toLowerCase()] : null;
  if (f && !forbehold) return null;
  const kerne = f ? tekst.slice(f[0].length) : tekst;
  for (const [moenster, byg] of KERNER) {
    const m = moenster.exec(kerne);
    const vist = m ? byg(m) : null;
    if (vist != null) return forbehold ? `${forbehold} ${vist}` : vist;
  }
  return null;
}

// Inde i løbende tekst rettes kun »dag måned år«. Står der et spænd, en skråstreg eller et spørgsmålstegn op ad
// datoen, er den ikke entydig, og den røres ikke.
const INDE = /(\d{1,2})\.? ?(\p{L}+)\.? ?(\d{4})/gu;
const SPAEND_FORAN = /[\d/\-–—]\s*$/u;
const USIKKER_EFTER = /^\s*(?:\(\s*\?|[?/\-–—\d])/u;

export function visDato(raw: string): string {
  const tekst = raw.replace(/\s+/g, ' ').trim();
  return (
    helDato(tekst.replace(TEGN, '')) ??
    tekst.replace(INDE, (fund: string, d: string, maaned: string, aar: string, start: number) => {
      if (SPAEND_FORAN.test(tekst.slice(0, start)) || USIKKER_EFTER.test(tekst.slice(start + fund.length))) return fund;
      return dato(d, maaned, aar) ?? fund;
    })
  );
}
