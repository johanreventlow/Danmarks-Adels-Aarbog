import { fireEvent, screen } from '@testing-library/react';

/**
 * Slår øvetilstanden til på redaktionens arbejdsbord. Redaktøren starter med den slået fra (#552).
 * Kontakten er en til/fra-knap, så den søges med navnet for »fra«: står øvetilstanden allerede til (fx hos et medlem),
 * fejler kaldet i stedet for at slå den fra.
 */
export async function slaaOevetilstandTil(): Promise<void> {
  fireEvent.click(await screen.findByRole('button', { name: 'Øvetilstand fra' }));
  screen.getByRole('region', { name: 'Øvetilstand' });
}
