// Review 37 Y2: loadModel's samme_som-led. En fejl giver ikke længere en model med tavse dubletpersoner, og
// redaktionen (collapse: false) henter hverken relationer eller konklusioner til collapse.
import { beforeEach, describe, expect, it, vi } from 'vitest';

const hentet: string[] = [];
let relationFejler = false;

const TABELLER: Record<string, unknown[]> = {
  person: [
    { id: 1, visning_navn: 'A', visning_fuldt_navn: 'A', visning_foedt: null, visning_doed: null, visning_titel: null, koen: 'mand', privat: false },
    { id: 2, visning_navn: 'A', visning_fuldt_navn: 'A', visning_foedt: null, visning_doed: null, visning_titel: null, koen: 'mand', privat: false },
  ],
  relation: [{ id: 10, subjekt_id: 2, objekt_id: 1 }],
  conclusion: [{ target_id: 10 }],
};

function kaede(t: string) {
  const svar = () => (t === 'relation' && relationFejler
    ? { data: null, error: { message: 'relation utilgængelig' } }
    : { data: TABELLER[t] ?? [], error: null });
  const q: Record<string, unknown> = {};
  for (const m of ['select', 'in', 'or', 'order', 'not', 'is']) q[m] = () => q;
  q.eq = (_k: string, v: unknown) => { if (v === 'samme_som') hentet.push('samme_som'); return q; };
  q.range = async (a: number, b: number) => {
    const s = svar();
    return s.error ? s : { data: (s.data as unknown[]).slice(a, b + 1), error: null };
  };
  q.then = (res: (v: unknown) => unknown, rej?: (e: unknown) => unknown) => Promise.resolve(svar()).then(res, rej);
  return q;
}

vi.mock('../../supabase', () => ({
  supabase: {
    from: (t: string) => { hentet.push(t); return kaede(t); },
    rpc: () => kaede('rpc'),
  },
}));

vi.mock('../genforsoeg', async (orig) => {
  const m = await orig<typeof import('../genforsoeg')>();
  // Genforsøget uden ventetid i testen, så intet genforsøg hænger over i næste test.
  return { ...m, medGenforsoeg: <T,>(hvad: string, _ventMs: number, kald: () => Promise<T>, proevIgen?: (e: unknown) => boolean) => m.medGenforsoeg(hvad, 0, kald, proevIgen) };
});

const { loadModel } = await import('../model');

beforeEach(() => { hentet.length = 0; relationFejler = false; });

describe('loadModel samme_som (review 37 Y2)', () => {
  it('folder en afklaret samme_som-alias ind i den kanoniske person', async () => {
    const model = await loadModel();
    expect(model.canonicalIdById?.['2']).toBe('1');
    expect(model.persons.map((p) => p.id)).toEqual(['1']);
  });

  it('en vedvarende fejl afviser loadModel i stedet for at vise dubletter', async () => {
    const warn = vi.spyOn(console, 'warn').mockImplementation(() => {});
    relationFejler = true;
    await expect(loadModel()).rejects.toMatchObject({ message: 'relation utilgængelig' });
    warn.mockRestore();
  });

  it('collapse: false henter hverken relation eller conclusion til collapse', async () => {
    relationFejler = true; // ville afvise, hvis den blev hentet
    const model = await loadModel({ collapse: false });
    expect(model.persons.map((p) => p.id).sort()).toEqual(['1', '2']);
    // #541: relation hentes tolerant til postmarkeringerne (med genforsøg, #444 §3); collapse-kanterne
    // (samme_som: relation + conclusion) hentes ikke.
    expect(hentet).not.toContain('samme_som');
    expect(hentet).not.toContain('conclusion');
  });

  // Review 37 M11: redaktionens fold-prognose bygger på det rå grundlag; den offentlige model bærer det ikke.
  it('collapse: false bærer grundlagDb med alle personer; den offentlige model gør ikke', async () => {
    const redaktion = await loadModel({ collapse: false });
    expect(redaktion.grundlagDb?.persons.map((p) => p.id).sort()).toEqual(['1', '2']);
    expect(redaktion.grundlagDb?.unions).toBeDefined();
    expect((await loadModel()).grundlagDb).toBeUndefined();
  });
});
