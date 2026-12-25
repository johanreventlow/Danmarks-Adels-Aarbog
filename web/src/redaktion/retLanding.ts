// Hvor lander »Ret« fra læsersiden (#552, etape 2d)? Ren beslutning ud fra det hentede: hvilken udgave, og hvilke linjer.
import type { UdgaveFaktaInput } from '@daa/core';
import type { PersonRelation } from '../data/redaktionRead';
import type { RetMaal as Adresse } from '../data/retAdresse';
import { embedeLinjer, godsRaekker } from './Forhold';
import { linjeNavne, redaktionsLinjer, tilRettelse } from './LinjeListe';
import { rettemaalMedEvidens, type Samlet } from './samletData';

/** Formularen, der skal åbnes; samme felter som panelets tilstand i SamletPerson. */
export type Aabning =
  | { slags: 'ret'; noegle: string; factIds: string[]; navn: string }
  | { slags: 'retEmbede' | 'retEjerforhold'; relationIds: number[]; navn: string };

/** En linje, adressen kan pege på. `linje`: dens `data-linje`. `aabn` null = den kan ikke rettes her. */
export type Kandidat = { linje: string; tekst: string; ider: string[]; aabn: Aabning | null };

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
  const forhold = (slags: 'retEmbede' | 'retEjerforhold', l: { noegle: string; raekker: PersonRelation[]; kanRettes: boolean }, navn: string): Kandidat => ({
    linje: l.noegle, tekst: navn, ider: l.raekker.map((r) => relation(r.relationId)),
    aabn: l.kanRettes ? { slags, relationIds: l.raekker.map((r) => r.relationId), navn } : null,
  });
  return [
    ...linjer.map(({ l, navn, retNavn }): Kandidat => {
      const t = tilRettelse(l, valgt, udgave !== null);
      const factIds = rettemaalMedEvidens(t, samlet.evidens).map((m) => m.maal.factId);
      return { linje: l.noegle, tekst: `${navn}: ${l.vaerdi}${l.kunI ? ` (${l.kunI.label})` : ''}`, ider: t.maal.map((m) => fakta(m.factId)),
        aabn: factIds.length ? { slags: 'ret', noegle: l.noegle, factIds, navn: retNavn } : null };
    }),
    ...embedeLinjer(relationer).map((l) => forhold('retEmbede', l, l.navn)),
    ...godsRaekker(relationer).map((l) => forhold('retEjerforhold', l, l.navn)),
    ...relationer.filter((r) => r.art === 'event').map((r): Kandidat => (
      { linje: `begivenhed:${r.relationId}`, tekst: 'Historisk begivenhed', ider: [relation(r.relationId)], aabn: null })),
  ];
}

/** Udgaven fra adressen, hvis den viser alt det, id'erne rammer; ellers Samlet. Kun linjer, der kan rettes, spørges der om. */
export function findLanding(maal: Adresse, udgave: string | null, i: (udgave: string | null) => Kandidat[]): Landing {
  const oensket = new Set([...(maal.fakta ?? []).map(fakta), ...(maal.relation ?? []).map(relation)]);
  const ramt = (k: Kandidat[]) => k.filter((x) => x.ider.some((id) => oensket.has(id)));
  const fundne = (k: Kandidat[]) => new Set(k.flatMap((x) => x.ider).filter((id) => oensket.has(id)));
  const samlet = ramt(i(null));
  const egen = udgave === null ? [] : ramt(i(udgave));
  const iEgen = fundne(egen);
  const brugEgen = udgave !== null && (samlet.length === 0 || (iEgen.size > 0 && [...fundne(samlet)].every((id) => iEgen.has(id))));
  const hits = brugEgen ? egen : samlet;
  const kan = hits.filter((k) => k.aabn);
  const valg = kan.length ? kan : hits.slice(0, 1);
  const alleId = fundne(valg);
  const medAlle = valg.filter((k) => [...alleId].every((id) => k.ider.includes(id)));
  return { udgave: brugEgen ? udgave : null, kandidater: valg.length > 1 && medAlle.length ? medAlle : valg };
}
