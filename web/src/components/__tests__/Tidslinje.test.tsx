// @vitest-environment jsdom
import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, expect, it, vi } from 'vitest';
import { Tidslinje } from '../Tidslinje';

afterEach(cleanup);
const aar = (fra: number) => ({ fra, til: fra, omtrentlig: false, relationId: null });

it('et træk flytter det nærmeste håndtag til et årti', () => {
  const onPeriode = vi.fn();
  render(<Tidslinje spaend={[aar(1700), aar(1795)]} fra={1700} til={1799} onPeriode={onPeriode} />);
  const linje = screen.getByTestId('tidslinje');
  linje.getBoundingClientRect = () => ({ left: 0, width: 100 }) as DOMRect;
  fireEvent.pointerMove(linje, { clientX: 50 }); // uden tryk sker intet
  expect(onPeriode).not.toHaveBeenCalled();
  fireEvent.pointerDown(linje, { clientX: 20 });
  expect(onPeriode).toHaveBeenLastCalledWith({ fra: 1720, til: 1799 });
  fireEvent.pointerUp(linje);
  fireEvent.pointerDown(linje, { clientX: 90 });
  expect(onPeriode).toHaveBeenLastCalledWith({ fra: 1700, til: 1789 });
});

it('ét årti er ingen tidslinje', () => {
  render(<Tidslinje spaend={[aar(1700)]} fra={1700} til={1709} onPeriode={vi.fn()} />);
  expect(screen.queryByTestId('tidslinje')).toBeNull();
});
