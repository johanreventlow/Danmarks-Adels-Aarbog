// @vitest-environment jsdom
import { fireEvent, render, screen, within } from '@testing-library/react';
import { buildModel, type AppPerson } from '@daa/core';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import type { Model } from '../../data/types';
import { STANDARD_FILTRE, type SoegFiltre } from '../../data/soeg';

vi.mock('../../router', () => ({ navigate: vi.fn() }));
const liste = vi.hoisted(() => ({ nu: { slaegter: [{ slug: 'reventlow', navn: 'Reventlow' }] as { id?: string; slug: string; navn: string }[], klar: false, fejl: false, proevIgen: () => {} } }));
vi.mock('../../data/useSlaegter', () => ({ useSlaegter: () => liste.nu }));
vi.mock('../../data/useSlaegtsVaaben', () => ({ useSlaegtsVaaben: () => null }));
const { SoegView } = await import('../SoegView');

const P = (id: string, name: string, born: number | null = null, died: number | null = null): AppPerson =>
  ({ id, name, born, died, years: born ? `${born}–${died ?? ''}` : '', title: '', bio: '', privat: false, koen: null });
const mange = Array.from({ length: 30 }, (_, i) => P(`m${i}`, `Hans Reventlow ${String(i).padStart(2, '0')}`, 1700 + i, 1760 + i));
const model = buildModel({
  persons: [P('1', 'Greve Conrad de Reventlow', 1640, 1708), P('2', 'Conradina Reventlow'), P('3', 'Adelheid de Reventlou', 1909, 1981), ...mange],
  unions: [], parentChild: [],
}) as unknown as Model;
model.lineage = { byPerson: { 1: ['L5'] }, list: [], navn: { L5: 'V. linje' } } as never;
const estates = [{ id: 'e1', navn: 'Conradsborg', slags: 'gods', ownerCount: 2 }];
const linjer = [{ linje: 'L5', count: 1, headId: null, navn: 'V. linje' }];

const vis = (f: Partial<SoegFiltre> = {}, o: Partial<Parameters<typeof SoegView>[0]> = {}) => {
  const p = { model, estates, filtre: { ...STANDARD_FILTRE, ...f }, linjer, bogmaerker: null, onFiltre: vi.fn(), ...o };
  return { ...render(<SoegView {...p} />), p };
};

describe('SoegView', () => {
  // #622 trin 4: besiddelserne hentes først, når læseren kommer til søgningen.
  it('»Henter …«, til besiddelserne er landet: hverken »Ingen resultater« eller »(0)«', () => {
    const { rerender, p } = vis({ q: 'Conradsborg' }, { estates: null });
    expect(screen.getByText('Henter Aarbogen …')).toBeTruthy();
    expect(screen.queryByText('Ingen resultater')).toBeNull();
    expect(screen.queryByRole('radio', { name: /\(0\)/ })).toBeNull();
    rerender(<SoegView {...p} estates={estates} />);
    expect(screen.getByRole('radio', { name: 'Besiddelser (1)' })).toBeTruthy();
    expect(screen.queryByText('Henter Aarbogen …')).toBeNull();
  });

  it.each(['personer', 'alt'] as const)('fundne personer venter ikke på besiddelserne, og typerne viser ingen tal imens (%s)', (type) => {
    vis({ type }, { estates: null });
    expect(screen.queryByText('Henter Aarbogen …')).toBeNull();
    expect(screen.getByText(/^\d+ personer/)).toBeTruthy();
    expect(screen.queryByRole('radio', { name: /\(\d+\)/ })).toBeNull();
  });

  it('floruit vises som Nævnes; uden år står kun titlen', () => {
    const m = buildModel({
      persons: [{ ...P('7', 'Niels Brahe'), years: 'Nævnes 1349–1391', title: 'ridder' }, { ...P('8', 'Anna Brahe'), title: 'frue' }],
      unions: [], parentChild: [],
    }) as unknown as Model;
    m.lineage = { byPerson: {}, list: [], navn: {} } as never;
    vis({ q: 'Brahe' }, { model: m });
    const res = screen.getByRole('region', { name: 'Resultater' });
    expect(within(res).getByText('Nævnes 1349–1391 · ridder')).toBeTruthy();
    expect(within(res).getByText('frue')).toBeTruthy();
    expect(screen.queryByText(/Livsdatoer ikke angivet/)).toBeNull();
  });

  it('fremhæver søgeordet; godser og personer; linjens navn', () => {
    vis({ q: 'Conrad' });
    const res = screen.getByRole('region', { name: 'Resultater' });
    expect(within(res).getByRole('status').textContent).toBe('2 personer · 1 besiddelse');
    const conrad = within(res).getByRole('link', { name: /Greve Conrad de Reventlow/ });
    expect(conrad.getAttribute('href')).toBe('/person/1');
    expect(within(conrad).getByText('Conrad', { selector: 'mark' })).toBeTruthy();
    expect(within(conrad).getByText('V. linje')).toBeTruthy();
    expect(within(res).getByRole('link', { name: /Conradsborg/ }).getAttribute('href')).toBe('/besiddelse/e1');
  });

  it('filtre skrives i adressen', () => {
    const { p } = vis({ q: 'Conrad' });
    fireEvent.click(screen.getByRole('radio', { name: 'Personer (2)' }));
    expect(p.onFiltre).toHaveBeenLastCalledWith('/soeg?q=Conrad&type=personer');
    fireEvent.click(screen.getByRole('button', { name: 'V. linje' }));
    expect(p.onFiltre).toHaveBeenLastCalledWith('/soeg?q=Conrad&linje=L5');
    fireEvent.change(screen.getByLabelText('Fra år'), { target: { value: '1700' } });
    expect(p.onFiltre).toHaveBeenLastCalledWith('/soeg?q=Conrad&fra=1700');
    fireEvent.change(screen.getByRole('combobox', { name: 'Sortér' }), { target: { value: 'foedt' } });
    expect(p.onFiltre).toHaveBeenLastCalledWith('/soeg?q=Conrad&sort=foedt');
  });

  it('aktiv linje er trykket ned; levetid tæller personer uden årstal for sig', () => {
    vis({ q: 'Conrad', linje: 'L5', fra: 1600, til: 1700 });
    expect(screen.getByRole('button', { name: 'V. linje' }).getAttribute('aria-pressed')).toBe('true');
    expect(screen.getByRole('status').textContent).toBe('1 person');
    vis({ q: 'Conradina', fra: 1600, til: 1700 });
    expect(screen.getByText(/1 uden årstal er ikke med/)).toBeTruthy();
  });

  it('ingen træffere: »Mente du …?« med link til den rettede søgning', () => {
    vis({ q: 'Revenlow' });
    expect(screen.getByRole('heading', { name: 'Ingen hedder »Revenlow«' })).toBeTruthy();
    expect(screen.getByRole('link', { name: 'Reventlow' }).getAttribute('href')).toBe('/soeg?q=Reventlow');
  });

  it('ingen træffere: læsere uden adgang til levende får at vide, at nulevende er skjult; redaktøren ikke (#444)', () => {
    const { unmount } = vis({ q: 'Revenlow' });
    expect(screen.getByText('Nulevende personer vises ikke offentligt.')).toBeTruthy();
    unmount();
    vis({ q: 'Revenlow' }, { visLevende: true });
    expect(screen.queryByText('Nulevende personer vises ikke offentligt.')).toBeNull();
  });

  it('ingen træffere med årstal: årstallet står ikke i »hedder« (#444)', () => {
    vis({ q: 'Reventlow 1500' });
    expect(screen.getByRole('heading', { name: 'Ingen hedder »Reventlow« og er født eller død 1500' })).toBeTruthy();
  });

  it('med træffere: andre stavemåder med antal (Reventlow ↔ Reventlou)', () => {
    vis({ q: 'Reventlow' });
    expect(screen.getByText(/Andre stavemåder/)).toBeTruthy();
    expect(screen.getByRole('link', { name: 'Reventlou (1)' }).getAttribute('href')).toBe('/soeg?q=Reventlou');
  });

  it('uden søgeord: alle personer, 25 ad gangen', () => {
    vis();
    const liste = () => within(screen.getByRole('region', { name: 'Resultater' })).getAllByRole('listitem');
    expect(liste()).toHaveLength(25); // uden søgeord er siden personregistret; godser kun ved valg
    fireEvent.click(screen.getByRole('button', { name: 'Vis 8 mere (af 8)' }));
    expect(liste()).toHaveLength(33);
  });

  it('bogmærkefilter kun, når der er bogmærker', () => {
    vis({ q: 'Conrad' });
    expect(screen.queryByRole('checkbox', { name: 'Kun bogmærkede' })).toBeNull();
    const { p } = vis({ q: 'Conrad' }, { bogmaerker: new Set(['1']) });
    fireEvent.click(screen.getByRole('checkbox', { name: 'Kun bogmærkede' }));
    expect(p.onFiltre).toHaveBeenLastCalledWith('/soeg?q=Conrad&bm=1');
  });
});

describe('SoegView med flere slægter', () => {
  const en = liste.nu;
  const ASK = { id: '1', slug: 'ask', navn: 'Ask' };
  const BIRK = { id: '2', slug: 'birk', navn: 'Birk' };
  const m = buildModel({ persons: [P('a', 'Asger Ask', 1700, 1760), P('b', 'Bent Birk', 1710, 1770), P('n', 'NN')],
    unions: [{ id: 'u', p1: 'a', p2: 'n', p2_name: null, year: null }], parentChild: [] }) as unknown as Model;
  m.lineage = { byPerson: { a: ['slaegt:1:lineage:5'], b: ['slaegt:2:lineage:7'] }, list: [], navn: {} } as never;
  const askLinje = [{ linje: 'slaegt:1:lineage:5', count: 1, headId: null, navn: 'Den gamle linje' }];
  const her = (f: Partial<SoegFiltre> = {}, o: Parameters<typeof vis>[1] = {}) => vis(f, { model: m, linjer: askLinje, ...o });
  const knap = (name: string) => screen.queryByRole('button', { name });
  beforeEach(() => { liste.nu = { ...en, klar: true, slaegter: [ASK, BIRK] }; });
  afterEach(() => { liste.nu = en; });

  it('en eller flere slægter vælges, og linjerne vises først, når netop én er valgt', () => {
    const { p, unmount } = her();
    expect(knap('Den gamle linje')).toBeNull();
    fireEvent.click(knap('Ask')!);
    expect(p.onFiltre).toHaveBeenLastCalledWith('/soeg?slaegt=ask');
    unmount();
    const to = her({ slaegter: ['ask'] });
    expect(knap('Ask')!.getAttribute('aria-pressed')).toBe('true');
    expect(screen.getByRole('status').textContent).toBe('2 personer');
    fireEvent.click(knap('Den gamle linje')!);
    expect(to.p.onFiltre).toHaveBeenLastCalledWith('/soeg?slaegt=ask&linje=slaegt%3A1%3Alineage%3A5');
    fireEvent.click(knap('Birk')!);
    expect(to.p.onFiltre).toHaveBeenLastCalledWith('/soeg?slaegt=ask,birk');
    to.unmount();
    her({ slaegter: ['ask', 'birk'] });
    expect(knap('Den gamle linje')).toBeNull();
  });
  it('et gammelt link med kun en linje viser slægten som valgt', () => {
    her({ linje: askLinje[0].linje });
    expect(knap('Ask')!.getAttribute('aria-pressed')).toBe('true');
    expect(knap('Den gamle linje')!.getAttribute('aria-pressed')).toBe('true');
  });
  it('slægten står øverst i resultatet med link, og »NN« siger, hvem hun er gift med', () => {
    const { unmount } = her({ q: 'ask' });
    expect(screen.getByRole('link', { name: /^AAsk$|^Ask$/ }).getAttribute('href')).toBe('/slaegt/ask');
    expect(screen.getByRole('status').textContent).toBe('1 slægt · 1 person');
    unmount();
    her({ slaegter: ['ask'] });
    expect(screen.getByText('gift med Asger Ask')).toBeTruthy();
  });
  it('slægten i adressen kendes ikke endnu: »Henter …«; kunne listen ikke hentes: besked, aldrig et forkert svar', () => {
    liste.nu = { ...en, klar: false };
    const { unmount } = her({ slaegter: ['ask'] });
    expect(screen.getByText('Henter Aarbogen …')).toBeTruthy();
    unmount();
    liste.nu = { ...en, fejl: true };
    her({ slaegter: ['ask'] });
    expect(screen.getByText(/Slægterne kunne ikke hentes/)).toBeTruthy();
    expect(screen.queryByText(/Ingen/)).toBeNull();
  });
  it('mange slægter: et felt at finde dem i', () => {
    liste.nu = { ...liste.nu, slaegter: [ASK, ...Array.from({ length: 12 }, (_, i) => ({ id: `x${i}`, slug: `x${i}`, navn: `Xslægt ${i}` }))] };
    her();
    expect(screen.getByText('5 flere. Skriv for at finde dem.')).toBeTruthy();
    fireEvent.change(screen.getByRole('searchbox', { name: 'Find slægt' }), { target: { value: 'xslægt 11' } });
    expect(knap('Xslægt 11')).toBeTruthy();
    expect(knap('Ask')).toBeNull();
  });
});
