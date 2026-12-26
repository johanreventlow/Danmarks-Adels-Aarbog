// @vitest-environment jsdom
import { fireEvent, render, screen, waitFor } from '@testing-library/react';
import { VaabenEjere } from '../VaabenEjere';
import type { fetchVaabenEjere } from '../../data/redaktionRead';

const data: Awaited<ReturnType<typeof fetchVaabenEjere>> = {
  slaegter: [{ id: '2', navn: 'Månegran' }],
  linjer: [
    { id: '4', navn: 'Nordre gren', kode: 'II', slaegtId: '2' },
    { id: '5', navn: 'Søndre gren', kode: null, slaegtId: '2' },
  ],
  koblinger: [
    { ejerType: 'slaegt', ejerId: '2', vaabenId: '9' },
    { ejerType: 'lineage', ejerId: '4', vaabenId: '8' },
  ],
};

it('viser én afkrydsning pr. ejer, med kode hvor den findes', () => {
  render(<VaabenEjere vaabenId="9" data={data} onSaet={vi.fn()} />);
  expect(screen.getByRole('heading', { name: 'Våben for' })).toBeTruthy();
  expect(screen.getAllByRole('checkbox')).toHaveLength(3);
  expect(screen.getByRole<HTMLInputElement>('checkbox', { name: 'Slægten Månegran' }).checked).toBe(true);
  expect(screen.getByRole<HTMLInputElement>('checkbox', { name: 'Nordre gren (II)' }).checked).toBe(false);
  expect(screen.getByRole<HTMLInputElement>('checkbox', { name: 'Søndre gren' }).checked).toBe(false);
});

it('kræver bekræftelse før et andet våben erstattes', async () => {
  const onSaet = vi.fn().mockResolvedValue(undefined);
  render(<VaabenEjere vaabenId="9" data={data} onSaet={onSaet} />);
  fireEvent.click(screen.getByRole('checkbox', { name: 'Nordre gren (II)' }));
  expect(screen.getByText('Erstatter Nordre grens nuværende våben')).toBeTruthy();
  expect(onSaet).not.toHaveBeenCalled();
  fireEvent.click(screen.getByRole('button', { name: 'Bekræft' }));
  await waitFor(() => expect(onSaet).toHaveBeenCalledExactlyOnceWith('lineage', '4', '9'));
});

it('kobler direkte, når linjen ikke allerede har et våben', async () => {
  const onSaet = vi.fn().mockResolvedValue(undefined);
  render(<VaabenEjere vaabenId="9" data={data} onSaet={onSaet} />);
  fireEvent.click(screen.getByRole('checkbox', { name: 'Søndre gren' }));
  await waitFor(() => expect(onSaet).toHaveBeenCalledExactlyOnceWith('lineage', '5', '9'));
});

it('viser at våbnet deles og fjerner linjens kobling ved afkrydsning fra', async () => {
  const onSaet = vi.fn().mockResolvedValue(undefined);
  const delt = { ...data, koblinger: [...data.koblinger, { ejerType: 'lineage' as const, ejerId: '5', vaabenId: '9' }] };
  render(<VaabenEjere vaabenId="9" data={delt} onSaet={onSaet} />);
  expect(screen.getByText('Samme våben vises som slægtens og linjens')).toBeTruthy();
  fireEvent.click(screen.getByRole('checkbox', { name: 'Søndre gren' }));
  await waitFor(() => expect(onSaet).toHaveBeenCalledExactlyOnceWith('lineage', '5', null));
});

it('linjerne står under deres egen slægt, og en slægt, der ikke er udgivet, er mærket men kan vælges', async () => {
  const onSaet = vi.fn().mockResolvedValue(undefined);
  render(<VaabenEjere vaabenId="9" onSaet={onSaet} data={{
    slaegter: [{ id: '3', navn: 'Dugelm', ikkeUdgivet: true }, { id: '2', navn: 'Månegran' }],
    linjer: [
      { id: '4', navn: 'Nordre gren', kode: 'I', slaegtId: '2' }, { id: '6', navn: 'Ældre gren', kode: 'I', slaegtId: '3' },
      { id: '7', navn: 'Løs gren', kode: 'X', slaegtId: null },
    ],
    koblinger: [{ ejerType: 'slaegt', ejerId: '2', vaabenId: '9' }, { ejerType: 'lineage', ejerId: '6', vaabenId: '9' }],
  }} />);
  expect(screen.getAllByRole('checkbox').map((c) => c.closest('label')!.textContent)).toEqual([
    'Slægten Dugelm', 'Ældre gren (I)', 'Slægten Månegran', 'Nordre gren (I)', 'Løs gren (X)',
  ]);
  expect(screen.getAllByText('Ikke udgivet')).toHaveLength(1);
  expect(screen.queryByText('Samme våben vises som slægtens og linjens')).toBeNull(); // to forskellige slægter
  fireEvent.click(screen.getByRole('checkbox', { name: 'Slægten Dugelm' }));
  await waitFor(() => expect(onSaet).toHaveBeenCalledExactlyOnceWith('slaegt', '3', '9'));
});
