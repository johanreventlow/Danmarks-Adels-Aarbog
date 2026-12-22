// @vitest-environment jsdom
// R38-27: filtre, sortering og bogstaver i »Gennemse hele slægten« kan bruges med tastatur og melder deres tilstand.
import { render, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { describe, expect, it, vi } from 'vitest';
import { TreeSearch, type TreeSearchBundle } from '../TreeSearch';

const bundt = (o: Partial<TreeSearchBundle> = {}): TreeSearchBundle => ({
  query: '', setQuery: vi.fn(), sort: 'navn', setSort: vi.fn(), activeLetter: 'B', setActiveLetter: vi.fn(),
  browse: { flat: [], groups: [], letters: ['A', 'B'], grouped: true } as unknown as TreeSearchBundle['browse'],
  linjeList: [{ linje: '1', navn: 'Prøvelinjen' }] as unknown as TreeSearchBundle['linjeList'],
  activeLinje: null, setActiveLinje: vi.fn(), bmOnly: false, setBmOnly: vi.fn(), hasBookmarks: true,
  browsing: true, setBrowsing: vi.fn(), showResults: true, clearSearch: vi.fn(), focusToken: 0, resetFocus: vi.fn(), onPick: vi.fn(), ...o,
});
const knap = (navn: string) => screen.getByRole('button', { name: navn });

describe('TreeSearch med tastatur', () => {
  it('alle valg er knapper og melder, om de er valgt', () => {
    render(<TreeSearch {...bundt()} />);
    const tilstand = Object.fromEntries(['Hele slægten', 'Prøvelinjen', 'Bogmærker', 'A–Å', 'Født', 'Alle', 'A', 'B'].map((n) => [n, knap(n).getAttribute('aria-pressed')]));
    expect(tilstand).toEqual({ 'Hele slægten': 'true', 'Prøvelinjen': 'false', 'Bogmærker': 'false', 'A–Å': 'true', 'Født': 'false', 'Alle': 'false', 'A': 'false', 'B': 'true' });
    expect(within(screen.getByRole('group', { name: 'Forbogstav' })).getAllByRole('button')).toHaveLength(3);
  });

  it('Enter og mellemrum vælger', async () => {
    const s = bundt();
    render(<TreeSearch {...s} />);
    const bruger = userEvent.setup();
    knap('Prøvelinjen').focus(); await bruger.keyboard('{Enter}');
    knap('Bogmærker').focus(); await bruger.keyboard(' ');
    knap('Født').focus(); await bruger.keyboard('{Enter}');
    knap('A').focus(); await bruger.keyboard('{Enter}');
    expect(s.setActiveLinje).toHaveBeenCalledWith('1');
    expect(s.setBmOnly).toHaveBeenCalledWith(true);
    expect(s.setSort).toHaveBeenCalledWith('aar');
    expect(s.setActiveLetter).toHaveBeenCalledWith('A');
  });
});
