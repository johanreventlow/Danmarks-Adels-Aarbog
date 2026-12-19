import { act, renderHook } from '@testing-library/react-native';
import { buildModel } from '@daa/core';
import { genoptag } from '../../lib/feedUddeling';
import { useStore, withBios } from '../../store/useStore';
import { useAarbogFeedgrundlag } from '../aarbog';
import { buildAux } from '../buildAux';

jest.mock('../../lib/supabase', () => ({ supabase: null, supabaseEnabled: false }));

const bio = 'I prøvehistorien byggede Fabel et vinddrevet tårnur til en fiktiv by. '
  + 'Værkstedet lå ved en opdigtet kanal, hvor lærlinge afprøvede tandhjul af træ og førte notesbøger om deres forsøg. '
  + 'Bogen beskriver også, hvordan tårnuret blev prøvet i flere modeller.';
const model = buildModel({
  persons: [{
    id: 'pr', name: 'Fabel Prøvesen', born: 1811, died: 1884, years: '', title: '', bio, privat: false,
  }],
  unions: [], parentChild: [],
});
const aux = buildAux({ sources: [], relations: [], estates: [], orgs: [], media: [] });
const feedInputs = { seed: 1, todayISO: '2091-03-03', meId: null, focusId: null };

beforeEach(() => useStore.setState(useStore.getInitialState(), true));

test('delvise bios opdaterer næste strøm ved samme epoke og bevarer det viste portræt ved genoptagelse', () => {
  useStore.setState({ source: 'live', status: 'ready', loadEpoch: 1, fornyetEpoch: 1, biosStatus: 'komplet', model, aux });
  const { result } = renderHook(useAarbogFeedgrundlag);
  const bygFraKopimodel = result.current.bygFeed;
  const fraKopien = bygFraKopimodel(feedInputs)!.stream;
  const visteKort = fraKopien.next(1);
  expect(visteKort).toMatchObject([{ id: 'portrait:pr', bio }]);

  const delvisBio = `Delvist fornyet. ${bio}`;
  act(() => useStore.setState({ model: withBios(model, { pr: delvisBio }), biosStatus: 'delvis' }));
  expect(result.current).toMatchObject({ biosStatus: 'delvis', fornyetEpoch: 1 });
  expect(result.current.personTilKort('pr').person?.bio).toBe(delvisBio);
  expect(bygFraKopimodel(feedInputs)!.stream.next(1)).toMatchObject([{ id: 'portrait:pr', bio }]);
  expect(result.current.bygFeed(feedInputs)!.stream.next(1)).toMatchObject([{ id: 'portrait:pr', bio: delvisBio }]);
  const nyStroem = result.current.bygFeed(feedInputs)!.stream;
  expect(genoptag(nyStroem, visteKort, 12, true, fraKopien.done()).shown).toBe(visteKort);

  const kompletBio = `Helt fornyet. ${bio}`;
  act(() => useStore.setState({ model: withBios(model, { pr: kompletBio }), biosStatus: 'komplet', fornyetEpoch: 2 }));
  expect(result.current).toMatchObject({ biosStatus: 'komplet', fornyetEpoch: 2 });
  expect(result.current.bygFeed(feedInputs)!.stream.next(1)).toMatchObject([{ id: 'portrait:pr', bio: kompletBio }]);
});
