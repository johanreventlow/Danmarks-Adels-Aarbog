import { fireEvent, render, screen } from '@testing-library/react-native';
import { StyleSheet } from 'react-native';
import { AarbogsfotoBillede } from '../../AarbogsfotoBillede';
import { SignedImage } from '../../SignedImage';
import { FeedMediaStrip } from '../FeedMediaStrip';

jest.mock('../../SignedImage', () => ({ SignedImage: jest.fn(() => null) }));

test('toner stribens våbenbillede, tilpasser bredden og viser originalen i lightboxen', () => {
  const mediumUri = 'https://example.test/medium.jpg';
  const largeUri = 'https://example.test/large.jpg';
  render(<FeedMediaStrip media={[{
    id: 'm1', slags: 'våben', titel: 'Prøvevåben', kunstner: null, datering: null, mediumUri, largeUri,
  }]} />);

  const aabn = () => screen.getByRole('button', { name: 'Åbn billede: Prøvevåben' });
  expect(screen.UNSAFE_getByType(AarbogsfotoBillede).props.uri).toBe(mediumUri);
  expect(StyleSheet.flatten(aabn().props.style).width).toBe(160);
  fireEvent(screen.UNSAFE_getByType(SignedImage), 'load', { source: { width: 80, height: 100 } });
  expect(StyleSheet.flatten(aabn().props.style).width).toBe(176);

  fireEvent.press(aabn());
  expect(screen.getByRole('button', { name: 'Luk billedevisning' })).toBeTruthy();
  expect(screen.UNSAFE_getByType(AarbogsfotoBillede).props.uri).toBe(mediumUri);
  expect(screen.UNSAFE_getAllByType(SignedImage).map(({ props }) => props.uri)).toContain(largeUri);
});
