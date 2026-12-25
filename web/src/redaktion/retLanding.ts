// Hvor lander »Ret« fra læsersiden (#552, etape 2d)? Ren beslutning ud fra det hentede: hvilken udgave, og hvilke linjer.
import type { UdgaveFaktaInput } from '@daa/core';
import type { PersonRelation } from '../data/redaktionRead';
import type { RetMaal as Adresse } from '../data/retAdresse';
import { embedeLinjer, godsRaekker } from './Forhold';
import { LUKKET } from './svar/BedreOplysning';
import { ejerforholdLukket } from './svar/EjerforholdForm';
import { embedeLukket } from './svar/EmbedeForm';
import { linjeNavne, redaktionsLinjer, tilRettelse } from './LinjeListe';
import { rettemaalMedEvidens, type Samlet } from './samletData';

/** Formularen, der skal åbnes; samme felter som panelets tilstand i SamletPerson. */
export type Aabning =
  | { slags: 'ret'; noegle: string; factIds: string[]; navn: string }
  | { slags: 'retEmbede' | 'retEjerforhold'; relationIds: number[]; navn: string };

/** En linje, adressen kan pege på. `linje`: dens `data-linje`. Kan den ikke rettes her, siger `grund` hvorfor, og `gammel`
 *  er personen, den gamle visning kan rette den på (null = heller ikke dér). */
export type Kandidat = { linje: string; tekst: string; ider: string[] }
  & ({ aabn: Aabning } | { aabn: null; grund: string; gammel: string | null });

const IKKE_HER = 'Linjen kan ikke rettes her endnu.';

/** `kandidater` tom = id'erne findes ikke på personen; flere = redaktøren skal vælge. */
export type Landing = { udgave: string | null; kandidater: Kandidat[] };

// Fakta og relationer har hver deres id'er.
const fakta = (id: string) => `f${id}`;
const relation = (id: string | number) => `r${id}`;

/** Sidens linjer i én udgave (null = Samlet). */
export function kandidaterI({ input, samlet, standard, udgave, relationer }: {
  input: UdgaveFaktaInput | null; samlet: Samlet; standard: string | null; udgave: string | null;
  relationer: PersonRelation[]; // udgavens
}): Kandidat[] {
  const valgt = udgave ?? standard;
  const linjer = input ? linjeNavne(input, redaktionsLinjer(input, samlet.egne, valgt, udgave !== null), valgt) : [];
  const forhold = (slags: 'retEmbede' | 'retEjerforhold', l: { noegle: string; raekker: PersonRelation[]; kanRettes: boolean }, navn: string): Kandidat => {
    const faelles = { linje: l.noegle, tekst: navn, ider: l.raekker.map((r) => relation(r.relationId)) };
    if (l.kanRettes) return { ...faelles, aabn: { slags, relationIds: l.raekker.map((r) => r.relationId), navn } };
    const [foerste] = l.raekker;
    return { ...faelles, aabn: null, grund: (slags === 'retEmbede' ? embedeLukket(foerste) : ejerforholdLukket(foerste)) ?? IKKE_HER,
      gammel: l.raekker.every((r) => r.ikkeGods) ? null : foerste.personId };
  };
  return [
    ...linjer.map(({ l, navn, retNavn }): Kandidat => {
      const t = tilRettelse(l, valgt, udgave !== null);
      const factIds = rettemaalMedEvidens(t, samlet.evidens).map((m) => m.maal.factId);
      const faelles = { linje: l.noegle, tekst: `${navn}: ${l.vaerdi}${l.kunI ? ` (${l.kunI.label})` : ''}`, ider: t.maal.map((m) => fakta(m.factId)) };
      if (factIds.length) return { ...faelles, aabn: { slags: 'ret', noegle: l.noegle, factIds, navn: retNavn } };
      const spaerret = l.spaerret ?? t.maal.find((m) => m.spaerret)?.spaerret;
      return { ...faelles, aabn: null, grund: spaerret ? LUKKET[spaerret][0] : IKKE_HER, gammel: t.maal[0]?.personId ?? null };
    }),
    ...embedeLinjer(relationer).map((l) => forhold('retEmbede', l, l.navn)),
    ...godsRaekker(relationer).map((l) => forhold('retEjerforhold', l, l.navn)),
    ...relationer.filter((r) => r.art === 'event').map((r): Kandidat => (
      { linje: `begivenhed:${r.relationId}`, tekst: 'Historisk begivenhed', ider: [relation(r.relationId)], aabn: null, grund: IKKE_HER, gammel: r.personId })),
  ];
}

/** Udgaven fra adressen, hvis den viser alt det, id'erne rammer; ellers Samlet. Låste linjer er med. */
export function findLanding(maal: Adresse, udgave: string | null, i: (udgave: string | null) => Kandidat[]): Landing {
  const oensket = new Set([...(maal.fakta ?? []).map(fakta), ...(maal.relation ?? []).map(relation)]);
  const ramt = (k: Kandidat[]) => k.filter((x) => x.ider.some((id) => oensket.has(id)));
  const fundne = (k: Kandidat[]) => new Set(k.flatMap((x) => x.ider).filter((id) => oensket.has(id)));
  const samlet = ramt(i(null));
  const egen = udgave === null ? [] : ramt(i(udgave));
  const iEgen = fundne(egen);
  const brugEgen = udgave !== null && (samlet.length === 0 || (iEgen.size > 0 && [...fundne(samlet)].every((id) => iEgen.has(id))));
  const hits = brugEgen ? egen : samlet;
  const alleId = fundne(hits);
  const medAlle = hits.filter((k) => [...alleId].every((id) => k.ider.includes(id)));
  return { udgave: brugEgen ? udgave : null, kandidater: hits.length > 1 && medAlle.length ? medAlle : hits };
}
