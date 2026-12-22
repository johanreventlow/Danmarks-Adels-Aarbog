// @vitest-environment jsdom
// Opgave 5 (#552): »Afpublicér« i Feed-styring spørger først, fordi historien forsvinder for læserne. Opdigtede data.
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { beforeEach, describe, expect, test, vi } from 'vitest';

const mocks = vi.hoisted(() => ({ fetchFeedPinRows: vi.fn(), fetchPubliceredeStories: vi.fn() }));
vi.mock('../../data/feedPins', () => ({ fetchFeedPinRows: mocks.fetchFeedPinRows }));
vi.mock('../../data/redaktionRead', () => ({ fetchPubliceredeStories: mocks.fetchPubliceredeStories }));

import { FeedStyring as FeedStyringRaa } from '../FeedStyring';
import { medBekraeft } from './spoergHarness';
import type { Model } from '../../data/types';

const FeedStyring = medBekraeft(FeedStyringRaa);
const model = { byId: { '-1': { id: '-1', name: 'Anna Eksempel' } } } as unknown as Model;
const historie = {
  id: -50, titel: 'Eksempelhistorie', tekst: 'Opdigtet tekst.', status: 'publiceret', privat: false, publiceretDato: '2026-01-02',
  dato: { min: null, max: null, qualifier: null, raw: null }, haendelseId: null, factId: null, relationId: null,
  historicalEventId: null, kilder: [], subjektId: -1,
};

beforeEach(() => {
  vi.clearAllMocks();
  mocks.fetchFeedPinRows.mockResolvedValue([]);
  mocks.fetchPubliceredeStories.mockResolvedValue([historie]);
});

describe('Feed-styring — Afpublicér spørger først', () => {
  test('klik spørger, Annullér sender intet, bekræft sender ét kald for den viste historie', async () => {
    const run = vi.fn().mockResolvedValue({ dryRun: false });
    render(<FeedStyring role="redaktion" model={model} run={run} />);
    fireEvent.click(await screen.findByRole('button', { name: 'Afpublicér' }));
    const d = await screen.findByRole('dialog');
    expect(within(d).getByRole('heading', { name: 'Skjul historien for læserne?' })).toBeTruthy();
    expect(d.textContent).toContain('Eksempelhistorie');
    expect(d.textContent).toContain('Anna Eksempel');
    expect(d.textContent).toContain('Kan fortrydes i personens historik.');
    expect(run).not.toHaveBeenCalled();
    expect(document.activeElement).toBe(within(d).getByRole('button', { name: 'Annullér' }));
    fireEvent.click(within(d).getByRole('button', { name: 'Annullér' }));
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(run).not.toHaveBeenCalled();

    fireEvent.click(screen.getByRole('button', { name: 'Afpublicér' }));
    fireEvent.click(within(await screen.findByRole('dialog')).getByRole('button', { name: 'Skjul historien' }));
    await waitFor(() => expect(run).toHaveBeenCalledTimes(1));
    expect(run.mock.calls[0][0]).toMatchObject({ art: 'setStoryStatus', subjektType: 'person', subjektId: '-1', storyId: -50, storyStatus: 'klar' });
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(run).toHaveBeenCalledTimes(1);
  });

  test('en fortrydelse (ny revision) henter listerne igen', async () => {
    const el = (revision: number) => <FeedStyring role="redaktion" model={model} run={vi.fn()} revision={revision} />;
    const { rerender } = render(el(0));
    await screen.findByRole('button', { name: 'Afpublicér' });
    mocks.fetchPubliceredeStories.mockResolvedValue([]);
    rerender(el(1));
    await waitFor(() => expect(screen.queryByRole('button', { name: 'Afpublicér' })).toBeNull());
  });

  test('Escape annullerer uden at sende', async () => {
    const run = vi.fn();
    render(<FeedStyring role="redaktion" model={model} run={run} />);
    fireEvent.click(await screen.findByRole('button', { name: 'Afpublicér' }));
    await screen.findByRole('dialog');
    fireEvent.keyDown(document, { key: 'Escape' });
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(run).not.toHaveBeenCalled();
  });
});
