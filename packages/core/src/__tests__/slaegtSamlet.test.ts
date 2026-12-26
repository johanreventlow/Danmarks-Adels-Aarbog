// #622 trin 4, del C: hele slægten i to kald, fælles for web og mobil. Facit er svarene fra en rigtig database (tests/fixtures).
import { readFileSync } from 'node:fs';
import { describe, expect, it, vi } from 'vitest';
import { hentSlaegtSamlet, SlaegtKanIkkeBruges, type FamilierSvar, type PersonerSvar } from '../slaegtSamlet';

const PERSONER = 'public_slaegt_personer', FAMILIER = 'public_slaegt_familier';
const { fuld } = JSON.parse(readFileSync(new URL('../../../../tests/fixtures/person-kreds-622.json', import.meta.url), 'utf8')) as {
  fuld: Omit<PersonerSvar & FamilierSvar, 'version'> };
const { personer, slaegter_uden_linje, ...familier } = fuld;
const SVAR: Record<string, unknown> = { [PERSONER]: { version: 1, personer, slaegter_uden_linje }, [FAMILIER]: { version: 1, ...familier } };
type Svar = { data: unknown; error: unknown };
const fejl = (code: string): Svar => ({ data: null, error: { code, message: 'opdigtet fejl' } });

// Svarene pr. funktion, ét pr. forsøg; er listen brugt op, svarer databasen rigtigt.
function hent(afvig: Record<string, Svar[]> = {}) {
  const rpc = vi.fn(async (navn: string, _args: object, _valg: { get: true }): Promise<Svar> => afvig[navn]?.shift() ?? { data: SVAR[navn], error: null });
  const svar = hentSlaegtSamlet({ rpc }, {
    kanGaaOver: (e) => (e as { code?: string }).code !== '42501',
    medGenforsoeg: async (_hvad, _ventMs, kald, igen = () => true) => { try { return await kald(); } catch (e) { if (!igen(e)) throw e; return kald(); } },
  });
  return { svar, antal: (navn: string) => rpc.mock.calls.filter(([n]) => n === navn).length, rpc };
}

describe('hentSlaegtSamlet', () => {
  it('giver svarenes rækker uændret og i samme orden, og evidensen samlet pr. person, familie og linje', async () => {
    const { svar, rpc } = hent();
    const r = await svar;
    expect(r.persons).toBe(personer);
    expect(r.udenLinje).toBe(slaegter_uden_linje);
    expect(r.members).toBe(familier.familiemedlemmer);
    expect(r.postRows).toBe(familier.postmarkeringer);
    expect(r.sammeSom).toEqual(familier.samme_som.map((k) => ({ alias: String(k.alias), canonical: String(k.canonical) })));
    expect(r.foraeldreUkendt).toEqual({ facts: familier.foraeldre_ukendt.fakta, conclusions: familier.foraeldre_ukendt.konklusioner,
      assertions: familier.foraeldre_ukendt.paastande, citations: familier.foraeldre_ukendt.henvisninger });
    // Alt er repræsenteret i facit, så ingen af linjerne ovenfor sammenligner tomt med tomt.
    const maal = [r.persons, r.udenLinje!, r.members, r.postRows, r.sammeSom, r.foraeldreUkendt.facts, r.foraeldreUkendt.citations, Object.keys(r.skilsmisser!), Object.keys(r.foedenavne), Object.keys(r.adelsnavne)];
    expect(maal.every((l) => l.length > 0)).toBe(true);
    // GET: Supabase-klienten prøver kun GET igen af sig selv ved netudfald og 503.
    expect(rpc.mock.calls).toEqual([[PERSONER, {}, { get: true }], [FAMILIER, {}, { get: true }]]);
  });

  it('en database uden feltet slaegter_uden_linje svarer som før', async () => {
    const r = await hent({ [PERSONER]: [{ data: { version: 1, personer }, error: null }] }).svar;
    expect(r.persons).toBe(personer);
    expect(r.udenLinje).toBeUndefined();
  });

  it.each([PERSONER, FAMILIER])('%s: et tidsudløb → ét genforsøg af netop det kald; to → afvisning med databasens fejl', async (navn) => {
    const en = hent({ [navn]: [fejl('57014')] });
    await expect(en.svar).resolves.toBeTruthy();
    expect([en.antal(PERSONER), en.antal(FAMILIER)].sort()).toEqual([1, 2]);
    const to = hent({ [navn]: [fejl('57014'), fejl('57014')] });
    await expect(to.svar).rejects.toMatchObject({ code: '57014' });
    expect(to.antal(navn)).toBe(2);
  });

  it.each([
    ['PGRST202', fejl('PGRST202'), true], ['42883', fejl('42883'), true], ['ukendt version', { data: { version: 2 }, error: null }, true],
    ['tom liste', { data: [], error: null }, false], ['null', { data: null, error: null }, false],
  ])('%s på ét af kaldene → SlaegtKanIkkeBruges uden genforsøg', async (_navn, svar, sikkert) => {
    for (const navn of [PERSONER, FAMILIER]) {
      const h = hent({ [navn]: [svar as Svar] });
      const e = await h.svar.catch((x: unknown) => x);
      expect(e).toBeInstanceOf(SlaegtKanIkkeBruges);
      expect(e).toMatchObject({ sikkert });
      expect(h.antal(navn)).toBe(1);
    }
  });

  it('en varig fejl (manglende rettighed) prøves ikke igen og er ikke »kan ikke bruges«', async () => {
    const h = hent({ [PERSONER]: [fejl('42501')] });
    const e = await h.svar.catch((x: unknown) => x);
    expect(e).toMatchObject({ code: '42501' });
    expect(e).not.toBeInstanceOf(SlaegtKanIkkeBruges);
    expect(h.antal(PERSONER)).toBe(1);
  });
});
