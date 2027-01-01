// Fejlgrænser (#860, R39-11): en fejl i ét afsnit eller én skærm må ikke fjerne resten af appen og dermed ugemt tekst.
// SkaermGraense lægges om hver skærm med navigatorens `screenLayout`; SektionGraense om et afsnit på en skærm. En
// fejlgrænse fanger kun fejl i komponenter under sig, så et afsnit, der er skrevet direkte i skærmen, gives som `tegn`.
import { router } from 'expo-router';
import React, { type ErrorInfo, type ReactNode } from 'react';
import { Pressable, StyleSheet, View } from 'react-native';
import { meldFejl } from '../lib/fejlmelding';
import { Border, Colors, Radius } from '../theme/tokens';
import { Body, BtnLabel, Serif } from './Typography';

type Props = { navn: string; rute?: string; visning: (proevIgen: () => void) => ReactNode; tegn?: () => ReactNode; children?: ReactNode };

const Tegn = ({ tegn }: { tegn: () => ReactNode }) => <>{tegn()}</>;

class Graense extends React.Component<Props, { fejl: boolean }> {
  state = { fejl: false };
  static getDerivedStateFromError() { return { fejl: true }; }
  componentDidCatch(error: Error, info: ErrorInfo) {
    console.error(`[fejlgraense] ${this.props.navn}`, error, info.componentStack);
    meldFejl(this.props.rute ? 'side' : 'panel', this.props.rute ?? '', error);
  }
  render() {
    if (this.state.fejl) return this.props.visning(() => this.setState({ fejl: false }));
    return this.props.tegn ? <Tegn tegn={this.props.tegn} /> : this.props.children;
  }
}

function Knap({ tekst, onPress }: { tekst: string; onPress: () => void }) {
  return (
    <Pressable accessibilityRole="button" onPress={onPress} hitSlop={8}>
      <BtnLabel size={13} color={Colors.bordeaux}>{tekst}</BtnLabel>
    </Pressable>
  );
}

type Nav = { canGoBack(): boolean; goBack(): void };
/** Hele skærmen er væk; de andre skærme i stakken står der stadig. Bruges også af rod-layoutet. */
export function SkaermFejl({ onProevIgen, nav }: { onProevIgen: () => void; nav?: Nav }) {
  // Om der er noget at gå tilbage til, afgøres først ved trykket: fejler skærmen, idet den åbnes, kender navigationen
  // den endnu ikke. Er der intet, går vejen til forsiden, og er det den, der fejlede, prøves den igen.
  const tilbage = () => { if (nav?.canGoBack()) nav.goBack(); else { router.replace('/'); onProevIgen(); } };
  return (
    <View accessibilityRole="alert" style={s.skaerm}>
      <Serif size={22} style={s.midt}>Skærmen kunne ikke vises</Serif>
      <Body color={Colors.inkMuted} style={s.midt}>{nav ? 'Der opstod en uventet fejl. Resten af appen virker stadig.' : 'Der opstod en uventet fejl. Hjælper det ikke at prøve igen, så luk appen, og åbn den igen.'}</Body>
      <Pressable accessibilityRole="button" onPress={onProevIgen} style={s.primaer}>
        <BtnLabel color={Colors.inkOnInverse}>Prøv igen</BtnLabel>
      </Pressable>
      {nav ? <Knap tekst="Tilbage" onPress={tilbage} /> : null}
    </View>
  );
}

type LayoutArgs = { route: { name: string }; navigation: unknown; children: React.ReactElement };
/** Giv den til `screenLayout` på enhver Stack og Tabs. */
export function skaermLayout({ route, navigation, children }: LayoutArgs) {
  return (
    <Graense navn={route.name} rute={route.name}
      visning={(igen) => <SkaermFejl onProevIgen={igen} nav={navigation as Nav} />}>
      {children}
    </Graense>
  );
}

/** `onLuk`: afsnittet er et ark uden plads på skærmen; beskeden lægges nederst, og »Luk« lukker det ark, der fejlede.
 *  `skriver`: arket gemmer selv. Et nyt forsøg kunne gemme to gange, så der tilbydes kun »Luk«. */
export function SektionGraense({ navn, onLuk, skriver, tegn, children }: { navn: string; onLuk?: () => void; skriver?: boolean; tegn?: () => ReactNode; children?: ReactNode }) {
  return (
    <Graense navn={navn} tegn={tegn} visning={(igen) => (
      <View accessibilityRole="alert" style={[s.sektion, onLuk && s.ark]}>
        <Body size={13}>»{navn}« kunne ikke vises. {skriver ? 'Var du ved at gemme, så kontrollér, om ændringen er gemt.' : 'Resten af skærmen virker stadig.'}</Body>
        <View style={s.knapper}>
          {skriver ? null : <Knap tekst="Prøv igen" onPress={igen} />}
          {onLuk ? <Knap tekst="Luk" onPress={() => { onLuk(); igen(); }} /> : null}
        </View>
      </View>
    )}>{children}</Graense>
  );
}

const s = StyleSheet.create({
  skaerm: { flex: 1, backgroundColor: Colors.surfaceGround, alignItems: 'center', justifyContent: 'center', padding: 32, gap: 12 },
  midt: { textAlign: 'center' },
  primaer: { marginVertical: 12, backgroundColor: Colors.bordeaux, borderRadius: Radius.field, paddingVertical: 12, paddingHorizontal: 24 },
  sektion: { borderWidth: 1, borderColor: Colors.danger, borderRadius: Radius.field, backgroundColor: Colors.surfaceRaised, padding: 12, marginVertical: 8, gap: 10 },
  ark: { position: 'absolute', left: 16, right: 16, bottom: 32, borderColor: Border.medium },
  knapper: { flexDirection: 'row', gap: 20 },
});
