import { Ionicons } from '@expo/vector-icons';
import { Tabs } from 'expo-router';
import { useCallback, useState } from 'react';
import type { ColorValue } from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import { BorgIcon } from '../../components/BorgIcon';
import { MenuDrawer } from '../../components/MenuDrawer';
import { SkjoldIcon } from '../../components/SkjoldIcon';
import { AabnSlaegtArk, SlaegtArk } from '../../components/SlaegtArk';
import { AabnMenu } from '../../components/TabTopBar';
import { TraeIcon } from '../../components/TraeIcon';
import { Border, Colors, Fonts } from '../../theme/tokens';

type IconName = keyof typeof Ionicons.glyphMap;

function tabIcon(name: IconName) {
  return ({ color, size }: { color: ColorValue; size: number }) => (
    <Ionicons name={name} color={color as string} size={size} />
  );
}

const FANEBJAELKE = 49;

export default function TabsLayout() {
  const { bottom } = useSafeAreaInsets();
  // Uden sikkerhedsfelt (fx Android med knapper) får teksten stadig lidt luft.
  const bundLuft = Math.max(bottom, 8);
  const [arkAabent, setArkAabent] = useState(false);
  const aabnArk = useCallback(() => setArkAabent(true), []);
  const [menuAaben, setMenuAaben] = useState(false);
  const aabnMenu = useCallback(() => setMenuAaben(true), []);

  return (
    <AabnSlaegtArk.Provider value={aabnArk}>
      <AabnMenu.Provider value={aabnMenu}>
        <Tabs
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
            options={{ title: 'Slægterne', tabBarIcon: SkjoldIcon }}
            listeners={{ tabPress: (event) => { event.preventDefault(); aabnArk(); } }}
          />
          <Tabs.Screen
            name="dit-stamtrae"
            options={{ title: 'Dit stamtræ', tabBarIcon: TraeIcon }}
          />
          <Tabs.Screen name="kort-her" options={{ title: 'Kort', tabBarIcon: tabIcon('map-outline') }} />
          <Tabs.Screen name="soeg" options={{ title: 'Søg', tabBarIcon: tabIcon('search-outline') }} />
        </Tabs>
        <SlaegtArk visible={arkAabent} onClose={() => setArkAabent(false)} />
        <MenuDrawer visible={menuAaben} onClose={() => setMenuAaben(false)} />
      </AabnMenu.Provider>
    </AabnSlaegtArk.Provider>
  );
}
