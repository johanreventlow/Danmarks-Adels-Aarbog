// #622 trin 4, opgave 7: personens kreds bygger samme model som hele slægtens for det, personsiden bruger, for hver testperson i facitfilen.
// At siden selv bliver ens, prøves i components/__tests__/PersonSide.kreds.test.tsx.
import { personensAdelsnavn, soeg } from '@daa/core';
import { afterEach, beforeAll, beforeEach, describe, expect, it, vi } from 'vitest';
import type { Raekke } from '@daa/core/test/attrapBase';
import { personMemberIds } from '../personMembers';
import type { AppModel, FamilieModel } from '../types';
import type { Sb } from '../forside/kilder';
import { facitBase, laesFacit, medFoldetStifter, type Facit } from './facitKreds';

const base = vi.hoisted(() => ({ nu: null as unknown as ReturnType<typeof import('./facitKreds').facitBase> }));
vi.mock('../../supabase', () => ({ supabase: { from: (t: string) => base.nu.from(t), rpc: (f: string, a: Raekke) => base.nu.rpc(f, a) } }));
const { loadModel } = await import('../model');
const { hentKreds } = await import('../kreds');

const facit = laesFacit();
const som = (b: unknown) => b as Sb;
const hentFuld = async (f: Facit): Promise<AppModel> => { base.nu = facitBase(f); return loadModel(); };
const kredsAf = async (f: Facit, id: string) => {
  const svar = await hentKreds(som(facitBase(f)), id);
  if (!('kreds' in svar)) throw new Error(`ingen kreds for ${id}: ${JSON.stringify(svar)}`);
  return svar.kreds;
};
const kanon = (m: FamilieModel, id: string) => m.canonicalIdById?.[id] ?? id;

// Skrevet ud i hånden: 52/53 er en mand og en kvinde, der ikke kan være samme person (54 og 55 er ægtefælle og barn), og 56-58 peger på hinanden i ring.
const AFVIST = ['52', '53', '54', '55', '56', '57', '58'];
const SKJULTE = ['40', '41', '43', '44', '45', '47', '48', '70', '79']; // 79 findes slet ikke
const alle = Object.keys(facit.kredse);
const VISTE = alle.filter((id) => !AFVIST.includes(id) && !SKJULTE.includes(id));

let warn: ReturnType<typeof vi.spyOn>;
beforeEach(() => { warn = vi.spyOn(console, 'warn').mockImplementation(() => {}); });
afterEach(() => vi.restoreAllMocks());

describe('kredsen mod hele slægtens model', () => {
  let fuld: AppModel;
  beforeAll(async () => { vi.spyOn(console, 'warn').mockImplementation(() => {}); fuld = await hentFuld(facit); });

  it('facitfilen dækker det, den skal (ens svar er ikke nok, hvis begge er forkerte)', () => {
    expect(VISTE).toHaveLength(43);
    expect([kanon(fuld, '2'), kanon(fuld, '3'), kanon(fuld, '4')]).toEqual(['1', '1', '4']); // to led foldes; en uafklaret gør ikke
    expect(fuld.foedenavne).toMatchObject({ 6: 'Sommerfugl', 10: 'Havgus', 26: 'Stormvejr' });
    expect(['1', '19', '34', '72'].map((id) => fuld.byId[id].name)).toEqual(['Alf Vintermåne', 'Unavngivet barn', 'Unavngivet barn', '(uden navn)']);
    expect(fuld.indexes.parentsByChild['1']).toEqual(['5', '6', '9']); // udgaverne nævner hver sin mor
    expect(fuld.lineage!.list.map((l) => l.headId)).toEqual(['5', '71', '62']);
  });

  it('en skjult eller ukendt person: findesIkke, netop når den fulde model heller ikke har hende', async () => {
    for (const id of alle) {
      const svar = await hentKreds(som(facitBase(facit)), id);
      expect('findesIkke' in svar, id).toBe(SKJULTE.includes(id));
      expect(!fuld.byId[kanon(fuld, id)], id).toBe(SKJULTE.includes(id));
    }
  });

  it('en gruppe, kontrollen afviser, giver den fulde model for alle, der har den i kredsen', async () => {
    for (const id of AFVIST) expect(await hentKreds(som(facitBase(facit)), id), id).toEqual({ brugFuld: true, grund: 'afvist-gruppe' });
  });

  it.each(VISTE)('person %s: samme kanoniske id, medlemmer og kildekontekst til detaljehentningen', async (id) => {
    const kreds = await kredsAf(facit, id);
    const k = kreds.fokusId;
    expect(k).toBe(kanon(fuld, id));
    const medlemmer = personMemberIds(k, fuld.byId[k]);
    expect(personMemberIds(k, kreds.byId[k])).toEqual(medlemmer);
    expect(medlemmer).toContain(id);
    expect(kreds.udgaver).toEqual(fuld.udgaver);
    // Kredsens opslag har kun kredsens rækker (og stifternes); detaljen slår kun personens egne op.
    const egne = (m: FamilieModel) => medlemmer.map((r) => [m.udgaveForPersonRaekke?.[r], m.koordinatForPersonRaekke?.[r]]);
    expect(egne(kreds)).toEqual(egne(fuld));
    expect(kreds.sourcesBy![k]).toEqual(fuld.sourcesBy![k]); // tom → detaljen henter kilden fra citationerne
  });

  it.each(VISTE)('person %s: alle i kredsen har samme navn, år, titel, fødenavn og poster som i den fulde model', async (id) => {
    const kreds = await kredsAf(facit, id);
    for (const p of Object.values(kreds.byId)) {
      // parentId og spouse er afledt af familierne, og dem har en person i kanten ikke med.
      const uden = ({ parentId: _f, spouse: _a, ...rest }: typeof p) => rest;
      expect(uden(p), p.id).toEqual(uden(fuld.byId[p.id]));
      if (p.id === kreds.fokusId) expect(p).toEqual(fuld.byId[p.id]);
      // Siden viser kun fødenavnet hos en indgift med egen titel, og sådan en har facitfilen ikke; derfor sammenlignes det her.
      expect(kreds.foedenavne![p.id], p.id).toBe(fuld.foedenavne![p.id]);
    }
  });

  it.each(VISTE)('person %s: samme linjer og samme stifter pr. linje', async (id) => {
    const kreds = await kredsAf(facit, id);
    // Er stifteren uden for kredsen, er headId hans rå post, fordi hans samme_som-kanter ikke sendes. Slået op i den fulde model er det samme person.
    const stiftere = (m: FamilieModel) => m.lineage!.list.map((l) => [l.linje, l.navn, kanon(fuld, l.headId!)]);
    expect(stiftere(kreds)).toEqual(stiftere(fuld));
    for (const p of Object.keys(kreds.byId)) {
      expect(kreds.lineage!.byPerson[p], p).toEqual(fuld.lineage!.byPerson[p]);
      expect(kreds.lineage!.udenLinje?.[p], p).toEqual(fuld.lineage!.udenLinje?.[p]);
      expect(personensAdelsnavn(p, kreds.lineage!, kreds.adelsnavne!), p).toBe(personensAdelsnavn(p, fuld.lineage!, fuld.adelsnavne!));
    }
  });

  it('medlemmer uden linje: en kopi foldes ind, og har den kanoniske person en linje i slægten, tæller han ikke med', () => {
    expect(facit.fuld.slaegter_uden_linje!.map((r) => String(r.person_id))).toEqual(['2', '15', '25', '62', '72']);
    expect(fuld.lineage!.udenLinje).toEqual({ 10: ['2'], 25: ['2'], 62: ['1'], 72: ['2'] }); // 2 er 1, der har linjen; 15 er 10
  });

  it('ugifte forældre og medlemmer uden linje i samme svar: begge felter bruges, i kredsen som i den fulde model', async () => {
    const svar = facit.kredse['1']!; // 1 har et barn med 13 uden at være gift med hende; hustruen 10 (posten 15) er medlem uden linje
    expect([svar.ugifte_familier, svar.slaegter_uden_linje!.map((r) => r.person_id)]).toEqual([[4, 5], [2, 15]]);
    for (const m of [await kredsAf(facit, '1'), fuld]) {
      expect(m.indexes.medforaeldreBy['1']).toEqual(['13']);
      expect(m.indexes.spousesBy['1'].map((x) => x.id)).not.toContain('13');
      expect(m.lineage!.udenLinje!['10']).toEqual(['2']);
    }
  });

  it('kredsen kan ikke gives til en funktion, der kræver hele slægten', async () => {
    const kreds = await kredsAf(facit, '1');
    expect('persons' in kreds).toBe(false);
    // @ts-expect-error — søgningen kræver Model; typetjekket (tsconfig.test.json) fejler, hvis en kreds en dag passer.
    expect(() => soeg(kreds, [], {})).toThrow();
  });
});

describe('en stifter uden for kredsen, som er en foldet post', () => {
  const f = medFoldetStifter(facit);

  it('kommer med sit rå id, men ingen person i kredsen bliver af den grund stifter eller mister det', async () => {
    const fuld = await hentFuld(f);
    const hoved = (m: FamilieModel) => m.lineage!.list[0].headId;
    expect(hoved(fuld)).toBe('5');
    const raa: string[] = [];
    for (const id of VISTE) {
      const kreds = await kredsAf(f, id);
      if (hoved(kreds) !== '5') { raa.push(id); expect(hoved(kreds)).toBe('8'); expect(kreds.byId['5'] ?? kreds.byId['8']).toBeUndefined(); }
      // Personsiden spørger kun, om en vist person er stifter (headId === id, personensAdelsnavn). At den ser ens ud, prøves i PersonSide.kreds.test.tsx.
      for (const p of Object.keys(kreds.byId)) {
        const stifterAf = (m: FamilieModel) => m.lineage!.list.filter((l) => l.headId === p).map((l) => l.linje);
        expect(stifterAf(kreds), `${id}: ${p}`).toEqual(stifterAf(fuld));
      }
    }
    expect(raa).toContain('60'); // tilfældet forekommer
    expect(raa).not.toContain('1');
  });
});

describe('hentKreds: hvert andet svar', () => {
  const svarer = (svar: { data: unknown; error: unknown }) => { const rpc = vi.fn(async () => svar); return { sb: som({ rpc }), rpc }; };
  const fejler = (code?: string) => svarer({ data: null, error: { code, message: 'afvist' } }).sb;

  it('spørger om netop adressens id, uden at gøre det til et tal', async () => {
    const { sb, rpc } = svarer({ data: null, error: null });
    expect(await hentKreds(sb, '9007199254740993')).toEqual({ findesIkke: true });
    expect(rpc.mock.calls).toEqual([['public_person_kreds', { p_person_id: '9007199254740993' }]]);
  });
  it('et id, der ikke er et tal: intet kald', async () => {
    const { sb, rpc } = svarer({ data: null, error: null });
    for (const id of ['', 'abc', '1e3', '-1', '1 or 1']) expect(await hentKreds(sb, id), id).toEqual({ findesIkke: true });
    expect(rpc).not.toHaveBeenCalled();
  });
  it('funktionen findes ikke, loftet er nået, eller en anden fejl: den fulde model, og fejlen kan ses i konsollen', async () => {
    expect(await hentKreds(fejler('PGRST202'), '1')).toEqual({ brugFuld: true, grund: 'ukendt-funktion' });
    expect(await hentKreds(fejler('42883'), '1')).toEqual({ brugFuld: true, grund: 'ukendt-funktion' });
    expect(await hentKreds(fejler('22023'), '1')).toEqual({ brugFuld: true, grund: 'over-loft' });
    expect(await hentKreds(fejler('57014'), '1')).toEqual({ brugFuld: true, grund: 'fejl' });
    expect(await hentKreds(fejler(), '1')).toEqual({ brugFuld: true, grund: 'fejl' });
    expect(warn).toHaveBeenCalledTimes(5);
  });
  it('en version, klienten ikke kender: den fulde model', async () => {
    const { sb } = svarer({ data: { ...facit.kredse['1'], version: 2 }, error: null });
    expect(await hentKreds(sb, '1')).toEqual({ brugFuld: true, grund: 'ukendt-version' });
  });
  it('kaster aldrig: hverken ved netfejl eller et svar med manglende felter', async () => {
    expect(await hentKreds(som({ rpc: () => Promise.reject(new TypeError('intet net')) }), '1')).toEqual({ brugFuld: true, grund: 'fejl' });
    expect(await hentKreds(som({ rpc: () => { throw new Error('ødelagt'); } }), '1')).toEqual({ brugFuld: true, grund: 'fejl' });
    expect(await hentKreds(svarer({ data: { version: 1, person_id: 1 }, error: null }).sb, '1')).toEqual({ brugFuld: true, grund: 'fejl' });
    expect(await hentKreds(svarer({ data: undefined, error: null }).sb, '1')).toEqual({ brugFuld: true, grund: 'fejl' });
  });
});
