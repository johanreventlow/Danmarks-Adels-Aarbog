// @vitest-environment jsdom
import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { useState } from 'react';
import { afterEach, expect, it } from 'vitest';
import type { Periode } from '@daa/core';
import { PeriodeVaelger } from '../PeriodeVaelger';

afterEach(cleanup);

function Vaelger() {
  const [periode, setPeriode] = useState<Periode | null>(null);
  const [visUdenAar, setVisUdenAar] = useState(true);
  return (
    <>
      <PeriodeVaelger periode={periode} onPeriode={setPeriode} spaend={[
        { fra: 1683, til: 1692, omtrentlig: false, relationId: null },
        { fra: 1811, til: null, omtrentlig: true, relationId: null },
      ]} udenAar={3} visUdenAar={visUdenAar} onVisUdenAar={setVisUdenAar} />
      <output>{periode ? `${periode.fra}–${periode.til}` : 'Alle år'}</output>
    </>
  );
}

it('tilbyder årtier fra første til sidste kendte årti og forhindrer omvendte perioder', () => {
  render(<Vaelger />);
  const fra = screen.getByRole('combobox', { name: 'Fra' });
  const til = screen.getByRole('combobox', { name: 'Til' });
  expect(within(fra).getAllByRole('option').map((o) => o.textContent))
    .toEqual([...Array.from({ length: 14 }, (_, i) => String(1680 + 10 * i)), '1811']);
  // Kun »Fra« ændret: »Til« står på dataenes seneste år, så punkter efter sidste hele årti ikke falder ud.
  fireEvent.change(fra, { target: { value: '1690' } });
  expect(screen.getByText('1690–1811')).toBeTruthy();
  fireEvent.change(til, { target: { value: '1700' } });
  fireEvent.change(fra, { target: { value: '1750' } });
  expect(screen.getByText('1750–1750')).toBeTruthy();
  expect(within(til).queryByRole('option', { name: '1700' })).toBeNull();
});

it('viser kun århundreder i data, vælger hele århundredet og kan nulstille', () => {
  render(<Vaelger />);
  expect(screen.queryByRole('button', { name: '1700-tallet' })).toBeNull();
  fireEvent.click(screen.getByRole('button', { name: '1600-tallet' }));
  expect(screen.getByText('1600–1699')).toBeTruthy();
  fireEvent.click(screen.getByRole('button', { name: 'Hele perioden' }));
  expect(screen.getByText('Alle år')).toBeTruthy();
});

it('viser afkrydsningen med antal og har den slået til fra start', () => {
  render(<Vaelger />);
  const felt = screen.getByRole<HTMLInputElement>('checkbox', { name: 'Vis også dem uden årstal (3)' });
  expect(felt.checked).toBe(true);
  fireEvent.click(felt);
  expect(felt.checked).toBe(false);
});
