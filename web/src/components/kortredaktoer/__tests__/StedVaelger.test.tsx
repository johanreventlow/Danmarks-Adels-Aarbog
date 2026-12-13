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
  const hits = screen.getAllByRole('button');
  expect(hits.map((hit) => hit.textContent)).toEqual(['Testrup Kirke · kirke · Testby · #4']);
  await userEvent.click(hits[0]);
  expect(onVaelg).toHaveBeenCalledWith('4');
});

it.each(['øster', 'ØSTÉR'])('finder Øster Testby ved søgning på %s', async (soegning) => {
  render(<StedVaelger register={register} valgt={null} onVaelg={vi.fn()} label="Mål" />);
  await userEvent.type(screen.getByLabelText('Mål'), soegning);
  expect(screen.getByRole('button', { name: 'Øster Testby · by · #5' })).toBeTruthy();
});

it('viser højst 20 hits', async () => {
  const mange = new Map(Array.from({ length: 25 }, (_, i) => [String(i), sted(String(i), 'Testby', 'by')]));
  render(<StedVaelger register={mange} valgt={null} onVaelg={vi.fn()} label="Mål" />);
  await userEvent.type(screen.getByLabelText('Mål'), 'Testby');
  expect(screen.getAllByRole('button')).toHaveLength(20);
});
