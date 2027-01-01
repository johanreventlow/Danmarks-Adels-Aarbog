// @vitest-environment jsdom
import { render, screen } from '@testing-library/react';
import { useLayoutEffect } from 'react';
import { expect, test } from 'vitest';
import { useListeAdresse } from '../redaktion/useListeAdresse';

// Skrives der i feltet, lige når siden er tegnet, må opstarten ikke tømme det igen.
function SkriverStraks() {
  const { adresse, saetSoeg } = useListeAdresse();
  useLayoutEffect(() => { saetSoeg('Prøve'); }, [saetSoeg]);
  return <output>{adresse.q}</output>;
}

test('tekst, der skrives lige efter første tegning, bliver stående', () => {
  window.history.pushState(null, '', '/redaktion/person');
  render(<SkriverStraks />);
  expect(screen.getByRole('status').textContent).toBe('Prøve');
});
