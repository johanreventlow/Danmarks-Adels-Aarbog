// Svaret fra public_person_kreds, beregnet af en tests egne rækker, så personsidens tests prøver den samme vej som læseren. Reglerne for, hvem der er
// med, står i planen for trin 4 (»Hvem er med«); kredsSvar.test.ts holder dem op mod facitfilen fra den rigtige database.
// Uden import af web- eller core-kode, så browserprøverne også kan bruge den.
import type { KredsRaekker } from '../data/kreds';

export type Raekker = Omit<KredsRaekker, 'version' | 'person_id'>;
type Id = number | string;

const TOM = { fakta: [], konklusioner: [], paastande: [] };
const BARN_ROLLER = new Set(['barn', 'adopteret_barn', 'plejebarn', 'stedbarn']);
const tekst = (x: Id) => String(x);
const rolleAf = (m: Raekker['familiemedlemmer'][number]) => (m.rolle ?? '').toLowerCase();

/** En person med alle kolonner; testen skriver kun det, den bruger. */
export const personRaekke = (r: { id: Id } & Partial<Raekker['personer'][number]>): Raekker['personer'][number] => ({
  visning_navn: `Person ${r.id}`, visning_fuldt_navn: null, visning_foedt: null, visning_doed: null, visning_floruit: null, visning_titel: null,
  koen: null, privat: false, levende: false, er_barn: false, ...r,
} as Raekker['personer'][number]);

/** En hel base af de rækker, testen har; resten er tomt. */
export const raekker = (r: Partial<Raekker>): Raekker => ({
  personer: [], familiemedlemmer: [], samme_som: [], koordinater: [], postmarkeringer: [], skilsmisser: TOM, foedenavne: TOM, adelsnavne: TOM,
  linjer: [], skemaer: [], skemaindgange: [], skemalinjer: [], kilder: [], ...r,
});

/** Stamtavleskemaer til linjerækkerne, som importen skriver dem: ét pr. slægt med én indgang pr. linje med kode. */
export function skemaFor(linjer: readonly { id: number; source_id: number; kode: string | null; navn: string; slaegt_id: number }[]) {
  const med = linjer.filter((l) => l.kode);
  return {
    linjer: linjer as unknown as Raekker['linjer'],
    skemaer: [...new Set(med.map((l) => l.slaegt_id))].map((s) => ({ id: s * 100, slaegt_id: s, source_id: med.find((l) => l.slaegt_id === s)!.source_id, kind: 'stamtavle' })) as unknown as Raekker['skemaer'],
    skemaindgange: med.map((l) => ({ id: l.id * 10, scheme_id: l.slaegt_id * 100, code: l.kode, label: l.navn })) as unknown as Raekker['skemaindgange'],
    skemalinjer: med.map((l) => ({ entry_id: l.id * 10, lineage_id: l.id, relation_kind: 'canonical' })) as unknown as Raekker['skemalinjer'],
  };
}

type Koordinat = Raekker['koordinater'][number];
const nr = (x: number | string | null | undefined) => (x == null ? null : Number(x));
const stifterOrden = (a: Koordinat, b: Koordinat): number => {
  const ga = nr(a.generation_local), gb = nr(b.generation_local);
  if (ga !== gb) return ga === null ? 1 : gb === null ? -1 : ga - gb;
  const na = nr(a.printed_number), nb = nr(b.printed_number);
  if ((na !== null) !== (nb !== null)) return na === null ? -1 : 1;
  if (na !== nb) return na! - nb!;
  const la = a.printed_number_label ?? tekst(na ?? ''), lb = b.printed_number_label ?? tekst(nb ?? '');
  return la < lb ? -1 : la > lb ? 1 : Number(a.person_id) - Number(b.person_id);
};

/** null = ingen synlig person med det id, som i databasen. */
export function kredsSvar(alt: Raekker, personId: Id): KredsRaekker | null {
  if (!alt.personer.some((p) => tekst(p.id) === tekst(personId))) return null;
  const synlig = new Set(alt.personer.map((p) => tekst(p.id)));
  const med = (ider: Iterable<string>): Set<string> => {
    const ud = new Set([...ider].filter((i) => synlig.has(i)));
    for (let foer = -1; foer !== ud.size;) {
      foer = ud.size;
      for (const k of alt.samme_som) {
        if (ud.has(tekst(k.alias)) || ud.has(tekst(k.canonical))) { ud.add(tekst(k.alias)); ud.add(tekst(k.canonical)); }
      }
    }
    return ud;
  };
  const medlemmer = alt.familiemedlemmer;
  const familier = (ider: Set<string>, rolle: 'partner' | 'barn') => new Set(medlemmer
    .filter((m) => ider.has(tekst(m.person_id)) && rolleAf(m) === rolle).map((m) => tekst(m.family_id)));
  const personerI = (fam: Set<string>, kunPartnere: boolean) => medlemmer
    .filter((m) => fam.has(tekst(m.family_id)) && (!kunPartnere || rolleAf(m) === 'partner')).map((m) => tekst(m.person_id));

  const egne = med([tekst(personId)]);
  const egneFamilier = familier(egne, 'partner');
  const andet = med([...egne, ...personerI(egneFamilier, false), ...personerI(familier(egne, 'barn'), true)]);
  const foedsel = familier(andet, 'barn');
  const tredje = med([...andet, ...personerI(foedsel, true)]);
  const alle = med([...tredje, ...alt.postmarkeringer
    .filter((r) => tredje.has(tekst(r.subjekt_id)) || tredje.has(tekst(r.objekt_id))).flatMap((r) => [tekst(r.subjekt_id), tekst(r.objekt_id)])]);

  const familieIder = new Set([...egneFamilier, ...foedsel]);
  const stiftere = new Map<string, Koordinat>();
  for (const k of alt.koordinater) {
    if (!k.legacy_line_code) continue;
    const linje = `${k.source_id}|${k.legacy_line_code}`, foer = stiftere.get(linje);
    if (!foer || stifterOrden(k, foer) < 0) stiftere.set(linje, k);
  }
  const stifterRaekker = new Set(stiftere.values());
  const evidens = <P extends { id: Id }>(e: { fakta: { id: Id; subjekt_id: Id }[]; konklusioner: { target_id: Id; valgt_assertion_id: Id | null }[]; paastande: P[] }, ider: Set<string>) => {
    const fakta = e.fakta.filter((f) => ider.has(tekst(f.subjekt_id)));
    const faktaIder = new Set(fakta.map((f) => tekst(f.id)));
    const konklusioner = e.konklusioner.filter((k) => faktaIder.has(tekst(k.target_id)));
    const valgte = new Set(konklusioner.map((k) => tekst(k.valgt_assertion_id ?? '')));
    return { fakta, konklusioner, paastande: e.paastande.filter((p) => valgte.has(tekst(p.id))) };
  };
  // »Forældre ukendt« hentes kun med hele slægten; kredsen har det ikke.
  const { foraeldre_ukendt: _ukendt, ...felter } = alt as Raekker & { foraeldre_ukendt?: unknown };
  return {
    ...felter, version: 1, person_id: personId,
    personer: alt.personer.filter((p) => alle.has(tekst(p.id)))
      .map((p) => ({ ...p, er_barn: p.er_barn || medlemmer.some((m) => tekst(m.person_id) === tekst(p.id) && BARN_ROLLER.has(rolleAf(m))) })),
    familiemedlemmer: medlemmer.filter((m) => familieIder.has(tekst(m.family_id)) && alle.has(tekst(m.person_id))),
    ...(alt.ugifte_familier ? { ugifte_familier: alt.ugifte_familier.filter((f) => familieIder.has(tekst(f))) } : {}),
    samme_som: alt.samme_som.filter((k) => alle.has(tekst(k.alias)) && alle.has(tekst(k.canonical))),
    koordinater: alt.koordinater.filter((k) => alle.has(tekst(k.person_id)) || stifterRaekker.has(k)),
    postmarkeringer: alt.postmarkeringer.filter((r) => alle.has(tekst(r.subjekt_id)) && alle.has(tekst(r.objekt_id))),
    skilsmisser: evidens(alt.skilsmisser, familieIder),
    foedenavne: evidens(alt.foedenavne, alle),
    // Uden feltet svarer attrappen som en database fra før det.
    ...(alt.slaegter_uden_linje ? { slaegter_uden_linje: alt.slaegter_uden_linje.filter((r) => alle.has(tekst(r.person_id))) } : {}),
  } as KredsRaekker;
}

/** Databasens funktioner for en personside-test: kredsen af testens rækker; andre funktioner svarer tomt. */
export const kredsRpc = (alt: Raekker) => async (fn: string, a?: { p_person_id?: Id }) =>
  ({ data: fn === 'public_person_kreds' ? kredsSvar(alt, a!.p_person_id!) : [], error: null });
/** Funktionen findes ikke endnu: siden bruger hele slægtens model, som før kredsen. */
export const UDEN_KREDS = async (fn: string) => (fn === 'public_person_kreds' ? { data: null, error: { code: 'PGRST202', message: 'opdigtet' } } : { data: [], error: null });
/** Slægtslisten med standardslægten alene, som i databasen, før en ny slægt er udgivet. */
export const KUN_REVENTLOW = [{ id: 1, slug: 'reventlow', navn: 'Reventlow', sorteringsnavn: null, status: 'active' }];
const auth: ((haendelse: string, session: null) => void)[] = [];
/** Som efter logout: det, klienten har husket for brugeren (fx slægtslisten), glemmes. */
export const glemBrugeren = () => auth.forEach((cb) => cb('SIGNED_OUT', null));
/** En klient, hvor kun funktionerne og slægtslisten svarer med noget; de andre tabeller er tomme. `fejler` siger, hvilke tabelkald der fejler. */
export function klientMed(rpc: (fn: string, a?: never) => unknown, fejler: (tabel: string) => boolean = () => false) {
  const tabel = (navn: string, data: object[]) => {
    const q: Record<string, unknown> = {};
    for (const m of ['select', 'eq', 'neq', 'is', 'in', 'not', 'or', 'order', 'limit', 'range']) q[m] = () => q;
    q.then = (ja: (v: unknown) => unknown, nej: (e: unknown) => unknown) => Promise.resolve(fejler(navn) ? { data: null, error: { message: 'opdigtet fejl' } } : { data, error: null }).then(ja, nej);
    return q;
  };
  return { rpc, from: (t: string) => tabel(t, t === 'slaegt' ? KUN_REVENTLOW : []), auth: { getSession: async () => ({ data: { session: null } }), onAuthStateChange: (cb: typeof auth[number]) => { auth.push(cb); return { data: { subscription: { unsubscribe: () => {} } } }; } } };
}
