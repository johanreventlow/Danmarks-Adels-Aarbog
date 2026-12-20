// @vitest-environment jsdom
// #555 / #554 trin 2: godsredigeringen sender de rigtige ændringer gennem `run`, kræver kilde og bogens ordlyd for
// »hører under«, beder om bekræftelse før en sammenlægning og genindlæser kun efter en LIVE-ændring.
// Eksempeldata er opdigtede.
import { fireEvent, render, screen } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { GodsRedigering } from '../GodsRedigering';
import type { EntityRecord, SourceRow } from '../../data/redaktionRead';

vi.mock('../../supabase', () => ({ supabase: { rpc: vi.fn(), from: vi.fn(), auth: { onAuthStateChange: vi.fn() } } }));

const godser: EntityRecord[] = [
  { id: '1', label: 'Prøvegård', sub: 'gård', badge: '⌂', slags: 'gård' },
  { id: '2', label: 'Prøvegaard', sub: 'gård', badge: '⌂', slags: 'gård' },
  { id: '3', label: 'Andengård', sub: 'gård', badge: '⌂', slags: 'gård' },
  { id: '9', label: 'Grevskabet Prøvested', sub: 'grevskab', badge: '⚜', slags: 'grevskab' },
  { id: '10', label: 'Ikke-et-gods', sub: 'ikke_gods', badge: '⌂', slags: 'ikke_gods' },
  { id: '4', label: 'Prøvepalæ', sub: 'byejendom', badge: '⌂', slags: 'byejendom' },
  { id: '5', label: 'Ukendt art', sub: '', badge: '⌂', slags: null },
];
const sources: SourceRow[] = [{ id: 3, titel: 'Prøveårbogen', udgave: 'Prøveudgave 1900', slags: 'DAA-udgave', aar: 1900 }];

const run = vi.fn();
const onAendret = vi.fn();
const onSammenlagt = vi.fn();
const setup = (gods = { id: '1', navn: 'Prøvegård', slags: 'gård' as string | null }, side: 'estate' | 'majorat' = 'estate') =>
  render(<GodsRedigering gods={gods} side={side} godser={godser} sources={sources} run={run} onAendret={onAendret} onSammenlagt={onSammenlagt} />);

beforeEach(() => { vi.clearAllMocks(); run.mockResolvedValue({ dryRun: false }); });

describe('Navn og art', () => {
  it('art-vælgeren har »Byejendom«', () => {
    setup();
    const art = screen.getByLabelText('Art') as HTMLSelectElement;
    expect([...art.options].map((o) => o.value)).toEqual(['', 'gård', 'byejendom', 'grevskab', 'baroni', 'stamhus', 'ikke_gods']);
    expect([...art.options].find((o) => o.value === 'byejendom')?.textContent).toBe('Byejendom');
  });

  it('gem er slået fra, indtil noget er ændret, og sender saetEstate', async () => {
    setup();
    const gem = screen.getByRole('button', { name: 'Gem navn og art' }) as HTMLButtonElement;
    expect(gem.disabled).toBe(true);
    fireEvent.change(screen.getByLabelText('Navn'), { target: { value: 'Prøvegaard' } });
    fireEvent.change(screen.getByLabelText('Art'), { target: { value: 'stamhus' } });
    fireEvent.click(gem);
    await vi.waitFor(() => expect(onAendret).toHaveBeenCalled());
    expect(run.mock.calls[0][0]).toMatchObject({ art: 'saetEstate', subjektId: '1', payload: { navn: 'Prøvegaard', slags: 'stamhus' } });
  });

  it('genindlæser ikke efter en dry-run', async () => {
    run.mockResolvedValue({ dryRun: true });
    setup();
    fireEvent.change(screen.getByLabelText('Navn'), { target: { value: 'Nyt navn' } });
    fireEvent.click(screen.getByRole('button', { name: 'Gem navn og art' }));
    await vi.waitFor(() => expect(run).toHaveBeenCalled());
    expect(onAendret).not.toHaveBeenCalled();
  });
});

describe('Hører under', () => {
  it('på et gods vælges kun majorater; kilde og ordlyd er påkrævet', async () => {
    setup();
    const valg = screen.getByLabelText('Majorat') as HTMLSelectElement;
    expect([...valg.options].map((o) => o.textContent)).toEqual(['Vælg …', 'Grevskabet Prøvested']);
    const knap = screen.getByRole('button', { name: 'Sæt under majorat' }) as HTMLButtonElement;
    fireEvent.change(valg, { target: { value: '9' } });
    fireEvent.change(screen.getByLabelText('Periode (som bogen skriver den)'), { target: { value: '1700-1800' } });
    expect(knap.disabled).toBe(true);
    fireEvent.change(screen.getByLabelText('Kilde'), { target: { value: '3' } });
    expect(knap.disabled).toBe(true);
    fireEvent.change(screen.getByLabelText('Bogens ordlyd'), { target: { value: 'under grevskabet' } });
    fireEvent.click(knap);
    await vi.waitFor(() => expect(onAendret).toHaveBeenCalled());
    expect(run.mock.calls[0][0]).toMatchObject({ art: 'hoererUnder', subjektId: '1',
      payload: { gaardId: '1', majoratId: '9', periodeRaw: '1700-1800', sourceId: 3, citat: 'under grevskabet' } });
  });

  it('på et majorat vælges kun gårde og byejendomme (ikke majorater, »ikke et gods« eller ukendt art)', () => {
    setup({ id: '9', navn: 'Grevskabet Prøvested', slags: 'grevskab' }, 'majorat');
    const valg = screen.getByLabelText('Gård eller byejendom') as HTMLSelectElement;
    expect([...valg.options].map((o) => o.textContent)).toEqual(['Vælg …', 'Prøvegård', 'Prøvegaard', 'Andengård', 'Prøvepalæ']);
    expect(screen.getByRole('button', { name: 'Tilføj gård eller byejendom' })).toBeTruthy();
  });

  it('en byejendoms side kan sættes under et majorat', () => {
    setup({ id: '4', navn: 'Prøvepalæ', slags: 'byejendom' }, 'estate');
    expect(screen.getByText('Sæt under et majorat')).toBeTruthy();
    const valg = screen.getByLabelText('Majorat') as HTMLSelectElement;
    expect([...valg.options].map((o) => o.textContent)).toEqual(['Vælg …', 'Grevskabet Prøvested']);
  });

  it('vises ikke for et gods med ukendt art (databasen afviser det)', () => {
    setup({ id: '5', navn: 'Ukendt art', slags: null }, 'estate');
    expect(screen.queryByText('Sæt under et majorat')).toBeNull();
  });

  it('vises ikke for et majorat set som gods', () => {
    setup({ id: '9', navn: 'Grevskabet Prøvested', slags: 'grevskab' }, 'estate');
    expect(screen.queryByText('Sæt under et majorat')).toBeNull();
  });
});

describe('Læg sammen', () => {
  it('kræver bekræftelse, siger hvad der sker, og går til det beholdte gods efter LIVE', async () => {
    setup();
    fireEvent.change(screen.getByLabelText('Find det gods, »Prøvegård« skal lægges ind i'), { target: { value: 'prøveg' } });
    // Godset selv står ikke blandt kandidaterne.
    expect(screen.queryByRole('button', { name: /^Prøvegård/ })).toBeNull();
    fireEvent.click(screen.getByRole('button', { name: /^Prøvegaard/ }));
    expect(run).not.toHaveBeenCalled();
    expect(screen.getByRole('alert').textContent).toMatch(/»Prøvegård« lægges ind i »Prøvegaard«.*forsvinder fra listen.*kan fortrydes/);
    fireEvent.click(screen.getByRole('button', { name: 'Læg sammen' }));
    await vi.waitFor(() => expect(onSammenlagt).toHaveBeenCalledWith('2'));
    expect(run.mock.calls[0][0]).toMatchObject({ art: 'sammenlaegEstate', subjektId: '1', payload: { tilId: '2' } });
  });

  it('»Fortryd valget« sender intet', () => {
    setup();
    fireEvent.change(screen.getByLabelText('Find det gods, »Prøvegård« skal lægges ind i'), { target: { value: 'ande' } });
    fireEvent.click(screen.getByRole('button', { name: /^Andengård/ }));
    fireEvent.click(screen.getByRole('button', { name: 'Fortryd valget' }));
    expect(screen.queryByRole('alert')).toBeNull();
    expect(run).not.toHaveBeenCalled();
  });
});
