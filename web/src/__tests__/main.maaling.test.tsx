// @vitest-environment jsdom
// Redaktionens elementer har id'er med personnumre, som målescriptet ellers ville sende med. Hele værnet hviler på, at
// opstartsfilen stopper målingen, når redaktionen vises (#622), så netop det kald efterprøves her.
import { act } from '@testing-library/react';
import { beforeEach, expect, it, vi } from 'vitest';

const maaling = vi.hoisted(() => ({ startMaaling: vi.fn(), stopMaaling: vi.fn() }));
vi.mock('../maaling', () => maaling);
vi.mock('../Folgesvend', () => ({ default: () => <p>læsersiden</p> }));
vi.mock('../Redaktion', () => ({ default: () => <p>redaktionen</p> }));
vi.mock('../data/forside/klient', () => ({ forhaandsHentForsideData: vi.fn() }));
vi.mock('../fonts', () => ({}));

const aabn = async (sti: string) => {
  window.history.replaceState({}, '', sti);
  document.body.innerHTML = '<div id="root"></div>';
  vi.resetModules();
  await act(async () => { await import('../main'); });
};
beforeEach(() => { vi.clearAllMocks(); });

it('en læserside måles; skifter læseren til redaktionen uden genindlæsning, stopper målingen', async () => {
  await aabn('/person/1');
  expect(maaling.startMaaling).toHaveBeenCalledTimes(1);
  expect(maaling.stopMaaling).not.toHaveBeenCalled();
  const { navigate } = await import('../router');
  await act(async () => { navigate('/redaktion'); });
  expect(maaling.stopMaaling).toHaveBeenCalled();
});

it('redaktionen åbnet direkte stopper målingen', async () => {
  await aabn('/redaktion/personer');
  expect(maaling.stopMaaling).toHaveBeenCalled();
});
