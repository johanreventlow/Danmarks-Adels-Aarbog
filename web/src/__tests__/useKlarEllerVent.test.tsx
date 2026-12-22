// @vitest-environment jsdom
import { act, renderHook } from '@testing-library/react';
import { afterEach, beforeEach, expect, it, vi } from 'vitest';
import { VENT_HOEJST_MS, useKlarEllerVent } from '../useKlarEllerVent';

beforeEach(() => { vi.useFakeTimers(); });
afterEach(() => { vi.useRealTimers(); });
const start = (klar: boolean) => renderHook(({ k, n }) => useKlarEllerVent(k, n), { initialProps: { k: klar, n: 'a' } });

it('venter på svaret, men højst til loftet', () => {
  const { result } = start(false);
  act(() => { vi.advanceTimersByTime(VENT_HOEJST_MS - 1); });
  expect(result.current).toBe(false);
  act(() => { vi.advanceTimersByTime(1); });
  expect(result.current).toBe(true);
});

it('vist én gang skjules det ikke igen for samme emne (»Prøv igen«), men et nyt emne venter forfra', () => {
  const { result, rerender } = start(true);
  rerender({ k: false, n: 'a' });
  expect(result.current).toBe(true);
  rerender({ k: false, n: 'b' });
  expect(result.current).toBe(false);
});
