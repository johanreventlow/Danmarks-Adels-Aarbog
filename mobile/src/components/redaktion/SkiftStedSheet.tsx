import { useEffect, useRef, useState } from 'react';
import { Modal, Pressable, ScrollView, TextInput, View } from 'react-native';
import { erRelativOrdlyd } from '@daa/core';
import { hentFaktaDetalje, soegSteder, stedHitEtiket, type StedHit } from '../../data/redaktionRead';
import { Colors } from '../../theme/tokens';
import { TastaturRamme } from '../TastaturRamme';
import { Body, Mono, Serif } from '../Typography';
import { pickerSheetStyles } from './pickerSheetStyles';
import { SheetButtons } from './SheetButtons';

// #775: skift ét faktums sted. Søg i stedregistret (land/region/relative henvisninger og det nuværende sted tilbydes ikke),
// vælg, og skriv evt. en navneform og en præcisering. Faktummets nuværende præcisering læses og sendes med, når der er en
// navneform (en detalje kræver en navneform; uden den forsvinder præciseringen, og det advares om). Ingen kilde kræves.
// Ét native Modal: arket lukker sig selv, når kalderen tager over med forhåndsvisningen (som RelTilfoejSheet).
export function SkiftStedSheet({ factId, stedId, stedNavn, label, onClose, onGem }: {
  factId: number;
  stedId: number | null;
  stedNavn: string | null;
  label: string;
  onClose: () => void;
  onGem: (tilId: string, navneform: string | null, detalje: string | null) => void;
}) {
  const [soeg, setSoeg] = useState('');
  const [hits, setHits] = useState<StedHit[]>([]);
  const [fejl, setFejl] = useState(false);
  const [valgt, setValgt] = useState<StedHit | null>(null);
  const [navneform, setNavneform] = useState(stedNavn && !erRelativOrdlyd(stedNavn) ? stedNavn : '');
  const [detalje, setDetalje] = useState('');
  // undefined = læses, null = ingen præcisering, string = præciseringen, 'fejl' = kunne ikke læses
  const [nu, setNu] = useState<string | null | undefined | 'fejl'>(undefined);
  const soegNr = useRef(0);

  useEffect(() => {
    let aktuel = true;
    hentFaktaDetalje(String(factId)).then(
      (d) => { if (aktuel) { setNu(d); setDetalje(d ?? ''); } },
      () => { if (aktuel) setNu('fejl'); },
    );
    return () => { aktuel = false; };
  }, [factId]);

  useEffect(() => {
    const q = soeg.trim();
    const nr = ++soegNr.current;
    setHits([]); // gamle hits må ikke kunne vælges, mens den nye søgning venter
    if (!q) { setFejl(false); return; }
    const timer = setTimeout(() => {
      soegSteder(q, stedId != null ? String(stedId) : null).then(
        (h) => { if (nr === soegNr.current) { setHits(h); setFejl(false); } },
        () => { if (nr === soegNr.current) { setHits([]); setFejl(true); } },
      );
    }, 250);
    return () => clearTimeout(timer);
  }, [soeg, stedId]);

  const nuLaest = nu !== undefined && nu !== 'fejl';
  const feltNavneform = navneform.trim() || null;
  const feltDetalje = feltNavneform ? detalje.trim() || null : null;
  const aendring = nuLaest && nu !== null && feltDetalje !== nu
    ? (feltDetalje === null ? `Præciseringen »${nu}« forsvinder.` : `Præciseringen ændres fra »${nu}« til »${feltDetalje}«.`)
    : null;

  return (
    <Modal visible transparent animationType="slide" onRequestClose={onClose}>
      <TastaturRamme>
        <Pressable style={pickerSheetStyles.backdrop} onPress={onClose} />
        <View style={pickerSheetStyles.sheet}>
          <Serif size={20} style={{ marginBottom: 4 }}>Vælg nyt sted</Serif>
          <Body size={13} color={Colors.inkMuted} style={{ marginBottom: 10 }}>
            {`${label}: ${stedNavn ? `nu ${stedNavn}` : 'intet sted nu'}. Ingen kilde kræves.`}
          </Body>
          {nuLaest && nu !== null ? <Body size={13} style={{ marginBottom: 6 }}>{`Præcisering: ${nu}`}</Body> : null}
          {nu === 'fejl' ? <Body size={13} color={Colors.danger} style={{ marginBottom: 6 }}>Præciseringen kunne ikke læses.</Body> : null}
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
          <TextInput style={[pickerSheetStyles.input, { marginTop: 8 }]} placeholder="Præcisering (valgfri)"
            placeholderTextColor={Colors.inkMuted} value={feltNavneform ? detalje : ''} editable={!!feltNavneform}
            onChangeText={setDetalje} />
          {aendring ? <Body size={13} color={Colors.danger} style={{ marginTop: 4 }}>{aendring}</Body> : null}
          <SheetButtons gemLabel="Skift sted" gemDisabled={!valgt || !nuLaest}
            onGem={() => { if (valgt && nuLaest) onGem(valgt.id, feltNavneform, feltDetalje); }} onClose={onClose} />
        </View>
      </TastaturRamme>
    </Modal>
  );
}
