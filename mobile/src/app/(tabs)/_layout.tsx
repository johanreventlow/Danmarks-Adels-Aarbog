import { Ionicons } from '@expo/vector-icons';
import { Tabs } from 'expo-router';
import { useCallback, useState } from 'react';
import type { ColorValue } from 'react-native';
import { BorgIcon } from '../../components/BorgIcon';
import { SkjoldIcon } from '../../components/SkjoldIcon';
import { AabnSlaegtArk, SlaegtArk } from '../../components/SlaegtArk';
import { Border, Colors, Fonts } from '../../theme/tokens';

type IconName = keyof typeof Ionicons.glyphMap;

function tabIcon(name: IconName) {
  return ({ color, size }: { color: ColorValue; size: number }) => (
    <Ionicons name={name} color={color as string} size={size} />
  );
}

export default function TabsLayout() {
  const [arkAabent, setArkAabent] = useState(false);
  const aabnArk = useCallback(() => setArkAabent(true), []);

  return (
    <AabnSlaegtArk.Provider value={aabnArk}>
      <Tabs
        screenOptions={{
          headerShown: false,
          tabBarActiveTintColor: Colors.bordeaux,
          tabBarInactiveTintColor: Colors.inkMuted,
          tabBarStyle: {
            height: 66,
            paddingTop: 8,
            paddingBottom: 10,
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
          options={{ title: 'Dit stamtræ', tabBarIcon: tabIcon('git-network-outline') }}
        />
        <Tabs.Screen name="kort-her" options={{ title: 'Kort', tabBarIcon: tabIcon('map-outline') }} />
        <Tabs.Screen name="soeg" options={{ title: 'Søg', tabBarIcon: tabIcon('search-outline') }} />
      </Tabs>
      <SlaegtArk visible={arkAabent} onClose={() => setArkAabent(false)} />
    </AabnSlaegtArk.Provider>
  );
}
