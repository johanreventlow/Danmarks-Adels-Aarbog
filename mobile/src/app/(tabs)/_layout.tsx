import { Ionicons } from '@expo/vector-icons';
import { Tabs } from 'expo-router';
import { useCallback, useRef, useState } from 'react';
import type { ColorValue } from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import { BorgIcon } from '../../components/BorgIcon';
import { SektionGraense, skaermLayout } from '../../components/Fejlgraense';
import { MenuDrawer } from '../../components/MenuDrawer';
import { SkjoldIcon } from '../../components/SkjoldIcon';
import { AabnSlaegtArk, SlaegtArk } from '../../components/SlaegtArk';
import { AabnMenu } from '../../components/TabTopBar';
import { TraeIcon } from '../../components/TraeIcon';
import { useStore, type TraeNoegle } from '../../store/useStore';
import { Border, Colors, Fonts } from '../../theme/tokens';

type IconName = keyof typeof Ionicons.glyphMap;

function tabIcon(name: IconName) {
  return ({ color, size }: { color: ColorValue; size: number }) => (
    <Ionicons name={name} color={color as string} size={size} />
  );
}

const FANEBJAELKE = 49;

type Rute = { name: string; state?: { index?: number; routes: readonly Rute[] } };
type Fane = { key: string; trae: TraeNoegle | null };

function valgtUnderRute(rute: Rute): string {
  const under = rute.state;
  const valgt = under?.routes[under.index ?? under.routes.length - 1];
  return valgt ? valgtUnderRute(valgt) : rute.name;
}

export default function TabsLayout() {
  const { bottom } = useSafeAreaInsets();
  // Uden sikkerhedsfelt (fx Android med knapper) får teksten stadig lidt luft.
  const bundLuft = Math.max(bottom, 8);
  const forrigeFane = useRef<Fane | null>(null);
  const [arkAabent, setArkAabent] = useState(false);
  const aabnArk = useCallback(() => setArkAabent(true), []);
  const [menuAaben, setMenuAaben] = useState(false);
  const aabnMenu = useCallback(() => setMenuAaben(true), []);

  return (
    <AabnSlaegtArk.Provider value={aabnArk}>
      <AabnMenu.Provider value={aabnMenu}>
        <Tabs
          screenLayout={skaermLayout}
          screenListeners={{
            state: ({ data: { state } }) => {
              const valgt = state.routes[state.index];
              const trae = valgt.name === 'dit-stamtrae' ? 'dit'
                : valgt.name === '(slaegter)' && valgtUnderRute(valgt) === 'stamtrae' ? 'slaegt' : null;
              const foer = forrigeFane.current;
              forrigeFane.current = { key: valgt.key, trae };
              // Rodstakkens profil ændrer ikke tab-navigatorens valgte rute.
              if (foer?.trae && foer.key !== valgt.key) useStore.getState().forladTrae(foer.trae);
            },
          }}
          screenOptions={{
            headerShown: false,
            // Fanernes skærme arver ellers navigationens standardbaggrund (lysegrå), som skinner igennem
            // på skærme uden egen baggrund (Dit stamtræ, Kort) — rodstakken har allerede papirfarven.
            sceneStyle: { backgroundColor: Colors.surfaceGround },
            tabBarActiveTintColor: Colors.bordeaux,
            tabBarInactiveTintColor: Colors.inkMuted,
            // Apples fanebjælke: 49 pt plus telefonens sikkerhedsfelt under den (hjem-stregen og de runde
            // hjørner). En fast højde overskrev feltet, så de yderste ikoner sad klemt i hjørnerne.
            tabBarStyle: {
              height: FANEBJAELKE + bundLuft,
              paddingTop: 6,
              paddingBottom: bundLuft,
              backgroundColor: Colors.surfaceRaised,
              borderTopColor: Border.light,
            },
            tabBarLabelStyle: {
              // Designets tabbar-label: Hanken Grotesk 600 (ikoner er vores tilføjelse, beholdt).
              fontFamily: Fonts.sansSemi,
              fontSize: 11,
              letterSpacing: 0.1,
            },
          }}>
          <Tabs.Screen name="index" options={{ title: 'Hjem', tabBarIcon: BorgIcon }} />
          <Tabs.Screen
            name="(slaegter)"
            options={{ title: 'Slægter', tabBarIcon: SkjoldIcon }}
            listeners={{ tabPress: (event) => { event.preventDefault(); aabnArk(); } }}
          />
          <Tabs.Screen
            name="dit-stamtrae"
            options={{ title: 'Dit stamtræ', tabBarIcon: TraeIcon }}
            listeners={({ navigation }) => ({
              tabPress: () => {
                if (!navigation.isFocused()) return;
                const state = useStore.getState();
                state.setVisning('familie', 'dit');
                state.setDitSammenlignAaben(false);
              },
            })}
          />
          <Tabs.Screen name="kort-her" options={{ title: 'Kort', tabBarIcon: tabIcon('map-outline') }} />
          <Tabs.Screen name="soeg" options={{ title: 'Søg', tabBarIcon: tabIcon('search-outline') }} />
        </Tabs>
        <SektionGraense navn="Slægter" onLuk={() => setArkAabent(false)}>
          <SlaegtArk visible={arkAabent} onClose={() => setArkAabent(false)} />
        </SektionGraense>
        <SektionGraense navn="Menuen" onLuk={() => setMenuAaben(false)}>
          <MenuDrawer visible={menuAaben} onClose={() => setMenuAaben(false)} />
        </SektionGraense>
      </AabnMenu.Provider>
    </AabnSlaegtArk.Provider>
  );
}
