import { aarSpaend, FORBEHOLD } from './fields';
import { erRelativDato, oploesRelativDato } from './relativeDates';
import { visDato } from './visDato';
import type { AarSpaend, AppPerson, GeoDato, GeoEjerskab, GeoKind } from './types';

function isoAar(dato: string | null): number | null {
  const aar = dato?.match(/^(\d{3,})-\d{2}-\d{2}$/)?.[1];
  return aar == null ? null : Number(aar);
}

function harForbehold(tekst: string | null | undefined): boolean {
  return tekst != null && (tekst.includes('?') || tekst.match(FORBEHOLD) != null);
}

export function begivenhedsSpaend(kind: GeoKind, dato: GeoDato | undefined, person: AppPerson | undefined): AarSpaend | null {
  if (kind === 'fødsel' || kind === 'død') {
    const spaend = kind === 'fødsel' ? person?.foedtSpaend : person?.doedSpaend;
    if (!spaend) return null;
    const [fra, til] = spaend;
    const tekst = kind === 'fødsel' ? person?.foedtTekst : person?.doedTekst;
    return { fra, til, omtrentlig: fra !== til || harForbehold(tekst), relationId: null };
  }
  if (kind === 'estate' || !dato) return null;

  let fra = isoAar(dato.date_min);
  let til = isoAar(dato.date_max);
  if (fra == null && til == null) {
    if (kind === 'vielse' || !dato.date_raw || !erRelativDato(dato.date_raw)) return null;
    const reference = kind === 'dåb' ? person?.foedtTekst : person?.doedTekst;
    // Referencen skrives som på personsiden, så begge steder kan læse »1720 (14. jan.)«.
    const spaend = aarSpaend(oploesRelativDato(dato.date_raw, reference ? visDato(reference) : null, { ikkeFoerReference: true }));
    if (!spaend) return null;
    [fra, til] = spaend;
  }

  const omtrentlig = fra !== til || dato.omstridt || dato.date_qualifier === 'about'
    || dato.date_certainty === 'uncertain' || dato.date_certainty === 'ambiguous'
    || harForbehold(dato.date_raw);
  return { fra, til, omtrentlig, relationId: null };
}

export function ejerskabsSpaend(e: GeoEjerskab, ejer: AppPerson): AarSpaend | null {
  // Startens tidligste og slutningens seneste år. En ukendt start er ejerens fødselsår, en ukendt slutning ejerens
  // dødsår (designet, regel D; også »-1490-†«). Kun når den livsdato mangler, bruges den anden grænse (»senest 1490«),
  // så spændet ikke bliver helt åbent i den ende. Begge veje gør spændet omtrentligt.
  const periode = e.ejerperiode_type != null;
  const startMin = periode ? isoAar(e.ejerperiode_start_min) : null;
  const slutMax = periode ? isoAar(e.ejerperiode_end_max) : null;
  const fra = startMin ?? ejer.foedtSpaend?.[0] ?? (periode ? isoAar(e.ejerperiode_start_max) : null);
  const til = slutMax ?? ejer.doedSpaend?.[1] ?? (periode ? isoAar(e.ejerperiode_end_min) : null);
  if (fra == null && til == null) return null;
  return { fra, til, omtrentlig: startMin == null || slutMax == null, relationId: e.relationId };
}

type Id = string | number;

export function datoRaekkerTilGeoDatoer(
  facts: { id: Id }[],
  konkl: { target_id: Id; valgt_assertion_id: Id | null; status: string | null }[],
  assertions: ({ id: Id } & Omit<GeoDato, 'omstridt'>)[],
): Record<string, GeoDato> {
  const factIds = new Set(facts.map((f) => String(f.id)));
  const datoByAssertionId = new Map(assertions.map(({ id, ...dato }) => [String(id), dato]));
  const datoByFactId = new Map<string, GeoDato>();
  for (const { target_id, valgt_assertion_id, status } of konkl) {
    const factId = String(target_id);
    if (!factIds.has(factId) || valgt_assertion_id == null || (status !== 'afklaret' && status !== 'omstridt')) continue;
    const dato = datoByAssertionId.get(String(valgt_assertion_id));
    if (dato) datoByFactId.set(factId, { ...dato, omstridt: status === 'omstridt' });
  }
  return Object.fromEntries(datoByFactId);
}
