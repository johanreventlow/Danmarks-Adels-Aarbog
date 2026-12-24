// @vitest-environment jsdom
// FeedMediaStrip bruger den feed-berigede altTekst som img-alt (medie-metadata Task 6) — falder
// tilbage til titel/slags-labelen når fakten mangler (fx et upubliceret medie, RLS-gatet).
import { fireEvent, render, screen, within } from '@testing-library/react';
import { FeedMediaStrip } from '../FeedMediaStrip';
import type { WebFeedMediaItem } from '../../../data/feedMedia';

const item = (overrides: Partial<WebFeedMediaItem>): WebFeedMediaItem => ({
  id: '1', slags: 'maleri', titel: 'Et portræt', kunstner: '', datering: '',
  mediumUrl: 'https://x/medium.jpg', largeUrl: 'https://x/large.jpg', ...overrides,
});

describe('FeedMediaStrip — alt-tekst', () => {
  it('bruger altTekst som img-alt når sat', () => {
    render(<FeedMediaStrip media={[item({ altTekst: 'En dame i sort kjole' })]} />);
    expect(screen.getByRole('img').getAttribute('alt')).toBe('En dame i sort kjole');
  });

  it('falder tilbage til titel uden altTekst', () => {
    render(<FeedMediaStrip media={[item({ altTekst: null })]} />);
    expect(screen.getByRole('img').getAttribute('alt')).toBe('Et portræt');
  });
});

it('billedet hentes først, når læseren nærmer sig, og holder sin højde imens (#622)', () => {
  render(<FeedMediaStrip media={[item({})]} />);
  const billede = screen.getByRole<HTMLImageElement>('img');
  expect(billede.getAttribute('loading')).toBe('lazy');
  expect(billede.style.height).toBe('240px');
});

describe('FeedMediaStrip — årbogsfoto', () => {
  it('lægger årbogstonen på alle billedtyper i striben, også våben og ukendt type', () => {
    render(<FeedMediaStrip media={[
      item({ slags: 'portræt' }),
      item({ id: '2', slags: 'våben', titel: 'Et våben' }),
      item({ id: '3', slags: '', titel: 'Uden type' }),
    ]} />);
    for (const name of ['Et portræt', 'Et våben', 'Uden type']) {
      expect(screen.getByRole<HTMLImageElement>('img', { name }).style.filter).toMatch(/^url\((["']?)#daa-aarbogsfoto\1\)$/);
    }
  });

  it('viser våbnet i fuld størrelse med originalfarver', () => {
    render(<FeedMediaStrip media={[item({ slags: 'våben', titel: 'Et våben' })]} />);
    fireEvent.click(screen.getByRole('button', { name: 'Åbn billede: Et våben' }));
    const billede = within(screen.getByRole('dialog')).getByRole<HTMLImageElement>('img');
    expect(billede.getAttribute('src')).toBe('https://x/large.jpg');
    expect(billede.style.filter).toBe('');
  });
});
