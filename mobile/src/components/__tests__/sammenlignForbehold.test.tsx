// »Sammenlign udgaver« viser livsdatoerne med bogens forbehold (#476), som på web.
import { render, screen } from '@testing-library/react-native';

jest.mock('../TopBar', () => ({ TopBar: () => null }));
jest.mock('../redaktion/SkrivePreviewSheet', () => ({ SkrivePreviewSheet: () => null }));
jest.mock('../../store/useStore', () => ({
  useStore: (vaelg: (s: { rolle: string }) => unknown) => vaelg({ rolle: 'redaktion' }),
}));
jest.mock('../../data/redaktionRead', () => {
  const person = (id: string, sourceId: number, foedtTekst: string, doedTekst: string) => ({
    id, navn: 'Bent Prøvesen', fuldtNavn: null, koen: 'mand',
    foedsel: { date_min: '1501-01-01', date_max: '1501-12-31' },
    doed: { date_min: '1561-01-01', date_max: '1561-12-31' },
    foedtTekst, doedTekst, titel: null, bogReferencer: [], sourceIds: [sourceId], staged: false, udenforMatchning: false,
  });
  return {
    fetchSources: jest.fn(() => Promise.resolve([
      { id: 3, titel: 'Bog', udgave: '1939', slags: 'bog', aar: 1939 },
      { id: 7, titel: 'Bog', udgave: '2018-20', slags: 'bog', aar: 2018 },
    ])),
    fetchMatchPersoner: jest.fn(() => Promise.resolve([
      person('1', 3, '* o. 1501', '† før 1561'),
      person('2', 7, '* ca. 1501', '† efter 1561'),
    ])),
    fetchFamilyGraph: jest.fn(() => Promise.resolve({ unions: [], parentChild: [] })),
    fetchIkkeSammeSomPar: jest.fn(() => Promise.resolve([])),
    fetchSammeSomPar: jest.fn(() => Promise.resolve([])),
  };
});

import SammenlignUdgaver from '../../app/redaktion/sammenlign';
import { fetchIkkeSammeSomPar } from '../../data/redaktionRead';

test('person og kandidat vises med årstal og forbehold', async () => {
  await render(<SammenlignUdgaver />);
  expect(await screen.findByText('Bent Prøvesen (* ca. 1501 † efter 1561)')).toBeTruthy();
  expect(screen.getByText(/Bent Prøvesen \(\* ca\. 1501 † før 1561\)/)).toBeTruthy();
});

test('en person, hvis forslag alle er afvist, tælles som ny, som på web (R39-19)', async () => {
  jest.mocked(fetchIkkeSammeSomPar).mockResolvedValueOnce([{ relationId: '1', aId: '1', bId: '2' }]);
  await render(<SammenlignUdgaver />);
  expect(await screen.findByText(/1 af 1 afklaret \(0 matchet · 1 nye\)/)).toBeTruthy();
});
