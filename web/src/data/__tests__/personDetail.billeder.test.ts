// R38-23: biografien venter kun på svaret på, OM personen har billeder; selve billederne kommer i mediaSenere.
import { beforeEach, describe, expect, it, vi } from 'vitest';

type Opts = { vedKoblinger?: (antal: number) => void; kastVedFejl?: boolean };
const media = vi.hoisted(() => ({ hent: null as unknown as (ids: number[], o: Opts) => Promise<unknown[]> }));
vi.mock('../media', () => ({ fetchPersonMedia: (ids: number[], o: Opts) => media.hent(ids, o), fetchObjectMedia: async () => new Map() }));
vi.mock('../../supabase', () => {
  const q: Record<string, unknown> = {};
  for (const m of ['select', 'eq', 'in', 'not', 'is', 'order', 'range', 'limit']) q[m] = () => q;
  q.then = (ok: (v: unknown) => unknown) => Promise.resolve({ data: [], error: null }).then(ok);
  return { supabase: {
    from: () => q,
    rpc: (n: string) => Promise.resolve({ data: n === 'narrative_record_contract_version' ? 2 : [], error: null }),
  } };
});
const { fetchPersonDetail } = await import('../public');

const B = { id: '1', url: 'signed:1' };
beforeEach(() => { vi.spyOn(console, 'warn').mockImplementation(() => undefined); });

describe('fetchPersonDetail: billeder', () => {
  it('teksten venter ikke på billederne', async () => {
    let loes!: (m: unknown[]) => void;
    media.hent = (_i, o) => { o.vedKoblinger?.(1); return new Promise((r) => { loes = r; }); };
    const d = await fetchPersonDetail('1');
    expect(d.media).toBeNull();
    loes([B]);
    expect(await d.mediaSenere).toEqual({ media: [B], mediaFejl: false });
  });
  it('ingen koblinger: ingen billeder med det samme, og intet kommer senere', async () => {
    media.hent = async (_i, o) => { o.vedKoblinger?.(0); return []; };
    const d = await fetchPersonDetail('1');
    expect(d.media).toEqual([]);
    expect(d.mediaFejl).toBe(false);
    expect(d.mediaSenere).toBeUndefined();
  });
  it('koblingsopslaget fejler: teksten vises, og fejlen er ikke »ingen billeder«', async () => {
    media.hent = async (_i, o) => { expect(o.kastVedFejl).toBe(true); throw new Error('opdigtet fejl'); };
    const d = await fetchPersonDetail('1');
    expect([d.media, d.mediaFejl]).toEqual([[], true]);
  });
  it('koblinger, men intet billede kunne signeres: fejl', async () => {
    media.hent = async (_i, o) => { o.vedKoblinger?.(1); await new Promise((r) => setTimeout(r, 20)); return [{ ...B, url: null }]; };
    const d = await fetchPersonDetail('1');
    expect((d.mediaSenere ? await d.mediaSenere : d).mediaFejl).toBe(true);
  });
});
