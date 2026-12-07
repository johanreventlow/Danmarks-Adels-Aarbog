import { fireEvent, render, screen } from '@testing-library/react-native';
import { StyleSheet, View } from 'react-native';
import { Filter } from 'react-native-svg';
import { AarbogsfotoBillede } from '../AarbogsfotoBillede';
import { SignedImage } from '../SignedImage';

jest.mock('../SignedImage', () => ({ SignedImage: jest.fn(() => null) }));
jest.mock('../aarbogsfotoVersion', () => ({
  AARBOGSFOTO_AFPROEVET_SVG: '15.15.4',
  INSTALLERET_SVG: '16.0.0',
  aarbogsfotoUnderstoettet: () => false,
}));

beforeEach(() => jest.spyOn(console, 'warn').mockImplementation(() => {}));
afterEach(() => jest.restoreAllMocks());

test('en uafprøvet react-native-svg giver originalbilledet uden filter', () => {
  render(<AarbogsfotoBillede uri="https://example.test/a.jpg" style={{ width: 160, height: 220 }} contentFit="cover" />);

  expect(screen.UNSAFE_queryAllByType(Filter)).toHaveLength(0);
  const original = screen.UNSAFE_getByType(SignedImage);
  expect(original.props.uri).toBe('https://example.test/a.jpg');
  expect(original.props.contentFit).toBe('cover');
  expect(StyleSheet.flatten(original.props.style).opacity ?? 1).toBe(1);
});

test('udviklerskærmens afprøvning viser filtret alligevel', () => {
  render(<AarbogsfotoBillede uri="https://example.test/a.jpg" afproevning />);
  const felt = screen.UNSAFE_getAllByType(View).find((v) => typeof v.props.onLayout === 'function');
  expect(felt).toBeDefined();
  fireEvent(felt!, 'layout', { nativeEvent: { layout: { x: 0, y: 0, width: 160, height: 220 } } });
  expect(screen.UNSAFE_getAllByType(Filter)).toHaveLength(1);
});
