// R38-11: udgaverne er uenige om moderen til et barn. Slægtskabet gennem den sikre far må hverken tælles dobbelt eller
// afhænge af databasens numre; uenigheden bliver en forklaring under svaret. Opdigtede personer.
import { describe, expect, it } from 'vitest';
import { buildModel } from '../buildModel';
import { collapseSameAs } from '../collapseSameAs';
import { computeRelationship } from '../relationship';
import { slaegtskabsKontekst, uenighedsTekst } from '../slaegtskab';
import type { AppPerson, Db, Koen, Konfidens, Model, ParentChild } from '../types';

const P = (id: string, name: string, koen: Koen | null = null, born: number | null = null): AppPerson =>
  ({ id, name, born, died: null, years: '', title: '', bio: '', privat: false, koen });
const UDGAVER = [{ sourceId: '1', aar: 2018, label: 'DAA 2018-20' }, { sourceId: '3', aar: 1939, label: 'DAA 1939' }];
const kant = (child: string, parent: string, union: string, kilde?: string, konfidens?: Konfidens): ParentChild =>
  ({ child, parent, union, ...(kilde ? { konfidens: 'omstridt' as const, udgaveUenig: { sourceIds: [kilde] } } : konfidens ? { konfidens } : {}) });
const union = (id: string, p1: string, p2: string | null) => ({ id, p1, p2, p2_name: null, year: null });
const byg = (db: Db): Model => ({ ...buildModel(db), udgaver: UDGAVER });

// Otto er far til alle. Bent og Carl: 1939 siger Anna, 2018-20 siger Birte. Dorte er Annas, Dagny Birtes, Else Cillas.
function familie(anna: string, birte: string, farKonf?: Konfidens): Model {
  const uenig = (b: string) => [kant(b, 'far', 'f1', undefined, farKonf), kant(b, anna, 'f1', '3'), kant(b, 'far', 'f2', undefined, farKonf), kant(b, birte, 'f2', '1')];
  return byg({
    persons: [P('far', 'Otto Prøve', 'mand'), P(anna, 'Anna Testrup', 'kvinde'), P(birte, 'Birte Opdigt', 'kvinde'), P('cilla', 'Cilla Digt', 'kvinde'),
      P('bent', 'Bent Prøve', 'mand'), P('carl', 'Carl Prøve', 'mand'), P('dorte', 'Dorte Prøve', 'kvinde'), P('dagny', 'Dagny Prøve', 'kvinde'), P('else', 'Else Prøve', 'kvinde'),
      P('erik', 'Erik Prøve', 'mand'), P('frans', 'Frans Prøve', 'mand'), P('morfar', 'Mads Testrup', 'mand')],
    unions: [union('f1', 'far', anna), union('f2', 'far', birte), union('f3', 'far', 'cilla'), union('f4', 'bent', null), union('f5', 'carl', null), union('f6', 'morfar', null)],
    parentChild: [...uenig('bent'), ...uenig('carl'),
      kant('dorte', 'far', 'f1'), kant('dorte', anna, 'f1'), kant('dagny', 'far', 'f2'), kant('dagny', birte, 'f2'), kant('else', 'far', 'f3'), kant('else', 'cilla', 'f3'),
      kant('erik', 'bent', 'f4'), kant('frans', 'carl', 'f5'), kant(anna, 'morfar', 'f6')],
  });
}

describe.each([['Anna har det laveste id', 'a1', 'z1'], ['Birte har det laveste id', 'z1', 'a1']])('udgaverne er uenige om moderen (%s)', (_n, anna, birte) => {
  const m = familie(anna, birte);
  it.each([
    ['bent', 'carl', 'Brødre'], ['bent', 'dorte', 'Bror & søster'], ['bent', 'dagny', 'Bror & søster'],
    ['erik', 'frans', 'Fætre'], ['erik', 'dorte', 'Tante & nevø'],
  ])('%s og %s: %s, én sikker vej gennem faren', (a, b, label) => {
    for (const r of [computeRelationship(m, a, b), computeRelationship(m, b, a)]) {
      expect(r.lines).toHaveLength(1);
      expect(r.lines[0]).toMatchObject({ multiplicitet: 1, half: false, usikker: false, weakestKonfidens: null, aner: ['Otto Prøve'], uafhaengige: 1 });
    }
    expect(computeRelationship(m, a, b).label).toBe(label);
  });

  it('en tredje mor, ingen af udgaverne nævner: stadig halvsøskende, uden forklaring', () => {
    const r = computeRelationship(m, 'bent', 'else');
    expect(r.label).toBe('Halvbror & halvsøster');
    expect(uenighedsTekst(m, r.lines[0])).toBeNull();
  });

  it('en vej, der kun går gennem en omstridt mor, er stadig omstridt', () => {
    for (const til of [anna, 'morfar']) expect(computeRelationship(m, 'bent', til).lines[0]).toMatchObject({ weakestKonfidens: 'omstridt', usikker: true });
  });

  it('forklaringen siger, hvem udgaverne nævner', () => {
    const t = (a: string, b: string) => uenighedsTekst(m, computeRelationship(m, a, b).lines[0]);
    const MOEDRE = 'DAA 1939: Anna Testrup · DAA 2018-20: Birte Opdigt.';
    expect(t('bent', 'carl')).toBe(`Udgaverne er uenige om moderen til Bent Prøve og Carl Prøve. ${MOEDRE}`);
    expect(t('erik', 'dorte')).toBe(`Udgaverne er uenige om moderen til Bent Prøve. ${MOEDRE}`);
    // Hel eller halv afhænger af moderen; udgaven selv siger måske intet om den anden søskende.
    expect(t('bent', 'dorte')).toBe(`Udgaverne er uenige om moderen til Bent Prøve. ${MOEDRE} De er helsøskende, hvis moderen er Anna Testrup, og halvsøskende, hvis hun er Birte Opdigt.`);
    expect(t('dagny', 'bent')).toBe(`Udgaverne er uenige om moderen til Bent Prøve. ${MOEDRE} De er helsøskende, hvis moderen er Birte Opdigt, og halvsøskende, hvis hun er Anna Testrup.`);
    expect(t('dorte', 'dagny')).toBeNull();
  });

  it('personsiden: bror uden »omstridt«', () => {
    expect(slaegtskabsKontekst(m, 'bent', 'carl')).toMatchObject({ art: 'blod', ord: 'din bror', sikkerhed: 'sikker', veje: 1 });
  });

  it('et formodet bånd til faren vises stadig som usikkert', () => {
    expect(computeRelationship(familie(anna, birte, 'formodet'), 'bent', 'carl').lines[0]).toMatchObject({ weakestKonfidens: 'formodet', usikker: true });
  });
});

it('gennem den rigtige sammenfoldning af to udgaver', () => {
  const raa: Db = {
    persons: [P('far39', 'Holger Opdigt', 'mand', 1600), P('far18', 'Holger Opdigt', 'mand', 1600), P('inge', 'Inge Prøvesen', 'kvinde'), P('sofie', 'Sofie Testrup', 'kvinde'),
      P('x39', 'Mette Opdigt', 'kvinde', 1630), P('x18', 'Mette Opdigt', 'kvinde', 1630), P('y39', 'Niels Opdigt', 'mand', 1632), P('y18', 'Niels Opdigt', 'mand', 1632)],
    unions: [union('f1', 'far39', 'inge'), union('f2', 'far18', 'sofie')],
    parentChild: ['x', 'y'].flatMap((b) => [kant(`${b}39`, 'far39', 'f1'), kant(`${b}39`, 'inge', 'f1'), kant(`${b}18`, 'far18', 'f2'), kant(`${b}18`, 'sofie', 'f2')]),
  };
  const foldet = collapseSameAs(raa, ['far', 'x', 'y'].map((b) => ({ alias: `${b}39`, canonical: `${b}18` })), new Map(),
    { far39: '3', inge: '3', x39: '3', y39: '3', far18: '1', sofie: '1', x18: '1', y18: '1' });
  expect(foldet.quarantined).toEqual([]);
  const m = byg(foldet.db);
  const r = computeRelationship(m, 'x18', 'y18');
  expect(r.label).toBe('Bror & søster');
  expect(r.lines).toHaveLength(1);
  expect(uenighedsTekst(m, r.lines[0])).toBe('Udgaverne er uenige om moderen til Mette Opdigt og Niels Opdigt. DAA 1939: Inge Prøvesen · DAA 2018-20: Sofie Testrup.');
});

describe('ægte dobbelt slægtskab røres ikke', () => {
  // To brødre gift med to søstre. Udgaverne er desuden uenige om moderen til den ene bror.
  const db = (ekstra: ParentChild[]): Db => ({
    persons: ['ff', 'fm', 'fm2', 'mf', 'mm', 'b1', 'b2', 's1', 's2', 'c1', 'c2'].map((id) => P(id, `Navn${id} Opdigt${id}`, ['ff', 'mf', 'b1', 'b2', 'c1', 'c2'].includes(id) ? 'mand' : 'kvinde')),
    unions: [union('u1', 'ff', 'fm'), union('u2', 'mf', 'mm'), union('u3', 'b1', 's1'), union('u4', 'b2', 's2'), union('u5', 'ff', 'fm2')],
    parentChild: [kant('b2', 'ff', 'u1'), kant('b2', 'fm', 'u1'), kant('s1', 'mf', 'u2'), kant('s1', 'mm', 'u2'), kant('s2', 'mf', 'u2'), kant('s2', 'mm', 'u2'),
      kant('c1', 'b1', 'u3'), kant('c1', 's1', 'u3'), kant('c2', 'b2', 'u4'), kant('c2', 's2', 'u4'), ...ekstra],
  });
  it('dobbelte fætre forbliver dobbelte', () => {
    const r = computeRelationship(byg(db([kant('b1', 'ff', 'u1'), kant('b1', 'fm', 'u1', '3'), kant('b1', 'ff', 'u5'), kant('b1', 'fm2', 'u5', '1')])), 'c1', 'c2');
    expect(r.label).toBe('Dobbelt fætre');
    expect(r.lines[0].multiplicitet).toBe(2);
  });

  it('den omstridte mor er fælles ane ad en anden vej end faren: vejen består', () => {
    // Hendes barn af et andet ægteskab (k) og farens barn af et tredje (h) er forældre til z.
    const m = byg({
      persons: ['far', 'mor', 'mor2', 'x', 'k', 'h', 'z'].map((id) => P(id, `Navn${id} Opdigt${id}`)),
      unions: [union('u1', 'far', 'mor'), union('u2', 'far', 'mor2'), union('u3', 'mor', null), union('u4', 'far', null), union('u5', 'k', 'h')],
      parentChild: [kant('x', 'far', 'u1'), kant('x', 'mor', 'u1', '3'), kant('x', 'far', 'u2'), kant('x', 'mor2', 'u2', '1'),
        kant('k', 'mor', 'u3'), kant('h', 'far', 'u4'), kant('z', 'k', 'u5'), kant('z', 'h', 'u5')],
    });
    const r = computeRelationship(m, 'x', 'z');
    expect(r.lines.flatMap((l) => l.aner).join(' ')).toContain('Navnmor ');
  });
});

it('to mulige mødre, der hver for sig giver en vej, tælles ikke sammen til »Dobbelt«', () => {
  // Annas og Birtes fædre er begge bedstefar til z. Kun én af vejene kan være rigtig.
  const m = byg({
    persons: [P('far', 'Otto Prøve', 'mand'), P('anna', 'Anna Testrup', 'kvinde'), P('birte', 'Birte Opdigt', 'kvinde'), P('af', 'Mads Testrup', 'mand'), P('bf', 'Jens Opdigt', 'mand'),
      P('x', 'Bent Prøve', 'mand'), P('k', 'Karl Testrup', 'mand'), P('h', 'Hanne Opdigt', 'kvinde'), P('z', 'Ziro Testrup', 'mand')],
    unions: [union('u1', 'far', 'anna'), union('u2', 'far', 'birte'), union('u3', 'af', null), union('u4', 'bf', null), union('u5', 'k', 'h')],
    parentChild: [kant('x', 'far', 'u1'), kant('x', 'anna', 'u1', '3'), kant('x', 'far', 'u2'), kant('x', 'birte', 'u2', '1'),
      kant('anna', 'af', 'u3'), kant('k', 'af', 'u3'), kant('birte', 'bf', 'u4'), kant('h', 'bf', 'u4'), kant('z', 'k', 'u5'), kant('z', 'h', 'u5')],
  });
  const r = computeRelationship(m, 'x', 'z');
  expect(r.lines.map((l) => [l.label, l.multiplicitet, l.weakestKonfidens])).toEqual([['Fætre', 1, 'omstridt'], ['Fætre', 1, 'omstridt']]);
});

describe('reviewets tilfælde (R38-11)', () => {
  const N = (id: string, koen: Koen | null = null) => P(id, `Navn${id} Slægt${id}`, koen);

  it('modsatrettet uenighed: forbindelsen forsvinder ikke, den er omstridt og forklares', () => {
    // 1939: begge er Ottos og Annas. 2018-20: Bent er Ottos og Birtes, Carl er Peters og Annas.
    const m = byg({
      persons: [P('otto', 'Otto Prøve', 'mand'), P('anna', 'Anna Testrup', 'kvinde'), P('birte', 'Birte Opdigt', 'kvinde'), P('peter', 'Peter Digt', 'mand'), P('bent', 'Bent Prøve', 'mand'), P('carl', 'Carl Prøve', 'mand')],
      unions: [union('u1', 'otto', 'anna'), union('u2', 'otto', 'birte'), union('u3', 'peter', 'anna')],
      parentChild: [kant('bent', 'otto', 'u1'), kant('bent', 'anna', 'u1', '3'), kant('bent', 'otto', 'u2'), kant('bent', 'birte', 'u2', '1'),
        kant('carl', 'anna', 'u1'), kant('carl', 'otto', 'u1', '3'), kant('carl', 'anna', 'u3'), kant('carl', 'peter', 'u3', '1')],
    });
    const r = computeRelationship(m, 'bent', 'carl');
    expect(r.found).toBe(true);
    expect(r.lines[0]).toMatchObject({ label: 'Brødre', weakestKonfidens: 'omstridt' });
    expect(uenighedsTekst(m, r.lines[0])).toMatch(/^Udgaverne er uenige om (moderen til Bent Prøve|faderen til Carl Prøve)\. DAA 1939: /);
    expect(uenighedsTekst(m, r.lines[0])).not.toContain('helsøskende');
  });

  it('en vej gennem en mulig mor forklares også', () => {
    const m = familie('a1', 'z1');
    expect(uenighedsTekst(m, computeRelationship(m, 'bent', 'a1').lines[0])).toBe('Udgaverne er uenige om moderen til Bent Prøve. DAA 1939: Anna Testrup · DAA 2018-20: Birte Opdigt.');
  });

  it.each([['far', 'mor'], ['z', 'a']])('et par, der nås ad hver sin vej, svarer ens uanset id (%s, %s)', (far, mor) => {
    const m = byg({
      persons: [N(far, 'mand'), N(mor, 'kvinde'), N('n', 'kvinde'), N('x', 'mand'), N('k', 'mand'), N('h', 'kvinde'), N('y', 'mand')],
      unions: [union('u1', far, mor), union('u2', far, 'n'), union('u3', mor, null), union('u4', far, null), union('u5', 'k', 'h')],
      parentChild: [kant('x', far, 'u1'), kant('x', mor, 'u1', '3'), kant('x', far, 'u2'), kant('x', 'n', 'u2', '1'),
        kant('k', mor, 'u3'), kant('h', far, 'u4'), kant('y', 'k', 'u5'), kant('y', 'h', 'u5')],
    });
    expect(computeRelationship(m, 'x', 'y').lines[0]).toMatchObject({ lcaId: far, usikker: false });
  });

  it.each([['af', 'bf'], ['zf', 'bf']])('en sikker vej og to mulige: ingen af de mulige tælles med i den sikre (%s, %s)', (af, bf) => {
    const m = byg({
      persons: [N('ff', 'mand'), N(af, 'mand'), N(bf, 'mand'), N('far', 'mand'), N('anna', 'kvinde'), N('birte', 'kvinde'), N('x', 'mand'), N('k', 'mand'), N('h', 'kvinde'), N('z', 'mand'), N('k1', 'mand'), N('k2', 'kvinde'), N('h1', 'mand')],
      unions: [union('u1', 'far', 'anna'), union('u2', 'far', 'birte'), union('u3', af, null), union('u4', bf, null), union('u5', 'k', 'h'), union('u6', 'ff', null), union('u7', 'k1', 'k2'), union('u8', 'h1', null)],
      parentChild: [kant('x', 'far', 'u1'), kant('x', 'anna', 'u1', '3'), kant('x', 'far', 'u2'), kant('x', 'birte', 'u2', '1'), kant('far', 'ff', 'u6'),
        kant('anna', af, 'u3'), kant('birte', bf, 'u4'), kant('k1', 'ff', 'u6'), kant('k2', af, 'u3'), kant('h1', bf, 'u4'), kant('k', 'k1', 'u7'), kant('k', 'k2', 'u7'), kant('h', 'h1', 'u8'), kant('z', 'k', 'u5'), kant('z', 'h', 'u5')],
    });
    const r = computeRelationship(m, 'x', 'z');
    expect(r.lines.map((l) => [l.multiplicitet, l.usikker])).toEqual([[1, false], [1, true], [1, true]]);
    expect(r.lines[0].lcaId).toBe('ff');
  });

  it('forklaringen nævner kun børn på den viste vej', () => {
    // a nedstammer fra Otto gennem både k1 og k2 i samme afstand; begge har to mulige mødre.
    const uenig = (b: string) => [kant(b, 'far', 'u1'), kant(b, 'anna', 'u1', '3'), kant(b, 'far', 'u2'), kant(b, 'birte', 'u2', '1')];
    const m = byg({
      persons: [N('far', 'mand'), N('anna', 'kvinde'), N('birte', 'kvinde'), N('k1', 'mand'), N('k2', 'kvinde'), N('a'), N('b')],
      unions: [union('u1', 'far', 'anna'), union('u2', 'far', 'birte'), union('u3', 'k1', 'k2')],
      parentChild: [...uenig('k1'), ...uenig('k2'), kant('a', 'k1', 'u3'), kant('a', 'k2', 'u3'), kant('b', 'far', 'u1'), kant('b', 'anna', 'u1')],
    });
    const l = computeRelationship(m, 'a', 'b').lines[0];
    expect(l.uenigeBoern).toHaveLength(1);
    expect(l.steps.map((s) => s.id)).toContain(l.uenigeBoern![0]);
  });
});
