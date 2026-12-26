// Svarene fra public_slaegt_personer og public_slaegt_familier, beregnet af en tests egne tabeller, så testene går samme vej som læseren.
// slaegtSamlet.test.ts (web) holder reglerne op mod facitfilen fra den rigtige database. Fælles for web og mobil; importerer kun typer, så
// browserprøverne også kan bruge den.
import type { FamilierSvar, PersonerSvar } from '../slaegtSamlet';

type Raekke = Record<string, unknown>;
const PERSON = ['id', 'visning_navn', 'visning_fuldt_navn', 'visning_foedt', 'visning_doed', 'visning_floruit', 'visning_titel', 'koen', 'privat', 'levende'];

/** En kolonne, testen ikke har skrevet, er null; en tabel, den ikke har, er tom. */
export function slaegtSvar(tabeller: Record<string, readonly object[] | undefined>): { public_slaegt_personer: PersonerSvar; public_slaegt_familier: FamilierSvar } {
  const alle = (t: string) => (tabeller[t] ?? []) as Raekke[];
  const kun = (r: Raekke, kolonner: string[]) => Object.fromEntries(kolonner.map((k) => [k, r[k] ?? null]));
  const mellemPersoner = alle('relation').filter((r) => r.subjekt_type === 'person' && r.objekt_type === 'person');
  const afklaret = (art: string) => alle('conclusion').filter((k) => k.target_type === art && k.status === 'afklaret');
  const afklaredeRelationer = new Set(afklaret('relation').map((k) => String(k.target_id)));
  const evidens = (subjekt_type: string, faktatype: string, kolonner: string[], konklusion = ['target_id', 'valgt_assertion_id']) => {
    const fakta = alle('fact').filter((f) => f.subjekt_type === subjekt_type && f.faktatype === faktatype);
    const ider = new Set(fakta.map((f) => String(f.id)));
    const konklusioner = afklaret('fact').filter((k) => ider.has(String(k.target_id)));
    const valgte = new Set(konklusioner.map((k) => String(k.valgt_assertion_id)));
    return {
      fakta: fakta.map((f) => kun(f, ['id', 'subjekt_id'])), konklusioner: konklusioner.map((k) => kun(k, konklusion)),
      paastande: alle('assertion').filter((a) => valgte.has(String(a.id))).map((a) => kun(a, kolonner)), valgte,
    };
  };
  const uden = ({ valgte: _v, ...e }: ReturnType<typeof evidens>) => e;
  // En testbase med tabellen medlem_uden_linje svarer som en database med feltet; uden den som en ældre database.
  const uden_linje = tabeller.medlem_uden_linje ? { slaegter_uden_linje: alle('medlem_uden_linje').map((r) => kun(r, ['person_id', 'slaegt_id'])) } : {};
  const ukendt = evidens('person', 'forældre_ukendt', ['id', 'vaerdi_tekst']);
  return {
    public_slaegt_personer: { version: 1, personer: alle('person').map((p) => kun(p, PERSON)), ...uden_linje } as PersonerSvar,
    public_slaegt_familier: {
      version: 1,
      familiemedlemmer: alle('family_member').map((m) => kun(m, ['family_id', 'person_id', 'rolle', 'ordinal', 'konfidens'])),
      ugifte_familier: alle('family').filter((f) => f.type === 'ugift union').map((f) => f.id),
      samme_som: mellemPersoner.filter((r) => r.rolle === 'samme_som' && afklaredeRelationer.has(String(r.id))).map((r) => ({ alias: r.subjekt_id, canonical: r.objekt_id })),
      postmarkeringer: mellemPersoner.filter((r) => r.rolle === 'henviser_til' || r.rolle === 'fejlpost_af').map((r) => kun(r, ['subjekt_id', 'objekt_id', 'rolle'])),
      skilsmisser: uden(evidens('family', 'skilsmisse', ['id', 'date_min', 'date_max'], ['target_id', 'valgt_assertion_id', 'status'])),
      foedenavne: uden(evidens('person', 'fødenavn', ['id', 'vaerdi_tekst'])),
      adelsnavne: uden(evidens('lineage', 'adelsnavn', ['id', 'vaerdi_tekst'])),
      foraeldre_ukendt: {
        ...uden(ukendt),
        henvisninger: alle('citation').filter((c) => ukendt.valgte.has(String(c.assertion_id)))
          .map((c) => kun(c, ['assertion_id', 'citat_tekst', 'source_id', 'side_trykt', 'source'])),
      },
    } as unknown as FamilierSvar,
  };
}
