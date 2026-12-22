import { Ionicons } from '@expo/vector-icons';
import { useRouter, type Href } from 'expo-router';
import { useEffect, useState } from 'react';
import { Modal, Pressable, ScrollView, StyleSheet, useWindowDimensions, View } from 'react-native';
import Animated, { useAnimatedStyle, useSharedValue, withTiming } from 'react-native-reanimated';
import { HENTFEJL_TITEL } from '@/components/HentFejl';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import appConfig from '../../app.json';
import { selectMeBeskrivelse } from '../data/ditStamtrae';
import { useFaellesBogmaerker } from '../navigation/BogmaerkerProvider';
import { useStore } from '../store/useStore';
import { Border, Colors, Motion, NavigationSize, Space, Type } from '../theme/tokens';
import { InitialBadge } from './InitialBadge';
import { Body, BtnLabel, Kicker, Mono, Serif } from './Typography';

export function MenuDrawer({ visible, onClose }: { visible: boolean; onClose: () => void }) {
  const insets = useSafeAreaInsets();
  const router = useRouter();
  const { width } = useWindowDimensions();
  const drawerWidth = Math.min(width - Space[5], NavigationSize.drawerWidth);
  const session = useStore((s) => s.session);
  const rolle = useStore((s) => s.rolle);
  const doSignOut = useStore((s) => s.doSignOut);
  const mig = useStore(selectMeBeskrivelse);
  const hentFejlet = useStore((s) => s.status === 'error');
  const { count } = useFaellesBogmaerker();
  const [loggerUd, setLoggerUd] = useState(false);
  const [logudFejl, setLogudFejl] = useState(false);
  const redaktoer = session && rolle === 'redaktion';
  const metadata = session?.user?.user_metadata;
  const profilnavn = [metadata?.full_name, metadata?.name]
    .find((navn): navn is string => typeof navn === 'string' && navn.trim() !== '')?.trim();
  const navn = profilnavn ?? session?.user?.email;
  const navne = profilnavn?.split(/\s+/);
  const initialer = navne && navne.length > 1
    ? (navne[0][0] + navne[navne.length - 1][0]).toLocaleUpperCase('da-DK')
    : undefined;

  const prog = useSharedValue(0);
  useEffect(() => {
    prog.value = withTiming(visible ? 1 : 0, { duration: Motion.drawerDuration });
  }, [visible, prog]);
  const scrimStyle = useAnimatedStyle(() => ({ opacity: prog.value }));
  const drawerStyle = useAnimatedStyle(() => ({ transform: [{ translateX: (prog.value - 1) * drawerWidth }] }));

  const go = (href: Href) => {
    onClose();
    router.push(href);
  };

  const logUd = async () => {
    setLoggerUd(true);
    setLogudFejl(false);
    try {
      await doSignOut();
      onClose();
    } catch {
      setLogudFejl(true);
    } finally {
      setLoggerUd(false);
    }
  };

  return (
    <Modal visible={visible} transparent animationType="none" onRequestClose={onClose}>
      <Animated.View style={[styles.scrim, scrimStyle]}>
        <Pressable accessible={false} style={styles.fill} onPress={onClose} />
      </Animated.View>

      <Animated.View accessibilityViewIsModal style={[styles.drawer, { width: drawerWidth }, drawerStyle]}>
        <ScrollView
          contentContainerStyle={[styles.content, { paddingTop: insets.top, paddingBottom: insets.bottom + Space[4] }]}>
          <View style={styles.heading}>
            <Kicker accessibilityRole="header" color={Colors.goldInk} style={styles.label}>MIN SIDE</Kicker>
            <Pressable accessibilityRole="button" accessibilityLabel="Luk menu" onPress={onClose} style={styles.close}>
              <Ionicons name="close-outline" size={NavigationSize.smallCrest} color={Colors.ink} />
            </Pressable>
          </View>
          {session ? (
            <View style={styles.profile}>
              <InitialBadge name={navn ?? ''} initials={initialer} size={NavigationSize.pressTarget} />
              <View style={styles.fill}>
                <Serif size={Type.name.fontSize}>{navn ?? 'Logget ind'}</Serif>
                <Body>{redaktoer ? 'Redaktør' : 'Medlem'}</Body>
              </View>
            </View>
          ) : (
            <Pressable accessibilityRole="link" onPress={() => go('/min-side')} style={styles.login}>
              <BtnLabel color={Colors.bordeaux}>Log ind</BtnLabel>
            </Pressable>
          )}

          <MenuLink title="Er vi i familie?" onPress={() => go('/slaegtskab')} />
          <MenuLink title="Bogmærker" count={count} onPress={() => go('/min-side/bogmaerker')} />
          <MenuLink
            title="Det er mig"
            subtitle={hentFejlet ? HENTFEJL_TITEL : mig ?? 'Vælg hvem du er i Aarbogen'}
            onPress={() => go('/min-side')}
          />
          {redaktoer && <MenuLink title="Redaktionen" onPress={() => go('/redaktion')} />}

          {__DEV__ && <MenuLink title="Årbogsfoto-prøve (udvikler)" onPress={() => go('/dev/aarbogsfoto')} />}

          <View style={styles.footer}>
            {session && (
              <Pressable accessibilityRole="button" disabled={loggerUd} onPress={logUd} style={styles.login}>
                <BtnLabel color={Colors.bordeaux}>Log ud</BtnLabel>
              </Pressable>
            )}
            {session && logudFejl && <Body accessibilityRole="alert" color={Colors.danger}>Kunne ikke logge ud. Prøv igen.</Body>}
            <Mono style={styles.label}>version {appConfig.expo.version}</Mono>
          </View>
        </ScrollView>
      </Animated.View>
    </Modal>
  );
}

function MenuLink({ title, subtitle, count, onPress }: {
  title: string;
  subtitle?: string;
  count?: number;
  onPress: () => void;
}) {
  return (
    <Pressable
      accessibilityRole="link"
      accessibilityLabel={count === undefined ? title : `${title}, ${count} gemt`}
      accessibilityHint={subtitle}
      onPress={onPress}
      style={styles.row}>
      <View style={styles.fill}>
        <Serif size={Type.name.fontSize}>{title}</Serif>
        {subtitle && <Body size={Type.ui.fontSize} style={styles.subtitle}>{subtitle}</Body>}
      </View>
      {count !== undefined && <Mono>{count}</Mono>}
      <Serif size={Type.name.fontSize} color={Colors.inkMuted}>›</Serif>
    </Pressable>
  );
}

const styles = StyleSheet.create({
  fill: { flex: 1 },
  scrim: { ...StyleSheet.absoluteFill, backgroundColor: Colors.scrim },
  drawer: {
    position: 'absolute', top: 0, bottom: 0, left: 0, backgroundColor: Colors.surfaceGround,
    borderRightWidth: StyleSheet.hairlineWidth, borderRightColor: Border.light,
  },
  content: { flexGrow: 1, paddingHorizontal: Space[5] },
  heading: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between' },
  label: { fontSize: Type.label.fontSize },
  close: {
    minWidth: NavigationSize.pressTarget, minHeight: NavigationSize.pressTarget,
    alignItems: 'center', justifyContent: 'center',
  },
  profile: { flexDirection: 'row', alignItems: 'center', gap: Space[3], marginBottom: Space[3] },
  login: { minHeight: NavigationSize.pressTarget, justifyContent: 'center' },
  row: {
    minHeight: NavigationSize.menuRow, flexDirection: 'row', alignItems: 'center',
    gap: Space[2], paddingVertical: Space[2],
  },
  subtitle: { fontSize: Type.ui.fontSize, lineHeight: Type.ui.lineHeight },
  footer: { marginTop: 'auto', borderTopWidth: StyleSheet.hairlineWidth, borderTopColor: Border.light, paddingTop: Space[3] },
});
