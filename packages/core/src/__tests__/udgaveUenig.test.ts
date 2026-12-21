// Udgaverne er uenige om moderen (projektejeren 2026-12-02): 1939 og 2018-20 giver samme barn samme far, men hver sin
// mor. Parret foldes (fælles forælder), de ikke-fælles morkanter mærkes med udgaven, og farens side viser barnet under
// begge ægteskaber. Opdigtede personer og år.
import { describe, expect, it } from 'vitest';
import { collapseSameAs, validateGroups } from '../collapseSameAs';
import { buildModel } from '../buildModel';
import { byggFokusRaekker, erHalvSoeskende } from '../fokusTrae';
import { kunIAeldreTekst } from '../kunIAeldre';
import { computeRelationship } from '../relationship';
import { udgaveUenighed } from '../udgaveUenig';
import type { AppPerson, BogNr, Db, Model, SameAsEdge } from '../index';

const P = (id: string, name: string, koen: 'mand' | 'kvinde' | null = null, born: number | null = null): AppPerson =>
  ({ id, name, born, died: null, years: '', title: '', bio: '', privat: false, koen });
const nr = (sourceId: string, n: number): BogNr => ({ sourceId, linje: 'V', nr: n, nrLabel: null });

// Udgave '3' = DAA 1939, '1' = DAA 2018-20 (som i prod, men id'erne kommer fra data, ikke koden).
const UDGAVER = [{ sourceId: '1', aar: 2018, label: 'DAA 2018-20' }, { sourceId: '3', aar: 1939, label: 'DAA 1939' }];

// Faren står i begge udgaver (far39 → far18). 1939: barnet er af første ægteskab (Ingeborg); 2018-20: af andet (Sidsel).
// Hver udgave har desuden et sikkert barn af »sit« ægteskab.
const raa: Db = {
  persons: [
    P('far39', 'Holger Opdigt', 'mand', 1600), P('far18', 'Holger Opdigt', 'mand', 1600),
    P('ingeborg', 'Ingeborg Prøvesen', 'kvinde', 1605), P('sidsel', 'Sidsel Testrup', 'kvinde', 1610),
    P('barn39', 'Margrethe Opdigt', 'kvinde', 1630), P('barn18', 'Margrethe Opdigt', 'kvinde', 1630),
    P('bror39', 'Erik Opdigt', 'mand', 1628), P('soester18', 'Karen Opdigt', 'kvinde', 1640),
  ],
  unions: [
    { id: 'f1', p1: 'far39', p2: 'ingeborg', p2_name: null, year: null },
    { id: 'f2', p1: 'far18', p2: 'sidsel', p2_name: null, year: null },
  ],
  parentChild: [
    { child: 'barn39', parent: 'far39', union: 'f1', konfidens: 'sikker' }, { child: 'barn39', parent: 'ingeborg', union: 'f1', konfidens: 'sikker' },
    { child: 'bror39', parent: 'far39', union: 'f1' }, { child: 'bror39', parent: 'ingeborg', union: 'f1' },
    { child: 'barn18', parent: 'far18', union: 'f2' }, { child: 'barn18', parent: 'sidsel', union: 'f2' },
    { child: 'soester18', parent: 'far18', union: 'f2' }, { child: 'soester18', parent: 'sidsel', union: 'f2' },
  ],
};
const kanter: SameAsEdge[] = [{ alias: 'far39', canonical: 'far18' }, { alias: 'barn39', canonical: 'barn18' }];
const udgaveForRaekke = { far39: '3', ingeborg: '3', barn39: '3', bror39: '3', far18: '1', sidsel: '1', barn18: '1', soester18: '1' };

const foldet = collapseSameAs(raa, kanter, new Map(), udgaveForRaekke);
const model: Model = {
  ...buildModel(foldet.db),
  canonicalIdById: foldet.canonicalIdById,
  udgaver: UDGAVER,
  bogNrBy: {
    far18: [nr('1', 1), nr('3', 1)],
    barn18: [nr('1', 3), nr('3', 3)], bror39: [nr('3', 2)], soester18: [nr('1', 4)],
  },
};

describe('sammenfoldning, når udgaverne er uenige om moderen', () => {
  it('fælles far, forskellige mødre → foldes (ingen karantæne)', () => {
    expect(foldet.quarantined).toEqual([]);
    expect(foldet.canonicalIdById.barn39).toBe('barn18');
    expect(foldet.db.persons.some((p) => p.id === 'barn39')).toBe(false);
  });

  it('kun morkanterne mærkes, med udgaven og som omstridte; farens kanter er urørte', () => {
    const kant = (parent: string, union: string) =>
      foldet.db.parentChild.find((pc) => pc.child === 'barn18' && pc.parent === parent && pc.union === union);
    expect(kant('ingeborg', 'f1')).toMatchObject({ konfidens: 'omstridt', udgaveUenig: { sourceIds: ['3'] } });
    expect(kant('sidsel', 'f2')).toMatchObject({ konfidens: 'omstridt', udgaveUenig: { sourceIds: ['1'] } });
    // Den sikre 1939-påstand om faren er stadig sikker og umærket.
    expect(kant('far18', 'f1')).toEqual({ child: 'barn18', parent: 'far18', union: 'f1', konfidens: 'sikker' });
    expect(kant('far18', 'f2')?.udgaveUenig).toBeUndefined();
    // Søskende (ingen uenighed) er urørte.
    expect(foldet.db.parentChild.filter((pc) => pc.child !== 'barn18').some((pc) => pc.udgaveUenig)).toBe(false);
  });

  it('uden udgaveopslag mærkes kanterne stadig, blot uden udgaver', () => {
    const uden = collapseSameAs(raa, kanter, new Map());
    const m = uden.db.parentChild.find((pc) => pc.child === 'barn18' && pc.parent === 'ingeborg');
    expect(m).toMatchObject({ konfidens: 'omstridt', udgaveUenig: { sourceIds: [] } });
  });

  it('adskilte forældresæt (faren ikke koblet på tværs) → stadig karantæne', () => {
    const r = collapseSameAs(raa, [{ alias: 'barn39', canonical: 'barn18' }], new Map(), udgaveForRaekke);
    expect(r.quarantined).toHaveLength(1);
    expect(r.quarantined[0].reason).toMatch(/konkurrerende forældre/);
    expect(r.db.parentChild.some((pc) => pc.udgaveUenig)).toBe(false);
  });

  it('fælles far, forskellige mødre, men intet fælles vital-belæg → karantæne (kan være halvsøskende med samme navn)', () => {
    const medAar = (b39: number | null, b18: number | null, d39: number | null = null, d18: number | null = null): Db => ({
      ...raa,
      persons: raa.persons.map((p) =>
        p.id === 'barn39' ? { ...p, born: b39, died: d39 } : p.id === 'barn18' ? { ...p, born: b18, died: d18 } : p),
    });
    for (const d of [medAar(1630, 1633), medAar(null, null), medAar(1630, null, 1650, 1652)]) {
      const r = collapseSameAs(d, kanter, new Map(), udgaveForRaekke);
      expect(r.quarantined.map((q) => q.reason)).toEqual(['konkurrerende forældre (forskellige ikke-tomme sæt)']);
      expect(r.canonicalIdById.barn39).toBeUndefined();
      expect(r.db.parentChild.some((pc) => pc.udgaveUenig)).toBe(false);
    }
    // Samme dødsår (fødselsår mangler i den ene udgave) er belæg nok: foldes med udgavemærket.
    const r = collapseSameAs(medAar(null, 1630, 1652, 1652), kanter, new Map(), udgaveForRaekke);
    expect(r.quarantined).toEqual([]);
    expect(r.db.parentChild.find((pc) => pc.child === 'barn18' && pc.parent === 'ingeborg')?.udgaveUenig).toEqual({ sourceIds: ['3'] });
  });

  it('tre poster: belæg mellem to, der er enige om moderen, rækker ikke til den tredje med en anden mor', () => {
    const d: Db = {
      persons: [P('a', 'a', null, 1700), P('b', 'b', null, 1700), P('c', 'c'), P('f', 'f'), P('m1', 'm1'), P('m2', 'm2')],
      unions: [],
      parentChild: [
        { child: 'a', parent: 'f', union: 'u1' }, { child: 'a', parent: 'm1', union: 'u1' },
        { child: 'b', parent: 'f', union: 'u1' }, { child: 'b', parent: 'm1', union: 'u1' },
        { child: 'c', parent: 'f', union: 'u2' }, { child: 'c', parent: 'm2', union: 'u2' },
      ],
    };
    const g = new Map([['c', ['a', 'b', 'c']]]);
    expect(validateGroups(g, d).quarantined[0].reason).toMatch(/konkurrerende forældre/);
    // Samme fødselsår mellem c og en af de andre → foldes.
    const medBelaeg: Db = { ...d, persons: d.persons.map((p) => (p.id === 'c' ? { ...p, born: 1700 } : p)) };
    expect(validateGroups(g, medBelaeg).accepted.has('c')).toBe(true);
  });

  it('validateGroups: delt forælder accepteres, helt adskilte sæt afvises', () => {
    const d: Db = {
      persons: [P('a', 'a', null, 1700), P('b', 'b', null, 1700), P('f', 'f'), P('m1', 'm1'), P('m2', 'm2')],
      unions: [],
      parentChild: [
        { child: 'a', parent: 'f', union: 'u1' }, { child: 'a', parent: 'm1', union: 'u1' },
        { child: 'b', parent: 'f', union: 'u2' }, { child: 'b', parent: 'm2', union: 'u2' },
      ],
    };
    expect(validateGroups(new Map([['b', ['a', 'b']]]), d).accepted.has('b')).toBe(true);
    const adskilt: Db = { ...d, parentChild: d.parentChild.filter((pc) => pc.parent !== 'f') };
    expect(validateGroups(new Map([['b', ['a', 'b']]]), adskilt).quarantined[0].reason).toMatch(/konkurrerende forældre/);
  });
});

describe('erHalvSoeskende ved uenighed om moderen', () => {
  it('flertydig anden forælder (to mulige mødre) → falsk', () => {
    expect(erHalvSoeskende(model, 'barn18', 'soester18', 'far18')).toBe(false);
    expect(erHalvSoeskende(model, 'barn18', 'bror39', 'far18')).toBe(false);
  });
});

describe('modellen: begge mødre er forældre, som omstridte', () => {
  it('parentsByChild har faren og begge mødre; søskendes forældre er uændrede', () => {
    expect([...model.indexes.parentsByChild.barn18].sort()).toEqual(['far18', 'ingeborg', 'sidsel']);
    expect(model.indexes.parentsByChild.soester18).toEqual(['far18', 'sidsel']);
    expect(model.indexes.konfByEdge['barn18|ingeborg']).toBe('omstridt');
    expect(model.indexes.konfByEdge['barn18|far18']).toBe('sikker');
    expect(model.indexes.udgaveUenigByEdge).toEqual({
      'barn18|ingeborg': { unions: ['f1'], sourceIds: ['3'] },
      'barn18|sidsel': { unions: ['f2'], sourceIds: ['1'] },
    });
  });

  it('en model uden uenighed får ingen udgaveUenigByEdge', () => {
    expect(buildModel(raa).indexes.udgaveUenigByEdge).toBeUndefined();
  });

  it('udgaveUenighed: mødrene med hver sin udgave, ældste først, »om moderen«', () => {
    const u = udgaveUenighed(model, 'barn18')!;
    expect(u.om).toBe('moderen');
    expect(u.maerke).toBe('Udgaverne er uenige om moderen');
    expect(u.kortMaerke).toBe('Udgaverne er uenige');
    expect(u.foraeldre.map((f) => [f.id, f.udgaver])).toEqual([['ingeborg', 'DAA 1939'], ['sidsel', 'DAA 2018-20']]);
    expect(u.linje).toBe('DAA 1939: med Ingeborg Prøvesen · DAA 2018-20: med Sidsel Testrup');
    expect(udgaveUenighed(model, 'soester18')).toBeNull();
  });

  it('uenighed om faderen og om blandede forældre', () => {
    const m: Model = { ...model, byId: { ...model.byId, ingeborg: { ...model.byId.ingeborg, koen: 'mand' }, sidsel: { ...model.byId.sidsel, koen: 'mand' } } };
    expect(udgaveUenighed(m, 'barn18')!.maerke).toBe('Udgaverne er uenige om faderen');
    const blandet: Model = { ...model, byId: { ...model.byId, ingeborg: { ...model.byId.ingeborg, koen: null } } };
    expect(udgaveUenighed(blandet, 'barn18')!.maerke).toBe('Udgaverne er uenige om forældrene');
  });

  it('det foldede barn står i begge udgaver → intet »Kun i DAA 1939«', () => {
    expect(kunIAeldreTekst(model, 'barn18')).toBeNull();
    expect(kunIAeldreTekst(model, 'bror39')?.maerke).toBe('Kun i DAA 1939'); // det ægte 1939-barn beholder mærket
  });

  it('slægtskabsfinderen: søskende gennem faren er sikre; stien over en omstridt mor flages', () => {
    const r = computeRelationship(model, 'barn18', 'soester18');
    expect(r.found).toBe(true);
    // Moderen er omstridt: barnet er ikke halvsøster (Sidsel er en mulig mor) — ingen falsk »halv«.
    expect(r.lines.every((l) => !l.half)).toBe(true);
    const tilMor = computeRelationship(model, 'barn18', 'ingeborg');
    expect(tilMor.lines[0].weakestKonfidens).toBe('omstridt');
    expect(tilMor.lines[0].usikker).toBe(true);
  });
});

describe('fokusrækkerne: barnet under begge ægteskaber', () => {
  it('farens side: barnet står under begge mødre med mærket; de øvrige børn kun under deres eget', () => {
    const r = byggFokusRaekker(model, 'far18')!;
    expect(r.aegteskaber.map((a) => a.navn)).toEqual(['Ingeborg Prøvesen', 'Sidsel Testrup']);
    expect(r.boerneGrupper.map((g) => [g.aegteskab?.navn, g.boern.map((b) => b.person.id)])).toEqual([
      ['Ingeborg Prøvesen', ['bror39', 'barn18']],
      ['Sidsel Testrup', ['barn18', 'soester18']],
    ]);
    const marker = r.boerneGrupper.flatMap((g) => g.boern.filter((b) => b.udgaveUenig).map((b) => b.udgaveUenig!.linje));
    expect(marker).toEqual([
      'DAA 1939: med Ingeborg Prøvesen · DAA 2018-20: med Sidsel Testrup',
      'DAA 1939: med Ingeborg Prøvesen · DAA 2018-20: med Sidsel Testrup',
    ]);
    // Børn uden uenighed har intet mærke-felt; barnet tælles én gang.
    expect(r.boerneGrupper.flatMap((g) => g.boern).filter((b) => b.person.id !== 'barn18').every((b) => !('udgaveUenig' in b))).toBe(true);
    expect(r.antalBoern).toBe(3);
    expect(r.boerneNote).toBeNull();
  });

  it('barnets side: begge mødre som omstridte forældre; ingen søskende kaldes halv ud fra familiernes rækkefølge', () => {
    const r = byggFokusRaekker(model, 'barn18')!;
    expect(r.foraeldre.map((f) => [f.person.id, f.rolle, f.konf])).toEqual([
      ['far18', 'Far', ''], ['ingeborg', 'Mor', 'omstridt'], ['sidsel', 'Mor', 'omstridt'],
    ]);
    expect(r.soeskende.filter((s) => !s.iFokus).map((s) => [s.person.id, s.halv])).toEqual([['bror39', false], ['soester18', false]]);
  });

  it('uden uenighed: et barn i to af farens familier står stadig kun under det første ægteskab', () => {
    // Samme fold, men uden uenighed: begge udgaver giver Ingeborg som mor (Sidsel-kanten fjernet).
    const enig: Db = {
      ...raa,
      parentChild: raa.parentChild.map((pc) => (pc.child === 'barn18' && pc.parent === 'sidsel' ? { ...pc, parent: 'ingeborg' } : pc)),
    };
    const f = collapseSameAs(enig, kanter, new Map(), udgaveForRaekke);
    const m: Model = { ...buildModel(f.db), canonicalIdById: f.canonicalIdById, udgaver: UDGAVER, bogNrBy: model.bogNrBy };
    const r = byggFokusRaekker(m, 'far18')!;
    expect(r.boerneGrupper.flatMap((g) => g.boern.map((b) => b.person.id)).filter((id) => id === 'barn18')).toHaveLength(1);
  });
});
