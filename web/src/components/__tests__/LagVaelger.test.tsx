// @vitest-environment jsdom
import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, expect, it, vi } from 'vitest';
import { KORT_LAG } from '@daa/core';
import { LagVaelger } from '../LagVaelger';

afterEach(cleanup);

const tal = { foedsel: 34, vielse: 2, doed: 5, begravelse: 0, gods: 7 };
const aar = { udenAar: 3, visUdenAar: true, onVisUdenAar: vi.fn() };
const felt = (navn: RegExp) => screen.getByRole<HTMLInputElement>('checkbox', { name: navn });

it('viser én række pr. lag med tal, afkrydsning og segl', () => {
  render(<LagVaelger valgte={KORT_LAG} lagtal={tal} onValgte={vi.fn()} {...aar} />);
  const knap = felt(/Fødsel/).closest('label')!;
  expect(felt(/Fødsel/).checked).toBe(true);
  expect(knap.textContent).toContain('34');
  expect(knap.querySelector('img')?.getAttribute('src')).toMatch(/^data:image\/svg\+xml/);
  expect(knap.querySelector('img')?.getAttribute('aria-hidden')).toBe('true');
  for (const navn of ['Fødsel', 'Vielse', 'Død', 'Begravelse', 'Godser']) {
    expect(felt(new RegExp(navn))).toBeTruthy();
  }
});

it('klik slår laget fra, og et slukket lag kan slås til igen', () => {
  const onValgte = vi.fn();
  const { rerender } = render(<LagVaelger valgte={KORT_LAG} lagtal={tal} onValgte={onValgte} {...aar} />);
  fireEvent.click(felt(/Fødsel/));
  expect(onValgte).toHaveBeenLastCalledWith(['vielse', 'doed', 'begravelse', 'gods']);
  rerender(<LagVaelger valgte={['vielse']} lagtal={tal} onValgte={onValgte} {...aar} />);
  expect(felt(/Fødsel/).checked).toBe(false);
  fireEvent.click(felt(/Fødsel/));
  expect(onValgte).toHaveBeenLastCalledWith(['foedsel', 'vielse']);
});

it('dem uden årstal kan slås fra', () => {
  render(<LagVaelger valgte={KORT_LAG} lagtal={tal} onValgte={vi.fn()} {...aar} />);
  fireEvent.click(felt(/uden årstal 3/));
  expect(aar.onVisUdenAar).toHaveBeenCalledWith(false);
});
