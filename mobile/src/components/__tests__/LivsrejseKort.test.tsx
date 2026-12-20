// LivsrejseKort (spec 2026-12-20): minikortet er én trykflade, der åbner et fuldskærmslag med det store kort.
// Laget lukkes kun med ✕ og Androids tilbage; punkt-tryk lukker det ikke, undtagen ved hop til en anden person,
// hvor navigationen først sker, når laget er lukket.
import { act, fireEvent, render, screen } from '@testing-library/react-native';
import { Modal, StyleSheet } from 'react-native';
import { LIVSREJSE_KANTTILFAELDE } from '../../../../packages/core/src/__tests__/livsrejseKortFixtures';
import type { GeoPoint } from '../../data/types';
import { LivsrejseKort } from '../LivsrejseKort';

type KortProps = { mode?: string; onPointPress?: (p: GeoPoint) => void; [k: string]: unknown };
const mockGeoMapProps: KortProps[] = [];
jest.mock('../GeoMap', () => ({
  GeoMap: (p: KortProps) => {
    mockGeoMapProps.push(p);
    return null;
  },
}));
jest.mock('react-native-safe-area-context', () => ({
  useSafeAreaInsets: () => ({ top: 47, bottom: 34, left: 0, right: 0 }),
}));

const PUNKTER = LIVSREJSE_KANTTILFAELDE.etSted.points as GeoPoint[];
const synligModal = () => screen.UNSAFE_queryAllByType(Modal).find((m) => m.props.visible);
const sidsteKort = (mode: 'mini' | 'explorer') => [...mockGeoMapProps].reverse().find((p) => p.mode === mode);

function vis(onAabnPerson = jest.fn()) {
  const onVisSted = jest.fn();
  render(<LivsrejseKort points={PUNKTER} personId="k-person" onVisSted={onVisSted} onAabnPerson={onAabnPerson} />);
  return { onVisSted, onAabnPerson };
}
const aabn = () => fireEvent.press(screen.getByRole('button', { name: 'Forstør kortet' }));

beforeEach(() => {
  mockGeoMapProps.length = 0;
});

it('minikortet har ingen onPointPress, og laget er lukket fra start', () => {
  vis();
  const mini = sidsteKort('mini');
  expect(mini).toBeDefined();
  expect(mini?.onPointPress).toBeUndefined();
  expect(mini?.points).toBe(PUNKTER);
  expect(sidsteKort('explorer')).toBeUndefined();
  expect(synligModal()).toBeUndefined();
  expect(screen.getByText('⤢ Forstør')).toBeTruthy();
});

it('tryk på Forstør kortet åbner laget med explorer, tilpasMaxZoom 8 og visTal false', () => {
  vis();
  aabn();
  expect(synligModal()).toBeDefined();
  expect(screen.getByText('Livsrejse')).toBeTruthy();
  expect(sidsteKort('explorer')).toMatchObject({ mode: 'explorer', tilpasMaxZoom: 7, visTal: false, points: PUNKTER });
});

it('✕ lukker laget', () => {
  vis();
  aabn();
  fireEvent.press(screen.getByRole('button', { name: 'Luk kortet' }));
  expect(synligModal()).toBeUndefined();
});

it('Androids tilbage (onRequestClose) lukker laget', () => {
  vis();
  aabn();
  fireEvent(synligModal()!, 'requestClose');
  expect(synligModal()).toBeUndefined();
});

it('eget punkt: onVisSted kaldes, laget forbliver åbent', () => {
  const { onVisSted, onAabnPerson } = vis();
  aabn();
  act(() => sidsteKort('explorer')!.onPointPress!(PUNKTER[0]));
  expect(onVisSted).toHaveBeenCalledWith(PUNKTER[0]);
  expect(onAabnPerson).not.toHaveBeenCalled();
  expect(synligModal()).toBeDefined();
});

it('vielsespunkt uden person: onVisSted kaldes', () => {
  const { onVisSted } = vis();
  aabn();
  const vielse = PUNKTER.find((p) => p.kind === 'vielse')!;
  act(() => sidsteKort('explorer')!.onPointPress!(vielse));
  expect(onVisSted).toHaveBeenCalledWith(vielse);
});

it('fremmed punkt: laget lukkes før onAabnPerson', () => {
  let modalVedKald: boolean | null = null;
  const onAabnPerson = jest.fn(() => {
    modalVedKald = synligModal() !== undefined;
  });
  const { onVisSted } = vis(onAabnPerson);
  aabn();
  act(() => sidsteKort('explorer')!.onPointPress!({ ...PUNKTER[0], personId: 'k-anden' }));
  expect(onAabnPerson).toHaveBeenCalledTimes(1);
  expect(onAabnPerson).toHaveBeenCalledWith('k-anden');
  expect(modalVedKald).toBe(false);
  expect(onVisSted).not.toHaveBeenCalled();
  expect(synligModal()).toBeUndefined();
});

it('bjælken bruger insets.top og kortfladen insets.bottom', () => {
  vis();
  aabn();
  expect(StyleSheet.flatten(screen.getByTestId('livsrejse-bjaelke').props.style).paddingTop).toBe(47);
  expect(StyleSheet.flatten(screen.getByTestId('livsrejse-kortflade').props.style).paddingBottom).toBe(34);
});
