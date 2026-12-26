// @vitest-environment jsdom
import { render, screen, fireEvent } from '@testing-library/react';
import { BookmarksView } from '../BookmarksView';
import type { Model, ModelPerson } from '../../data/types';

function person(id: string, name: string): ModelPerson {
  return { id, name, born: null, died: null, years: '', title: '', bio: '', privat: false, parentId: null, spouse: '' };
}

function makeModel(persons: ModelPerson[]): Model {
  return {
    persons,
    byId: Object.fromEntries(persons.map((p) => [p.id, p])),
    indexes: { spousesBy: {}, medforaeldreBy: {}, childIdx: {}, parentsByChild: {}, childrenByUnion: {}, unionById: {}, konfByEdge: {} },
    lineage: { byPerson: {}, list: [], navn: {} },
  };
}

describe('BookmarksView', () => {
  it('review 37 W12: en hentefejl vises som fejl med »Prøv igen«, ikke som »Ingen bogmærker endnu«', () => {
    const onRetry = vi.fn();
    render(<BookmarksView model={makeModel([])} ids={[]} sort="navn" setSort={vi.fn()} onPick={vi.fn()} onRemove={vi.fn()} loggedIn onRequireLogin={vi.fn()} fejl onRetry={onRetry} />);
    expect(screen.getByRole('alert').textContent).toContain('Dine bogmærker kunne ikke hentes');
    expect(screen.queryByText(/Ingen bogmærker endnu/)).toBeNull();
    fireEvent.click(screen.getByRole('button', { name: 'Prøv igen' }));
    expect(onRetry).toHaveBeenCalledTimes(1);
  });

  it('bogmærke-navnet er et ægte anker til /person/<id>', () => {
    const model = makeModel([person('1', 'Anders Reventlow')]);
    render(<BookmarksView model={model} ids={['1']} sort="navn" setSort={vi.fn()} onPick={vi.fn()} onRemove={vi.fn()} loggedIn onRequireLogin={vi.fn()} />);
    const anker = screen.getByText('Anders Reventlow').closest('a');
    expect(anker).not.toBeNull();
    expect(anker!.getAttribute('href')).toBe('/person/1');
  });

  it('klik på navnet kalder onPick præcis én gang (rækkens egen handler fyrer ikke også)', () => {
    const model = makeModel([person('1', 'Anders Reventlow')]);
    const onPick = vi.fn();
    render(<BookmarksView model={model} ids={['1']} sort="navn" setSort={vi.fn()} onPick={onPick} onRemove={vi.fn()} loggedIn onRequireLogin={vi.fn()} />);
    fireEvent.click(screen.getByText('Anders Reventlow'));
    expect(onPick).toHaveBeenCalledTimes(1);
    expect(onPick).toHaveBeenCalledWith('1');
  });

  it('cmd-klik på navnet lader browseren om det og rækken navigerer ikke', () => {
    const model = makeModel([person('1', 'Anders Reventlow')]);
    const onPick = vi.fn();
    render(<BookmarksView model={model} ids={['1']} sort="navn" setSort={vi.fn()} onPick={onPick} onRemove={vi.fn()} loggedIn onRequireLogin={vi.fn()} />);
    fireEvent.click(screen.getByText('Anders Reventlow'), { metaKey: true });
    expect(onPick).not.toHaveBeenCalled();
  });

  it('viser tom-tilstand når ingen bogmærker', () => {
    render(<BookmarksView model={makeModel([])} ids={[]} sort="linje" setSort={vi.fn()} onPick={vi.fn()} onRemove={vi.fn()} loggedIn onRequireLogin={vi.fn()} />);
    expect(screen.getByText(/Ingen bogmærker endnu/)).toBeTruthy();
  });

  it('viser login-CTA i tom-tilstand når udlogget', () => {
    const onRequireLogin = vi.fn();
    render(<BookmarksView model={makeModel([])} ids={[]} sort="linje" setSort={vi.fn()} onPick={vi.fn()} onRemove={vi.fn()} loggedIn={false} onRequireLogin={onRequireLogin} />);
    expect(screen.getByText(/Log ind for at samle dine bogmærker/)).toBeTruthy();
    fireEvent.click(screen.getByText('Log ind ›'));
    expect(onRequireLogin).toHaveBeenCalled();
  });

  it('renderer grupper og rækker fra buildBookmarkList', () => {
    const model = makeModel([person('1', 'Anders Reventlow'), person('2', 'Bertha Reventlow')]);
    render(<BookmarksView model={model} ids={['1', '2']} sort="navn" setSort={vi.fn()} onPick={vi.fn()} onRemove={vi.fn()} loggedIn onRequireLogin={vi.fn()} />);
    expect(screen.getByText('Anders Reventlow')).toBeTruthy();
    expect(screen.getByText('Bertha Reventlow')).toBeTruthy();
  });

  it('klik på række kalder onPick med person-id', () => {
    const model = makeModel([person('1', 'Anders Reventlow')]);
    const onPick = vi.fn();
    render(<BookmarksView model={model} ids={['1']} sort="navn" setSort={vi.fn()} onPick={onPick} onRemove={vi.fn()} loggedIn onRequireLogin={vi.fn()} />);
    fireEvent.click(screen.getByText('Anders Reventlow'));
    expect(onPick).toHaveBeenCalledWith('1');
  });

  it('fjern-knap kalder onRemove uden også at kalde onPick', () => {
    const model = makeModel([person('1', 'Anders Reventlow')]);
    const onPick = vi.fn();
    const onRemove = vi.fn();
    render(<BookmarksView model={model} ids={['1']} sort="navn" setSort={vi.fn()} onPick={onPick} onRemove={onRemove} loggedIn onRequireLogin={vi.fn()} />);
    fireEvent.click(screen.getByTitle('Fjern bogmærke'));
    expect(onRemove).toHaveBeenCalledWith('1');
    expect(onPick).not.toHaveBeenCalled();
  });

  it('sortér-segment kalder setSort', () => {
    const setSort = vi.fn();
    render(<BookmarksView model={makeModel([])} ids={[]} sort="linje" setSort={setSort} onPick={vi.fn()} onRemove={vi.fn()} loggedIn onRequireLogin={vi.fn()} />);
    fireEvent.click(screen.getByText('A–Å'));
    expect(setSort).toHaveBeenCalledWith('navn');
  });

  it('viser antal-label matchende antal fundne personer', () => {
    const model = makeModel([person('1', 'Anders Reventlow')]);
    render(<BookmarksView model={model} ids={['1', '999']} sort="navn" setSort={vi.fn()} onPick={vi.fn()} onRemove={vi.fn()} loggedIn onRequireLogin={vi.fn()} />);
    expect(screen.getByText(/1/).textContent).toMatch(/1/);
  });
});

it('sortering og »Log ind« er knapper, så de kan bruges med tastatur (#820)', () => {
  const setSort = vi.fn(), onRequireLogin = vi.fn();
  const { rerender } = render(<BookmarksView model={makeModel([person('1', 'Alma Prøvesen')])} ids={['1']} sort="navn" setSort={setSort} onPick={vi.fn()} onRemove={vi.fn()} loggedIn onRequireLogin={onRequireLogin} />);
  const knapper = Array.from(screen.getByRole('group', { name: 'Sortering' }).querySelectorAll('button'));
  expect(knapper.filter((k) => k.getAttribute('aria-pressed') === 'true')).toHaveLength(1);
  fireEvent.click(knapper.find((k) => k.getAttribute('aria-pressed') === 'false')!);
  expect(setSort).toHaveBeenCalledTimes(1);
  rerender(<BookmarksView model={makeModel([])} ids={[]} sort="navn" setSort={setSort} onPick={vi.fn()} onRemove={vi.fn()} loggedIn={false} onRequireLogin={onRequireLogin} />);
  fireEvent.click(screen.getByRole('button', { name: /Log ind/ }));
  expect(onRequireLogin).toHaveBeenCalledTimes(1);
});
