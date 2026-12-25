// Opdigtede data til den samlede side: én person i to udgaver (900001 er den nyeste, 900002 er DAA 1939).
import { buildModel, type PublicPersonFactRow, type Udgave } from '@daa/core';
import type { AppModel, AppPerson, Db } from '../../data/types';
import type { PersonDetailData } from '../../data/public';
import type { PersonRelation } from '../../data/redaktionRead';
import type { Gruppe, Samlet } from '../samletData';

export const NY = '900001', GAMMEL = '900002';
export const U2018: Udgave = { sourceId: '8', label: 'DAA 2018-20', aar: 2018 };
export const U1939: Udgave = { sourceId: '7', label: 'DAA 1939', aar: 1939 };

export const person = (id: string, name: string, over: Partial<AppPerson> = {}): AppPerson =>
  ({ id, name, born: null, died: null, years: '', title: '', bio: '', privat: false, koen: 'mand', ...over });

export function model(over: Partial<AppModel> = {}, db: Partial<Db> = {}): AppModel {
  const m = buildModel({ persons: [person(NY, 'Henrik Eksempel'), person('900003', 'Karl Eksempel'), person('900004', 'Anna Eksempel')],
    unions: [], parentChild: [], ...db }) as AppModel;
  m.byId[NY].mergedFrom = [NY, GAMMEL].map((personId) => ({ personId, linje: null, nr: null, nr_label: null }));
  return { ...m, canonicalIdById: { [NY]: NY, [GAMMEL]: NY }, udgaver: [U2018, U1939],
    udgaveForPersonRaekke: { [NY]: '8', [GAMMEL]: '7' }, sammeSomKarantaene: [],
    loadGeo: async () => ({ geo: m.geo!, fejl: false }), ...over };
}

let naeste = 900100;
/** Én påstand; assertion og faktum får egne id'er, medmindre de er givet. */
export const raekke = (personId: string, faktatype: string, vaerdi: string, over: Partial<PublicPersonFactRow> = {}): PublicPersonFactRow => ({
  person_id: personId, fact_id: ++naeste, faktatype, conclusion_status: 'afklaret', assertion_id: ++naeste, chosen: true,
  vaerdi_tekst: vaerdi, date_raw: null, date_min: null, date_max: null, date_qualifier: null, date_certainty: null,
  source_id: personId === GAMMEL ? 7 : 8, source_label: personId === GAMMEL ? 'DAA 1939' : 'DAA 2018-20', side: null,
  record_ref: null, record_label: null, citation_label: null, ...over,
});
export const redaktoerens = { source_id: null, source_label: null } as const;

export const detalje = (rows: PublicPersonFactRow[], over: Partial<PersonDetailData> = {}): PersonDetailData => ({
  bio: '', bioVersions: [], offices: [], estates: [], media: [], mediaFejl: false, sources: [], facts: [], factsError: false,
  faktaInput: { rows, udgaver: [U2018, U1939], udgaveForPersonRaekke: { [NY]: '8', [GAMMEL]: '7' }, fritekstKilde: {},
    // som opslaget i data/public.ts: påstande uden kilde og bogpost er her redaktørens egne
    egneUdenKilde: new Set(rows.filter((r) => r.source_id === null && !r.record_ref).map((r) => String(r.assertion_id))) }, ...over,
});

export const relation = (relationId: number, personId: string, over: Partial<PersonRelation> = {}): PersonRelation => ({
  relationId, personId, art: 'gods', objektType: 'estate', objektId: '900050', navn: 'Eksempelgård', rolle: 'ejer', periode: '',
  periodType: null, ikkeGods: false, oprindelse: 'bog', kildeTekst: null, rolleRaa: 'ejer', periodeRaa: null, valgtAssertionId: undefined, ...over,
});

export const GRUPPE: Gruppe = { ids: [NY, GAMMEL], nyesteId: NY, uafklaret: false };
export const samlet = (rows: PublicPersonFactRow[], over: Partial<Samlet> = {}): Samlet => ({
  gruppe: GRUPPE, detail: detalje(rows), relationer: [], evidens: new Map([[NY, []], [GAMMEL, []]]), egne: new Set(),
  livsraekker: [{ id: NY, foedt: null, doed: null, floruit: null }, { id: GAMMEL, foedt: null, doed: null, floruit: null }], ...over,
});

/** Et løfte, testen selv afslutter. */
export function udskudt<T = unknown>() {
  let loes!: (v: T) => void;
  const loefte = new Promise<T>((r) => { loes = r; });
  return { loefte, loes };
}
