// Materialets »Vælg eksisterende billede«: knyt et allerede uploadet billede til subjektet (person,
// gods, våben eller linje) i stedet for at uploade det igen. Samme skrivning (tilknytMedia) som
// »Tilknyt« fra billedets egen side; udvælgelsen er delt med web (@daa/core).
import { useEffect, useMemo, useState } from 'react';
import { Modal, Pressable, ScrollView, StyleSheet, TextInput, View } from 'react-native';
import { eksisterendeMedierTilValg, foretrukketMedieSlags, mediaSlagsLabel } from '@daa/core';
import { fetchMediaBibliotek, type MediaBibliotekPost } from '../../data/redaktionRead';
import type { Change } from '../../data/redaktionWrite';
import { useMediaAndThumbUris } from '../../lib/media';
import { Colors } from '../../theme/tokens';
import { SignedImage } from '../SignedImage';
import { Body, Mono, Serif } from '../Typography';
import { pickerSheetStyles } from './pickerSheetStyles';

export function VaelgEksisterendeMedieSheet({ maalType, maalId, harAllerede, onVaelg, onClose }: {
  maalType: 'person' | 'estate' | 'coat_of_arms' | 'lineage';
  maalId: string;
  harAllerede: readonly string[];
  onVaelg: (change: Change) => void;
  onClose: () => void;
}) {
  const [alle, setAlle] = useState<MediaBibliotekPost[]>([]);
  const [status, setStatus] = useState<'loading' | 'ready' | 'error'>('loading');
  const [query, setQuery] = useState('');

  useEffect(() => {
    let aktiv = true;
    fetchMediaBibliotek()
      .then((rows) => { if (aktiv) { setAlle(rows); setStatus('ready'); } })
      .catch(() => { if (aktiv) setStatus('error'); });
    return () => { aktiv = false; };
  }, []);

  const udelukkede = useMemo(() => new Set(harAllerede), [harAllerede]);
  const synlige = useMemo(
    () => eksisterendeMedierTilValg(alle, udelukkede, query, foretrukketMedieSlags(maalType)),
    [alle, udelukkede, query, maalType],
  );
  // Signér kun miniaturerne for de viste billeder (højst 60), ikke hele biblioteket.
  const { thumbUris } = useMediaAndThumbUris(
    synlige.map((m) => ({ id: m.id, storage_path: null, thumb_storage_path: m.thumbStoragePath ?? m.storagePath })),
    (m) => m.thumb_storage_path,
  );

  return <Modal visible transparent animationType="slide" onRequestClose={onClose}>
    <Pressable style={pickerSheetStyles.backdrop} onPress={onClose} />
    <View style={pickerSheetStyles.sheet}>
      <Serif size={20} style={{ marginBottom: 10 }}>Vælg eksisterende billede</Serif>
      <TextInput style={pickerSheetStyles.input} placeholder="Søg i titel, kunstner eller motiv…" placeholderTextColor={Colors.inkMuted}
        value={query} onChangeText={setQuery} autoCorrect={false} />
      <ScrollView style={{ maxHeight: 420 }} keyboardShouldPersistTaps="handled">
        {status === 'loading' ? <Body color={Colors.inkMuted} style={{ padding: 12 }}>Henter billeder…</Body> : null}
        {status === 'error' ? <Body color={Colors.danger} style={{ padding: 12 }}>Kunne ikke hente billederne.</Body> : null}
        {status === 'ready' && !synlige.length ? <Body color={Colors.inkMuted} style={{ padding: 12 }}>Ingen træffere.</Body> : null}
        <View style={styles.grid}>
          {synlige.map((m) => (
            <Pressable key={m.id} testID={`vaelg-eksisterende-${m.id}`} style={styles.cell} onPress={() => onVaelg({
              art: 'tilknytMedia', subjektType: 'media', subjektId: m.id, mediaId: m.id,
              payload: { maalType, maalId },
            })}>
              {thumbUris[m.id]
                ? <SignedImage uri={thumbUris[m.id]} style={styles.thumb} contentFit="cover" />
                : <View style={styles.thumb} />}
              <Body size={10} numberOfLines={1}>{m.titel || '(uden titel)'}</Body>
              <Mono size={8} color={Colors.inkMuted}>{mediaSlagsLabel(m.slags)}</Mono>
            </Pressable>
          ))}
        </View>
      </ScrollView>
    </View>
  </Modal>;
}

const styles = StyleSheet.create({
  grid: { flexDirection: 'row', flexWrap: 'wrap', gap: 10 },
  cell: { width: 96 },
  thumb: { width: 96, height: 96, borderRadius: 8, backgroundColor: Colors.surfaceSunken, marginBottom: 2 },
});
