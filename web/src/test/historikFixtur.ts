// Opdigtede historiksæt til tests (`red_historik`s form). Negative id'er og »Eksempel«-navne.
import type { HistorikSaet } from '@daa/core';

export const linje = (over: Partial<HistorikSaet['linjer'][number]> = {}): HistorikSaet['linjer'][number] => ({
  slags: 'person', op: 'UPDATE', om: null, modpart: null, felt: 'koen', foer: 'mand', efter: 'kvinde', ...over,
});
export const post = (id: number, navn: string | null = `Eksempel ${-id}`, type: HistorikSaet['poster'][number]['type'] = 'person') =>
  ({ type, id, navn });
export const saet = (over: Partial<HistorikSaet> = {}): HistorikSaet => ({
  id: -900, tidspunkt: '2026-01-02T10:00:00Z', aktoer: 'Eksempelredaktør', operation: 'red_set_koen', handling: 'red_set_koen',
  reverteret_af: null, reverterer_id: null, antal_poster: 1, poster: [post(-7)], linjer: [linje()], antal_linjer: 1,
  tekstpublicering: [], ...over,
});
/** Et sæt, der rører n personer; den første er -7. */
export const flerePoster = (n: number, over: Partial<HistorikSaet> = {}): HistorikSaet => saet({
  antal_poster: n, poster: [post(-7, 'Eksempel 7'), ...Array.from({ length: n - 1 }, (_, i) => post(-100 - i, `Eksempel ${100 + i}`))], ...over,
});
