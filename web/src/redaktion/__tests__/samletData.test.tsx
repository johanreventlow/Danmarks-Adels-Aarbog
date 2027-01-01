// @vitest-environment jsdom
// Den samlede sides data (#552): gruppen, ét kald til fakta for hele gruppen, evidens pr. række, og hvad der sker ved fejl.
import { act, renderHook, waitFor } from '@testing-library/react';
import { beforeEach, describe, expect, test, vi } from 'vitest';

const db = vi.hoisted(() => ({
  kald: [] as { tabel: string; subjekt?: unknown }[], rpc: [] as { fn: string; args: unknown }[],
  tabeller: {} as Record<string, Record<string, unknown>[]>, fejl: new Set<string>(), loadModel: vi.fn(),
}));
vi.mock('../../supabase', () => {
  const kaede = (tabel: string) => {
    const post: { tabel: string; subjekt?: unknown } = { tabel };
    db.kald.push(post);
    let filtre: ((r: Record<string, unknown>) => boolean)[] = [];
    const svar = () => (db.fejl.has(`${tabel}:${String(post.subjekt)}`)
      ? { data: null, error: { message: 'afbrudt' } }
      : { data: (db.tabeller[tabel] ?? []).filter((r) => filtre.every((f) => f(r))), error: null });
    const q: Record<string, unknown> = {};
    for (const m of ['select', 'order', 'not', 'is', 'or']) q[m] = () => q;
    q.eq = (k: string, v: unknown) => { if (k === 'subjekt_id') post.subjekt = v; filtre = [...filtre, (r) => !(k in r) || r[k] === v]; return q; };
    q.in = (k: string, v: unknown[]) => { filtre = [...filtre, (r) => !(k in r) || v.includes(r[k])]; return q; };
    q.range = async () => svar();
    q.maybeSingle = async () => ({ data: null, error: null });
    q.then = (ok: (v: unknown) => unknown, nej?: (e: unknown) => unknown) => Promise.resolve(svar()).then(ok, nej);
    return q;
  };
  return { supabase: {
    from: kaede,
    rpc: async (fn: string, args: unknown) => { db.rpc.push({ fn, args }); if (fn === 'person_offentlig') return db.fejl.has(fn) ? { data: null, error: { message: 'afbrudt' } } : { data: (args as { pid: number }).pid === Number(GAMMEL), error: null }; return { data: fn === 'narrative_record_contract_version' ? 2 : [], error: null }; },
    auth: { onAuthStateChange: () => ({ data: { subscription: { unsubscribe() {} } } }) },
  } };
});
vi.mock('../../data/model', async (orig) => ({ ...(await orig<typeof import('../../data/model')>()), loadModel: db.loadModel }));

import { feltForFaktatype, findGruppe, hentPersonStatus, hentSamlet } from '../samletData';
import { useSamletModel } from '../useSamletModel';
import type { Model } from '../../data/types';
import { GAMMEL, GRUPPE, NY, model, udskudt } from './fixtur';

beforeEach(() => {
  db.kald = []; db.rpc = []; db.fejl = new Set(); db.loadModel.mockReset();
  db.tabeller = { person: [
    { id: Number(GAMMEL), visning_foedt: null, visning_doed: null, visning_floruit: null, levende: false, privat: false, staged: false },
    { id: Number(NY), visning_foedt: '1702', visning_doed: '', visning_floruit: null, levende: false, privat: false, staged: true, visning_fuldt_navn: 'Henrik Eksempel' },
  ] };
});

describe('findGruppe', () => {
  test('alias_id_samme_side: et id fra enhver udgave giver samme gruppe, med den nyeste først', () => {
    expect(findGruppe(model(), GAMMEL)).toEqual(GRUPPE);
    expect(findGruppe(model(), NY)).toEqual(GRUPPE);
  });
  test('ukendt_id giver null, også for navne, ethvert objekt har', () => {
    for (const id of ['900999', 'constructor', '']) expect(findGruppe(model(), id)).toBeNull();
  });
  test('uafklaret_gruppe er rækken alene', () => {
    expect(findGruppe(model({ sammeSomKarantaene: ['900003', '900004'] }), '900003')).toEqual({ ids: ['900003'], nyesteId: '900003', uafklaret: true });
  });
  test('en person i én udgave er en gruppe med én række', () => {
    expect(findGruppe(model(), '900003')).toEqual({ ids: ['900003'], nyesteId: '900003', uafklaret: false });
  });
});

test('den foldede model siger, hvilke rækker der ikke kunne foldes entydigt', async () => {
  const warn = vi.spyOn(console, 'warn').mockImplementation(() => {});
  db.tabeller.relation = [{ id: 900501, subjekt_id: Number(NY), objekt_id: Number(GAMMEL) }, { id: 900502, subjekt_id: Number(GAMMEL), objekt_id: Number(NY) }];
  db.tabeller.conclusion = [{ target_id: '900501' }, { target_id: '900502' }]; // hver peger på den anden
  const { loadModel } = await vi.importActual<typeof import('../../data/model')>('../../data/model');
  const m = await loadModel();
  expect([...m.sammeSomKarantaene!].sort()).toEqual([NY, GAMMEL]);
  expect(findGruppe(m, GAMMEL)).toEqual({ ids: [GAMMEL], nyesteId: GAMMEL, uafklaret: true });
  warn.mockRestore();
});

describe('hentSamlet', () => {
  test('to_laesninger: ét kald til fakta for hele gruppen og én evidenslæsning pr. række', async () => {
    await hentSamlet(model(), GRUPPE);
    expect(db.rpc.filter((r) => r.fn === 'public_person_facts').map((r) => r.args)).toEqual([{ p_person_ids: [Number(NY), Number(GAMMEL)] }]);
    expect(db.kald.filter((k) => k.tabel === 'fact' && k.subjekt !== undefined).map((k) => k.subjekt)).toEqual([Number(NY), Number(GAMMEL)]);
  });
  test('livsrækkerne har alle gruppens id\'er, den nyeste først, også uden datoer eller uden række', async () => {
    db.tabeller.person = db.tabeller.person.filter((p) => p.id === Number(NY));
    expect((await hentSamlet(model(), GRUPPE)).livsraekker).toEqual([
      { id: NY, foedt: '1702', doed: null, floruit: null, udgaveAar: null }, { id: GAMMEL, foedt: null, doed: null, floruit: null, udgaveAar: null }]);
  });
  test('uden_evidens: fejler én rækkes evidens, er evidensen null, og resten står', async () => {
    db.fejl.add(`fact:${GAMMEL}`);
    const warn = vi.spyOn(console, 'warn').mockImplementation(() => {});
    const s = await hentSamlet(model(), GRUPPE);
    expect([s.evidens, s.egne.size, s.livsraekker.length]).toEqual([null, 0, 2]);
    warn.mockRestore();
  });
  test('redaktørens egne påstande er dem, der ikke er uforanderlige; relationerne bærer række, periodeart og »ikke et gods«', async () => {
    db.tabeller.fact = [{ id: 900201, subjekt_id: Number(GAMMEL), faktatype: 'død', sted_id: null }];
    db.tabeller.assertion = [
      { id: 900301, target_type: 'fact', target_id: 900201, vaerdi_tekst: '1741', uforanderlig: true },
      { id: 900302, target_type: 'fact', target_id: 900201, vaerdi_tekst: '1747', uforanderlig: false }];
    db.tabeller.conclusion = [{ target_id: 900201, valgt_assertion_id: 900302, status: 'afklaret' }];
    db.tabeller.relation = [
      { id: 900402, subjekt_id: Number(NY), objekt_type: 'estate', objekt_id: 900050, rolle: 'forpagter', periode_raw: '(1710)', period_type: null },
      { id: 900401, subjekt_id: Number(GAMMEL), objekt_type: 'organisation', objekt_id: 900060, rolle: 'amtmand', periode_raw: null, period_type: 'floruit' }];
    db.tabeller.estate = [{ id: 900050, navn: 'Eksempelgård', slags: 'ikke_gods' }];
    const s = await hentSamlet(model(), GRUPPE);
    expect([...s.egne]).toEqual(['900302']);
    expect(s.evidens!.get(GAMMEL)!.map((f) => f.felt)).toEqual(['doed']);
    expect(s.relationer.map((r) => [r.relationId, r.personId, r.periodType, r.ikkeGods])).toEqual([
      [900401, GAMMEL, 'floruit', false], [900402, NY, null, true]]);
  });
  test('synligheden læses pr. række', async () => {
    const s = await hentPersonStatus(GRUPPE.ids);
    expect(s.map((r) => [r.id, r.upubliceret, r.skjult, r.navn])).toEqual([[NY, true, true, 'Henrik Eksempel'], [GAMMEL, false, false, null]]);
  });
  test('kan databasen ikke sige, om gæster ser personen, er det en fejl og aldrig »synlig«', async () => {
    db.fejl.add('person_offentlig');
    await expect(hentPersonStatus(GRUPPE.ids)).rejects.toThrow('om gæster kan se personen');
  });
  test('faktatypen omsættes til skrivelagets nøgle ét sted; en ukendt type har ingen', () => {
    expect([feltForFaktatype('død'), feltForFaktatype('fødsel'), feltForFaktatype('eksempeltype'), feltForFaktatype('constructor')]).toEqual(['doed', 'foedt', null, null]);
  });
});

describe('useSamletModel', () => {
  test('hentes først, når siden er åben, og kasseres, når arbejdsbordet har hentet sin egen model igen eller melder en ny gruppe', async () => {
    const [a, b, c] = [model(), model(), model()];
    const sen = udskudt();
    db.loadModel.mockResolvedValueOnce(a).mockReturnValueOnce(sen.loefte).mockResolvedValueOnce(c);
    const raa1 = {} as Model, raa2 = {} as Model;
    const { result, rerender } = renderHook((p: { aktiv: boolean; raa: Model | null; rev: number }) => useSamletModel(p.aktiv, p.raa, p.rev),
      { initialProps: { aktiv: false, raa: null as Model | null, rev: 0 } });
    expect(db.loadModel).not.toHaveBeenCalled();
    rerender({ aktiv: true, raa: null, rev: 0 });
    await waitFor(() => expect(result.current.model).toBe(a));
    rerender({ aktiv: true, raa: raa1, rev: 0 }); // arbejdsbordets første hentning ændrer intet
    expect(result.current.model).toBe(a);
    rerender({ aktiv: true, raa: raa2, rev: 0 });
    expect(result.current.model).toBeNull();
    rerender({ aktiv: true, raa: raa2, rev: 1 });
    await waitFor(() => expect(result.current.model).toBe(c));
    await act(async () => { sen.loes(b); await sen.loefte; }); // svaret på den kasserede hentning
    expect(result.current.model).toBe(c);
    expect(db.loadModel).toHaveBeenCalledTimes(3);
  });
  test('en fejl vises og kan prøves igen', async () => {
    db.loadModel.mockRejectedValueOnce(new Error('afbrudt')).mockResolvedValueOnce(model());
    const { result } = renderHook(() => useSamletModel(true, null, 0));
    await waitFor(() => expect(result.current.fejl).not.toBeNull());
    act(() => result.current.proevIgen());
    await waitFor(() => expect(result.current.model).not.toBeNull());
    expect(result.current.fejl).toBeNull();
  });
});
