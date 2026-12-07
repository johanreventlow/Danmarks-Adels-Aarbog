import { fireEvent, render, screen } from '@testing-library/react-native';
import { StyleSheet } from 'react-native';
import { FeComposite, Filter, Image as SvgImage } from 'react-native-svg';
import { AarbogsfotoBillede } from '../AarbogsfotoBillede';
import { SignedImage } from '../SignedImage';

jest.mock('../SignedImage', () => ({ SignedImage: jest.fn(() => null) }));

test('viser originalen under et filter med to arithmetic-produkter og eget id', () => {
  render(
    <>
      <AarbogsfotoBillede uri="https://example.test/a.jpg" />
      <AarbogsfotoBillede uri="https://example.test/b.jpg" contentFit="cover" />
    </>,
  );

  const originaler = screen.UNSAFE_getAllByType(SignedImage);
  const filtre = screen.UNSAFE_getAllByType(Filter);
  const svgBilleder = screen.UNSAFE_getAllByType(SvgImage);
  expect(filtre[0].props.id).not.toBe(filtre[1].props.id);
  for (const [i, filter] of filtre.entries()) {
    const produkter = filter.findAllByType(FeComposite);
    expect(produkter).toHaveLength(2);
    expect(produkter.map(({ props }) => props.operator)).toEqual(['arithmetic', 'arithmetic']);
    expect(svgBilleder[i].props.filter).toBe(`url(#${filter.props.id})`);
    expect(svgBilleder[i].props.href).toBe(originaler[i].props.uri);
    expect(StyleSheet.flatten(originaler[i].props.style).opacity).toBe(1);
  }
  expect(svgBilleder[0].props.preserveAspectRatio).toBe('xMidYMid meet');
  expect(svgBilleder[1].props.preserveAspectRatio).toBe('xMidYMid slice');

  fireEvent(svgBilleder[0], 'load', { nativeEvent: { source: { width: 40, height: 20 } } });
  expect(StyleSheet.flatten(originaler[0].props.style).opacity).toBe(0);
  expect(StyleSheet.flatten(originaler[1].props.style).opacity).toBe(1);
});

test('viser den nye original, indtil SVG-billedet for den nye adresse er indlæst', () => {
  const { rerender } = render(<AarbogsfotoBillede uri="https://example.test/a.jpg" />);
  fireEvent(screen.UNSAFE_getByType(SvgImage), 'load', { nativeEvent: { source: { width: 40, height: 20 } } });

  rerender(<AarbogsfotoBillede uri="https://example.test/b.jpg" />);

  const original = screen.UNSAFE_getByType(SignedImage);
  expect(original.props.uri).toBe('https://example.test/b.jpg');
  expect(StyleSheet.flatten(original.props.style).opacity).toBe(1);
});
