// Søgevælgerne er bund-ark i en <Modal>. Uden tastatur-ramme lå en kort resultatliste bag
// iPhonens tastatur og kunne ikke vælges. Testen låser, at søgefelt og resultater i hver
// søgevælger ligger inde i rammen, og at rammen skubber arket op på iOS.
import { render, waitFor, within } from '@testing-library/react-native';
import { Platform } from 'react-native';

const mockState = {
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
