// Søgevælgerne er bund-ark i en <Modal>. Uden tastatur-ramme lå en kort resultatliste bag
// iPhonens tastatur og kunne ikke vælges. Testen låser, at søgefelt og resultater i hver
// søgevælger ligger inde i rammen, og at rammen skubber arket op på iOS.
import { render, waitFor, within } from '@testing-library/react-native';
import { Platform } from 'react-native';

const mockState = { slaegter: [],
  model: { persons: [{ id: '1', name: 'Anna Testesen', years: '1800–1850' }] },
  redaktionAux: { orgListe: [], godsListe: [{ id: '9', navn: 'Prøvegård' }] },
};
jest.mock('../../store/useStore', () => ({
  useStore: (sel: (s: typeof mockState) => unknown) => sel(mockState),
}));
jest.mock('../../data/redaktionRead', () => ({
  fetchRedaktionPersoner: jest.fn(() => Promise.resolve([{ id: '2', navn: 'Bent Prøvesen', aar: '1900', born: 1900 }])),
}));

import { PersonPicker } from '../PersonPicker';
import { PersonPicker as RedPersonPicker } from '../redaktion/PersonPicker';
import { MentionPicker } from '../redaktion/MentionPicker';
import { EntitetPicker } from '../redaktion/EntitetPicker';

const noop = () => {};

describe('søgevælgere står oven på tastaturet', () => {
  it('rammen skubber arket op med tastaturets højde på iOS', () => {
    expect(Platform.OS).toBe('ios');
    const view = render(<PersonPicker visible title="Vælg" onClose={noop} onPick={noop} />);
    expect(view.UNSAFE_getByType(require('react-native').KeyboardAvoidingView).props.behavior).toBe('padding');
  });

  it('læserens personvælger', () => {
    const view = render(<PersonPicker visible title="Vælg" onClose={noop} onPick={noop} />);
    const ramme = within(view.getByTestId('tastatur-ramme'));
    expect(ramme.getByPlaceholderText('Søg navn…')).toBeTruthy();
    expect(ramme.getByText('Anna Testesen')).toBeTruthy();
  });

  it('redaktionens personvælger', async () => {
    const view = render(<RedPersonPicker onValg={noop} onClose={noop} />);
    const ramme = within(view.getByTestId('tastatur-ramme'));
    expect(ramme.getByPlaceholderText('Søg navn…')).toBeTruthy();
    await waitFor(() => expect(ramme.getByText('Bent Prøvesen')).toBeTruthy());
  });

  it('link-vælgeren i narrativ-teksten', async () => {
    const view = render(<MentionPicker onVælg={noop} onClose={noop} />);
    const ramme = within(view.getByTestId('tastatur-ramme'));
    await waitFor(() => expect(ramme.getByText('Bent Prøvesen')).toBeTruthy());
  });

  it('gods-vælgeren; første tryk vælger, også med tastaturet oppe', () => {
    const view = render(<EntitetPicker type="estate" onValg={noop} onClose={noop} />);
    const ramme = within(view.getByTestId('tastatur-ramme'));
    expect(ramme.getByText('Prøvegård')).toBeTruthy();
    expect(view.UNSAFE_getByType(require('react-native').ScrollView).props.keyboardShouldPersistTaps).toBe('handled');
  });
});

// Fuldskærms-søgelister: margenen i bunden følger tastaturets højde, holdt på skærmen selv.
// (ScrollView's automaticallyAdjustKeyboardInsets virkede ikke på Søg-fanen: resultatlisten
// monteres, mens tastaturet allerede er oppe, og hører aldrig om det.)
describe('fuldskærms-søgelister kan rulles fri af tastaturet', () => {
  const { Keyboard } = require('react-native') as typeof import('react-native');
  const { renderHook, act } = require('@testing-library/react-native') as typeof import('@testing-library/react-native');
  const { useTastaturHoejde, listeBundMargen } = require('../../hooks/useTastaturHoejde') as typeof import('../../hooks/useTastaturHoejde');

  let lyttere: Record<string, (e: any) => void>;
  beforeEach(() => {
    lyttere = {};
    jest.spyOn(Keyboard, 'addListener').mockImplementation(((navn: string, fn: (e: any) => void) => {
      lyttere[navn] = fn;
      return { remove: () => { delete lyttere[navn]; } };
    }) as any);
  });
  afterEach(() => jest.restoreAllMocks());

  it('følger tastaturet op og ned', () => {
    jest.spyOn(Keyboard, 'metrics').mockReturnValue(undefined);
    const { result, unmount } = renderHook(() => useTastaturHoejde());
    expect(result.current).toBe(0);
    act(() => lyttere.keyboardWillShow({ endCoordinates: { height: 336 } }));
    expect(result.current).toBe(336);
    act(() => lyttere.keyboardWillHide({}));
    expect(result.current).toBe(0);
    unmount();
    expect(Object.keys(lyttere)).toHaveLength(0);
  });

  it('kender højden, når skærmen monteres med tastaturet allerede oppe', () => {
    jest.spyOn(Keyboard, 'metrics').mockReturnValue({ height: 336, width: 390, screenX: 0, screenY: 508 });
    const { result } = renderHook(() => useTastaturHoejde());
    expect(result.current).toBe(336);
  });

  it('margenen dækker hele tastaturet, når det er oppe, ellers den faste', () => {
    expect(listeBundMargen(114, 0)).toBe(114);
    expect(listeBundMargen(114, 336)).toBe(360);
    expect(listeBundMargen(400, 336)).toBe(400);
  });

  const fs = require('fs') as typeof import('fs');
  const path = require('path') as typeof import('path');
  it.each(['app/(tabs)/soeg.tsx', 'components/redaktion/RedPersonListe.tsx', 'app/redaktion/entitet/[type].tsx'])(
    '%s: hver lodret liste bruger bundmargenen', (fil) => {
      const kilde = fs.readFileSync(path.join(__dirname, '../..', fil), 'utf8');
      const lodrette = (kilde.match(/<(FlatList|SectionList|ScrollView)\b[^>]*>/g) ?? []).filter((t) => !/\bhorizontal\b/.test(t));
      expect(lodrette.length).toBeGreaterThan(0);
      expect((kilde.match(/paddingBottom: bundMargen/g) ?? []).length).toBe(lodrette.length);
      expect(kilde).not.toMatch(/automaticallyAdjustKeyboardInsets/);
    });
});
