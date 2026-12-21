// En persons årstal ud fra visningsfelterne (person.visning_foedt/visning_doed, rå datotekst). Én kilde for web-modellen
// og forside-filens Vercel-funktion (#607 pkt 1c): filen udelader personer, der aldrig kan komme på forsiden, og skal
// derfor læse datoerne præcis som browseren. Ingen importer uden for denne pakkes egne filer (Edge-bundtet tager den
// med relativ sti; web/src/data/forside/__tests__/edgeImporter.test.ts).
import { aarSpaend, parseYear } from './fields';
import { oploesRelativDato } from './relativeDates';

export type LivsdatoFelter = {
  born: number | null;
  died: number | null;
  foedtSpaend: [number, number] | null;
  doedSpaend: [number, number] | null;
  foedtTekst: string | null;
  doedTekst: string | null;
};

export function livsdatoFelter(visningFoedt: string | null | undefined, visningDoed: string | null | undefined): LivsdatoFelter {
  return {
    born: parseYear(visningFoedt),
    died: parseYear(visningDoed),
    foedtSpaend: aarSpaend(visningFoedt),
    // »† s.å.« opløses mod fødslen, så et barn, der døde samme år, ikke får et åbent dødsår.
    doedSpaend: aarSpaend(visningDoed == null ? null : oploesRelativDato(visningDoed, visningFoedt ?? null) ?? visningDoed),
    foedtTekst: visningFoedt ?? null,
    doedTekst: visningDoed ?? null,
  };
}
