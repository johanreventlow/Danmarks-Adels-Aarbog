// Forældresider (#715): fast orden far/mor/forælder, første fødselsfamilie, udgaveuenighed. Opdigtede personer.
import { buildModel, collapseSameAs, type Db, type SameAsEdge } from '@daa/core';
import { foraeldreSider, sideIndeks } from '../foraeldreSider';
import type { AppPerson, Model } from '../types';

const P = (id: string, name: string, koen: 'mand' | 'kvinde' | null = null, born = 1600): AppPerson =>
  ({ id, name, born, died: null, years: '', title: '', bio: '', privat: false, koen } as AppPerson);
const m = (db: Db, extra: Partial<Model> = {}): Model => ({ ...buildModel(db), canonicalIdById: {}, ...extra } as Model);

// Begge forældre i samme union.
const par = (): Db => ({
  persons: [P('far', 'Karl Holm', 'mand'), P('mor', 'Else Brun', 'kvinde'), P('b', 'Ida Lindeborg', 'kvinde', 1630)],
  unions: [{ id: 'u1', p1: 'far', p2: 'mor', p2_name: null, year: null }],
  parentChild: [{ child: 'b', parent: 'mor', union: 'u1' }, { child: 'b', parent: 'far', union: 'u1' }],
});

describe('foraeldreSider', () => {
  it('far før mor uanset rækkefølge; gyldige, ikke uenige', () => {
    const s = foraeldreSider(m(par()), 'b', null, 'mand');
    expect(s).toEqual([
      { id: 'far', rolle: 'far', gyldig: true, uenig: false, udgave: null },
      { id: 'mor', rolle: 'mor', gyldig: true, uenig: false, udgave: null },
    ]);
    expect(sideIndeks(s, 'mor')).toBe(1);
    expect(sideIndeks(s, 'x')).toBe(-1);
  });

  it('én forælder → én side; ingen → []', () => {
    const d = par();
    const en = m({ ...d, parentChild: d.parentChild.filter((pc) => pc.parent === 'mor') });
    expect(foraeldreSider(en, 'b', null, 'mand').map((x) => x.id)).toEqual(['mor']);
    expect(foraeldreSider(m({ ...d, parentChild: [] }), 'b', null, 'mand')).toEqual([]);
  });

  it('uenig forælder med ukendt køn → rolle forælder, uenig', () => {
    const d = par();
    const model = m(d, { udgaver: [{ sourceId: '1', aar: 2018, label: 'DAA 2018-20' }] });
    model.indexes.udgaveUenigByEdge = { 'b|mor': { unions: ['u1'], sourceIds: ['1'] } };
    model.byId.mor = { ...model.byId.mor, koen: null };
    expect(foraeldreSider(model, 'b', null, 'mand')[1]).toEqual({ id: 'mor', rolle: 'forælder', gyldig: true, uenig: true, udgave: 'DAA 2018-20' });
  });

  it('visningskant står med gyldig:false efter de gyldige af samme rolle', () => {
    const d = par();
    d.persons.push(P('aa', 'Anna Bro', 'kvinde'));
    d.unions.push({ id: 'u2', p1: 'far', p2: 'aa', p2_name: null, year: null });
    d.parentChild.push({ child: 'c', parent: 'aa', union: 'u2' });
    d.persons.push(P('c', 'Cecilie Bro', 'kvinde', 1640));
    const s = foraeldreSider(m(d), 'b', 'aa', 'mand');
    expect(s.map((x) => [x.id, x.gyldig])).toEqual([['far', true], ['mor', true], ['aa', false]]);
  });

  it('to mødre uden for første familie → ordnet efter model.udgaver, ukendt udgave sidst', () => {
    const d: Db = {
      persons: [P('far', 'F', 'mand'), P('m1', 'M1', 'kvinde'), P('m2', 'M2', 'kvinde'), P('m3', 'M3', 'kvinde'), P('b', 'B', 'mand', 1630)],
      unions: [{ id: 'u0', p1: 'far', p2: null, p2_name: null, year: null }],
      parentChild: [{ child: 'b', parent: 'far', union: 'u0' }, { child: 'b', parent: 'm3', union: 'u0' }, { child: 'b', parent: 'm2', union: 'u0' }, { child: 'b', parent: 'm1', union: 'u0' }],
    };
    const model = m(d, { udgaver: [{ sourceId: 'A', aar: 1939, label: 'Første' }, { sourceId: 'B', aar: 2018, label: 'Anden' }] });
    model.indexes.udgaveUenigByEdge = {
      'b|m1': { unions: ['u0'], sourceIds: ['B'] }, 'b|m2': { unions: ['u0'], sourceIds: ['A'] }, 'b|m3': { unions: ['u0'], sourceIds: ['Z'] },
    };
    expect(foraeldreSider(model, 'b', null, 'mand').map((x) => x.id)).toEqual(['far', 'm2', 'm1', 'm3']);
  });
});

// Uenige mødre fra to udgaver (som i udgaveUenig.test.ts).
const raa: Db = {
  persons: [
    P('far39', 'Holger Opdigt', 'mand'), P('far18', 'Holger Opdigt', 'mand'),
    P('ingeborg', 'Ingeborg Prøvesen', 'kvinde'), P('sidsel', 'Sidsel Testrup', 'kvinde'),
    P('barn39', 'Margrethe Opdigt', 'kvinde', 1630), P('barn18', 'Margrethe Opdigt', 'kvinde', 1630),
  ],
  unions: [
    { id: 'f1', p1: 'far39', p2: 'ingeborg', p2_name: null, year: null },
    { id: 'f2', p1: 'far18', p2: 'sidsel', p2_name: null, year: null },
  ],
  parentChild: [
    { child: 'barn39', parent: 'far39', union: 'f1' }, { child: 'barn39', parent: 'ingeborg', union: 'f1' },
    { child: 'barn18', parent: 'far18', union: 'f2' }, { child: 'barn18', parent: 'sidsel', union: 'f2' },
  ],
};
const kanter: SameAsEdge[] = [{ alias: 'far39', canonical: 'far18' }, { alias: 'barn39', canonical: 'barn18' }];
const raekke = { far39: '3', ingeborg: '3', barn39: '3', far18: '1', sidsel: '1', barn18: '1' };
const UDGAVER = [{ sourceId: '1', aar: 2018, label: 'DAA 2018-20' }, { sourceId: '3', aar: 1939, label: 'DAA 1939' }];
const foldet = collapseSameAs(raa, kanter, new Map(), raekke);
const bygUenig = (rows: Db['parentChild']): Model =>
  ({ ...buildModel({ ...foldet.db, parentChild: rows }), canonicalIdById: foldet.canonicalIdById, udgaver: UDGAVER } as Model);
const barnRaekker = () => foldet.db.parentChild.filter((pc) => pc.child === 'barn18');
const andre = () => foldet.db.parentChild.filter((pc) => pc.child !== 'barn18');
const moderNaevnt = (rows: Db['parentChild']) => rows.filter((pc) => pc.child === 'barn18' && pc.parent !== 'far18');

describe('foraeldreSider ved uenighed om moderen', () => {
  const foersteMor = (rows: Db['parentChild']) => {
    const f = rows.find((pc) => pc.child === 'barn18')!.union;
    return f === 'f1' ? 'ingeborg' : 'sidsel';
  };

  it('begge mødre uenige, med udgave; moren fra første fødselsfamilie først', () => {
    const rows = [...barnRaekker(), ...andre()];
    const s = foraeldreSider(bygUenig(rows), 'barn18', null, 'mand').filter((x) => x.rolle === 'mor');
    expect(s).toHaveLength(2);
    expect(s.every((x) => x.uenig && x.udgave !== null)).toBe(true);
    expect(s[0].id).toBe(foersteMor(rows));
  });

  it('ombyttes rækkerne efter den første unions første række, er orden uændret', () => {
    const r = barnRaekker();
    const foerste = r[0];
    const rest = r.slice(1).reverse();
    const a = foraeldreSider(bygUenig(r), 'barn18', null, 'mand').map((x) => x.id);
    const b = foraeldreSider(bygUenig([foerste, ...rest]), 'barn18', null, 'mand').map((x) => x.id);
    expect(b).toEqual(a);
  });

  it('vendes alle rækker, står den nye første families mor først', () => {
    const rows = [...barnRaekker()].reverse();
    const s = foraeldreSider(bygUenig(rows), 'barn18', null, 'mand').filter((x) => x.rolle === 'mor');
    expect(s[0].id).toBe(foersteMor(rows));
    expect(moderNaevnt(rows)).toHaveLength(2);
  });
});
