import { Modal, Platform } from 'react-native';
import { act, fireEvent, render, waitFor } from '@testing-library/react-native';

jest.mock('../../../store/useStore', () => ({
  useStore: (sel: (s: unknown) => unknown) => sel({
    redaktionAux: {
      orgListe: [],
      godsListe: [
        { id: '3', navn: 'Testgård', slags: 'gård', ownerCount: 0 },
        { id: '4', navn: 'Ikkegård', slags: 'ikke_gods', ownerCount: 0 },
      ],
    },
  }),
}));

import { EntitetPicker } from '../EntitetPicker';

describe('EntitetPicker (#749)', () => {
  afterEach(() => jest.restoreAllMocks());

  it('udelader ikke_gods', () => {
    const view = render(<EntitetPicker type="estate" onValg={jest.fn()} onClose={jest.fn()} />);
    expect(view.getByText('Testgård')).toBeTruthy();
    expect(view.queryByText('Ikkegård')).toBeNull();
  });

  it('iOS: Modal skjules ved valg, og onLukket meldes først fra onDismiss', () => {
    jest.replaceProperty(Platform, 'OS', 'ios');
    const onValg = jest.fn(); const onClose = jest.fn(); const onLukket = jest.fn();
    const view = render(<EntitetPicker type="estate" onValg={onValg} onClose={onClose} onLukket={onLukket} />);
    fireEvent.press(view.getByText('Testgård'));
    expect(onValg).toHaveBeenCalledWith({ objektType: 'estate', objektId: '3', navn: 'Testgård' });
    expect(onLukket).not.toHaveBeenCalled();
    const modal = view.UNSAFE_getByType(Modal);
    expect(modal.props.visible).toBe(false);
    expect(typeof modal.props.onDismiss).toBe('function');
    modal.props.onDismiss();
    expect(onLukket).toHaveBeenCalledTimes(1);
    expect(onClose).not.toHaveBeenCalled();
  });

  it('iOS: onDismiss uden valg melder intet', () => {
    jest.replaceProperty(Platform, 'OS', 'ios');
    const onLukket = jest.fn();
    const view = render(<EntitetPicker type="estate" onValg={jest.fn()} onClose={jest.fn()} onLukket={onLukket} />);
    view.UNSAFE_getByType(Modal).props.onDismiss();
    expect(onLukket).not.toHaveBeenCalled();
  });

  it('iOS: faldback melder onLukket efter timeout, hvis onDismiss aldrig kommer', () => {
    jest.useFakeTimers();
    try {
      jest.replaceProperty(Platform, 'OS', 'ios');
      const onLukket = jest.fn();
      const view = render(<EntitetPicker type="estate" onValg={jest.fn()} onClose={jest.fn()} onLukket={onLukket} />);
      fireEvent.press(view.getByText('Testgård'));
      expect(onLukket).not.toHaveBeenCalled();
      act(() => { jest.advanceTimersByTime(700); });
      expect(onLukket).toHaveBeenCalledTimes(1);
    } finally { jest.useRealTimers(); }
  });

  it('iOS: onDismiss og faldback melder kun én gang', () => {
    jest.useFakeTimers();
    try {
      jest.replaceProperty(Platform, 'OS', 'ios');
      const onLukket = jest.fn();
      const view = render(<EntitetPicker type="estate" onValg={jest.fn()} onClose={jest.fn()} onLukket={onLukket} />);
      fireEvent.press(view.getByText('Testgård'));
      view.UNSAFE_getByType(Modal).props.onDismiss();
      act(() => { jest.advanceTimersByTime(700); });
      expect(onLukket).toHaveBeenCalledTimes(1);
    } finally { jest.useRealTimers(); }
  });

  it('Android: ingen onDismiss; onLukket kaldes lige efter lukning', async () => {
    jest.replaceProperty(Platform, 'OS', 'android');
    const onLukket = jest.fn();
    const view = render(<EntitetPicker type="estate" onValg={jest.fn()} onClose={jest.fn()} onLukket={onLukket} />);
    expect(view.UNSAFE_getByType(Modal).props.onDismiss).toBeUndefined();
    fireEvent.press(view.getByText('Testgård'));
    await waitFor(() => expect(onLukket).toHaveBeenCalledTimes(1));
  });
});
