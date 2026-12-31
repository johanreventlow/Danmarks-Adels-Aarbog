// Person- og godssidens kort må ikke blive tomt og forblive det (R39-44).
import { act, fireEvent, render, screen } from '@testing-library/react-native';
import type { WebViewProps } from 'react-native-webview';

let mockWebView: WebViewProps;
const mockMount = jest.fn();
jest.mock('react-native-webview', () => ({
  WebView: (props: WebViewProps) => {
    const { useEffect } = jest.requireActual<typeof import('react')>('react');
    mockWebView = props;
    useEffect(() => { mockMount(); }, []);
    return null;
  },
}));

import { GeoMap } from '../GeoMap';

const besked = (v: unknown) => act(() => {
  mockWebView.onMessage?.({ nativeEvent: { data: JSON.stringify(v) } } as never);
});
const FEJL = 'Kortet kunne ikke indlæses';

beforeEach(() => { jest.useFakeTimers(); mockMount.mockClear(); });
afterEach(() => { jest.useRealTimers(); });

test('melder kortet sig ikke, vises en fejl, og »Prøv igen« henter kortet forfra', async () => {
  const onFejl = jest.fn();
  await render(<GeoMap points={[]} onFejl={onFejl} />);
  await act(async () => { jest.advanceTimersByTime(15_000); });
  expect(screen.getByText(FEJL)).toBeTruthy();
  expect(onFejl).toHaveBeenLastCalledWith(true);
  await fireEvent.press(screen.getByText('Prøv igen'));
  expect(screen.queryByText(FEJL)).toBeNull();
  expect(onFejl).toHaveBeenLastCalledWith(false);
  expect(mockMount).toHaveBeenCalledTimes(2);
});

test('et kort, der melder klar, får ingen fejl, og »klar« er ikke et tryk på et punkt', async () => {
  const onPointPress = jest.fn();
  await render(<GeoMap points={[]} onPointPress={onPointPress} />);
  await besked('klar');
  await act(async () => { jest.advanceTimersByTime(60_000); });
  expect(screen.queryByText(FEJL)).toBeNull();
  expect(onPointPress).not.toHaveBeenCalled();
  await besked({ lat: 1, lon: 2 });
  expect(onPointPress).toHaveBeenCalledWith({ lat: 1, lon: 2 });
});

test('lukker telefonen kortet i baggrunden, bygges det igen', async () => {
  await render(<GeoMap points={[]} />);
  await besked('klar');
  await act(async () => { mockWebView.onContentProcessDidTerminate?.({} as never); });
  expect(mockMount).toHaveBeenCalledTimes(2);
});
