// @vitest-environment jsdom
// Skrivemåder af et slægtsnavn: listen, tilføj med kilde, fjern efter spørgsmål. Opdigtede data.
import { fireEvent, render, screen, waitFor } from '@testing-library/react';
import { beforeEach, expect, it, vi } from 'vitest';
import type { SourceRow } from '../../data/redaktionRead';
import { buildRpcCall, oversaetFejl, type Change } from '../../data/redaktionWrite';
import type { BekraeftValg } from '../BekraeftDialog';
import { Skrivemaader } from '../Skrivemaader';

const hent = vi.hoisted(() => vi.fn());
vi.mock('../../supabase', () => ({ supabase: { rpc: vi.fn(), from: vi.fn(), auth: { onAuthStateChange: vi.fn() } } }));
vi.mock('@daa/core', async (io) => ({ ...(await io<typeof import('@daa/core')>()), hentNavneformer: hent }));

const sources: SourceRow[] = [{ id: 3, titel: 'Prøveårbogen', udgave: 'Prøveudgave 1900', slags: 'DAA-udgave', aar: 1900 }];
const run = vi.fn();
const spoerg = vi.fn<(v: BekraeftValg) => void>();
const vis = (o: { revision?: number } = {}) => (
  <Skrivemaader rod={{ id: '10', navn: 'Prøvefleth' }} revision={o.revision ?? 0} sources={sources} kildelisteFejl={false} dryRun={false} run={run} spoerg={spoerg} />
);
const knap = () => screen.getByRole<HTMLButtonElement>('button', { name: 'Tilføj skrivemåde' });
const felt = () => screen.getByLabelText<HTMLInputElement>(/Ny skrivemåde/);
const udfyld = () => {
  fireEvent.change(felt(), { target: { value: 'Prøveflet' } });
  fireEvent.change(screen.getByLabelText('Kilde'), { target: { value: '3' } });
  fireEvent.change(screen.getByLabelText('Trykt side'), { target: { value: '55' } });
};

beforeEach(() => {
  vi.clearAllMocks();
  hent.mockResolvedValue([{ factId: '1', linjeId: '10', form: 'Prøvevleth' }, { factId: '2', linjeId: '20', form: 'Andenslægt' }]);
});

it('viser kun denne slægts skrivemåder og henter dem igen efter en ændring', async () => {
  const { rerender } = render(vis());
  expect(await screen.findByText('Prøvevleth')).toBeTruthy();
  expect(screen.queryByText('Andenslægt')).toBeNull();
  hent.mockResolvedValue([]);
  rerender(vis({ revision: 1 }));
  await waitFor(() => expect(screen.queryByText('Prøvevleth')).toBeNull());
});

it('tilføjer først, når skrivemåde og bog er valgt, og rydder felterne bagefter', async () => {
  run.mockResolvedValue({ dryRun: false });
  render(vis());
  await screen.findByText('Prøvevleth');
  expect(knap().disabled).toBe(true);
  udfyld();
  fireEvent.click(knap());
  await waitFor(() => expect(felt().value).toBe(''));
  expect(buildRpcCall(run.mock.calls[0][0] as Change)).toEqual({ fn: 'red_tilfoej_navneform',
    args: { p_lineage_id: 10, p_form: 'Prøveflet', p_source_id: 3, p_side_trykt: '55' } });
});

it('en fejl ved kilden står ved feltet, og det skrevne bliver', async () => {
  run.mockRejectedValue(new Error('KILDE_SIDE_UGYLDIG: siden findes ikke i bogen'));
  render(vis());
  await screen.findByText('Prøvevleth');
  udfyld();
  fireEvent.click(knap());
  expect((await screen.findByRole('alert')).textContent).toBe('siden findes ikke i bogen');
  expect(felt().value).toBe('Prøveflet');
});

it('i øvetilstand bliver det skrevne stående', async () => {
  run.mockResolvedValue({ dryRun: true });
  render(vis());
  await screen.findByText('Prøvevleth');
  udfyld();
  fireEvent.click(knap());
  await waitFor(() => expect(knap().disabled).toBe(false));
  expect(felt().value).toBe('Prøveflet');
});

it('spørger, før en skrivemåde fjernes', async () => {
  render(vis());
  fireEvent.click(await screen.findByRole('button', { name: 'Fjern skrivemåden Prøvevleth' }));
  expect(run).not.toHaveBeenCalled();
  await spoerg.mock.calls[0][0].udfoer();
  expect(buildRpcCall(run.mock.calls[0][0] as Change)).toEqual({ fn: 'red_tilbagetraek_fakta', args: { p_fact_id: 1 } });
});

it('siger det, når listen ikke kan hentes, og kan prøve igen', async () => {
  hent.mockRejectedValueOnce(new Error('net'));
  render(vis());
  fireEvent.click(await screen.findByRole('button', { name: 'Prøv igen' }));
  expect(await screen.findByText('Prøvevleth')).toBeTruthy();
});

it('databasens afvisning vises uden kode', () => {
  expect(oversaetFejl('NAVNEFORM_EGET_NAVN: det er allerede linjens slægtsnavn')).toBe('Det er allerede linjens slægtsnavn.');
});
