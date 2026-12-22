import { beforeEach, describe, expect, it, vi } from 'vitest';
import {
  buildRpcCall, laesFlytSvar, laesOpretStedSvar, laesSammenlaegSvar, oversaetFejl,
  planCall, strukturFejl, submitChange,
} from '../redaktionWrite';
import type { Change, RpcCall } from '../redaktionWrite';
import { supabase } from '../../supabase';

import { rpcSvar } from '../../test/rpcSvar';
vi.mock('../../supabase', () => ({
  supabase: { rpc: vi.fn(), auth: { onAuthStateChange: vi.fn() } },
}));
vi.mock('../mediaUpload', () => ({ performUpload: vi.fn() }));

const sted = { subjektType: 'place' } as const;
const opret = { ...sted, art: 'opretSted', subjektId: '', payload: { navn: '  Testby ', type: 'by', parentId: '7' } } as const;
const ret = { ...sted, art: 'retSted', subjektId: '3', placeId: '3', payload: { navn: 'Testby', type: null, parentId: null } } as const;
const sammenlaeg = {
  ...sted, art: 'sammenlaegSted', subjektId: '3', payload: { fraId: '3', tilId: '4', detalje: 'koret', opslag: true },
} as const;
const flyt = {
  ...sted, art: 'flytFaktaSted', subjektId: '4', payload: { factIds: ['11', '12'], tilId: '4', navneform: null, detalje: null },
} satisfies Change;
const fjernDetalje = {
  ...sted, art: 'retNavneformDetalje', subjektId: '3', payload: { navneformId: '9', detalje: null },
} as const;
const slet = { ...sted, art: 'sletSted', subjektId: '3', placeId: '3' } as const;

const kald: { change: Change; call: RpcCall; svar: unknown }[] = [
  { change: opret, call: { fn: 'red_opret_sted', args: { p_navn: 'Testby', p_type: 'by', p_parent_id: 7 } }, svar: { id: 42, ny: true } },
  { change: ret, call: { fn: 'red_ret_sted', args: { p_id: 3, p_navn: 'Testby', p_type: null, p_parent_id: null } }, svar: { id: 3, gammel_navneform_id: 9 } },
  {
    change: sammenlaeg, call: { fn: 'red_sammenlaeg_sted', args: { p_fra: 3, p_til: 4, p_detalje: 'koret', p_opslag: true } },
    svar: { flyttet_fakta: 2, flyttet_godser: 1, flyttet_boern: 0, koordinat: null },
  },
  {
    change: flyt, call: { fn: 'red_flyt_fakta_sted', args: { p_fact_ids: [11, 12], p_til: 4, p_navneform: null, p_detalje: null } },
    svar: { flyttet: 2, navneform_id: null, slettet_relativt: [8] },
  },
  {
    change: fjernDetalje, call: { fn: 'red_ret_navneform_detalje', args: { p_navneform_id: 9, p_detalje: null } },
    svar: { id: 9, place_id: 3, detalje: null, detalje_redaktion: false, antal_fakta: 2 },
  },
  { change: slet, call: { fn: 'red_slet_sted', args: { p_id: 3 } }, svar: { id: 3, navneformer: 2 } },
];

beforeEach(() => {
  vi.mocked(supabase.rpc).mockReset().mockReturnValue(rpcSvar({ data: null, error: null }) as never);
});

describe.each(kald)('$call.fn', ({ change, call, svar }) => {
  it('bygger de præcise argumenter og viser kaldet i dry-run uden at skrive', async () => {
    expect(buildRpcCall(change)).toEqual(call);
    await expect(submitChange(change, { dryRun: true, role: 'redaktion' }))
      .resolves.toEqual({ dryRun: true, call, direkte: true, noegle: expect.any(String) });
    expect(supabase.rpc).not.toHaveBeenCalled();
  });

  it('udfører kaldet én gang og returnerer writerens svar', async () => {
    vi.mocked(supabase.rpc).mockReturnValue(rpcSvar({ data: svar, error: null }) as never);
    await expect(submitChange(change, { dryRun: false, role: 'redaktion' }))
      .resolves.toEqual({ dryRun: false, call, direkte: true, noegle: expect.any(String), result: svar });
    expect(supabase.rpc).toHaveBeenCalledExactlyOnceWith(call.fn, call.args);
  });

  it('afviser forslag fra medlemmer', async () => {
    await expect(submitChange(change, { dryRun: false, role: 'medlem' }))
      .rejects.toThrow('Stedredigering kræver redaktør-rettigheder — kan ikke sendes som forslag.');
    expect(supabase.rpc).not.toHaveBeenCalled();
  });
});

it.each<{ navn: string; change: Change }>([
  { navn: 'tomt stednavn', change: { ...opret, payload: { ...opret.payload, navn: '  ' } } },
  { navn: 'ugyldigt forælder-id', change: { ...opret, payload: { ...opret.payload, parentId: 'x' } } },
  { navn: 'ugyldigt sted-id', change: { ...ret, placeId: '0' } },
  { navn: 'ugyldigt sted-id ved sletning', change: { ...slet, placeId: 'x' } },
  { navn: 'ugyldigt navneform-id', change: { ...fjernDetalje, payload: { ...fjernDetalje.payload, navneformId: '9.5' } } },
  { navn: 'sammenlægning med sig selv', change: { ...sammenlaeg, payload: { ...sammenlaeg.payload, tilId: '3' } } },
  { navn: 'ingen fakta', change: { ...flyt, payload: { ...flyt.payload, factIds: [] } } },
  { navn: '201 fakta', change: { ...flyt, payload: { ...flyt.payload, factIds: Array.from({ length: 201 }, (_, i) => String(i + 1)) } } },
  { navn: 'ugyldigt faktum-id', change: { ...flyt, payload: { ...flyt.payload, factIds: ['11', 'x'] } } },
])('afviser $navn før afsendelse', ({ change }) => {
  expect(buildRpcCall(change)).toBeNull();
  expect(() => planCall(change, 'redaktion')).toThrow('Ufuldstændig ændring');
});

it('bevarer store bigint-id’er uden afrunding', () => {
  const change = { ...ret, placeId: '9223372036854775807' };
  expect(buildRpcCall(change)?.args.p_id).toBe('9223372036854775807');
});

it('bevarer SQLSTATE, DETAIL og HINT på den kastede fejl', async () => {
  const error = { message: 'PLACE_DUBLET: sted findes', code: '23505', details: 'place_id=42', hint: null };
  vi.mocked(supabase.rpc).mockReturnValue(rpcSvar({ data: null, error }) as never);
  const fejl = await submitChange(opret, { dryRun: false, role: 'redaktion' }).catch((e: unknown) => e);
  expect(fejl).toBeInstanceOf(Error);
  expect(fejl).toMatchObject(error);
  expect(strukturFejl(fejl)).toEqual({ kode: 'PLACE_DUBLET', besked: 'sted findes', details: 'place_id=42', hint: null });
});

it('læser HINT og bevarer en besked uden præfiks', () => {
  expect(strukturFejl({ message: 'Prøv igen', hint: 'Vælg Testrup Kirke' }))
    .toEqual({ kode: null, besked: 'Prøv igen', details: null, hint: 'Vælg Testrup Kirke' });
  expect(strukturFejl('PLACE_FOO: forklaring: her'))
    .toEqual({ kode: 'PLACE_FOO', besked: 'forklaring: her', details: null, hint: null });
});

it.each([
  ['PLACE_DETALJE_FOR_LANG: …', 'En detalje må højst have 200 tegn.'],
  ['PLACE_DUBLET: …', 'Der findes allerede et sted med samme navn, type og forælder. Læg dem sammen i stedet.'],
  ['PLACE_NAVN_TOMT: …', 'Stedet skal have et navn.'],
  ['PLACE_PARENT_CYKEL: …', 'Forælderen ligger under stedet selv. Vælg en anden forælder.'],
  ['PLACE_FOR_MANGE_FAKTA: …', 'Højst 200 begivenheder kan flyttes ad gangen.'],
  ['PLACE_DETALJE_UDEN_FORM: …', 'En detalje kræver en navneform.'],
  ['PLACE_FOO: forklaring her', 'Forklaring her.'],
  ['PLACE_FOO: prøv igen.', 'Prøv igen.'],
  ['PLACE_FOO: ', 'Handlingen på stedet kunne ikke gennemføres.'],])('viser læsbar fejltekst for %s', (besked, forventet) => {
  expect(oversaetFejl(besked)).toBe(forventet);
});

describe('Svar fra stedredigering', () => {
  it('læser sted-id og om stedet er nyt', () => {
    expect(laesOpretStedSvar({ id: 42, ny: true })).toEqual({ id: '42', ny: true });
    expect(laesOpretStedSvar({ id: '9223372036854775807', ny: false }))
      .toEqual({ id: '9223372036854775807', ny: false });
  });

  it('læser flyttede rækker og afstand fra en sammenlægning', () => {
    const svar = { flyttet_fakta: 2, flyttet_godser: 1, flyttet_boern: 0 };
    const forventet = { flyttetFakta: 2, flyttetGodser: 1, flyttetBoern: 0 };
    expect(laesSammenlaegSvar({ ...svar, koordinat: null }))
      .toEqual({ ...forventet, afstandKm: null, opslagAendret: false });
    expect(laesSammenlaegSvar({ ...svar, koordinat: { afstand_km: 0 }, opslag_aendret: true }))
      .toEqual({ ...forventet, afstandKm: 0, opslagAendret: true });
  });

  it('læser flyttede fakta, navneform og slettede relative steder', () => {
    expect(laesFlytSvar({ flyttet: 2, navneform_id: 9, slettet_relativt: [8, '9223372036854775807'] }))
      .toEqual({ flyttet: 2, navneformId: '9', slettetRelativt: ['8', '9223372036854775807'] });
    expect(laesFlytSvar({ flyttet: 0, navneform_id: null, slettet_relativt: [] }))
      .toEqual({ flyttet: 0, navneformId: null, slettetRelativt: [] });
  });

  it('afviser svar uden de obligatoriske felter', () => {
    expect(() => laesOpretStedSvar(null)).toThrow('Ugyldigt svar fra stedredigering.');
    expect(() => laesSammenlaegSvar({})).toThrow('Ugyldigt svar fra stedredigering.');
    expect(() => laesFlytSvar({ flyttet: 1, navneform_id: null })).toThrow('Ugyldigt svar fra stedredigering.');
  });
});

// #552: versionsvagten i red_placer_sted — web sender, hvad redaktøren så.
describe('placerSted: forventning', () => {
  const placer = (forventet?: Change['forventet']) => buildRpcCall({
    art: 'placerSted', subjektType: 'place', subjektId: '3', placeId: '3', lat: 55.5, lon: 10.5, sikkerhed: 'sikker', forventet,
  })!.args;
  const grund = { p_place_id: 3, p_lat: 55.5, p_lon: 10.5, p_sikkerhed: 'sikker', p_fjern_qid: false };

  it('tomt sted: kun p_forventet_tom', () => {
    expect(placer({ lat: null, lon: null, sikkerhed: null, qid: null })).toStrictEqual({ ...grund, p_forventet_tom: true });
  });

  it('delvist sted: alle fire, uden p_forventet_tom', () => {
    expect(placer({ lat: null, lon: null, sikkerhed: null, qid: 'Q123' })).toStrictEqual({
      ...grund, p_forventet_lat: null, p_forventet_lon: null, p_forventet_sikkerhed: null, p_forventet_qid: 'Q123',
    });
  });

  it('fuldt sted, også på koordinaten 0', () => {
    expect(placer({ lat: 0, lon: 0, sikkerhed: 'omtrentlig', qid: 'Q123' })).toStrictEqual({
      ...grund, p_forventet_lat: 0, p_forventet_lon: 0, p_forventet_sikkerhed: 'omtrentlig', p_forventet_qid: 'Q123',
    });
    expect(placer({ lat: 0, lon: 0, sikkerhed: null, qid: null })).toMatchObject({ p_forventet_lat: 0, p_forventet_lon: 0 });
  });

  it('uden forventning sendes ingen', () => {
    expect(placer()).toStrictEqual(grund);
  });
});
