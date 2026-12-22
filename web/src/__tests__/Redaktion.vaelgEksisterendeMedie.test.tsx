// @vitest-environment jsdom
// Materialets »Vælg eksisterende billede«: et allerede uploadet billede knyttes til våbnet med
// tilknytMedia i stedet for en ny upload. Billeder, våbnet allerede har, tilbydes ikke.
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { beforeEach, describe, expect, test, vi } from 'vitest';
import type { RedSession } from '../data/auth';
import type { MediaBibliotekPost, PersonMedia } from '../data/redaktionRead';

const mocks = vi.hoisted(() => ({
  currentSession: vi.fn(),
  fetchRedaktionPersoner: vi.fn(),
  fetchSources: vi.fn(),
  fetchMediaBibliotek: vi.fn(),
  fetchEntityRecords: vi.fn(),
  fetchRedObjectMedia: vi.fn(),
  loadModel: vi.fn(),
  submitChange: vi.fn(),
}));

vi.mock('../data/personPurge', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/personPurge')>()),
  fetchPurgeUdbakke: vi.fn().mockResolvedValue([]),
}));
vi.mock('../data/auth', () => ({ currentSession: mocks.currentSession, onAuthChange: () => () => undefined, signIn: vi.fn(), signOut: vi.fn() }));
vi.mock('../data/redaktionRead', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionRead')>()),
  fetchRedaktionPersoner: mocks.fetchRedaktionPersoner,
  fetchSources: mocks.fetchSources,
  fetchMediaBibliotek: mocks.fetchMediaBibliotek,
  fetchEntityRecords: mocks.fetchEntityRecords,
  fetchRedObjectMedia: mocks.fetchRedObjectMedia,
}));
vi.mock('../data/model', () => ({ loadModel: mocks.loadModel }));
vi.mock('../data/redaktionWrite', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionWrite')>()),
  submitChange: mocks.submitChange,
}));

import { slaaOevetilstandTil } from '../test/oevetilstand';
import Redaktion from '../Redaktion';

const session: RedSession = { email: 'red@example.dk', role: 'redaktion', userId: 'u1' };

function medie(id: string, titel: string, slags = 'våben'): MediaBibliotekPost {
  return {
    id, slags, titel, storagePath: `${id}.jpg`, kunstner: null, datering: null, rettighederStatus: 'ukendt',
    mimeType: 'image/jpeg', byteSize: 100, bredde: 10, hoejde: 20, originalFilnavn: `${id}.jpg`,
    uploadStatus: 'klar', maaPubliceres: true, createdAt: null, primaer: false, sha256: null,
    url: `signed:${id}`, thumbUrl: `signed:thumb:${id}`, antalAfbildet: 1, antalMentions: 0, koeer: [],
  };
}

beforeEach(() => {
  vi.clearAllMocks();
  window.history.pushState(null, '', '/redaktion/arms/3');
  mocks.currentSession.mockResolvedValue(session);
  mocks.fetchRedaktionPersoner.mockResolvedValue([]);
  mocks.fetchSources.mockResolvedValue([]);
  mocks.loadModel.mockResolvedValue(null);
  mocks.fetchEntityRecords.mockImplementation(async (e: string) => e === 'arms'
    ? [{ id: '3', label: 'Opdigtet våben', sub: '', badge: '' }] : []);
  const harAllerede = { ...medie('11', 'Allerede tilknyttet'), relationId: 'r1' } as PersonMedia;
  mocks.fetchRedObjectMedia.mockResolvedValue([harAllerede]);
  mocks.fetchMediaBibliotek.mockResolvedValue([
    medie('11', 'Allerede tilknyttet'), medie('12', 'Skjold i farver'), medie('13', 'Gammelt portræt', 'portræt'),
  ]);
  mocks.submitChange.mockResolvedValue({ dryRun: false, call: { fn: 'red_relation', args: {} }, direkte: true });
});

describe('Redaktion — vælg eksisterende billede til materialet', () => {
  test('knytter et valgt eksisterende billede til våbnet og skjuler dem, våbnet har', async () => {
    render(<Redaktion />);
    fireEvent.click(await screen.findByText('Vælg eksisterende billede'));
    const dialog = await screen.findByRole('dialog', { name: 'Vælg eksisterende billede' });
    await within(dialog).findByText('Skjold i farver');
    expect(within(dialog).queryByText('Allerede tilknyttet')).toBeNull();

    fireEvent.change(within(dialog).getByPlaceholderText(/Søg/), { target: { value: 'skjold' } });
    expect(within(dialog).queryByText('Gammelt portræt')).toBeNull();

    fireEvent.click(within(dialog).getByText('Skjold i farver'));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalled());
    const [change] = mocks.submitChange.mock.calls[0];
    expect(change).toMatchObject({
      art: 'tilknytMedia', subjektType: 'media', subjektId: '12', mediaId: '12',
      payload: { maalType: 'coat_of_arms', maalId: '3' },
    });
    expect(screen.queryByRole('dialog', { name: 'Vælg eksisterende billede' })).toBeNull();
  });

  // #552 I1: vælgeren lukker kun, når tilknytningen er gemt (LIVE). I øvetilstand og ved fejl bliver den åben.
  test.each([
    ['øvetilstand', () => mocks.submitChange.mockResolvedValue({ dryRun: true, call: { fn: 'red_relation', args: {} }, direkte: true })],
    ['fejl', () => mocks.submitChange.mockRejectedValue(new Error('LEVENDE_UAENDRET'))],
  ])('vælgeren bliver åben ved %s', async (_navn, saet) => {
    saet();
    render(<Redaktion />);
    if (_navn === 'øvetilstand') await slaaOevetilstandTil();
    fireEvent.click(await screen.findByText('Vælg eksisterende billede'));
    const dialog = await screen.findByRole('dialog', { name: 'Vælg eksisterende billede' });
    fireEvent.click(await within(dialog).findByText('Skjold i farver'));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(mocks.submitChange.mock.calls[0][1]).toMatchObject({ dryRun: _navn === 'øvetilstand' });
    // Svaret kommer som kvittering (øvelse) eller fejlvindue (fejl); vælgeren står stadig under det.
    await waitFor(() => expect(screen.getByRole('status').textContent || screen.queryAllByRole('dialog').find((d) => d !== dialog)).toBeTruthy());
    expect(screen.getByRole('dialog', { name: 'Vælg eksisterende billede' })).toBeTruthy();
  });
});
