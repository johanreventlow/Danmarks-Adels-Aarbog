import { act, renderHook } from '@testing-library/react-native';
import { buildModel } from '@daa/core';
import { useEffect } from 'react';
import { useStore, withBios } from '../../store/useStore';
import { useAarbogFeedgrundlag } from '../aarbog';
import { buildAux } from '../buildAux';

jest.mock('../../lib/supabase', () => ({ supabase: null, supabaseEnabled: false }));

const model = buildModel({
  persons: [{
    id: 'pr', name: 'Fabel Prøvesen', born: null, died: null, years: '', title: '', bio: 'Fra kopien.', privat: false,
  }],
  unions: [], parentChild: [],
});
const aux = buildAux({ sources: [], relations: [], estates: [], orgs: [], media: [] });
const feedInputs = { seed: 1, todayISO: '2091-03-03', meId: null, focusId: null };

beforeEach(() => useStore.setState(useStore.getInitialState(), true));

test('delvise bios efter overgangen opdaterer modellen uden at genopbygge forsidens strøm', () => {
  useStore.setState({ source: 'live', status: 'ready', loadEpoch: 1, fornyetEpoch: 1, biosStatus: 'komplet', model, aux });
  const udledteStroemme = jest.fn();
  const { result } = renderHook(() => {
    const { bygFeed, feedBiosStatus, fornyetEpoch, personTilKort } = useAarbogFeedgrundlag();
    useEffect(() => {
      udledteStroemme(bygFeed(feedInputs));
    }, [bygFeed, feedBiosStatus, fornyetEpoch]);
    return personTilKort('pr').person;
  });
  expect(result.current?.bio).toBe('Fra kopien.');
  expect(udledteStroemme).toHaveBeenCalledTimes(1);

  act(() => useStore.setState({ model: withBios(model, { pr: 'Delvist fornyet.' }), biosStatus: 'delvis' }));
  expect(result.current?.bio).toBe('Delvist fornyet.');
  expect(udledteStroemme).toHaveBeenCalledTimes(1);

  act(() => useStore.setState({ model: withBios(model, { pr: 'Helt fornyet.' }), biosStatus: 'komplet', fornyetEpoch: 2 }));
  expect(udledteStroemme).toHaveBeenCalledTimes(2);
});
