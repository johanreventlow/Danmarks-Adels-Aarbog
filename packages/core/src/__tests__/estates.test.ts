import { describe, expect, it } from 'vitest';
import { BESIDDELSE_ROLLER, ESTATE_SLAGS, GODS_ROLLER, erBesiddelse, MAJORAT_SLAGS, erIkkeGods, estateArtEtiket, estateKanonisk, godserPaaKortet } from '../estates';

describe('estates', () => {
  it('ESTATE_SLAGS er præcis de fem koder', () => {
    expect([...ESTATE_SLAGS]).toEqual(['gård', 'grevskab', 'baroni', 'stamhus', 'ikke_gods']);
  });
  it('MAJORAT_SLAGS er grevskab, baroni og stamhus — ikke gård', () => {
    expect([...MAJORAT_SLAGS].sort()).toEqual(['baroni', 'grevskab', 'stamhus']);
    expect(MAJORAT_SLAGS.has('gård')).toBe(false);
    expect(MAJORAT_SLAGS.has('ikke_gods')).toBe(false);
  });
  it('estateArtEtiket giver label, og null for NULL og ukendt', () => {
    expect(estateArtEtiket('grevskab')).toBe('Grevskab');
    expect(estateArtEtiket('gård')).toBe('Gård');
    expect(estateArtEtiket('ikke_gods')).toBe('Ikke et gods');
    expect(estateArtEtiket(null)).toBeNull();
    expect(estateArtEtiket('ukendt')).toBeNull();
    expect(estateArtEtiket('toString')).toBeNull();
  });
  it('erIkkeGods er kun sand for ikke_gods', () => {
    expect(erIkkeGods('ikke_gods')).toBe(true);
    for (const s of ['gård', 'grevskab', 'baroni', 'stamhus', '', null, undefined]) expect(erIkkeGods(s)).toBe(false);
  });
  it('estateKanonisk følger sammenlagt_i og lader andre id uberørte', () => {
    const m = new Map([['405', '5']]);
    expect(estateKanonisk('405', m)).toBe('5');
    expect(estateKanonisk('5', m)).toBe('5');
    expect(estateKanonisk('9', new Map())).toBe('9');
  });
  it('estateKanonisk hænger ikke på cyklus og stopper efter 10 skridt', () => {
    expect(estateKanonisk('a', new Map([['a', 'b'], ['b', 'a']]))).toBe('b');
    const kaede = new Map(Array.from({ length: 30 }, (_, i) => [`k${i}`, `k${i + 1}`] as [string, string]));
    expect(estateKanonisk('k0', kaede)).toBe('k10');
  });
  it('godserPaaKortet udelader »ikke et gods« og sammenlagte rækker (de beholder deres sted_id), ikke hører under', () => {
    const estates = [
      { id: 5, slags: 'gård', sted_id: 1 },
      { id: 405, slags: null, sted_id: 1 }, // lagt sammen i 5
      { id: 7, slags: 'grevskab', sted_id: 2 },
      { id: 9, slags: 'ikke_gods', sted_id: 3 },
    ];
    const rels = [
      { subjekt_id: 405, objekt_id: 5, rolle: 'sammenlagt_i' },
      { subjekt_id: 5, objekt_id: 7, rolle: 'hører_under' },
    ];
    expect(godserPaaKortet(estates, rels).map((e) => e.id)).toEqual([5, 7]);
    expect(godserPaaKortet(estates, []).map((e) => e.id)).toEqual([5, 405, 7]);
  });
});

describe('besiddelsesreglen', () => {
  it('GODS_ROLLER og BESIDDELSE_ROLLER har de aftalte værdier', () => {
    expect([...GODS_ROLLER]).toEqual(['ejer', 'medejer', 'panthaver', 'forpagter', 'lejer']);
    expect([...BESIDDELSE_ROLLER]).toEqual(['ejer', 'medejer', 'panthaver']);
  });
  it('ejer, medejer og panthaver er besiddelse (uanset versaler)', () => {
    expect(erBesiddelse('ejer') && erBesiddelse('Medejer') && erBesiddelse('panthaver')).toBe(true);
  });
  it('forpagter, lejer, NULL og fremmede roller er det ikke', () => {
    expect(erBesiddelse('forpagter') || erBesiddelse('lejer') || erBesiddelse(null) || erBesiddelse(undefined) || erBesiddelse('afbildet')).toBe(false);
  });
});
