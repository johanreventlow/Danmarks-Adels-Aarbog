// @vitest-environment jsdom
// R39-10 (#860): det nyeste opslag vinder, uanset hvilket svar der lander sidst.
import { act, renderHook } from '@testing-library/react';
import { beforeEach, expect, test, vi } from 'vitest';

const hent = vi.hoisted(() => vi.fn());
vi.mock('../data/redaktionRead', () => ({ fetchRedaktionPersoner: hent }));
import { usePersonListe } from '../usePersonListe';

const person = (id: string, navn: string) => ({ id, navn, aar: '', born: null, levende: false, privat: false, efternavnAfledt: false });
type Kald = { id?: string; land: (v: unknown) => Promise<void>; fejl: () => Promise<void> };
let kald: Kald[];
const liste = () => {
  const { result } = renderHook(() => usePersonListe());
  return { r: result, navne: () => result.current.persons.map((p) => p.navn) };
};

beforeEach(() => {
  kald = [];
  vi.spyOn(console, 'warn').mockImplementation(() => undefined);
  hent.mockReset().mockImplementation((id?: string) => new Promise((ok, nej) => {
    kald.push({ id, land: (v) => act(async () => { ok(v); }), fejl: () => act(async () => { nej(new Error('eksempelfejl')); }) });
  }));
});

test('en linje bestilt efter listen vinder, også når listen lander sidst', async () => {
  const { r, navne } = liste();
  act(() => { void r.current.hentAllePersoner(); r.current.hentPersonLinje('1'); });
  await kald[1].land([person('1', 'Ny')]);
  await kald[0].land([person('1', 'Gammel'), person('2', 'Bent')]);
  expect(navne()).toEqual(['Ny', 'Bent']);
});

test('en linje bestilt før listen er forældet, når den lander efter', async () => {
  const { r, navne } = liste();
  act(() => { r.current.hentPersonLinje('1'); void r.current.hentAllePersoner(); });
  await kald[1].land([person('1', 'Ny')]);
  await kald[0].land([person('1', 'Gammel')]);
  expect(navne()).toEqual(['Ny']);
});

test('en ældre liste afløser ikke en nyere', async () => {
  const { r, navne } = liste();
  act(() => { void r.current.hentAllePersoner(); void r.current.hentAllePersoner(); });
  await kald[1].land([person('1', 'Ny')]);
  await kald[0].land([person('1', 'Gammel')]);
  expect(navne()).toEqual(['Ny']);
});

test('fejlede personer huskes hver for sig, til linjen eller en nyere liste er hentet', async () => {
  const { r } = liste();
  act(() => { r.current.hentPersonLinje('1'); r.current.hentPersonLinje('2'); });
  await kald[0].fejl(); await kald[1].fejl();
  expect(r.current.foraeldede).toEqual(['1', '2']);
  act(() => r.current.hentPersonLinje('1'));
  await kald[2].land([person('1', 'Ny')]);
  expect(r.current.foraeldede).toEqual(['2']);
  act(() => { void r.current.hentAllePersoner(); });
  await kald[3].land([person('1', 'Ny'), person('2', 'Bent')]);
  expect(r.current.foraeldede).toEqual([]);
});

test('fejler det andet af to hurtige opslag, holder den første linje stand mod en ældre liste', async () => {
  const { r, navne } = liste();
  act(() => { void r.current.hentAllePersoner(); r.current.hentPersonLinje('1'); });
  await kald[1].land([person('1', 'Første gem')]);
  act(() => r.current.hentPersonLinje('1'));
  await kald[2].fejl();
  await kald[0].land([person('1', 'Gammel')]);
  expect(navne()).toEqual(['Første gem']);
  expect(r.current.foraeldede).toEqual(['1']);
});

test('en helt slettet person kommer ikke tilbage med en ældre liste og nævnes ikke længere', async () => {
  const { r, navne } = liste();
  act(() => { r.current.hentPersonLinje('1'); void r.current.hentAllePersoner(); });
  await kald[0].fejl();
  act(() => r.current.fjernPerson('1'));
  expect(r.current.foraeldede).toEqual([]);
  await kald[1].land([person('1', 'Slettet'), person('2', 'Bent')]);
  expect(navne()).toEqual(['Bent']);
});
