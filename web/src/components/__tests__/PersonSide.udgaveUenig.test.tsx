// @vitest-environment jsdom
// Udgaverne er uenige om moderen (projektejeren 2026-12-02): 1939 og 2018-20 giver barnet samme far, men hver sin mor.
// Personsiden viser barnet ÉN gang under hvert ægteskab, som link med mærket og hvad hver udgave siger; barnets egen
// side viser begge mødre med udgaven; »Kun i DAA 1939« står ikke ved den foldede person. Opdigtede personer og år.
import { render, screen, within } from '@testing-library/react';
import { buildModel, collapseSameAs, type AppPerson, type Db, type Udgave } from '@daa/core';
import { describe, expect, it, vi } from 'vitest';
import type { PersonDetailData } from '../../data/public';
import type { Model } from '../../data/types';

vi.mock('../../router', () => ({ navigate: vi.fn() }));
vi.mock('../../useSmalSkaerm', () => ({ useSmalSkaerm: () => false }));
vi.mock('../../data/vielser', () => ({ hentVielsesDatoer: async () => ({}), hentVielsesSteder: async () => ({}), hentParKilder: async () => ({}) }));
vi.mock('../lazyMaps', () => ({ ExpandableMiniMap: () => null, MapFallback: () => null }));
const { PersonSide } = await import('../PersonSide');

const D18: Udgave = { sourceId: '1', label: 'DAA 2018-20', aar: 2018 };
const D39: Udgave = { sourceId: '3', label: 'DAA 1939', aar: 1939 };
const P = (id: string, name: string, koen: 'mand' | 'kvinde', born: number): AppPerson =>
  ({ id, name, born, died: null, years: String(born), title: '', bio: '', privat: false, koen });
const nr = (sourceId: string, n: number) => ({ sourceId, linje: 'V', nr: n, nrLabel: null });

const raa: Db = {
  persons: [
    P('10', 'Holger Opdigt', 'mand', 1600), P('20', 'Holger Opdigt', 'mand', 1600),
    P('11', 'Ingeborg Prøvesen', 'kvinde', 1605), P('21', 'Sidsel Testrup', 'kvinde', 1610),
    P('12', 'Margrethe Opdigt', 'kvinde', 1630), P('22', 'Margrethe Opdigt', 'kvinde', 1630),
    P('23', 'Karen Opdigt', 'kvinde', 1640),
  ],
  unions: [
    { id: 'f1', p1: '10', p2: '11', p2_name: null, year: null },
    { id: 'f2', p1: '20', p2: '21', p2_name: null, year: null },
  ],
  parentChild: [
    { child: '12', parent: '10', union: 'f1' }, { child: '12', parent: '11', union: 'f1' },
    { child: '22', parent: '20', union: 'f2' }, { child: '22', parent: '21', union: 'f2' },
    { child: '23', parent: '20', union: 'f2' }, { child: '23', parent: '21', union: 'f2' },
  ],
};
const foldet = collapseSameAs(raa, [{ alias: '10', canonical: '20' }, { alias: '12', canonical: '22' }], new Map(),
  { 10: '3', 11: '3', 12: '3', 20: '1', 21: '1', 22: '1', 23: '1' });
const model = {
  ...buildModel(foldet.db),
  canonicalIdById: foldet.canonicalIdById,
  udgaver: [D18, D39],
  udgaveForPersonRaekke: { 10: '3', 11: '3', 12: '3', 20: '1', 21: '1', 22: '1', 23: '1' },
  bogNrBy: { '20': [nr('1', 1), nr('3', 1)], '22': [nr('1', 2), nr('3', 2)], '23': [nr('1', 3)] },
} as unknown as Model;

const detalje: PersonDetailData = { bio: '', bioVersions: [], offices: [], estates: [], media: [], sources: [], facts: [], factsError: false, faktaInput: null };
const props = (focusId: string) => ({
  model, focusId, detail: detalje, detailError: null, onRetry: vi.fn(), onVisPerson: vi.fn(),
  onFindSlaegtskab: vi.fn(), onSlaegt: vi.fn(), loggetInd: false, onLogin: vi.fn(), erBogmaerket: false, onToggleBogmaerke: vi.fn(),
});
const dd = (etiket: string) => screen.getByText(etiket, { selector: 'dt' }).nextElementSibling as HTMLElement;

describe('PersonSide: udgaverne er uenige om moderen', () => {
  it('farens side: barnet står som link under begge ægteskaber med mærket og udgavernes udsagn', () => {
    render(<PersonSide {...props('20')} />);
    const boern = dd('Børn');
    const links = within(boern).getAllByRole('link', { name: 'Margrethe Opdigt' });
    expect(links).toHaveLength(2);
    const grupper = links.map((l) => l.closest('li')!.parentElement!.parentElement!);
    expect(within(grupper[0]).getByText('Med Ingeborg Prøvesen')).toBeTruthy();
    expect(within(grupper[1]).getByText('Med Sidsel Testrup')).toBeTruthy();
    for (const l of links) {
      const li = l.closest('li')!;
      const maerke = within(li).getByText('Udgaverne er uenige');
      expect(maerke.getAttribute('title')).toBe('DAA 1939: med Ingeborg Prøvesen · DAA 2018-20: med Sidsel Testrup');
      expect(within(li).getByText('DAA 1939: med Ingeborg Prøvesen · DAA 2018-20: med Sidsel Testrup')).toBeTruthy();
      expect(within(li).queryByText(/Kun i/)).toBeNull();
    }
    // Søsteren (ingen uenighed) står kun under sin mor, uden mærke.
    const soester = within(boern).getAllByRole('link', { name: 'Karen Opdigt' });
    expect(soester).toHaveLength(1);
    expect(within(soester[0].closest('li')!).queryByText(/uenige/)).toBeNull();
    expect(screen.queryByText(/Kun i DAA 1939/)).toBeNull();
  });

  it('barnets side: begge mødre med hver sin udgave og mærket én gang; ingen »omstridt« og ingen »Kun i«', () => {
    render(<PersonSide {...props('22')} />);
    const foraeldre = dd('Forældre');
    expect(within(foraeldre).getAllByRole('link').map((l) => l.textContent)).toEqual(['Holger Opdigt', 'Ingeborg Prøvesen', 'Sidsel Testrup']);
    const linje = (navn: string) => within(foraeldre).getByRole('link', { name: navn }).parentElement!;
    expect(within(linje('Ingeborg Prøvesen')).getByText('1605, ifølge DAA 1939')).toBeTruthy();
    expect(within(linje('Sidsel Testrup')).getByText('1610, ifølge DAA 2018-20')).toBeTruthy();
    expect(within(linje('Holger Opdigt')).queryByText(/ifølge/)).toBeNull();
    expect(within(foraeldre).getAllByText('Udgaverne er uenige om moderen')).toHaveLength(1);
    expect(within(foraeldre).queryByText('omstridt')).toBeNull();
    expect(screen.queryByText(/Kun i DAA 1939/)).toBeNull();
    expect(screen.queryByText(/Nævnes kun i/)).toBeNull();
  });

  it('formodet far, som udgaverne er enige om: »formodet« bliver stående ved siden af mærket', () => {
    const m = { ...model, indexes: { ...model.indexes, konfByEdge: { ...model.indexes.konfByEdge, '22|20': 'formodet' } } } as Model;
    render(<PersonSide {...props('20')} model={m} />);
    for (const l of within(dd('Børn')).getAllByRole('link', { name: 'Margrethe Opdigt' })) {
      expect(within(l.closest('li')!).getByText('formodet')).toBeTruthy();
      expect(within(l.closest('li')!).getByText('Udgaverne er uenige')).toBeTruthy();
    }
  });

  it('en udgave-uenig mors side: barnet med mærket, uden »omstridt« ved siden af', () => {
    render(<PersonSide {...props('11')} />);
    const li = within(dd('Børn')).getByRole('link', { name: 'Margrethe Opdigt' }).closest('li')!;
    expect(within(li).getByText('Udgaverne er uenige')).toBeTruthy();
    expect(within(li).queryByText('omstridt')).toBeNull();
  });
});
