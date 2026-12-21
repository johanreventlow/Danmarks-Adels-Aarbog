// @vitest-environment jsdom
import { cleanup, render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, expect, it, vi } from 'vitest';
import type { RegisterSted } from '../../../data/kortredaktoer';
import { StedVaelger } from '../StedVaelger';

afterEach(cleanup);

const sted = (id: string, navn: string, type: string, parent_id: string | null = null): RegisterSted =>
  ({ id, navn, type, parent_id, lat: null, lon: null, wikidata_qid: null });
const steder = [
  sted('1', 'Testby', 'by'),
  sted('4', 'Testrup Kirke', 'kirke', '1'),
  sted('5', 'Øster Testby', 'by'),
  sted('6', 'Testrup Testby', 'by'),
  sted('7', 'Testrup Henvisning', 'relativ_henvisning'),
];
const register = new Map(steder.map((s) => [s.id, s]));

it('finder kirken på navn og viser type, forælder og id, mens udeladte steder skjules', async () => {
  const onVaelg = vi.fn();
  render(<StedVaelger register={register} udelad={new Set(['6'])} udeladTyper={new Set(['relativ_henvisning'])}
    valgt={null} onVaelg={onVaelg} label="Forælder" />);
  await userEvent.type(screen.getByLabelText('Forælder'), 'testrup');
  const hits = screen.getAllByRole('option');
  expect(hits.map((hit) => hit.textContent)).toEqual(['Testrup Kirke · kirke · Testby · #4']);
  await userEvent.click(hits[0]);
  expect(onVaelg).toHaveBeenCalledWith('4');
});

it.each(['øster', 'ØSTÉR'])('finder Øster Testby ved søgning på %s', async (soegning) => {
  render(<StedVaelger register={register} valgt={null} onVaelg={vi.fn()} label="Mål" />);
  await userEvent.type(screen.getByLabelText('Mål'), soegning);
  expect(screen.getByRole('option', { name: 'Øster Testby · by · #5' })).toBeTruthy();
});

it('viser højst 20 hits', async () => {
  const mange = new Map(Array.from({ length: 25 }, (_, i) => [String(i), sted(String(i), 'Testby', 'by')]));
  render(<StedVaelger register={mange} valgt={null} onVaelg={vi.fn()} label="Mål" />);
  await userEvent.type(screen.getByLabelText('Mål'), 'Testby');
  expect(screen.getAllByRole('option')).toHaveLength(20);
});

it('har combobox- og listbox-semantik med aktivt hit', async () => {
  render(<StedVaelger register={register} valgt={null} onVaelg={vi.fn()} label="Mål" />);
  const felt = screen.getByRole('combobox', { name: 'Mål' });
  expect(felt.getAttribute('aria-expanded')).toBe('false');
  await userEvent.type(felt, 'testrup');
  expect(felt.getAttribute('aria-expanded')).toBe('true');
  const liste = screen.getByRole('listbox', { name: 'Forslag til Mål' });
  expect(felt.getAttribute('aria-controls')).toBe(liste.id);
  expect(felt.getAttribute('aria-activedescendant')).toBeNull();
  await userEvent.keyboard('{ArrowDown}');
  const [foerste, andet] = screen.getAllByRole('option');
  expect(felt.getAttribute('aria-activedescendant')).toBe(foerste.id);
  expect(foerste.getAttribute('aria-selected')).toBe('true');
  expect(andet.getAttribute('aria-selected')).toBe('false');
});

it('vælger med piletaster og Enter, og pilene løber rundt', async () => {
  const onVaelg = vi.fn();
  render(<StedVaelger register={register} valgt={null} onVaelg={onVaelg} label="Mål" />);
  const felt = screen.getByRole('combobox', { name: 'Mål' });
  await userEvent.type(felt, 'testrup');
  // Hits i registerets rækkefølge: Testrup Kirke (#4), Testrup Testby (#6), Testrup Henvisning (#7).
  await userEvent.keyboard('{Enter}');
  expect(onVaelg).not.toHaveBeenCalled(); // intet aktivt hit endnu
  await userEvent.keyboard('{ArrowUp}'); // fra ingen: det sidste
  expect(screen.getAllByRole('option').at(-1)?.getAttribute('aria-selected')).toBe('true');
  await userEvent.keyboard('{ArrowDown}'); // løber rundt til det første
  expect(screen.getAllByRole('option')[0].getAttribute('aria-selected')).toBe('true');
  await userEvent.keyboard('{ArrowDown}{Enter}');
  expect(onVaelg).toHaveBeenCalledExactlyOnceWith('6');
  expect((felt as HTMLInputElement).value).toBe('');
  expect(screen.queryByRole('option')).toBeNull();
});

it('ruller det aktive hit ind i synsfeltet', async () => {
  const rul = vi.fn();
  Object.defineProperty(HTMLElement.prototype, 'scrollIntoView', { value: rul, configurable: true });
  try {
    render(<StedVaelger register={register} valgt={null} onVaelg={vi.fn()} label="Mål" />);
    await userEvent.type(screen.getByRole('combobox', { name: 'Mål' }), 'testrup');
    await userEvent.keyboard('{ArrowDown}');
    expect(rul).toHaveBeenLastCalledWith({ block: 'nearest' });
    expect(rul.mock.contexts.at(-1)).toBe(screen.getAllByRole('option')[0]);
  } finally {
    delete (HTMLElement.prototype as { scrollIntoView?: unknown }).scrollIntoView;
  }
});

it('Esc rydder søgning og aktivt hit uden at lukke omgivelserne; Esc uden søgning går videre', async () => {
  const luk = vi.fn();
  document.addEventListener('keydown', luk);
  try {
    render(<StedVaelger register={register} valgt={null} onVaelg={vi.fn()} label="Mål" />);
    const felt = screen.getByRole<HTMLInputElement>('combobox', { name: 'Mål' });
    await userEvent.type(felt, 'testrup');
    await userEvent.keyboard('{ArrowDown}');
    luk.mockClear();
    await userEvent.keyboard('{Escape}');
    expect(felt.value).toBe('');
    expect(felt.getAttribute('aria-activedescendant')).toBeNull();
    expect(screen.queryByRole('option')).toBeNull();
    expect(luk).not.toHaveBeenCalled();
    await userEvent.keyboard('{Escape}');
    expect(luk).toHaveBeenCalledOnce();
  } finally {
    document.removeEventListener('keydown', luk);
  }
});

it('siger det, når intet sted passer', async () => {
  render(<StedVaelger register={register} valgt={null} onVaelg={vi.fn()} label="Mål" />);
  await userEvent.type(screen.getByRole('combobox', { name: 'Mål' }), 'zzz');
  expect(screen.getByText('Ingen steder fundet.')).toBeTruthy();
  expect(screen.queryByRole('option')).toBeNull();
});
