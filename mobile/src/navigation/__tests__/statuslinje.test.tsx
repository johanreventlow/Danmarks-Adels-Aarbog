import { render } from '@testing-library/react-native';
import type { ReactNode } from 'react';
import RootLayout from '../../app/_layout';

const mockStak = jest.fn();
jest.mock('expo-router', () => {
  const Stack = ({ children, ...props }: { children: ReactNode }) => { mockStak(props); return children; };
  Stack.Screen = () => null;
  return { Stack };
});
jest.mock('expo-splash-screen', () => ({
  preventAutoHideAsync: () => Promise.resolve(), hideAsync: () => Promise.resolve(),
}));
// Den rigtige tegner først børnene, når telefonens mål er kendt.
jest.mock('react-native-safe-area-context', () => ({ SafeAreaProvider: ({ children }: { children: ReactNode }) => children }));
jest.mock('../BogmaerkerProvider', () => ({ BogmaerkerProvider: ({ children }: { children: ReactNode }) => children }));
jest.mock('../../components/TextureOverlay', () => ({ TextureOverlay: () => null }));
jest.mock('../../theme/fonts', () => ({ useAppFonts: () => true }));
jest.mock('../../store/useStore', () => {
  const tilstand = { load: () => {}, hydrateMe: () => {}, hydrateAuth: () => {}, genhentVaaben: () => {} };
  return {
    lytPaaAuth: () => () => {},
    useStore: Object.assign((vaelg: (s: typeof tilstand) => unknown) => vaelg(tilstand), { getState: () => tilstand }),
  };
});

// iOS spørger skærmene, ikke <StatusBar>: uden en værdi her følger ur og batteri telefonens mørke tilstand og bliver
// hvide på appens lyse bund.
test('rodstakken giver alle skærme mørk skrift i statuslinjen', async () => {
  await render(<RootLayout />);
  expect(mockStak.mock.calls.at(-1)?.[0].screenOptions).toMatchObject({ statusBarStyle: 'dark' });
});
