import { useEffect, useState } from 'react';
import { Modal, Pressable, ScrollView, TextInput, View } from 'react-native';
import { erRelativOrdlyd } from '@daa/core';
import { soegSteder, stedHitEtiket, type StedHit } from '../../data/redaktionRead';
import { Colors } from '../../theme/tokens';
import { TastaturRamme } from '../TastaturRamme';
import { Body, Mono, Serif } from '../Typography';
import { pickerSheetStyles } from './pickerSheetStyles';
import { SheetButtons } from './SheetButtons';

// #775: skift ét faktums sted. Søg i stedregistret (land/region/relative henvisninger og det nuværende sted tilbydes ikke),
// vælg, og skriv evt. en navneform. Ingen kilde kræves. Ét native Modal: arket lukker sig selv, når kalderen tager over
// med forhåndsvisningen (samme mønster som RelTilfoejSheet).
export function SkiftStedSheet({ stedId, stedNavn, label, onClose, onGem }: {
  stedId: number | null;
  stedNavn: string | null;
  label: string;
  onClose: () => void;
  onGem: (tilId: string, navneform: string | null) => void;
}) {
  const [soeg, setSoeg] = useState('');
  const [hits, setHits] = useState<StedHit[]>([]);
  const [fejl, setFejl] = useState(false);
  const [valgt, setValgt] = useState<StedHit | null>(null);
  const [navneform, setNavneform] = useState(stedNavn && !erRelativOrdlyd(stedNavn) ? stedNavn : '');

  useEffect(() => {
    const q = soeg.trim();
    if (!q) { setHits([]); setFejl(false); return; }
    let aktuel = true;
    const timer = setTimeout(() => {
      soegSteder(q, stedId != null ? String(stedId) : null).then(
        (h) => { if (aktuel) { setHits(h); setFejl(false); } },
        () => { if (aktuel) { setHits([]); setFejl(true); } },
      );
    }, 250);
    return () => { aktuel = false; clearTimeout(timer); };
  }, [soeg, stedId]);

  return (
    <Modal visible transparent animationType="slide" onRequestClose={onClose}>
      <TastaturRamme>
        <Pressable style={pickerSheetStyles.backdrop} onPress={onClose} />
        <View style={pickerSheetStyles.sheet}>
          <Serif size={20} style={{ marginBottom: 4 }}>Vælg nyt sted</Serif>
          <Body size={13} color={Colors.inkMuted} style={{ marginBottom: 10 }}>
            {`${label}: ${stedNavn ? `nu ${stedNavn}` : 'intet sted nu'}. Ingen kilde kræves.`}
          </Body>
          {valgt ? (
            <Pressable onPress={() => setValgt(null)} style={{ marginBottom: 8 }}>
              <Body size={14}>{`Valgt: ${stedHitEtiket(valgt)}`}</Body>
              <Mono size={9} color={Colors.bordeaux}>Ryd valg</Mono>
            </Pressable>
          ) : null}
          <TextInput style={pickerSheetStyles.input} placeholder="Søg på stednavn" placeholderTextColor={Colors.inkMuted}
            value={soeg} onChangeText={setSoeg} autoFocus />
          {fejl ? <Body size={13} color={Colors.danger} style={{ marginBottom: 6 }}>Stedlisten kunne ikke hentes.</Body> : null}
          {!valgt ? (
            <ScrollView style={{ maxHeight: 220 }} keyboardShouldPersistTaps="handled">
              {hits.map((h) => (
                <Pressable key={h.id} style={pickerSheetStyles.row} onPress={() => setValgt(h)}>
                  <Body size={14}>{stedHitEtiket(h)}</Body>
                </Pressable>
              ))}
            </ScrollView>
          ) : null}
          <TextInput style={[pickerSheetStyles.input, { marginTop: 8 }]} placeholder="Navneform (valgfri)"
            placeholderTextColor={Colors.inkMuted} value={navneform} onChangeText={setNavneform} />
          <Body size={12} color={Colors.inkMuted}>
            Navneformen er stedtekst og kan blive vist offentligt — skriv aldrig noget om en person her.
          </Body>
          <SheetButtons gemLabel="Skift sted" gemDisabled={!valgt}
            onGem={() => { if (valgt) onGem(valgt.id, navneform.trim() || null); }} onClose={onClose} />
        </View>
      </TastaturRamme>
    </Modal>
  );
}
