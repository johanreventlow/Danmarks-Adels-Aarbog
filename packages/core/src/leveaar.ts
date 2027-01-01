// Leveårene ved navnet for en gruppe rækker (én pr. trykt udgave): reglen, læserne ser gennem collapseSameAs.
// Redaktionens forudsigelse står i leveaarGruppe.ts, så siden ikke henter den ved start.
import { fmtVisningsAar, kortLivsdatoEllerAar } from './fields';

type Datoer = {
  born: number | null;
  died: number | null;
  foedtTekst?: string | null;
  doedTekst?: string | null;
  floruit?: string | null;
  udgaveAar?: number | null; // bogens årstal; null = ukendt
};

// Leveårene ved navnet er ÉN udgaves udsagn (projektejeren 2026-11-24): den første post i coalesce-rækkefølgen
// (kanonisk først), der siger noget om datoerne — fødsel, død eller floruit. Felterne flettes ikke enkeltvis; ellers
// fik Siwert (id 97) »* 1500« fra én 1939-dublet og »† 1575« fra en anden, mens 2018-20 kun skriver »† efter 1575«.
// Den kanoniske kan være personens egen post i en ældre bog (sammeSomRetning, R39-20). Har en nyere bog en fødsel eller
// død, tages årene derfra. Ældre udgavers datoer står fortsat på personsiden (»Kun i DAA 1939«).
const harFoedselEllerDoed = (p: Datoer): boolean =>
  p.born != null || p.died != null || Boolean(p.foedtTekst) || Boolean(p.doedTekst);
const harDatoUdsagn = (p: Datoer): boolean => harFoedselEllerDoed(p) || Boolean(p.floruit);

// Posten, årene tages fra. `ordnede` står i coalesce-rækkefølge, den kanoniske først; siger ingen noget, vælges den.
// En post uden kendt bogår kan hverken overhale eller overhales.
export const vaelgDatoKilde = <T extends Datoer>(ordnede: T[]): T =>
  ordnede.filter(harFoedselEllerDoed).reduce(
    (valgt, p) => (p.udgaveAar != null && valgt.udgaveAar != null && p.udgaveAar > valgt.udgaveAar ? p : valgt),
    ordnede.find(harDatoUdsagn) ?? ordnede[0],
  );

// Årstal med bogens forbehold (kortLivsdato). Mangler bogens tekst (ældre fixtures), bruges tallet; en side uden
// årstal beholder bogens tekst (»† lille«, »† ung«).
export const vistFoedt = (p: Datoer): string | null => kortLivsdatoEllerAar(p.foedtTekst, p.born);
export const vistDoed = (p: Datoer): string | null => kortLivsdatoEllerAar(p.doedTekst, p.died);

// Visningsår for den valgte post, via samme formatter som loaderen.
export const visningsAarFor = (p: Datoer): string => fmtVisningsAar(vistFoedt(p), vistDoed(p), p.floruit ?? null);
