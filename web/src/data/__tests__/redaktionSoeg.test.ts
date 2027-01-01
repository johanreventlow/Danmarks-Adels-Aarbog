// #552 etape 3: søgningen på tværs. Navne og numre er opdigtede.
import { expect, test, vi } from 'vitest';
import type { ListeRaekke } from '../../redaktion/slags';
import { filtrer } from '../redaktionLister';
import { byggGrupper } from '../redaktionSoeg';

vi.mock('../../supabase', () => ({ supabase: { auth: { onAuthStateChange: vi.fn() } } }));
const r = (id: string, navn: string, ret: Partial<ListeRaekke> = {}): ListeRaekke => ({ id, navn, noegle: '', sted: '', maerker: [], soegetekst: [navn], aar: [], ...ret });
const gruppe = (g: ReturnType<typeof byggGrupper>, slags: string) => g.find((x) => x.slags === slags)!;

test('hoejst_fem_og_vis_alle_samme_antal, og familie_paa_begge_partnere', () => {
  const family = Array.from({ length: 7 }, (_, i) => r(`-${i + 1}`, `Eksempel ${i} og Prøve`));
  for (const q of ['prøve', 'eksempel']) {
    const g = gruppe(byggGrupper({ family }, q), 'family');
    expect([g.traef.length, g.iAlt]).toEqual([5, 7]);
    expect(filtrer(family, 'family', { q, filter: null, sortering: null })).toHaveLength(g.iAlt);
  }
});
test('navneform_finder_sted, og en stavemåde rammer som hos læserne', () => {
  const kilder = { steder: [r('-31', 'Prøveby', { soegetekst: ['Prøveby', 'Gammelprøve'] })], person: [r('-1', 'Anna Reventlow')] };
  expect(gruppe(byggGrupper(kilder, 'gammelprøve'), 'steder').traef[0].id).toBe('-31');
  expect(gruppe(byggGrupper(kilder, 'reventlov'), 'person').iAlt).toBe(1);
});
test('aarstal_alene og gods_siger_ikke_med_ved_aarstal', () => {
  const g = byggGrupper({ person: [r('-1', 'Anna Eksempel', { aar: [1701, 1760] }), r('-2', 'Bent Eksempel', { aar: [1702] })], estate: [r('-3', 'Eksempelgaard')], steder: 'fejl' }, '1701');
  expect(gruppe(g, 'person').traef.map((x) => x.id)).toEqual(['-1']);
  expect([gruppe(g, 'estate').tilstand, gruppe(g, 'steder').tilstand]).toEqual(['ikkeMed', 'ikkeMed']);
});
test('en_gruppe_fejler, tom_soegning og fast rækkefølge', () => {
  const kilder = { org: [r('-1', 'Prøvekloster')], estate: 'fejl' as const, person: 'henter' as const };
  expect(byggGrupper(kilder, 'prøve').map((g) => [g.slags, g.tilstand, g.iAlt])).toEqual([['person', 'henter', 0], ['estate', 'fejl', 0], ['org', 'klar', 1]]);
  expect(gruppe(byggGrupper(kilder, ' '), 'org').iAlt).toBe(0);
});
