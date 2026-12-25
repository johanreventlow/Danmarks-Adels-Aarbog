import { describe, expect, it, vi } from 'vitest';
import { forsideKandidater, hentForsideKandidater, type PersonDatoRaekke } from '../kandidater';

// Opdigtede personer (repoet er offentligt). dagsAar 2027 = filen bygget i 2026 med et års margen.
const p = (id: number, foedt: string | null, doed: string | null): PersonDatoRaekke =>
  ({ id, visning_foedt: foedt, visning_doed: doed });
const VOKSEN = p(1, '1700', '1760');
const BARN = p(2, '1700', '1701');
const UNG_DOED = p(3, null, '† ung');
const NYLIG = p(4, '1930', '2010');
const UDEN_DATOER = p(5, null, null);

describe('forsideKandidater (#607 pkt 1c)', () => {
  it('kun personer, hvis livsdatoer kan give et forsidekort', () => {
    expect(forsideKandidater([VOKSEN, BARN, UNG_DOED, NYLIG, UDEN_DATOER], [], 2027)).toEqual([1]);
  });

  it('død for præcis 25 år siden næste år er med (filen kan bruges hen over nytår)', () => {
    expect(forsideKandidater([p(6, '1940', '2002')], [], 2027)).toEqual([6]);
    expect(forsideKandidater([p(6, '1940', '2002')], [], 2026)).toEqual([]);
  });

  it('hele samme_som-gruppen er med, hvis én række består — også en række uden datoer, der kan bære biografien', () => {
    const kanter = [{ subjekt_id: 5, objekt_id: 1 }];
    expect(forsideKandidater([VOKSEN, UDEN_DATOER, BARN], kanter, 2027)).toEqual([1, 5]);
    // Også gennem flere led og uanset retningen.
    expect(forsideKandidater([VOKSEN, UDEN_DATOER, p(7, null, null)],
      [{ subjekt_id: 7, objekt_id: 5 }, { subjekt_id: 1, objekt_id: 5 }], 2027)).toEqual([1, 5, 7]);
  });

  it('en gruppe, hvor ingen række består, er ude', () => {
    expect(forsideKandidater([VOKSEN, BARN, UDEN_DATOER], [{ subjekt_id: 2, objekt_id: 5 }], 2027)).toEqual([1]);
  });

  it('uden samme_som-relationerne (null) er alle med', () => {
    expect(forsideKandidater([NYLIG, VOKSEN, BARN], null, 2027)).toEqual([1, 2, 4]);
  });
});

type Svar = { data: unknown; error: unknown };
const klient = (svar: Record<string, Svar>) => ({
  from(table: string) {
    const b: Record<string, unknown> = {};
    for (const m of ['select', 'eq', 'in', 'order']) b[m] = () => b;
    b.range = async () => svar[table];
    return b;
  },
  rpc: vi.fn(),
});

describe('hentForsideKandidater', () => {
  it('giver alle synlige id\'er som sorterede tal og kandidaterne', async () => {
    const sb = klient({
      person: { data: [p(12, '1700', '1760'), { ...BARN, id: '3' }, p(7, null, null)], error: null },
      relation: { data: [{ subjekt_id: 7, objekt_id: 12 }], error: null },
    });
    expect(await hentForsideKandidater(sb as never, 2027)).toEqual({ personIder: [3, 7, 12], kandidater: [7, 12], gruppe: expect.any(Function) });
  });

  it('fejler samme_som-relationerne, hentes der for alle', async () => {
    const warn = vi.spyOn(console, 'warn').mockImplementation(() => {});
    const sb = klient({
      person: { data: [VOKSEN, BARN], error: null },
      relation: { data: null, error: { message: 'timeout' } },
    });
    expect(await hentForsideKandidater(sb as never, 2027)).toEqual({ personIder: [1, 2], kandidater: [1, 2], gruppe: null });
    expect(warn).toHaveBeenCalled();
    warn.mockRestore();
  });

  it('fejler personlisten, kastes der', async () => {
    const sb = klient({ person: { data: null, error: { message: 'timeout' } }, relation: { data: [], error: null } });
    await expect(hentForsideKandidater(sb as never, 2027)).rejects.toBeTruthy();
  });
});
