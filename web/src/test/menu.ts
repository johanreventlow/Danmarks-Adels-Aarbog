import { fireEvent, screen } from '@testing-library/react';

/** Vælger et punkt under »Mere« i redaktionens menu. */
export function vaelgUnderMere(navn: string): void {
  fireEvent.click(screen.getByRole('button', { name: /^Mere/ }));
  fireEvent.click(screen.getByRole('link', { name: navn }));
}
