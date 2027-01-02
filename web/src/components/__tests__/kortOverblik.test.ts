// @vitest-environment jsdom
// Landsdelenes tal, de løftede steder og lagenes grænser på det fælles kort. Opdigtede steder.
import type maplibregl from 'maplibre-gl';
import { SKYGGE_ID } from '@daa/map-style';
import { beforeEach, expect, it, vi } from 'vitest';
import { saetOverblik, tegnMaerker, type KortOverblik } from '../kortOverblik';

const maerker: HTMLElement[] = [];
vi.mock('maplibre-gl', () => ({ default: { Marker: class {
  constructor({ element }: { element: HTMLElement }) { maerker.push(element); }
  setLngLat() { return this; }
  addTo() { return this; }
  setOffset() { return this; }
  remove() {}
} } }));

let zoom = 6;
const sat = { graenser: [] as string[], data: [] as unknown[] };
const map = {
  getZoom: () => zoom, project: ([lon, lat]: [number, number]) => ({ x: lon * 100, y: lat * 100 }), on: () => {}, off: () => {},
  getSource: () => ({ setData: (d: { features: unknown[] }) => { sat.data = d.features; } }), setFilter: () => {}, setLayerZoomRange: (lag: string) => { sat.graenser.push(lag); },
} as unknown as maplibregl.Map;
const L = (id: string, antal: number, udland = false) => ({ id, navn: id, udland, lat: 55, lon: 10, antal });
const overblik: KortOverblik = { kunGodser: true, valgt: null, steder: null, landsdele: [L('fyn', 100), L('lolland', 4), L('skaane', 9, true)] };
const S = (noegle: string, lon: number) => ({ noegle, navn: noegle, lat: 55, lon, omtrentlig: false, vaaben: [] });
beforeEach(() => { maerker.length = 0; zoom = 6; sat.graenser = []; });

it('skyggen beholder sin egen grænse, og en valgt landsdel viser kun sine egne steder', () => {
  const f = (noegle: string) => ({ type: 'Feature', geometry: { type: 'Point', coordinates: [10, 55] }, properties: { noegle, l_gods: true } }) as const;
  saetOverblik(map, { ...overblik, valgt: 'fyn', steder: new Set(['a']) }, [f('a'), f('b')] as never);
  expect(sat.graenser).toContain('kort-klynger');
  expect(sat.graenser).not.toContain(SKYGGE_ID);
  expect(sat.data).toEqual([f('a')]);
});

it('cirklen følger antallet, udlandet er en ring, og et tryk vælger landsdelen', () => {
  const onLandsdel = vi.fn();
  tegnMaerker(map, overblik, [], false, onLandsdel, vi.fn());
  const [fyn, lolland, skaane] = maerker;
  expect(parseFloat(fyn.querySelector('b')!.style.height)).toBeGreaterThan(parseFloat(lolland.querySelector('b')!.style.height));
  expect(skaane.className).toContain('nabo');
  fyn.click();
  expect(onLandsdel).toHaveBeenCalledWith('fyn');
});

it('med en valgt landsdel bliver naboerne stående som ringe, til man er tæt på', () => {
  zoom = 8;
  tegnMaerker(map, { ...overblik, valgt: 'fyn' }, [], false, vi.fn(), vi.fn());
  expect(maerker.map((m) => [m.querySelector('span')!.textContent, m.className, m.hidden])).toEqual([['lolland', 'ks-egn nabo', false], ['skaane', 'ks-egn nabo', false]]);
});

it('løftede steder beholder prikken, men et navn viger for andres mærker; et navn er aldrig HTML', () => {
  const bredde = vi.spyOn(HTMLElement.prototype, 'offsetWidth', 'get').mockImplementation(function (this: HTMLElement) { return this.tagName === 'SPAN' ? 60 : 16; });
  const onSted = vi.fn();
  tegnMaerker(map, null, [S('<b>Et</b>', 10), S('To', 10.3), S('Tre', 12), S('Fire', 12.03)], false, vi.fn(), onSted);
  expect(maerker.map((m) => [m.hidden, m.querySelector('span')!.hidden])).toEqual([[false, true], [false, false], [false, false], [false, true]]);
  expect(maerker.map((m) => m.classList.contains('prik'))).toEqual([false, false, false, true]); // selve mærket ville dække »Tre«
  bredde.mockRestore();
  expect(maerker[0].querySelector('span')!.textContent).toBe('<b>Et</b>');
  maerker[2].click();
  expect(onSted).toHaveBeenCalledWith('Tre');
});
