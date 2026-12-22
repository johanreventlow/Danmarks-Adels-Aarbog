// @vitest-environment jsdom
// Kortenes fejlgrænse (#820, R38-01): et kort, der ikke kan starte eller hentes, må ikke fjerne siden omkring det.
import { render, screen } from '@testing-library/react';
import { Suspense, type ComponentType } from 'react';
import { afterEach, beforeEach, expect, it, vi } from 'vitest';
import { kortMedGraense } from '../lazyMaps';

type P = { points: number[] };
const Kaster = (): never => { throw new Error('Failed to initialize WebGL'); };
const side = (Kort: ComponentType<P>, points: number[]) => <div><h1>Anna Prøvesen</h1><Suspense fallback="henter"><Kort points={points} /></Suspense></div>;

beforeEach(() => { vi.spyOn(console, 'error').mockImplementation(() => {}); });
afterEach(() => { vi.restoreAllMocks(); });

it('et kort, der kaster ved start, giver en besked i kortets plads; siden står', async () => {
  render(side(kortMedGraense<P>(async () => Kaster, (p) => p.points), [1]));
  expect(await screen.findByText('Kortet kan ikke vises i denne browser.')).toBeTruthy();
  expect(screen.getByRole('heading', { name: 'Anna Prøvesen' })).toBeTruthy();
  expect(screen.queryByRole('button')).toBeNull(); // genindlæsning hjælper ikke uden WebGL
});

it('kan filen ikke hentes, står siden, og læseren kan genindlæse den', async () => {
  render(side(kortMedGraense<P>(() => Promise.reject(new Error('404')), (p) => p.points), [1]));
  expect(await screen.findByText('Kortet kunne ikke hentes.')).toBeTruthy();
  expect(screen.getByRole('button', { name: 'Genindlæs siden' })).toBeTruthy();
  expect(screen.getByRole('heading', { name: 'Anna Prøvesen' })).toBeTruthy();
});

it('næste persons kort prøves, selv om det forrige fejlede', async () => {
  const Kort = kortMedGraense<P>(async () => ({ points }: P) => { if (points[0] === 1) throw new Error('fejl'); return <div>Kort med {points.length}</div>; }, (p) => p.points);
  const v = render(side(Kort, [1]));
  // Fejlen skyldes ikke WebGL, så beskeden skylder ikke på browseren, og genindlæsning tilbydes.
  expect(await screen.findByText('Kortet kunne ikke vises.')).toBeTruthy();
  expect(screen.getByRole('button', { name: 'Genindlæs siden' })).toBeTruthy();
  v.rerender(side(Kort, [2, 3]));
  expect(await screen.findByText('Kort med 2')).toBeTruthy();
});

it('samme punkter i et nyt array starter ikke det fejlede kort igen', async () => {
  const start = vi.fn((): never => { throw new Error('Failed to initialize WebGL'); });
  const Kort = kortMedGraense<P>(async () => start, (p) => p.points);
  const v = render(side(Kort, [1]));
  await screen.findByText('Kortet kan ikke vises i denne browser.');
  const forsoeg = start.mock.calls.length;
  for (let i = 0; i < 5; i++) v.rerender(side(Kort, [1]));
  expect(start.mock.calls.length).toBe(forsoeg);
});
