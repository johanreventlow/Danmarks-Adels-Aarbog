// @vitest-environment jsdom
import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { useState } from 'react';
import { afterEach, expect, it } from 'vitest';
import type { Periode } from '@daa/core';
import { PeriodeVaelger } from '../PeriodeVaelger';

afterEach(cleanup);

function Vaelger() {
  const [periode, setPeriode] = useState<Periode | null>(null);
  return (
    <>
      <PeriodeVaelger periode={periode} onPeriode={setPeriode} spaend={[
        { fra: 1683, til: 1692, omtrentlig: false, relationId: null },
        { fra: 1811, til: null, omtrentlig: true, relationId: null },
      ]} />
      <output>{periode ? `${periode.fra}–${periode.til}` : 'hele'}</output>
    </>
  );
}
const skriv = (navn: string, aar: string) => { const f = screen.getByRole('textbox', { name: navn }); fireEvent.change(f, { target: { value: aar } }); fireEvent.blur(f); };

it('tager to årstal, når feltet forlades, og giver aldrig en omvendt periode', () => {
  render(<Vaelger />);
  const fra = screen.getByRole<HTMLInputElement>('textbox', { name: 'Fra år' });
  expect(fra.value).toBe('1680');
  fireEvent.change(fra, { target: { value: '16' } });
  expect(screen.getByText('hele')).toBeTruthy(); // ikke for hvert ciffer
  fireEvent.blur(fra);
  expect(fra.value).toBe('1680'); // 16 er ikke et årstal her
  skriv('Fra år', '1690');
  expect(screen.getByText('1690–1811')).toBeTruthy();
  skriv('Til år', '1700');
  skriv('Fra år', '1750');
  expect(screen.getByText('1750–1750')).toBeTruthy();
});

it('viser kun århundreder i data, vælger hele århundredet og kan nulstille', () => {
  render(<Vaelger />);
  const liste = screen.getByRole('combobox', { name: 'Århundrede' });
  expect(within(liste).getAllByRole('option').map((o) => o.textContent)).toEqual(['Alle år', '1600-tallet', '1800-tallet']);
  fireEvent.change(liste, { target: { value: '1600' } });
  expect(screen.getByText('1600–1699')).toBeTruthy();
  fireEvent.change(liste, { target: { value: '' } });
  expect(screen.getByText('hele')).toBeTruthy();
});
