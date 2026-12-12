import type { LinjeEntry } from '@daa/core';
import { fireEvent, render, screen } from '@testing-library/react-native';
import { Modal, StyleSheet } from 'react-native';
import { STANDARD_KORTFILTRE, type KortFiltre } from '../../data/kortFiltre';
import { KortPiller } from '../kort/KortPiller';

jest.mock('react-native-safe-area-context', () => ({ useSafeAreaInsets: () => ({ bottom: 0 }) }));

const linjer: LinjeEntry[] = [
  { linje: 'eng', navn: 'Englylinjen', count: 2, headId: null },
  { linje: 'legacy-source:test', navn: 'Teknisk linje', count: 1, headId: null },
];
const standard = STANDARD_KORTFILTRE;

function visPiller(filtre: KortFiltre = standard) {
  const onFiltre = jest.fn();
  render(<KortPiller filtre={filtre} linjer={linjer} spaend={[]} antalUdenAar={() => 0} onFiltre={onFiltre} />);
  return onFiltre;
}

it('viser Linje, Besiddelser og Personer i rækkefølge og kan slå Besiddelser fra', () => {
  const onFiltre = visPiller();
  const piller = screen.getAllByRole('button');
  expect(piller).toEqual(['Linje ▾', 'Periode ▾', 'Besiddelser', 'Personer'].map((navn) => screen.getByRole('button', { name: navn })));
  expect(screen.getByRole('button', { name: 'Besiddelser', selected: true })).toBe(piller[2]);
  fireEvent.press(piller[2]);
  expect(onFiltre).toHaveBeenCalledWith({ ...standard, lag: ['foedsel', 'vielse', 'doed', 'begravelse'] });
});

it.each([
  ['Personer', { ...standard, lag: ['foedsel', 'vielse', 'doed', 'begravelse'] }],
  ['Besiddelser', { ...standard, lag: ['gods'] }],
])('beskytter den sidste aktive pille, %s', (navn, filtre) => {
  const onFiltre = visPiller(filtre);
  const pille = screen.getByRole('button', { name: navn });
  expect(pille).toBeDisabled();
  expect(pille.props.accessibilityHint).toBeTruthy();
  fireEvent.press(pille);
  expect(onFiltre).not.toHaveBeenCalled();
});

it('åbner linjearket og vælger en synlig linje', () => {
  const onFiltre = visPiller();
  fireEvent.press(screen.getByRole('button', { name: 'Linje ▾' }));
  const rækker = screen.getAllByRole('button').filter((knap) => ['Alle linjer', 'Englylinjen'].includes(knap.props.accessibilityLabel));
  expect(rækker.map((knap) => knap.props.accessibilityLabel)).toEqual(['Alle linjer', 'Englylinjen']);
  expect(screen.queryByText('Teknisk linje')).toBeNull();
  fireEvent.press(screen.getByRole('button', { name: 'Englylinjen' }));
  expect(onFiltre).toHaveBeenCalledWith({ ...standard, linje: 'eng' });
  expect(screen.queryByText('Alle linjer')).toBeNull();
});

it('viser den valgte linjes navn og åbner arket fra navnet', () => {
  const onFiltre = visPiller({ ...standard, linje: 'eng' });
  expect(screen.getByText('Englylinjen')).toBeTruthy();
  fireEvent.press(screen.getByRole('button', { name: 'Englylinjen', selected: true, expanded: false }));
  fireEvent.press(screen.getByRole('button', { name: 'Alle linjer' }));
  expect(onFiltre).toHaveBeenCalledWith(standard);
});

it('lukker linjearket ved Android Tilbage uden at ændre filteret', () => {
  const onFiltre = visPiller();
  fireEvent.press(screen.getByRole('button', { name: 'Linje ▾' }));
  fireEvent(screen.UNSAFE_getByType(Modal), 'requestClose');
  expect(screen.queryByText('Alle linjer')).toBeNull();
  expect(onFiltre).not.toHaveBeenCalled();
});

const trykhoejde = (knap: ReturnType<typeof screen.getByRole>) => {
  const slop = knap.props.hitSlop ?? {};
  return StyleSheet.flatten(knap.props.style).minHeight + (slop.top ?? 0) + (slop.bottom ?? 0);
};

it('pillerne er synligt 32 pt høje men har en trykflade på mindst 44 pt', () => {
  visPiller({ ...standard, linje: 'eng' });
  for (const navn of [/linje/i, 'Besiddelser', 'Personer']) {
    const knap = screen.getAllByRole('button', { name: navn })[0];
    expect(StyleSheet.flatten(knap.props.style).minHeight).toBe(32);
    expect(trykhoejde(knap)).toBeGreaterThanOrEqual(44);
  }
});

it('fjerner linjefilteret med et selvstændigt trykmål på mindst 44 pt', () => {
  const onFiltre = visPiller({ ...standard, linje: 'eng' });
  const fjern = screen.getByRole('button', { name: 'Fjern linjefilter' });
  expect(StyleSheet.flatten(fjern.props.style).minWidth).toBeGreaterThanOrEqual(44);
  expect(trykhoejde(fjern)).toBeGreaterThanOrEqual(44);
  fireEvent.press(fjern);
  expect(onFiltre).toHaveBeenCalledWith(standard);
  expect(screen.queryByText('Alle linjer')).toBeNull();
});

it('viser perioden og rydder den fra et selvstændigt trykmål', () => {
  const onFiltre = visPiller({ ...standard, periode: { fra: 1700, til: 1750 }, visUdenAar: false });
  const pille = screen.getByRole('button', { name: 'Periode 1700–1750' });
  expect(pille).toHaveTextContent('1700–1750');
  // Synligt lige så høj som de andre piller (32 pt); trykfladen når 44 pt via hitSlop.
  expect(StyleSheet.flatten(pille.props.style).minHeight).toBe(32);
  expect(trykhoejde(pille)).toBeGreaterThanOrEqual(44);
  const fjern = screen.getByRole('button', { name: 'Fjern periodefilter' });
  expect(StyleSheet.flatten(fjern.props.style).minWidth).toBeGreaterThanOrEqual(44);
  expect(trykhoejde(fjern)).toBeGreaterThanOrEqual(44);
  fireEvent.press(fjern);
  expect(onFiltre).toHaveBeenCalledWith(standard);
});
