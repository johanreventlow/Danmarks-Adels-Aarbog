// Facitfilen for personens kreds (tests/fixtures/person-kreds-622.json) som en database, web kan spørge: `fuld` er de rækker, loadModel henter i dag,
// og `kredse` svaret fra public_person_kreds for hver person. Filen skrives og kontrolleres af tests/sql/test-person-kreds-622.sh mod den rigtige
// database, så de to modeller herfra er de samme, som læseren ville få. Gæst og medlem får det samme (SQL-testen kræver det); derfor ét sæt.
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { attrapBase, type Raekke } from '../../test/attrapBase';
import type { KredsRaekker } from '../kreds';
import type { FamilierSvar } from '../slaegtSamlet';

export type FuldRaekker = Omit<KredsRaekker, 'version' | 'person_id'> & Pick<FamilierSvar, 'foraeldre_ukendt'>;
type Faelles = 'linjer' | 'skemaer' | 'skemaindgange' | 'skemalinjer' | 'kilder' | 'adelsnavne';
export type Facit = { fuld: FuldRaekker; kredse: Record<string, KredsRaekker | null> };

export function laesFacit(): Facit {
  const f = JSON.parse(readFileSync(resolve(import.meta.dirname, '../../../../tests/fixtures/person-kreds-622.json'), 'utf8')) as {
    fuld: FuldRaekker; faelles: Faelles[]; kredse: Record<string, Omit<KredsRaekker, Faelles> | null>;
  };
  // De små fælles tabeller er ens i alle svar og står derfor kun i `fuld`.
  const faelles = Object.fromEntries(f.faelles.map((k) => [k, f.fuld[k]])) as Pick<FuldRaekker, Faelles>;
  return { fuld: f.fuld, kredse: Object.fromEntries(Object.entries(f.kredse).map(([id, k]) => [id, k && { ...k, ...faelles }])) };
}

// I facitfilen er ingen linjes stifter en foldet post, når hans linje står i flere udgaver. Her fjernes 2001-udgavens linje I fra alle svar, som om
// den aldrig var indtastet. Så er stifteren 1901-udgavens første post, 8, der er en post for 5.
export function medFoldetStifter(f: Facit): Facit {
  const uden = <T extends { koordinater: FuldRaekker['koordinater'] }>(x: T): T =>
    ({ ...x, koordinater: x.koordinater.filter((k) => !(k.source_id === 2 && k.legacy_line_code === 'I')) });
  return { fuld: uden(f.fuld), kredse: Object.fromEntries(Object.entries(f.kredse).map(([id, k]) => [id, k && uden(k)])) };
}

// Facitfilens rækker lagt tilbage i de tabeller, de kommer fra.
export function facitTabeller({ fuld }: Pick<Facit, 'fuld'>): Record<string, Raekke[]> {
  const evidens = [['skilsmisser', 'family', 'skilsmisse'], ['foedenavne', 'person', 'fødenavn'], ['adelsnavne', 'lineage', 'adelsnavn'],
    ['foraeldre_ukendt', 'person', 'forældre_ukendt']] as const;
  const relationer: Raekke[] = [
    ...fuld.samme_som.map((k, i) => ({ id: 1000 + i, subjekt_id: k.alias, objekt_id: k.canonical, rolle: 'samme_som' })),
    ...fuld.postmarkeringer.map((r, i) => ({ id: 2000 + i, ...r })),
  ].map((r) => ({ ...r, subjekt_type: 'person', objekt_type: 'person' }));
  return {
    person: fuld.personer, family_member: fuld.familiemedlemmer, lineage: fuld.linjer, lineage_scheme: fuld.skemaer, lineage_scheme_entry: fuld.skemaindgange,
    lineage_scheme_entry_lineage: fuld.skemalinjer, source: fuld.kilder, estate: [], relation: relationer,
    fact: evidens.flatMap(([felt, subjekt_type, faktatype]) => fuld[felt].fakta.map((f) => ({ ...f, subjekt_type, faktatype, sted_id: null }))),
    conclusion: [
      ...evidens.flatMap(([felt]) => fuld[felt].konklusioner.map((k) => ({ ...k, target_type: 'fact', status: 'afklaret' }))),
      ...relationer.filter((r) => r.rolle === 'samme_som').map((r) => ({ target_type: 'relation', target_id: r.id, status: 'afklaret' })),
    ],
    assertion: evidens.flatMap(([felt]) => fuld[felt].paastande.map((p) => ({ ...p }))),
    citation: fuld.foraeldre_ukendt.henvisninger.map((h) => ({ ...h })),
    place: [], fact_steddetalje: [],
  };
}

// ekstra: rækker, facitfilen ikke har (kortets steder); de lægges til tabellerne.
export function facitBase({ fuld, kredse }: Facit, ekstra: Record<string, Raekke[]> = {}) {
  const tabeller = facitTabeller({ fuld });
  for (const [t, r] of Object.entries(ekstra)) tabeller[t] = [...tabeller[t], ...r];
  return attrapBase(tabeller, {
    public_person_source_coordinates_samlet: () => ({ data: fuld.koordinater, error: null }),
    // Den rigtige databases egne rækker, ikke regnet ud af tabellerne ovenfor.
    public_slaegt_personer: () => ({ data: { version: 1, personer: fuld.personer }, error: null }),
    public_slaegt_familier: () => {
      const { familiemedlemmer, samme_som, postmarkeringer, skilsmisser, foedenavne, adelsnavne, foraeldre_ukendt } = fuld;
      return { data: { version: 1, familiemedlemmer, samme_som, postmarkeringer, skilsmisser, foedenavne, adelsnavne, foraeldre_ukendt }, error: null };
    },
    public_person_kreds: ({ p_person_id }) => {
      if (!(String(p_person_id) in kredse)) throw new Error(`facitfilen har ingen kreds for ${String(p_person_id)}`);
      return { data: kredse[String(p_person_id)], error: null };
    },
  });
}
