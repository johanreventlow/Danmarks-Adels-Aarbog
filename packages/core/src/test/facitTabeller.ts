import type { FamilierSvar, PersonerSvar } from '../slaegtSamlet';
import type { Raekke } from './attrapBase';

export type FacitRaekker = Omit<PersonerSvar & FamilierSvar, 'version'>
  & Record<'linjer' | 'skemaer' | 'skemaindgange' | 'skemalinjer' | 'kilder' | 'koordinater', object[]>;

// Facitfilens rækker (`fuld` i tests/fixtures/person-kreds-622.json) lagt tilbage i de tabeller, de kommer fra. Fælles for web og mobil.
export function facitTabeller(fuld: FacitRaekker): Record<string, Raekke[]> {
  const evidens = [['skilsmisser', 'family', 'skilsmisse'], ['foedenavne', 'person', 'fødenavn'], ['adelsnavne', 'lineage', 'adelsnavn'],
    ['foraeldre_ukendt', 'person', 'forældre_ukendt']] as const;
  const relationer: Raekke[] = [
    ...fuld.samme_som.map((k, i) => ({ id: 1000 + i, subjekt_id: k.alias, objekt_id: k.canonical, rolle: 'samme_som' })),
    ...fuld.postmarkeringer.map((r, i) => ({ id: 2000 + i, ...r })),
  ].map((r) => ({ ...r, subjekt_type: 'person', objekt_type: 'person' }));
  return {
    person: fuld.personer, family_member: fuld.familiemedlemmer, family: (fuld.ugifte_familier ?? []).map((id) => ({ id, type: 'ugift union' })), lineage: fuld.linjer as Raekke[], lineage_scheme: fuld.skemaer as Raekke[], lineage_scheme_entry: fuld.skemaindgange as Raekke[],
    lineage_scheme_entry_lineage: fuld.skemalinjer as Raekke[], source: fuld.kilder as Raekke[], estate: [], relation: relationer,
    fact: evidens.flatMap(([felt, subjekt_type, faktatype]) => fuld[felt].fakta.map((f) => ({ ...f, subjekt_type, faktatype, sted_id: null }))),
    conclusion: [
      ...evidens.flatMap(([felt]) => fuld[felt].konklusioner.map((k) => ({ ...k, target_type: 'fact', status: 'afklaret' }))),
      ...relationer.filter((r) => r.rolle === 'samme_som').map((r) => ({ target_type: 'relation', target_id: r.id, status: 'afklaret' })),
    ],
    assertion: evidens.flatMap(([felt]) => fuld[felt].paastande.map((p) => ({ ...p }))),
    citation: fuld.foraeldre_ukendt.henvisninger.map((h) => ({ ...h })),
    place: [], fact_steddetalje: [], medlem_uden_linje: (fuld.slaegter_uden_linje ?? []) as Raekke[], // ikke en tabel: svarets felt
  };
}
