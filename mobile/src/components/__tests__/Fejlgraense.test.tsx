// R39-11 (#860): en fejl på én skærm fjerner ikke de andre skærme og den tekst, der er skrevet på dem.
import { fireEvent, screen, act } from '@testing-library/react-native';
import { router, Stack } from 'expo-router';
import { renderRouter } from 'expo-router/testing-library';
import { readdirSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { useState } from 'react';
import { Text, TextInput } from 'react-native';
import { SektionGraense, skaermLayout } from '../Fejlgraense';

let mockFejler: boolean;
beforeEach(() => { mockFejler = true; jest.spyOn(console, 'error').mockImplementation(() => undefined); });
afterEach(() => { jest.restoreAllMocks(); });

const Hjem = () => { const [t, s] = useState(''); return <TextInput accessibilityLabel="Tekst" value={t} onChangeText={s} />; };
const Skroebelig = () => { if (mockFejler) throw new Error('eksempelfejl'); return <Text>indholdet</Text>; };
const start = () => {
  renderRouter({ _layout: () => <Stack screenLayout={skaermLayout} />, index: Hjem, anden: Skroebelig });
  fireEvent.changeText(screen.getByLabelText('Tekst'), 'ugemt');
  act(() => router.push('/anden'));
};

test('skærmen, der fejler, siger det på dansk, og Tilbage viser den forrige med den ugemte tekst', () => {
  start();
  expect(screen.getByText('Skærmen kunne ikke vises')).toBeTruthy();
  expect(screen.queryByText(/eksempelfejl/)).toBeNull();
  fireEvent.press(screen.getByText('Tilbage'));
  expect(screen.getByLabelText('Tekst').props.value).toBe('ugemt');
});

test('Prøv igen viser skærmen, når fejlen er væk', () => {
  start();
  mockFejler = false;
  fireEvent.press(screen.getByText('Prøv igen'));
  expect(screen.getByText('indholdet')).toBeTruthy();
});

test('et ark, der fejler, kan lukkes', () => {
  const Skaerm = () => {
    const [aaben, setAaben] = useState(true);
    return <SektionGraense navn="Arket" onLuk={() => setAaben(false)} tegn={() => (aaben ? <Skroebelig /> : null)} />;
  };
  renderRouter({ index: Skaerm });
  expect(screen.getByText(/»Arket« kunne ikke vises/)).toBeTruthy();
  fireEvent.press(screen.getByText('Luk'));
  expect(screen.queryByText(/kunne ikke vises/)).toBeNull();
});

test('et ark, der selv gemmer, tilbyder ikke et nyt forsøg', () => {
  renderRouter({ index: () => <SektionGraense navn="Arket" skriver onLuk={() => undefined} tegn={() => <Skroebelig />} /> });
  expect(screen.getByText(/kontrollér, om ændringen er gemt/)).toBeTruthy();
  expect(screen.queryByText('Prøv igen')).toBeNull();
});

test('hver navigator i appen lægger grænsen om sine skærme', () => {
  const rod = path.resolve(__dirname, '../../app');
  const layouts = readdirSync(rod, { recursive: true, encoding: 'utf8' }).filter((f) => f.endsWith('_layout.tsx'));
  const mangler = layouts.filter((f) => {
    const kode = readFileSync(path.join(rod, f), 'utf8');
    return (kode.match(/<(Stack|Tabs)(?=[\s>])/g) ?? []).length !== (kode.match(/screenLayout=\{skaermLayout\}/g) ?? []).length;
  });
  expect(layouts.length).toBeGreaterThanOrEqual(6);
  expect(mangler).toEqual([]);
});
