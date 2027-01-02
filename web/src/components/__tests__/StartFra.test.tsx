// @vitest-environment jsdom
// »Start fra« (plan 2026-11-29-stamtrae-fokus, Task 5). Opdigtede personer.
import { fireEvent, render, screen, within } from '@testing-library/react';
import { expect, test, vi } from 'vitest';
import { buildModel } from '@daa/core';
import { StartFra } from '../StartFra';
import { SlaegterProvider } from '../../data/useSlaegter';

const P = (id: string, name: string) => ({ id, name, born: null, died: null, years: '', title: '', bio: '', privat: false });
const model = buildModel({ persons: [P('1', 'Ada Rod'), P('2', 'Bo Barn'), P('3', 'Cai Tredje')], unions: [], parentChild: [{ child: '2', parent: '1', union: 'u1' }] });
const vis = (o: Partial<Parameters<typeof StartFra>[0]> = {}) => {
  const p = { model, focusId: '2', meId: null, senestSet: [], onVaelg: vi.fn(), onSoeg: vi.fn(), ...o };
  return { ...render(<StartFra {...p} />), p };
};

test('viser personen i fokus og åbner valget', () => {
  vis();
  expect(screen.getByRole('button', { name: /^Viser Bo Barn/ })).toBeTruthy();
  fireEvent.click(screen.getByRole('button', { name: /^Viser/ }));
  expect(screen.getByText('▲ Slægtens stamfader')).toBeTruthy();
});

test('»★ Mig« kun når mig er sat', () => {
  vis();
  fireEvent.click(screen.getByRole('button', { name: /^Viser/ }));
  expect(screen.queryByText('★ Mig')).toBeNull();
});

test('valg af genvej kalder onVaelg og lukker', () => {
  const { p } = vis({ meId: '1' });
  fireEvent.click(screen.getByRole('button', { name: /^Viser/ }));
  fireEvent.click(screen.getByText('★ Mig'));
  expect(p.onVaelg).toHaveBeenCalledWith('1');
  expect(screen.queryByText('★ Mig')).toBeNull();
});

test('»Senest set« viser kun personer i modellen', () => {
  vis({ senestSet: ['2', 'skjult'] });
  fireEvent.click(screen.getByRole('button', { name: /^Viser/ }));
  expect(screen.getByRole('button', { name: 'Bo Barn' })).toBeTruthy();
  expect(screen.queryByText(/skjult/)).toBeNull();
});

test('»Søg efter en person…« bruger stamtræets søgning', () => {
  const { p } = vis();
  fireEvent.click(screen.getByRole('button', { name: /^Viser/ }));
  fireEvent.click(screen.getByRole('button', { name: 'Søg efter en person…' }));
  expect(p.onSoeg).toHaveBeenCalled();
});

test('Escape lukker kun valget (panelet er et overlay for Følgesvends Esc-lytter)', () => {
  const { container } = vis();
  fireEvent.click(screen.getByRole('button', { name: /^Viser/ }));
  expect(container.querySelector('[data-overlay]')).toBeTruthy();
  fireEvent.keyDown(screen.getByText('▲ Slægtens stamfader'), { key: 'Escape' });
  expect(screen.queryByText('▲ Slægtens stamfader')).toBeNull();
});

test('Esc lukker valget, også når fokus stadig står på knappen', () => {
  vis();
  fireEvent.click(screen.getByRole('button', { name: /^Viser/ }));
  const ogsaa = vi.fn();
  window.addEventListener('keydown', ogsaa);
  fireEvent.keyDown(document, { key: 'Escape' });
  window.removeEventListener('keydown', ogsaa);
  expect(ogsaa).not.toHaveBeenCalled(); // ellers lukkede personpanelet også
  expect(screen.queryByText('▲ Slægtens stamfader')).toBeNull();
});

test('klik uden for valget lukker det', () => {
  vis();
  fireEvent.click(screen.getByRole('button', { name: /^Viser/ }));
  fireEvent.mouseDown(document.body);
  expect(screen.queryByText('▲ Slægtens stamfader')).toBeNull();
});

test('med linjer: én blok pr. linje med navnet én gang, ingen fælles stamfar', () => {
  const medLinjer = { ...model, lineage: { byPerson: {}, navn: {}, list: [{ linje: 'slaegt:1:lineage:1:scheme:canonical', count: 1, headId: '2', navn: 'Første linje' }] } };
  vis({ model: medLinjer as typeof model });
  fireEvent.click(screen.getByRole('button', { name: /^Viser/ }));
  const blok = screen.getByRole('group', { name: 'Første linje' });
  expect(within(blok).getByRole('button', { name: /▲ Stamfader/ }).textContent).toContain('Bo Barn');
  expect(screen.queryByText('▲ Slægtens stamfader')).toBeNull();
});

test('linjens yngste står i samme blok som linjens stamfader', () => {
  const L = 'slaegt:1:lineage:1:scheme:canonical';
  const m2 = buildModel({ persons: [{ ...P('1', 'Ada Rod'), born: 1500 }, { ...P('2', 'Bo Barn'), born: 1900 }], unions: [], parentChild: [{ child: '2', parent: '1', union: 'u1' }] });
  const { p } = vis({ model: { ...m2, lineage: { byPerson: { '1': [L], '2': [L] }, navn: {}, list: [{ linje: L, count: 2, headId: '1', navn: 'Første linje' }] } } as typeof model });
  fireEvent.click(screen.getByRole('button', { name: /^Viser/ }));
  const blok = screen.getByRole('group', { name: 'Første linje' });
  expect(within(blok).getByRole('button', { name: /▲ Stamfader/ }).textContent).toContain('Ada Rod');
  fireEvent.click(within(blok).getByRole('button', { name: /▼ Yngste/ }));
  expect(p.onVaelg).toHaveBeenCalledWith('2');
});

test('»★ Mig« står øverst blandt genvejene, før linjerne', () => {
  const medLinjer = { ...model, lineage: { byPerson: {}, navn: {}, list: [{ linje: 'slaegt:1:lineage:1:scheme:canonical', count: 1, headId: '2', navn: 'Første linje' }] } };
  vis({ model: medLinjer as typeof model, meId: '1' });
  fireEvent.click(screen.getByRole('button', { name: /^Viser/ }));
  const tekster = screen.getAllByRole('button').map((b) => b.textContent ?? '');
  expect(tekster.findIndex((t) => t.includes('★ Mig'))).toBeLessThan(tekster.findIndex((t) => t.includes('▲ Stamfader')));
});

test('træet uden slægt: linjerne er samlet pr. slægt og siger, hvilken de hører til', () => {
  const l = (s: number, id: number, navn: string, headId: string) => ({ linje: `slaegt:${s}:lineage:${id}:scheme:canonical`, count: 1, headId, navn });
  const m = { ...model, lineage: { byPerson: {}, navn: {}, list: [l(1, 1, 'Den gamle linje', '1'), l(2, 2, 'Ask', '2'), l(2, 3, 'Ask til Skov', '3')] } } as typeof model;
  const slaegter = [{ id: '2', slug: 'ask', navn: 'Ask' }, { id: '1', slug: 'reventlow', navn: 'Reventlow' }];
  render(<SlaegterProvider value={{ slaegter, klar: true, fejl: false, proevIgen: () => {} }}>
    <StartFra model={m} focusId="2" meId={null} senestSet={[]} onVaelg={vi.fn()} onSoeg={vi.fn()} /></SlaegterProvider>);
  fireEvent.click(screen.getByRole('button', { name: /^Viser/ }));
  expect(screen.getAllByRole('group').map((g) => g.getAttribute('aria-label'))).toEqual(['Ask', 'Ask til Skov', 'Reventlow · Den gamle linje']);
});
