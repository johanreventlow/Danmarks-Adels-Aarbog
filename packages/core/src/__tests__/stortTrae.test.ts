// Det store stamtræ: hver streg sammenlignes med data fra ethvert udgangspunkt (spec §A3). Alle personer er opdigtede.
import { describe, expect, it } from 'vitest';
import { buildModel, type AppPerson, type Db } from '../index';
import type { Model } from '../types';
import { childrenOf, parentsOf } from '../modelTraversering';
import { foelgLinjen, generationsNavn, grenNavn, nodeHoejde, nodeTop, opstilGrene, opstilTrae, vejeOp, type Opstilling, type TraeGren, type TraeKort } from '../stortTrae';

const P = (id: string, koen: 'mand' | 'kvinde' | null = null, born: number | null = null): AppPerson =>
  ({ id, name: `Navn ${id}`, born, died: null, years: '', title: '', bio: '', privat: false, koen });
type Fam = [id: string, far: string | null, mor: string | null, boern: string[], konf?: 'formodet'];
function model(personer: AppPerson[], familier: Fam[], ugift: string[] = []): Model {
  const db: Db = {
    persons: personer,
    unions: familier.map(([id, far, mor], i) => ({ id, p1: (far ?? mor)!, p2: far ? mor : null, p2_name: null, year: 1700 + i, ...(ugift.includes(id) ? { ugift: true as const } : {}) })),
    parentChild: familier.flatMap(([union, far, mor, boern, konfidens]) => boern.flatMap((child) => [far, mor].filter((p): p is string => !!p).map((parent) => ({ child, parent, union, ...(konfidens ? { konfidens } : {}) })))),
  };
  return buildModel(db);
}
// Otto: to ægteskaber (A, B med Karen; C med Lise), et barn med ukendt mor (D). A er gift med sin fætter E: Gamle og Gerda er aner ad to veje.
const M = model(
  [P('gamle', 'mand', 1600), P('gerda', 'kvinde', 1605), P('otto', 'mand', 1630), P('ole', 'mand', 1632), P('karen', 'kvinde'), P('lise', 'kvinde'), P('ida', 'kvinde'),
    P('a', 'kvinde', 1660), P('b', 'mand', 1662), P('c', 'mand', 1670), P('d', null, 1672), P('e', 'mand', 1661), P('f', 'kvinde', 1690), P('g', 'mand', 1692)],
  [['f1', 'gamle', 'gerda', ['otto', 'ole']], ['f2', 'otto', 'karen', ['a', 'b']], ['f3', 'otto', 'lise', ['c']], ['f4', 'otto', null, ['d']],
    ['f5', 'ole', 'ida', ['e'], 'formodet'], ['f6', 'e', 'a', ['f', 'g']]],
);
const alleAabne = (m: Model) => Object.fromEntries(m.persons.flatMap((p) => ['o', 'n', 's'].map((r) => [r + p.id, true])));
const alle = (m: Model) => Object.fromEntries(m.persons.flatMap((p) => [[p.id, true], [`s${p.id}`, true]]));
const kortene = (o: Opstilling) => o.noder.filter((n): n is TraeKort => n.slags === 'kort');

function proevStreger(m: Model, o: Opstilling, hvor: string) {
  const midter = new Map<string, number[]>(); // `${række}|${id}` → x
  for (const k of kortene(o)) { const n = `${k.y}|${k.id}`; midter.set(n, [...(midter.get(n) ?? []), k.x]); }
  const ved = (y: number, id: string, x: number) => (midter.get(`${y}|${id}`) ?? []).some((v) => Math.abs(v - x) < 0.01);
  for (const s of o.streger) {
    if (s.slags !== 'barn') continue;
    const forventet = parentsOf(m, s.barn).map((p) => p.id);
    for (const f of s.fra) expect(forventet, `${hvor}: ${f} → ${s.barn}`).toContain(f);
    expect(ved(s.y + 1, s.barn, s.x1), `${hvor}: stregen ender ved ${s.barn}`).toBe(true);
    for (const f of s.fra) expect(midter.has(`${s.y}|${f}`), `${hvor}: ${f} står i rækken over ${s.barn}`).toBe(true);
    if (!s.midt) expect(ved(s.y, s.fra[0], s.x0), `${hvor}: stregen til ${s.barn} begynder under ${s.fra[0]}`).toBe(true);
    else if (s.fra.length === 2) { // mellem de to rigtige kort
      const [p, q] = s.fra.map((f) => midter.get(`${s.y}|${f}`)!);
      expect(p.some((a) => q.some((b) => Math.min(a, b) < s.x0 && s.x0 < Math.max(a, b))), `${hvor}: ${s.barn} hænger mellem ${s.fra.join(' og ')}`).toBe(true);
    }
  }
}
function proevOverlap(o: Opstilling, hvor: string) {
  const n = o.noder;
  for (let i = 0; i < n.length; i++) for (let j = i + 1; j < n.length; j++) {
    const [a, b] = [n[i], n[j]];
    const ind = Math.abs(a.x - b.x) < (a.w + b.w) / 2 - 0.01 && nodeTop(a) < nodeTop(b) + nodeHoejde(b) - 0.01 && nodeTop(b) < nodeTop(a) + nodeHoejde(a) - 0.01;
    expect(ind, `${hvor}: ${a.noegle} og ${b.noegle} dækker hinanden`).toBe(false);
  }
}

// En større, tilfældig, men fast slægt med flere ægteskaber, ukendte forældre og giftermål på tværs.
function stor(): Model {
  let fro = 7; const t = (n: number) => { fro = (fro * 1103515245 + 12345) % 2147483648; return Math.floor((fro / 2147483648) * n); };
  const personer: AppPerson[] = [], familier: Fam[] = [];
  let led = Array.from({ length: 8 }, (_, i) => { const p = P(`0-${i}`, i % 2 ? 'kvinde' : 'mand', 1500); personer.push(p); return p; });
  for (let g = 1; g <= 7; g++) {
    const nye: AppPerson[] = [], m = led.filter((p) => p.koen === 'mand'), k = led.filter((p) => p.koen === 'kvinde');
    for (let i = 0; i < 9 && m.length && k.length; i++) {
      const far = t(8) ? m[t(m.length)].id : null, mor = far && !t(7) ? null : k[t(k.length)].id;
      const boern = Array.from({ length: t(4) + (i === 0 ? 9 : 0) }, () => { const p = P(`${g}-${nye.length}`, t(2) ? 'mand' : 'kvinde', 1500 + g * 30); nye.push(p); return p.id; });
      familier.push([`f${g}-${i}`, far, mor, boern, t(6) ? undefined : 'formodet']);
    }
    personer.push(...nye); led = nye;
  }
  return model(personer, familier, ['f2-1', 'f4-3']);
}
const STOR = stor();

describe('opstilTrae', () => {
  it('hver streg passer med data, og intet dækker noget andet, uanset hvem der er i midten', () => {
    let streger = 0;
    for (const m of [M, STOR]) for (const p of m.persons) for (const [navn, ekstra] of [['familie', { op: 2, ned: 1 }], ['slægt', { op: 4, ned: 2 }], ['alt', { op: 3, ned: 1, aabne: alleAabne(m), alle: m === M ? alle(m) : {} }]] as const) {
      if (navn === 'alt' && m === STOR && !/^[37]-/.test(p.id)) continue; // alt foldet ud er stort; to slægtled er nok
      const o = opstilTrae(m, { midte: p.id, ...ekstra });
      proevStreger(m, o, `${navn} ${p.id}`);
      if (navn !== 'alt') proevOverlap(o, `${navn} ${p.id}`);
      expect(new Set(o.noder.map((n) => n.noegle)).size, `${navn} ${p.id}: nøglerne er entydige`).toBe(o.noder.length);
      streger += o.streger.length;
    }
    expect(streger).toBeGreaterThan(3000);
  });

  it('midtens viste børn har streg fra alle deres kendte forældre', () => {
    for (const p of STOR.persons) {
      const o = opstilTrae(STOR, { midte: p.id, op: 1, ned: 1, alle: { [p.id]: true } });
      for (const b of childrenOf(STOR, p.id)) {
        const fra = new Set(o.streger.flatMap((s) => (s.slags === 'barn' && s.barn === b.id && s.y === 0 ? s.fra : [])));
        expect([...fra].sort(), `${p.id} → ${b.id}`).toEqual(parentsOf(STOR, b.id).map((x) => x.id).sort());
      }
    }
  });

  it('halvsøskende hænger på deres egen mor, også når datteren af det andet ægteskab er i midten', () => {
    const o = opstilTrae(M, { midte: 'c', op: 2, ned: 1 });
    const fra = (barn: string) => o.streger.filter((s) => s.slags === 'barn' && s.barn === barn).flatMap((s) => (s.slags === 'barn' ? s.fra : []));
    expect(fra('c').sort()).toEqual(['lise', 'otto']);
    expect(fra('a').sort()).toEqual(['karen', 'otto']);
    expect(fra('d')).toEqual(['otto']);
  });

  it('to ægteskaber: en ægtefælle på hver side, årstal på stregen og børnene under deres eget', () => {
    const o = opstilTrae(M, { midte: 'otto', op: 1, ned: 1 });
    const x = (id: string) => kortene(o).find((k) => k.id === id)!.x;
    expect(x('karen')).toBeLessThan(0);
    expect(x('lise')).toBeGreaterThan(0);
    expect(Math.max(x('a'), x('b'))).toBeLessThan(x('c'));
    expect(o.streger.flatMap((s) => (s.slags === 'gift' ? [s.aar] : []))).toEqual([1701, 1702]);
  });

  it('en formodet forælder giver en usikker streg; de andre er sikre', () => {
    const o = opstilTrae(M, { midte: 'f', op: 3, ned: 0 });
    const u = Object.fromEntries(o.streger.flatMap((s) => (s.slags === 'barn' ? [[s.barn, s.usikker]] : [])));
    expect(u).toMatchObject({ e: true, a: false, otto: false });
  });

  it('en ane ad to veje står to gange, men hendes egne aner kun én gang', () => {
    const k = kortene(opstilTrae(M, { midte: 'f', op: 4, ned: 0 })).filter((n) => n.id === 'gamle');
    expect(k.map((n) => !!n.gentaget).sort()).toEqual([false, true]);
  });

  it('store flokke viser seks børn og resten som antal; de åbnes samlet', () => {
    const mange = model([P('far', 'mand'), ...Array.from({ length: 12 }, (_, i) => P(`b${String(i).padStart(2, '0')}`, 'mand', 1700 + i))], [['f1', 'far', null, Array.from({ length: 12 }, (_, i) => `b${String(i).padStart(2, '0')}`)]]);
    const ned = (a = {}) => opstilTrae(mange, { midte: 'far', op: 0, ned: 1, alle: a }).noder.filter((n) => n.y === 1);
    expect(ned()).toHaveLength(7);
    expect(ned()[6]).toMatchObject({ slags: 'flere', tekst: '6 børn mere', aabner: 'far' });
    expect(ned({ far: true })).toHaveLength(12);
    const side = opstilTrae(mange, { midte: 'b06', op: 1, ned: 0 }).noder.filter((n) => n.y === 0).sort((a, b) => a.x - b.x);
    expect([side[0], side[side.length - 1]].map((n) => (n.slags === 'flere' ? n.tekst : null))).toEqual(['4 søskende før', '3 søskende efter']);
    // Af et udsnit, hvor faderen ikke er hentet med alle sine børn, siges intet tal.
    const kant = opstilTrae({ ...mange, ikkeHeltHentet: new Set(['far']) }, { midte: 'b06', op: 1, ned: 0 }).noder.flatMap((n) => (n.slags === 'flere' ? [n.tekst] : []));
    expect(kant.sort()).toEqual(['Flere søskende efter', 'Flere søskende før']);
  });

  it('den, læseren ikke må se, er hverken kort, streg eller antal', () => {
    const uden = model(M.persons.filter((p) => p.id !== 'c').map((p) => P(p.id, p.koen)), [['f1', 'gamle', 'gerda', ['otto', 'ole']], ['f2', 'otto', 'karen', ['a', 'b']]]);
    const o = opstilTrae(uden, { midte: 'a', op: 2, ned: 1 });
    expect(JSON.stringify(o)).not.toContain('"c"');
    expect(kortene(o).find((k) => k.noegle === '0')!.soeskende).toBe(1);
  });

  it('en vej folder kun vejens personer ud', () => {
    const o = opstilTrae(M, { midte: 'gamle', op: 0, ned: 0, aabne: { ngamle: true, notto: true }, spor: { personer: new Set(['gamle', 'otto', 'b']) } });
    expect(kortene(o).map((k) => k.id)).toEqual(['gamle', 'otto', 'b']);
    expect(o.noder.flatMap((n) => (n.slags === 'flere' ? [n.tekst] : []))).toEqual(['3 børn mere', '1 barn mere']);
  });

  it('en ring i data giver ikke en uendelig opstilling', () => {
    const ring = model([P('x', 'mand'), P('y', 'mand')], [['f1', 'x', null, ['y']], ['f2', 'y', null, ['x']]]);
    expect(opstilTrae(ring, { midte: 'x', op: 6, ned: 2, aabne: alleAabne(ring) }).noder.length).toBeLessThan(12);
  });
});

describe('opstilGrene', () => {
  it('stregerne passer med data, og intet dækker noget andet, med og uden åben gren', () => {
    for (const p of STOR.persons.filter((q) => /^[67]-/.test(q.id))) for (const smal of [false, true]) {
      const par = parentsOf(STOR, p.id)[0], bedste = par && parentsOf(STOR, par.id)[0];
      for (const vej of [[p.id], ...(bedste ? [[p.id, par.id, bedste.id]] : [])]) for (const op of [3, 5, 6]) {
        const o = opstilGrene(STOR, { vej, op, smal }), hvor = `${vej.join('^')} ${op} ${smal}`;
        proevStreger(STOR, o, hvor); proevOverlap(o, hvor);
        for (const g of o.noder.filter((n): n is TraeGren => n.slags === 'gren')) for (const a of g.pladser.flat()) {
          if (a.af) expect(parentsOf(STOR, a.af.id).map((x) => x.id), hvor).toContain(a.id);
        }
      }
    }
  });

  it('grenen nævner fælles aner og usikre led, og navnet følger køn', () => {
    const g = opstilGrene(M, { vej: ['f'], op: 3 }).noder.filter((n): n is TraeGren => n.slags === 'gren');
    expect(g.map((n) => [n.id, [...n.faelles].sort(), n.usikre])).toEqual([['ole', ['gamle', 'gerda'], 0], ['otto', ['gamle', 'gerda'], 0]]);
    expect(grenNavn(M, ['f', 'e', 'ole'])).toBe('Farfars aner');
    expect(grenNavn(M, ['f', 'a', 'otto'])).toBe('Morfars aner');
    expect(grenNavn(M, ['f', 'a', 'otto', 'gamle'])).toBe('Aner til Navn gamle');
  });

  it('på telefonen står en bedsteforælder uden kendte forældre stadig', () => {
    const ider = opstilGrene(M, { vej: ['f'], op: 3, smal: true }).noder.map((n) => (n.slags === 'flere' ? '' : n.id));
    expect(ider).toEqual(expect.arrayContaining(['ole', 'ida', 'otto', 'karen']));
  });
});

describe('veje og linjer', () => {
  it('alle veje til en ane, den sikre først', () => {
    expect(vejeOp(M, 'f', 'gamle')).toEqual([['f', 'a', 'otto', 'gamle'], ['f', 'e', 'ole', 'gamle']]);
    expect(vejeOp(M, 'f', 'f')).toEqual([]);
    expect(vejeOp(M, 'gamle', 'f')).toEqual([]);
  });
  it('fædrene og mødrene følges, så langt de kendes', () => {
    expect(foelgLinjen(M, 'f', 'mand')).toEqual(['f', 'e', 'ole', 'gamle']);
    expect(foelgLinjen(M, 'f', 'kvinde')).toEqual(['f', 'a', 'karen']);
  });
  it('generationerne har navne', () => {
    expect([-7, -2, 0, 1, 9].map(generationsNavn)).toEqual(['4×tipoldeforældre', 'Bedsteforældre', '', 'Børn', 'Efterkommere']);
  });
});

describe('fund fra gennemgangen af stamtræet', () => {
  it('en ane, der står to steder, folder sig ud dér, hvor der er flest led tilbage', () => {
    // x ← a ← c ← z og x ← b ← z ← w: z står først tre led oppe til venstre, men w er kun tre led fra x ad den korte vej.
    const m = model([P('x'), P('a', 'mand'), P('b', 'kvinde'), P('c', 'mand'), P('z', 'mand'), P('w', 'mand')],
      [['g1', 'a', 'b', ['x']], ['g2', 'c', null, ['a']], ['g3', 'z', null, ['c', 'b']], ['g4', 'w', null, ['z']]]);
    const o = opstilTrae(m, { midte: 'x', op: 3, ned: 0 });
    expect(kortene(o).filter((k) => k.id === 'w')).toHaveLength(1);
    expect(kortene(o).filter((k) => k.id === 'z').map((k) => [k.y, !!k.gentaget]).sort()).toEqual([[-2, false], [-3, true]]);
    proevStreger(m, o, 'z to steder');
  });

  it('en ægtefælle, som modellen har afvist som forælder, får ingen streg til barnet', () => {
    const m = model([P('far', 'mand', 1700), { ...P('foerste', 'kvinde', 1702), died: 1730 }, P('anden', 'kvinde', 1710), P('barn', null, 1750), P('lille', null, 1752)],
      [['h1', 'far', 'foerste', ['barn']], ['h2', 'far', 'anden', ['lille']]]);
    expect(parentsOf(m, 'barn').map((p) => p.id)).toEqual(['far']); // moderen døde 20 år før fødslen
    proevStreger(m, opstilTrae(m, { midte: 'far', op: 0, ned: 1 }), 'afvist mor');
  });
});
