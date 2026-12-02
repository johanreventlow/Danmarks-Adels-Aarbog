// @vitest-environment jsdom
import { describe, expect, it } from 'vitest';
import { render, screen } from '@testing-library/react';
import { KortPynt } from '../KortPynt';

describe('KortPynt', () => {
  it('med kartouche: titel, over- og undertekst og kompasrose', () => {
    render(<KortPynt kartouche="Slægtens Kort" />);
    expect(screen.getByText('Danmarks Adels Aarbog')).toBeTruthy();
    expect(screen.getByText('Slægtens Kort')).toBeTruthy();
    expect(screen.getByText('over Steder og Herregaarde')).toBeTruthy();
    expect(screen.getByTestId('kompasrose')).toBeTruthy();
  });

  it('uden kartouche: kun kompasrosen', () => {
    render(<KortPynt />);
    expect(screen.queryByText('Danmarks Adels Aarbog')).toBeNull();
    expect(screen.getByTestId('kompasrose')).toBeTruthy();
  });
});
