// #552: kilden til en persons oplysning kan ses af læserne, og skærmens to egne kildefelter siger det. Opdigtede navne.
import { buildModel } from '@daa/core';
import { fireEvent, render, screen } from '@testing-library/react-native';

jest.mock('expo-router', () => ({
  useLocalSearchParams: () => ({ id: '-1' }),
  useRouter: () => ({ push: jest.fn(), back: jest.fn(), navigate: jest.fn() }),
}));
jest.mock('../TopBar', () => ({ TopBar: () => null }));
jest.mock('../redaktion/SkrivePreviewSheet', () => ({ SkrivePreviewSheet: () => null }));
// dele, der henter for sig selv og ikke har kildefelter til personens oplysninger
jest.mock('../redaktion/ForaeldrePaastandePanel', () => ({ ForaeldrePaastandePanel: () => null }));
jest.mock('../redaktion/NarrativEditor', () => ({ NarrativEditor: () => null }));
jest.mock('../../data/lokalKopi/lager', () => ({ laesKopi: () => Promise.resolve(null) }));
jest.mock('../../data/load', () => ({ loadFromSupabase: jest.fn(() => new Promise(() => undefined)) }));
jest.mock('../../lib/supabase', () => ({
  sessionsloesKlient: () => null,
  supabase: { auth: { getSession: () => new Promise(() => undefined), onAuthStateChange: jest.fn() } },
}));
// kun de to hentninger, felterne venter på, svarer; resten bliver stående som »henter«
jest.mock('../../data/redaktionRead', () => {
  const rigtig = jest.requireActual('../../data/redaktionRead');
  const aldrig = () => new Promise(() => undefined);
  return {
    ...Object.fromEntries(Object.entries(rigtig).map(([navn, v]) => [navn, navn.startsWith('fetch') ? aldrig : v])),
    fetchPersonEvidence: () => Promise.resolve({ koen: 'ukendt', felter: {} }),
    fetchForaeldreUkendtMarkering: () => Promise.resolve(null),
  };
});

import PersonEditor from '../../app/redaktion/person/[id]';
import { useStore } from '../../store/useStore';

test('kildefelt_siger_offentlig: »forældre ukendt« og »+ Ny …«', async () => {
  useStore.setState({
    session: { user: { id: 'u1', email: 'u1@example.dk' } } as never, rolle: 'redaktion', model: null,
    redaktionModel: buildModel({
      persons: [{ id: '-1', name: 'Eksempel Anna', born: null, died: null, years: '', title: '', bio: '', privat: false }],
      unions: [], parentChild: [],
    }) as never, redaktionStatus: 'ready',
  });
  await render(<PersonEditor />);
  expect(await screen.findByPlaceholderText('Kilde (fx DAA 1939 s.97)')).toBeTruthy();
  expect(screen.getAllByText('Kilden kan ses af læserne')).toHaveLength(1);
  await fireEvent.press((await screen.findAllByText(/^\+ Ny /))[0]);
  expect(screen.getAllByText('Kilden kan ses af læserne')).toHaveLength(2);
  for (const felt of ['Kilde (fx DAA 1939 s.97)', 'Kilde (valgfri)']) {
    expect(screen.getByPlaceholderText(felt).props.accessibilityHint).toBe('Kilden kan ses af læserne');
  }
});
