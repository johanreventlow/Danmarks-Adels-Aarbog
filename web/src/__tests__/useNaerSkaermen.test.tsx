// @vitest-environment jsdom
import { act, render, screen } from '@testing-library/react';
import { useRef } from 'react';
import { afterEach, expect, it, vi } from 'vitest';
import { NAER_PX, useNaerSkaermen } from '../useNaerSkaermen';

function Proeve() {
  const ref = useRef<HTMLDivElement>(null);
  return <div data-scroll data-testid="rulning"><div ref={ref}>{useNaerSkaermen(ref) ? 'nær' : 'langt væk'}</div></div>;
}
afterEach(() => vi.unstubAllGlobals());

it('bliver sand, når elementet nærmer sig rullebeholderens kant, og holder så op med at observere', () => {
  let meld!: (e: { isIntersecting: boolean }[]) => void;
  let valg: IntersectionObserverInit | undefined;
  const disconnect = vi.fn();
  vi.stubGlobal('IntersectionObserver', class {
    constructor(cb: typeof meld, o?: IntersectionObserverInit) { meld = cb; valg = o; }
    observe() {}
    disconnect = disconnect;
  });
  render(<Proeve />);
  expect(screen.getByText('langt væk')).toBeTruthy();
  expect(valg?.root).toBe(screen.getByTestId('rulning')); // margenen virker kun på roden
  expect(valg?.rootMargin).toBe(`${NAER_PX}px`);
  act(() => meld([{ isIntersecting: false }]));
  expect(screen.getByText('langt væk')).toBeTruthy();
  act(() => meld([{ isIntersecting: true }]));
  expect(screen.getByText('nær')).toBeTruthy();
  expect(disconnect).toHaveBeenCalled();
});

it('uden IntersectionObserver regnes elementet som nær', () => {
  vi.stubGlobal('IntersectionObserver', undefined);
  render(<Proeve />);
  expect(screen.getByText('nær')).toBeTruthy();
});
