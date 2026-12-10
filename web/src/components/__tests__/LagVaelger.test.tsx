// @vitest-environment jsdom
import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, expect, it, vi } from 'vitest';
import { KORT_LAG } from '@daa/core';
import { LagVaelger } from '../LagVaelger';

afterEach(cleanup);

const tal = { foedsel: 34, vielse: 2, doed: 5, begravelse: 0, gods: 7 };

it('viser ét chip pr. lag med tal, tryk-tilstand og segl', () => {
  render(<LagVaelger valgte={KORT_LAG} lagtal={tal} onValgte={vi.fn()} />);
  const knap = screen.getByRole('button', { name: /Fødsel/ });
  expect(knap.getAttribute('aria-pressed')).toBe('true');
  expect(knap.textContent).toContain('34');
  expect(knap.querySelector('img')?.getAttribute('src')).toMatch(/^data:image\/svg\+xml/);
  expect(knap.querySelector('img')?.getAttribute('aria-hidden')).toBe('true');
  for (const navn of ['Fødsel', 'Vielse', 'Død', 'Begravelse', 'Godser']) {
    expect(screen.getByRole('button', { name: new RegExp(navn) })).toBeTruthy();
  }
});

it('klik slår laget fra, og et slukket lag kan slås til igen', () => {
  const onValgte = vi.fn();
  const { rerender } = render(<LagVaelger valgte={KORT_LAG} lagtal={tal} onValgte={onValgte} />);
  fireEvent.click(screen.getByRole('button', { name: /Fødsel/ }));
  expect(onValgte).toHaveBeenLastCalledWith(['vielse', 'doed', 'begravelse', 'gods']);
  rerender(<LagVaelger valgte={['vielse']} lagtal={tal} onValgte={onValgte} />);
  expect(screen.getByRole('button', { name: /Fødsel/ }).getAttribute('aria-pressed')).toBe('false');
  fireEvent.click(screen.getByRole('button', { name: /Fødsel/ }));
  expect(onValgte).toHaveBeenLastCalledWith(['foedsel', 'vielse']);
});
