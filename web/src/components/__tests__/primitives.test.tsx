// @vitest-environment jsdom
// MediaThumb sætter alt-attributten ét sted (MM-05, medie-metadata Task 6) — dækker alle
// MediaItem-gallerier (DetailPanel/ArmsView/EstatesView) uden at kalderne selv skal håndtere det.
import { fireEvent, render, screen } from '@testing-library/react';
import { BookmarkFlag, MediaThumb } from '../primitives';
import type { MediaItem } from '../../data/media';

const base: MediaItem = {
  id: '1', slags: 'maleri', titel: 'Et portræt', kunstner: '', datering: '',
  url: 'https://x/large.jpg', thumbUrl: 'https://x/thumb.jpg',
  altTekst: null, kreditlinje: null, kildeUrl: null, kildeInstitution: null,
  beskrivelse: null, teknik: null, fysiskeMaal: null, dateringFakt: null,
};

it('MediaThumb henter den lille udgave, og først når læseren nærmer sig (#622)', () => {
  render(<MediaThumb m={base} w={80} h={80} onClick={vi.fn()} />);
  expect(screen.getByRole('img').getAttribute('src')).toBe(base.thumbUrl);
  expect(screen.getByRole('img').getAttribute('loading')).toBe('lazy');
});

it('MediaThumb kan hente sidens øverste billede med det samme', () => {
  render(<MediaThumb m={base} w={80} h={80} loading="eager" onClick={vi.fn()} />);
  expect(screen.getByRole('img').getAttribute('loading')).toBe('eager');
});

describe('MediaThumb — alt-tekst', () => {
  it('foretrækker altTekst over titel/slags', () => {
    render(<MediaThumb m={{ ...base, altTekst: 'En dame i sort kjole' }} w={80} h={80} onClick={vi.fn()} />);
    expect(screen.getByRole('img').getAttribute('alt')).toBe('En dame i sort kjole');
  });

  it('falder tilbage til titel uden altTekst', () => {
    render(<MediaThumb m={{ ...base, altTekst: null }} w={80} h={80} onClick={vi.fn()} />);
    expect(screen.getByRole('img').getAttribute('alt')).toBe('Et portræt');
  });

  it('falder tilbage til slags uden altTekst/titel', () => {
    render(<MediaThumb m={{ ...base, altTekst: null, titel: '' }} w={80} h={80} onClick={vi.fn()} />);
    expect(screen.getByRole('img').getAttribute('alt')).toBe('maleri');
  });

  it('falder tilbage til "billede" uden noget af det', () => {
    render(<MediaThumb m={{ ...base, altTekst: null, titel: '', slags: '' }} w={80} h={80} onClick={vi.fn()} />);
    expect(screen.getByRole('img').getAttribute('alt')).toBe('billede');
  });
});

describe('MediaThumb — tastatur (review 37 W8)', () => {
  it('er en knap med navn, der åbner ved aktivering', () => {
    const onClick = vi.fn();
    render(<MediaThumb m={base} w={80} h={80} onClick={onClick} />);
    const knap = screen.getByRole('button', { name: 'Vis Et portræt i fuld størrelse' });
    fireEvent.click(knap);
    expect(onClick).toHaveBeenCalledTimes(1);
  });
});

it('bogmærkets trykflade er mindst 24 × 24 px (#820, lav 11)', () => {
  render(<BookmarkFlag active onClick={vi.fn()} />);
  const { width, height } = screen.getByRole('button').style;
  expect(parseInt(width)).toBeGreaterThanOrEqual(24);
  expect(parseInt(height)).toBeGreaterThanOrEqual(24);
});
