import { createRef } from 'react';
import { act, fireEvent, render, screen } from '@testing-library/react-native';
import { kortStedEgenskaber } from '@daa/core';
import type { KortSted } from '../../data/kort';
import { DaaKort, type DaaKortRef } from '../kort/DaaKort';

const mockPostMessage = jest.fn();
const mockReload = jest.fn();
const mockMount = jest.fn();

jest.mock('react-native-webview', () => {
  const { forwardRef, useEffect, useImperativeHandle } = jest.requireActual<typeof import('react')>('react');
  const { View } = jest.requireActual<typeof import('react-native')>('react-native');
  return {
    WebView: forwardRef(function MockWebView(props: object, ref) {
      useImperativeHandle(ref, () => ({ postMessage: mockPostMessage, reload: mockReload }), []);
      useEffect(() => { mockMount(); }, []);
      return <View {...props} testID="kort" />;
    }),
  };
});

// Konsistent sted: egenskaberne kommer fra kernen ligesom i appen.
function lavSted(daempet: boolean): KortSted {
  const samlet = {
    noegle: '55.50000,10.50000', lat: 55.5, lon: 10.5, navn: 'Prøveborg', ogsaa: [], lag: ['gods' as const],
    antal: 2, antalPr: { personer: 1, vielser: 0, godser: 1 }, omtrentlig: 'nogle' as const, punkter: [], originaler: [],
  };
  return { noegle: samlet.noegle, lat: 55.5, lon: 10.5, navn: 'Prøveborg', slags: 'gods', antal: 2, personer: 1,
    vielser: 0, godser: 1, daempet, omtrentlig: 'nogle', egenskaber: kortStedEgenskaber(samlet, daempet, true) };
}
const sted = lavSted(false);
const stedBesked = (s: KortSted) => ({ ...s.egenskaber, lat: s.lat, lon: s.lon });
const placering = { lat: 55.6, lon: 10.7, noejagtighedM: 120 };
const udsnit = { t: 'udsnit', bbox: [9, 54, 12, 57], center: [10.8, 55.3], zoom: 8, bruger: true };
const basisProps = {
  steder: [sted], valgt: sted.noegle, minPlacering: placering, bundPadding: 160, overblik: null,
  onStedTryk: jest.fn(), onKlyngeTryk: jest.fn(), onLandsdelTryk: jest.fn(), onUdsnitAendret: jest.fn(),
};
const kort = () => screen.getByTestId('kort', { includeHiddenElements: true });
const modtag = (data: object) => fireEvent(kort(), 'message', { nativeEvent: { data: JSON.stringify(data) } });
const sendt = () => mockPostMessage.mock.calls.map(([data]) => JSON.parse(data));
const vent = (ms: number) => act(() => { jest.advanceTimersByTime(ms); });

beforeEach(() => {
  jest.useFakeTimers();
  jest.clearAllMocks();
});

afterEach(() => { jest.useRealTimers(); });

it('sender seneste tilstand og kun sidste ventende kamerakommando efter klar', () => {
  const ref = createRef<DaaKortRef>();
  const { rerender } = render(<DaaKort {...basisProps} ref={ref} valgt={null} />);
  ref.current?.flyvTil(55.8, 11.1, 11);
  ref.current?.visUdsnit([sted, { ...sted, lat: 56, lon: 10 }]);
  rerender(<DaaKort {...basisProps} ref={ref} />);
  vent(150);
  expect(sendt()).toEqual([]);

  modtag({ t: 'klar' });

  expect(sendt()).toEqual([
    { t: 'steder', v: 1, visTal: true, forklaring: true, skygger: [], skyggeForklaring: false, overblik: null, steder: [stedBesked(sted)] },
    { t: 'valgt', noegle: sted.noegle },
    { t: 'placering', her: placering },
    { t: 'padding', bund: 160 },
    { t: 'visUdsnit', bbox: [10, 55.5, 10.5, 56] },
  ]);
});

it('sender visTal: false, når stedernes egenskaber siger det (fokustilstand)', () => {
  const utalt = { ...sted, egenskaber: { ...sted.egenskaber, visTal: false } };
  render(<DaaKort {...basisProps} steder={[utalt]} />);
  modtag({ t: 'klar' });

  expect(sendt().find((b) => b.t === 'steder')).toMatchObject({ visTal: false });
});

it('erstatter hele listen med en nyere version uden at genindlæse HTML', () => {
  const { rerender } = render(<DaaKort {...basisProps} />);
  const kilde = kort().props.source;
  modtag({ t: 'klar' });

  rerender(<DaaKort {...basisProps} steder={[]} valgt={null} />);
  modtag({ t: 'klar' });

  expect(sendt().filter((b) => b.t === 'steder')).toEqual([
    { t: 'steder', v: 1, visTal: true, forklaring: true, skygger: [], skyggeForklaring: false, overblik: null, steder: [stedBesked(sted)] },
    { t: 'steder', v: 2, visTal: true, forklaring: false, skygger: [], skyggeForklaring: false, overblik: null, steder: [] },
  ]);
  expect(sendt().at(-1)).toEqual({ t: 'valgt', noegle: null });
  expect(kort().props.source).toBe(kilde);
  expect(mockMount).toHaveBeenCalledTimes(1);
  expect(mockReload).not.toHaveBeenCalled();
});

it('sender kun padding som har været stabil i 150 ms, også ved første klar', () => {
  const { rerender } = render(<DaaKort {...basisProps} />);
  modtag({ t: 'klar' });
  vent(149);
  expect(sendt().filter((b) => b.t === 'padding')).toEqual([]);

  rerender(<DaaKort {...basisProps} bundPadding={280} />);
  vent(149);
  expect(sendt().filter((b) => b.t === 'padding')).toEqual([]);
  vent(1);
  expect(sendt().filter((b) => b.t === 'padding')).toEqual([{ t: 'padding', bund: 280 }]);
});

it.each(['contentProcessDidTerminate', 'renderProcessGone'])('genmonterer HTML og gendanner tilstand efter %s', (hændelse) => {
  const { rerender } = render(<DaaKort {...basisProps} />);
  const kilde = kort().props.source;
  vent(150);
  modtag({ t: 'klar' });
  modtag(udsnit);
  mockPostMessage.mockClear();

  fireEvent(kort(), hændelse, { nativeEvent: {} });
  const daempet = lavSted(true);
  rerender(<DaaKort {...basisProps} steder={[daempet]} minPlacering={null} />);
  modtag({ ...udsnit, center: [20, 50] });
  expect(mockReload).not.toHaveBeenCalled();
  expect(mockMount).toHaveBeenCalledTimes(2);
  expect(kort().props.source).toBe(kilde);
  expect(basisProps.onUdsnitAendret).toHaveBeenCalledWith(udsnit.bbox, udsnit.zoom, true, udsnit.center);
  expect(sendt()).toEqual([]);

  modtag({ t: 'klar' });
  expect(sendt()).toEqual([
    { t: 'steder', v: 2, visTal: true, forklaring: true, skygger: [], skyggeForklaring: false, overblik: null, steder: [stedBesked(daempet)] },
    { t: 'valgt', noegle: sted.noegle },
    { t: 'placering', her: null },
    { t: 'padding', bund: 160 },
    { t: 'gendan', center: udsnit.center, zoom: udsnit.zoom },
  ]);
});

it('bevarer det kendte udsnit, hvis en genindlæsning afbrydes efter kortets første Danmarksudsnit', () => {
  render(<DaaKort {...basisProps} />);
  modtag({ t: 'klar' });
  modtag(udsnit);

  fireEvent(kort(), 'contentProcessDidTerminate', { nativeEvent: {} });
  modtag({ t: 'klar' });
  modtag({ t: 'udsnit', bbox: [8, 54.5, 15.2, 57.8], center: [11.6, 56.15], zoom: 5, bruger: false });
  expect(basisProps.onUdsnitAendret).toHaveBeenCalledTimes(1);

  fireEvent(kort(), 'contentProcessDidTerminate', { nativeEvent: {} });
  modtag({ t: 'klar' });
  expect(sendt().at(-1)).toEqual({ t: 'gendan', center: udsnit.center, zoom: udsnit.zoom });
  modtag({ ...udsnit, bruger: false });
  const nytUdsnit = { ...udsnit, center: [11.5, 56], zoom: 10 };
  modtag(nytUdsnit);
  expect(basisProps.onUdsnitAendret).toHaveBeenLastCalledWith(nytUdsnit.bbox, nytUdsnit.zoom, true, nytUdsnit.center);
});

it('viser genforsøg efter 15 sekunder uden klar og rydder kamera fra det udløbne forsøg', () => {
  const ref = createRef<DaaKortRef>();
  const fejl = 'Kortet kunne ikke indlæses';
  render(<DaaKort {...basisProps} ref={ref} />);
  ref.current?.flyvTil(55.8, 11.1, 11);

  vent(14_999);
  expect(screen.queryByText(fejl)).toBeNull();
  vent(1);
  expect(screen.getByText(fejl)).toBeOnTheScreen();

  fireEvent.press(screen.getByRole('button', { name: 'Prøv igen' }));
  expect(mockMount).toHaveBeenCalledTimes(2);
  expect(screen.queryByText(fejl)).toBeNull();
  vent(14_999);
  expect(screen.queryByText(fejl)).toBeNull();
  vent(1);
  expect(screen.getByText(fejl)).toBeOnTheScreen();
  modtag({ t: 'klar' });
  expect(screen.queryByText(fejl)).toBeNull();
  expect(sendt().filter(({ t }) => t === 'flyvTil')).toEqual([]);
});

it('sender skygger kun for ikke-dæmpede steder med skygge, og skyggeForklaring følger', () => {
  const usikker = { ...sted, skyggeM: 2000 };
  const daempetMedSkygge = { ...lavSted(true), noegle: 'x', skyggeM: 2000 };
  const { rerender } = render(<DaaKort {...basisProps} steder={[usikker, daempetMedSkygge]} />);
  modtag({ t: 'klar' });
  const besked = sendt().find((b) => b.t === 'steder');
  expect(besked.skygger).toHaveLength(1);
  expect(besked.skygger[0]).toMatchObject({ lat: 55.5, lon: 10.5 });
  expect(besked.skygger[0]).toEqual({ lat: expect.any(Number), lon: expect.any(Number) });
  expect(besked.skyggeForklaring).toBe(true);

  rerender(<DaaKort {...basisProps} steder={[daempetMedSkygge]} />);
  expect(sendt().filter((b) => b.t === 'steder').at(-1)).toMatchObject({ skygger: [], skyggeForklaring: false });
});
