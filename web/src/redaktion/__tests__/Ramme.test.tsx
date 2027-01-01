// @vitest-environment jsdom
import { render, screen } from '@testing-library/react';
import { expect, test, vi } from 'vitest';
import { laesAdresse } from '../adresse';

const smal = vi.hoisted(() => ({ kast: false }));
// Menuens punkter læser SLAGS; kaster den, er det menuen, der fejler.
vi.mock('../slags', async (i) => {
  const aegte = await i<typeof import('../slags')>();
  return { ...aegte, get SLAGS() { if (smal.kast) throw new Error('opdigtet fejl i menuen'); return aegte.SLAGS; } };
});
import { Ramme } from '../Ramme';

const vis = () => render(<Ramme adresse={laesAdresse('/redaktion/steder', '')} rolle="redaktion" bruger="red@example.dk" dryRun={false} dryRunLaast={false} onDryRun={vi.fn()} onLogout={vi.fn()}><textarea aria-label="Ugemt" defaultValue="min tekst" /></Ramme>);

test('fejl_i_menuen_bevarer_siden', () => {
  vi.spyOn(console, 'error').mockImplementation(() => undefined);
  const { rerender } = vis();
  smal.kast = true;
  rerender(<Ramme adresse={laesAdresse('/redaktion/steder', '')} rolle="redaktion" bruger="red@example.dk" dryRun={false} dryRunLaast={false} onDryRun={vi.fn()} onLogout={vi.fn()}><textarea aria-label="Ugemt" defaultValue="min tekst" /></Ramme>);
  expect(screen.getByText(/»Menuen« kunne ikke vises/)).toBeTruthy();
  expect(screen.getByLabelText<HTMLTextAreaElement>('Ugemt').value).toBe('min tekst');
  smal.kast = false;
});
