// @vitest-environment jsdom
// Etape 2e: »Ret ejerforholdet« følger reglen fra #860 (R39-11): formularen gemmer selv, så en fejl i den tilbyder
// kun »Luk« og rører ikke resten af godsets side. Eksempeldata er opdigtede.
import { fireEvent, render, screen } from '@testing-library/react';
import { afterEach, expect, it, vi } from 'vitest';
import { GodsRedigering } from '../GodsRedigering';

vi.mock('../../supabase', () => ({ supabase: { rpc: vi.fn(), from: vi.fn(), auth: { onAuthStateChange: vi.fn() } } }));
vi.mock('../../redaktion/svar/EjerforholdForm', () => ({ EjerforholdForm: () => { throw new Error('eksempelfejl'); } }));
vi.mock('../../data/redaktionRead', async (io) => ({
  ...(await io<typeof import('../../data/redaktionRead')>()),
  fetchGodsEjerforhold: vi.fn().mockResolvedValue([
    { relationId: '1', personId: '70', rolle: 'forpagter', periode: '1780-1800', udgave: null, kanRettes: true, spaerretFordi: null },
  ]),
}));
afterEach(() => { vi.restoreAllMocks(); });

it('en fejl i ejerforholdsformularen kan kun lukkes, og ejerlisten står', async () => {
  vi.spyOn(console, 'error').mockImplementation(() => {});
  render(<GodsRedigering gods={{ id: '1', navn: 'Prøvegård', slags: 'gård' }} side="estate" godser={[]} sources={[]}
    personer={[{ id: '70', navn: 'Anna Prøvesen', aar: '' }]} run={vi.fn()} onAendret={vi.fn()} onSammenlagt={vi.fn()} />);
  fireEvent.click(await screen.findByRole('button', { name: 'Ret Anna Prøvesen' }));
  expect(screen.getByRole('alert').textContent).toContain('»Formularen« kunne ikke vises');
  expect(screen.queryByText('Prøv igen')).toBeNull();
  expect(screen.getByRole('link', { name: /Anna Prøvesen/ })).toBeTruthy();
  fireEvent.click(screen.getByText('Luk'));
  expect(screen.queryByRole('alert')).toBeNull();
  expect(screen.getByRole('button', { name: 'Ret Anna Prøvesen' })).toBeTruthy();
});
