import { useState } from 'react';
import { Pressable, View } from 'react-native';
import { TopBar } from './TopBar';
import { Body, BtnLabel } from './Typography';
import { Colors } from '../theme/tokens';

// Fuld-skærm centreret besked (henter/fejl/ikke-fundet) — delt af redaktions-skærmene der
// tidligere hver havde deres egen kopi (person-editor, entitetsliste, objekt-materiale).
// onProevIgen: en fejlet hentning må ikke være en blindgyde.
export function CenterMsg({ title, children, showBack, onProevIgen }: {
  title: string; children: string; showBack?: boolean; onProevIgen?: () => unknown;
}) {
  const [henter, setHenter] = useState(false);
  // Et løfte holder »Henter …«, til hentningen er færdig (R39-13).
  const proevIgen = async () => {
    setHenter(true);
    try { await onProevIgen?.(); } finally { setHenter(false); }
  };
  return (
    <View style={{ flex: 1, backgroundColor: Colors.surfaceGround }}>
      <TopBar title={title} showBack={showBack} />
      <Body color={Colors.inkMuted} style={{ padding: 24 }}>{children}</Body>
      {onProevIgen ? (
        <Pressable onPress={() => { void proevIgen(); }} disabled={henter} accessibilityRole="button" accessibilityState={{ busy: henter }} hitSlop={8} style={{ paddingHorizontal: 24, alignSelf: 'flex-start' }}>
          <BtnLabel size={13} color={Colors.bordeaux}>{henter ? 'Henter …' : 'Prøv igen'}</BtnLabel>
        </Pressable>
      ) : null}
    </View>
  );
}
