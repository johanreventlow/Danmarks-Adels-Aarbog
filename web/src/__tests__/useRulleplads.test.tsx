// @vitest-environment jsdom
// #820, R38-16: rulleplads og fokus pr. historikindgang. Selve rulningen i en rigtig browser prøves i e2e/web-rest.spec.ts.
import { act, cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { useRef } from 'react';
import { afterEach, beforeEach, expect, test } from 'vitest';
import { navigate, useLocation } from '../router';
import { useRulleplads } from '../useRulleplads';

function Skal({ dialog = false }: { dialog?: boolean }) {
  const ref = useRef<HTMLElement>(null);
  const loc = useLocation();
  useRulleplads(ref, loc.path, loc.search);
  return <><input aria-label="Søg" /><main ref={ref} tabIndex={-1} />{dialog && <div role="dialog" aria-modal="true"><input aria-label="E-mail" /></div>}</>;
}
const flade = () => screen.getByRole('main');
const rul = (y: number) => { flade().scrollTop = y; fireEvent.scroll(flade()); };
const vent = () => act(async () => { await new Promise((r) => setTimeout(r, 10)); }); // fokus flyttes først efter tegningen
const gaa = async (sti: string, replace = false) => { act(() => navigate(sti, { replace })); await vent(); };
const hop = async (n: 1 | -1, sti: string) => {
  act(() => { window.history.go(n); });
  await waitFor(() => expect(window.location.pathname + window.location.search).toBe(sti));
  await vent();
};

beforeEach(async () => { await gaa('/start'); });
afterEach(cleanup);

test('en ny side begynder øverst med fokus i indholdet; Tilbage lander, hvor læseren var', async () => {
  render(<Skal />);
  rul(700);
  await gaa('/person/1');
  expect(flade().scrollTop).toBe(0);
  expect(document.activeElement).toBe(flade());
  await hop(-1, '/start');
  expect(flade().scrollTop).toBe(700);
});

test('erstattes adressen, mens læseren skriver, bliver fokus og rulleplads', async () => {
  render(<Skal />);
  await gaa('/besiddelse/1');
  rul(300);
  const felt = screen.getByRole('textbox', { name: 'Søg' });
  felt.focus();
  await gaa('/besiddelse/2', true);
  expect(document.activeElement).toBe(felt);
  expect(flade().scrollTop).toBe(300);
});

test('en ny indgang på samme side husker sin plads, også når læseren ikke ruller igen', async () => {
  render(<Skal />);
  rul(120);
  await gaa('/start?a=2&b=1');
  expect(flade().scrollTop).toBe(120);
  await gaa('/person/1');
  await hop(-1, '/start?a=2&b=1');
  expect(flade().scrollTop).toBe(120);
});

test('en åben dialog beholder fokus, når læseren går tilbage bag den', async () => {
  const { rerender } = render(<Skal />);
  await gaa('/person/1');
  rerender(<Skal dialog />);
  const epost = screen.getByRole('textbox', { name: 'E-mail' });
  epost.focus();
  await hop(-1, '/start');
  expect(document.activeElement).toBe(epost);
});

test('indgange uden løbenummer (fra før denne udgave) regnes ikke for den samme', async () => {
  window.history.replaceState(null, '', '/gammel-1');
  render(<Skal />);
  rul(500);
  window.history.pushState(null, '', '/gammel-2');
  act(() => { window.dispatchEvent(new PopStateEvent('popstate')); });
  await vent();
  expect(flade().scrollTop).toBe(0);
});
