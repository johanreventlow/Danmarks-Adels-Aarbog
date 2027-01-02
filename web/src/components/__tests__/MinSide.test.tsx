// @vitest-environment jsdom
import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { buildModel, type AppPerson } from '@daa/core';
import { afterEach, describe, expect, it, vi } from 'vitest';
import type { Model } from '../../data/types';

vi.mock('../../router', () => ({ navigate: vi.fn() }));
const smal = vi.hoisted(() => ({ v: false }));
vi.mock('../../useSmalSkaerm', () => ({ useSmalSkaerm: () => smal.v }));
const { MinSide } = await import('../MinSide');
const { MigRolleContext } = await import('../../data/migRolle');

const P = (id: string, name: string, years = '', koen: AppPerson['koen'] = null): AppPerson =>
  ({ id, name, born: null, died: null, years, title: '', bio: '', privat: false, koen });
const model = buildModel({
  persons: [P('1', 'Otto Testesen', '1634–1700', 'mand'), P('2', 'Birgitte Eksempel', '1660–1720', 'kvinde')],
  unions: [],
  parentChild: [],
}) as unknown as Model;

afterEach(cleanup);

describe('MinSide', () => {
  it('uden model: Henter …', () => {
    render(<MinSide model={null} meId={null} onSaetMig={vi.fn()} />);
    expect(screen.getByText('Henter …')).toBeTruthy();
  });

  it('uden markering: overskrift, »Ingen valgt« og ingen fjern-knap', () => {
    render(<MinSide model={model} meId={null} onSaetMig={vi.fn()} />);
    expect(screen.getByRole('heading', { level: 1, name: 'Min side' })).toBeTruthy();
    expect(screen.getByRole('heading', { name: 'Din plads i Aarbogen' })).toBeTruthy();
    expect(screen.getByTestId('min-side-valgt').textContent).toBe('Ingen valgt');
    expect(screen.queryByRole('button', { name: 'Fjern markeringen' })).toBeNull();
  });

  it('viser den aktuelle markering som link til personsiden', () => {
    render(<MinSide model={model} meId="1" onSaetMig={vi.fn()} />);
    const link = screen.getByRole('link', { name: 'Otto Testesen (1634–1700)' });
    expect(link.getAttribute('href')).toBe('/person/1');
  });

  it('vælger en person via vælgeren', () => {
    const onSaetMig = vi.fn();
    render(<MinSide model={model} meId={null} onSaetMig={onSaetMig} />);
    fireEvent.change(screen.getByRole('combobox'), { target: { value: 'birgitte' } });
    fireEvent.click(screen.getByRole('option', { name: /Birgitte Eksempel/ }));
    expect(onSaetMig).toHaveBeenCalledWith('2', 'mig');
  });

  it('»Det er min forfar« følger med, når personen vælges', () => {
    const onSaetMig = vi.fn();
    render(<MinSide model={model} meId={null} onSaetMig={onSaetMig} />);
    fireEvent.click(screen.getByRole('radio', { name: 'Det er min forfar' }));
    expect(onSaetMig).not.toHaveBeenCalled();
    fireEvent.change(screen.getByRole('combobox'), { target: { value: 'birgitte' } });
    fireEvent.click(screen.getByRole('option', { name: /Birgitte Eksempel/ }));
    expect(onSaetMig).toHaveBeenCalledWith('2', 'forfar');
  });

  it('en valgt forfar omtales som forfar, og rollen kan skiftes', () => {
    const onSaetMig = vi.fn();
    render(<MigRolleContext.Provider value="forfar"><MinSide model={model} meId="1" onSaetMig={onSaetMig} /></MigRolleContext.Provider>);
    expect(screen.getByTestId('min-side-valgt').textContent).toBe('Din forfar i Aarbogen: Otto Testesen (1634–1700)');
    fireEvent.click(screen.getByRole('radio', { name: 'Det er mig' }));
    expect(onSaetMig).toHaveBeenCalledWith('1', 'mig');
  });

  it('fjerner markeringen', () => {
    const onSaetMig = vi.fn();
    render(<MinSide model={model} meId="1" onSaetMig={onSaetMig} />);
    fireEvent.click(screen.getByRole('button', { name: 'Fjern markeringen' }));
    expect(onSaetMig).toHaveBeenCalledWith(null);
  });

  it('linker til bogmærkerne', () => {
    render(<MinSide model={model} meId={null} onSaetMig={vi.fn()} />);
    expect(screen.getByRole('heading', { name: 'Bogmærker' })).toBeTruthy();
    expect(screen.getByRole('link', { name: 'Mine bogmærker' }).getAttribute('href')).toBe('/min-side/bogmaerker');
  });
});
