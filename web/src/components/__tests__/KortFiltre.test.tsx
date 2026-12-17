// @vitest-environment jsdom
import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { KORT_LAG, type KortLag } from '@daa/core';
import { KortFiltre } from '../KortFiltre';

const lagtal = { foedsel: 3, vielse: 2, doed: 1, begravelse: 1, gods: 4 } as Record<KortLag, number>;
const spaend = [{ fra: 1700, til: 1750, omtrentlig: false, relationId: null }];
const linjer = [{ linje: 'I', navn: 'Nordlinjen' }, { linje: 'II', navn: 'Sydlinjen' }];

function opsaet(over: Partial<Parameters<typeof KortFiltre>[0]> = {}) {
  const p = {
    aaben: null, onAaben: vi.fn(), linjer, linje: null, onLinje: vi.fn(),
    spaend, periode: null, onPeriode: vi.fn(), udenAar: 2, visUdenAar: false, onVisUdenAar: vi.fn(),
    lag: KORT_LAG, lagtal, onLag: vi.fn(), ...over,
  } as Parameters<typeof KortFiltre>[0];
  return { p, ...render(<KortFiltre {...p} />) };
}

afterEach(cleanup);

describe('KortFiltre', () => {
  it('knapperne viser aktuelt valg', () => {
    const { rerender, p } = opsaet();
    expect(screen.getByRole('button', { name: 'Hele slægten' })).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Periode' })).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Lag' })).toBeTruthy();
    rerender(<KortFiltre {...p} linje="I" />);
    expect(screen.getByRole('button', { name: 'Nordlinjen' })).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Fjern linjefilter' })).toBeTruthy();
    rerender(<KortFiltre {...p} linje="IX" />);
    expect(screen.getByRole('button', { name: 'Linje IX' })).toBeTruthy();
    rerender(<KortFiltre {...p} periode={{ fra: 1700, til: 1750 }} />);
    expect(screen.getByRole('button', { name: '1700–1750' })).toBeTruthy();
    rerender(<KortFiltre {...p} lag={KORT_LAG.slice(0, 4)} />);
    expect(screen.getByRole('button', { name: 'Lag · 4 af 5' })).toBeTruthy();
  });

  it('roden er kun så bred som indholdet, så kortet ved siden af kan trækkes', () => {
    opsaet({ aaben: 'lag' });
    const rod = screen.getByTestId('kort-filtre-rod');
    expect(rod.style.alignSelf).toBe('flex-start');
    expect(rod.style.alignItems).toBe('flex-start');
    expect(rod.style.maxWidth).toBe('100%');
  });

  it('et tryk åbner kun den ene vælger', () => {
    const { p, rerender } = opsaet();
    fireEvent.click(screen.getByRole('button', { name: 'Lag' }));
    expect(p.onAaben).toHaveBeenCalledWith('lag');
    rerender(<KortFiltre {...p} aaben="lag" />);
    expect(screen.getByRole('dialog', { name: 'Lag' })).toBeTruthy();
    expect(screen.queryByRole('dialog', { name: 'Linje' })).toBeNull();
    expect(screen.queryByRole('dialog', { name: 'Periode' })).toBeNull();
    fireEvent.click(screen.getByRole('button', { name: 'Lag' }));
    expect(p.onAaben).toHaveBeenLastCalledWith(null);
  });

  it('linjevalg lukker', () => {
    const { p } = opsaet({ aaben: 'linje' });
    fireEvent.click(screen.getByRole('button', { name: 'Sydlinjen' }));
    expect(p.onLinje).toHaveBeenCalledWith('II');
    expect(p.onAaben).toHaveBeenCalledWith(null);
  });

  it.each(['Hele slægten', 'Sydlinjen'])('linjevalg »%s« giver fokus tilbage til linjeknappen', (valg) => {
    const { p, rerender } = opsaet({ aaben: 'linje', linje: 'I' });
    fireEvent.click(within(screen.getByRole('dialog', { name: 'Linje' })).getByRole('button', { name: valg }));
    rerender(<KortFiltre {...p} aaben={null} />);
    expect(document.activeElement).toBe(screen.getByRole('button', { name: 'Nordlinjen' }));
  });

  it('periode-✕ fjerner perioden og slår uden årstal til', () => {
    const { p } = opsaet({ periode: { fra: 1700, til: 1750 } });
    fireEvent.click(screen.getByRole('button', { name: 'Fjern periodefilter' }));
    expect(p.onPeriode).toHaveBeenCalledWith(null);
    expect(p.onVisUdenAar).toHaveBeenCalledWith(true);
  });

  it('Escape lukker og giver fokus tilbage til knappen', () => {
    const { p, rerender } = opsaet({ aaben: 'periode' });
    fireEvent.keyDown(screen.getByRole('dialog', { name: 'Periode' }), { key: 'Escape' });
    expect(p.onAaben).toHaveBeenCalledWith(null);
    rerender(<KortFiltre {...p} aaben={null} />);
    expect(document.activeElement).toBe(screen.getByRole('button', { name: 'Periode' }));
  });

  it('Escape med fokus på knappen lukker og giver fokus tilbage', () => {
    const { p, rerender } = opsaet({ aaben: 'periode' });
    const knap = screen.getByRole('button', { name: 'Periode' });
    knap.focus();
    fireEvent.keyDown(knap, { key: 'Escape' });
    expect(p.onAaben).toHaveBeenCalledWith(null);
    rerender(<KortFiltre {...p} aaben={null} />);
    expect(document.activeElement).toBe(knap);
  });

  it('lukker en åben periodevælger, når årstallene forsvinder', () => {
    const { p, rerender } = opsaet({ aaben: 'periode' });
    rerender(<KortFiltre {...p} spaend={[]} />);
    expect(p.onAaben).toHaveBeenCalledWith(null);
  });

  it('periodeknappen vises ikke uden årstal', () => {
    const { p, rerender } = opsaet({ spaend: [] });
    expect(screen.queryByRole('button', { name: 'Periode' })).toBeNull();
    rerender(<KortFiltre {...p} spaend={[{ fra: null, til: null, omtrentlig: false, relationId: null }]} />);
    expect(screen.queryByRole('button', { name: 'Periode' })).toBeNull();
  });
});
