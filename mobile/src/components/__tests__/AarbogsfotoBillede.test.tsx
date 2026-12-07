import { fireEvent, render, screen } from '@testing-library/react-native';
import { StyleSheet, View } from 'react-native';
import Svg, { FeComposite, Filter, Image as SvgImage } from 'react-native-svg';
import { AarbogsfotoBillede } from '../AarbogsfotoBillede';
import { SignedImage } from '../SignedImage';

jest.mock('../SignedImage', () => ({ SignedImage: jest.fn(() => null) }));

const indlaest = { nativeEvent: { source: { width: 40, height: 20 } } };

/** Feltets ydre View: det, der bærer onLayout. */
function felter() {
  return screen.UNSAFE_getAllByType(View).filter((v) => typeof v.props.onLayout === 'function');
}

function layout(felt: ReturnType<typeof felter>[number], width: number, height: number) {
  fireEvent(felt, 'layout', { nativeEvent: { layout: { x: 0, y: 0, width, height } } });
}

test('tegner først filtret, når feltets størrelse er målt', () => {
  render(<AarbogsfotoBillede uri="https://example.test/a.jpg" />);
  expect(screen.UNSAFE_queryAllByType(Filter)).toHaveLength(0);
  expect(StyleSheet.flatten(screen.UNSAFE_getByType(SignedImage).props.style).opacity).toBe(1);

  layout(felter()[0], 160, 220);
  const svg = screen.UNSAFE_getByType(Svg);
  expect(svg.props.width).toBe(160);
  expect(svg.props.height).toBe(220);
});

test('viser originalen under et filter med to arithmetic-produkter og eget id', () => {
  render(
    <>
      <AarbogsfotoBillede uri="https://example.test/a.jpg" />
      <AarbogsfotoBillede uri="https://example.test/b.jpg" contentFit="cover" />
    </>,
  );
  for (const felt of felter()) layout(felt, 160, 220);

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

  fireEvent(svgBilleder[0], 'load', indlaest);
  expect(StyleSheet.flatten(originaler[0].props.style).opacity).toBe(0);
  expect(StyleSheet.flatten(originaler[1].props.style).opacity).toBe(1);
});

test('tegner filtret forfra og viser originalen imens, når feltet skifter størrelse', () => {
  // Feedstriben giver feltet billedets bredde, først når billedet er indlæst; react-native-svg tegner
  // ikke filtret om ved størrelsesskift, så Svg'en skal monteres forfra i den nye størrelse.
  render(<AarbogsfotoBillede uri="https://example.test/a.jpg" />);
  const felt = felter()[0];
  layout(felt, 160, 220);
  fireEvent(screen.UNSAFE_getByType(SvgImage), 'load', indlaest);
  expect(StyleSheet.flatten(screen.UNSAFE_getByType(SignedImage).props.style).opacity).toBe(0);

  layout(felt, 177, 220);
  const svg = screen.UNSAFE_getByType(Svg);
  expect(svg.props.width).toBe(177);
  expect(StyleSheet.flatten(screen.UNSAFE_getByType(SignedImage).props.style).opacity).toBe(1);

  fireEvent(screen.UNSAFE_getByType(SvgImage), 'load', indlaest);
  expect(StyleSheet.flatten(screen.UNSAFE_getByType(SignedImage).props.style).opacity).toBe(0);

  // Samme størrelse igen (fx ny layoutrunde) må ikke tænde originalen.
  layout(felt, 177, 220);
  expect(StyleSheet.flatten(screen.UNSAFE_getByType(SignedImage).props.style).opacity).toBe(0);
});

test('viser den nye original, indtil SVG-billedet for den nye adresse er indlæst', () => {
  const { rerender } = render(<AarbogsfotoBillede uri="https://example.test/a.jpg" />);
  layout(felter()[0], 160, 220);
  fireEvent(screen.UNSAFE_getByType(SvgImage), 'load', indlaest);

  rerender(<AarbogsfotoBillede uri="https://example.test/b.jpg" />);

  const original = screen.UNSAFE_getByType(SignedImage);
  expect(original.props.uri).toBe('https://example.test/b.jpg');
  expect(StyleSheet.flatten(original.props.style).opacity).toBe(1);
});
