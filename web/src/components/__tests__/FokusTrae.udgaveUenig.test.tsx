// @vitest-environment jsdom
// #794: et barn, som udgaverne knytter til hver sin mor, står under begge ægteskaber i stamtræet. Kortet skal sige
// hvorfor, som personsiden gør (PersonSide.udgaveUenig.test.tsx). Opdigtede personer og år.
import { render, screen, within } from '@testing-library/react';
import { buildModel, collapseSameAs, type AppPerson, type Db } from '@daa/core';
import { describe, expect, it, vi } from 'vitest';
import type { Model } from '../../data/types';

vi.mock('../../router', () => ({ navigate: vi.fn() }));
const { FokusTrae } = await import('../FokusTrae');

const P = (id: string, name: string, koen: 'mand' | 'kvinde', born: number): AppPerson =>
  ({ id, name, born, died: null, years: String(born), title: '', bio: '', privat: false, koen });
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
  udgaver: [{ sourceId: '1', label: 'DAA 2018-20', aar: 2018 }, { sourceId: '3', label: 'DAA 1939', aar: 1939 }],
} as unknown as Model;
const LINJE = 'DAA 1939: med Ingeborg Prøvesen · DAA 2018-20: med Sidsel Testrup';
const vis = (focusId: string, smal: boolean, m: Model = model) => render(
  <FokusTrae model={m} focusId={focusId} onPick={vi.fn()} onFocus={vi.fn()} hasBookmark={() => false} onToggleBookmark={vi.fn()} smal={smal} />);

describe.each([false, true])('FokusTrae: udgaverne er uenige om moderen (smal: %s)', (smal) => {
  it('faren i fokus: begge barnets kort bærer mærket med udgavernes udsagn; søsterens gør ikke', () => {
    vis('20', smal);
    const kort = screen.getAllByText('Margrethe Opdigt').map((t) => t.closest('a')!);
    expect(kort).toHaveLength(2);
    for (const k of kort) expect(within(k).getByText('Udgaverne er uenige').getAttribute('title')).toBe(LINJE);
    expect(within(screen.getByText('Karen Opdigt').closest('a')!).queryByText(/uenige/)).toBeNull();
  });

  it('formodet far, som udgaverne er enige om: »formodet« bliver stående ved siden af mærket', () => {
    vis('20', smal, { ...model, indexes: { ...model.indexes, konfByEdge: { ...model.indexes.konfByEdge, '22|20': 'formodet' } } });
    for (const t of screen.getAllByText('Margrethe Opdigt')) {
      expect(within(t.closest('a')!).getByText('formodet')).toBeTruthy();
      expect(within(t.closest('a')!).getByText('Udgaverne er uenige')).toBeTruthy();
    }
  });

  it('en udgave-uenig mor i fokus: mærket står i stedet for »omstridt«', () => {
    vis('11', smal);
    const kort = screen.getByText('Margrethe Opdigt').closest('a')!;
    expect(within(kort).getByText('Udgaverne er uenige')).toBeTruthy();
    expect(within(kort).queryByText('omstridt')).toBeNull();
  });
});
