// Det fælles korts valg i adressen: slægter, en persons aner og perioden (decisions 2027-01-02). Resten af valget bor i history.state.
import { MAKS_KORTSLAEGTER, type Kortkreds, type Periode } from '@daa/core';
import { GYLDIGT_ID } from './nav';

export type KortAdresse = { slugs: readonly string[]; person: { id: string; kreds: Kortkreds } | null; periode: Periode | null };

const aar = (v: string | null) => (v && /^\d{3,4}$/.test(v) ? Number(v) : null);

export function laesKortAdresse(search: string): KortAdresse {
  const qs = new URLSearchParams(search);
  const id = qs.get('person'), kreds = qs.get('kreds');
  const fra = aar(qs.get('fra')), til = aar(qs.get('til'));
  const person: KortAdresse['person'] = id && GYLDIGT_ID.test(id) ? { id, kreds: kreds === 'aner' || kreds === 'familier' ? kreds : 'egne' } : null;
  return {
    person,
    slugs: person ? [] : [...new Set((qs.get('slaegt') ?? '').split(',').filter(Boolean))].slice(0, MAKS_KORTSLAEGTER),
    periode: fra !== null && til !== null && fra <= til ? { fra, til } : null,
  };
}

/** Er personen læseren selv, kommer hverken id eller kreds med: et delt link må ikke afsløre, hvem man er. */
export function kortSti({ slugs, person, periode }: KortAdresse, meId: string | null): string {
  const qs = new URLSearchParams();
  if (person && person.id !== meId) {
    qs.set('person', person.id);
    if (person.kreds !== 'egne') qs.set('kreds', person.kreds);
  }
  if (slugs.length) qs.set('slaegt', slugs.join(','));
  if (periode) { qs.set('fra', String(periode.fra)); qs.set('til', String(periode.til)); }
  const s = qs.toString().replace(/%2C/g, ',');
  return s ? `/kort?${s}` : '/kort';
}
