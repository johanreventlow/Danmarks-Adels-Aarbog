// @vitest-environment jsdom
import { afterEach, expect, test, vi } from 'vitest';
import { gemSenestSet, gemTraeFokus, laesSenestSet, laesTraeFokus } from '../traeFokusLager';

afterEach(() => { vi.restoreAllMocks(); window.localStorage.clear(); });

test('gemmer og læser stamtræ-fokus og »Senest set«', () => {
  gemTraeFokus('7');
  gemSenestSet(['7', '3']);
  expect(laesTraeFokus()).toBe('7');
  expect(laesSenestSet()).toEqual(['7', '3']);
});

test('kastende localStorage (privat vindue): tomt resultat, ingen fejl', () => {
  vi.spyOn(Storage.prototype, 'getItem').mockImplementation(() => { throw new Error('SecurityError'); });
  vi.spyOn(Storage.prototype, 'setItem').mockImplementation(() => { throw new Error('SecurityError'); });
  expect(laesTraeFokus()).toBeNull();
  expect(laesSenestSet()).toEqual([]);
  expect(() => gemTraeFokus('1')).not.toThrow();
  expect(() => gemSenestSet(['1'])).not.toThrow();
});
