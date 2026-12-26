// Slægts/linje-narrativ-editor — redigerings-skærm (billeder-i-narrativer 2026-07-05, Slice C3).
// subjektType 'slaegt' (fast sentinel) eller 'lineage' (rigtig lineage.id, sat af slaegt.tsx).
// Genbruger NarrativEditor uændret (samme komponent som person-editoren) + den delte
// MaterialeSektion (samme komponent som entitet/materiale.tsx) KUN for linjer — "Generelt" er en
// sentinel uden egen billed-samling, jf. schema-noten i plan-doc'et.
import { useLocalSearchParams } from 'expo-router';
import { linjerTilTekst } from '@daa/core';
import { useEffect, useState } from 'react';
import { ScrollView, View } from 'react-native';
import { TopBar } from '../../../components/TopBar';
import { CenterMsg } from '../../../components/CenterMsg';
import { Mono, Serif } from '../../../components/Typography';
import { NarrativEditor } from '../../../components/redaktion/NarrativEditor';
import { MaterialeSektion } from '../../../components/redaktion/MaterialeSektion';
import { useMediaAndThumbUris } from '../../../lib/media';
import { fetchLineages, type LineageRow, type PersonMedia } from '../../../data/redaktionRead';
import { useStore } from '../../../store/useStore';
import { Colors } from '../../../theme/tokens';

export default function SlaegtNarrativ() {
  const { subjektType, subjektId, navn } = useLocalSearchParams<{ subjektType: string; subjektId: string; navn?: string }>();
  const rolle = useStore((s) => s.rolle);
  const erLinje = subjektType === 'lineage';
  const brugerId = useStore((s) => s.session?.user?.id);

  // En linjetekst er offentlig med det samme: også på en direkte adresse kun i en udgivet slægt (som listen, slaegt.tsx).
  const slaegter = useStore((s) => s.slaegter);
  const slaegterFejl = useStore((s) => s.slaegterFejl);
  const [linjer, setLinjer] = useState<LineageRow[] | 'fejl' | null>(null);
  const [forsoeg, setForsoeg] = useState(0);
  useEffect(() => {
    if (!erLinje || rolle !== 'redaktion') return;
    let aktiv = true;
    fetchLineages().then((l) => { if (aktiv) setLinjer(l); }, () => { if (aktiv) setLinjer('fejl'); });
    return () => { aktiv = false; };
  }, [erLinje, rolle, forsoeg]);
  const maaRettes = !erLinje || (Array.isArray(linjer) && linjerTilTekst(linjer, slaegter).some((l) => l.id === subjektId));
  // Er teksten først åbnet, bliver den åben, mens slægterne hentes igen, så det ugemte ikke går tabt.
  const post = `${brugerId}:${subjektType}:${subjektId}`;
  const [aabnet, setAabnet] = useState<string | null>(null);
  useEffect(() => { if (maaRettes) setAabnet(post); }, [maaRettes, post]);

  // Spejler MaterialeSektions media-liste — NarrativEditors billed-picker skal vise DENNE
  // subjekts egne billeder, uden at duplikere MaterialeSektions fetch/refresh-logik.
  const [media, setMedia] = useState<PersonMedia[]>([]);
  const { thumbUris: mediaThumbUris } = useMediaAndThumbUris(
    media.map((m) => ({ id: m.id, storage_path: m.storagePath, thumb_storage_path: m.thumbStoragePath })),
    (m) => m.thumb_storage_path,
  );

  const titel = navn ?? '(uden navn)';

  if (!subjektType || !subjektId) return <CenterMsg title="Slægten">Ukendt post.</CenterMsg>;
  if (rolle !== 'redaktion') return <CenterMsg title={titel}>Kræver redaktør-rolle.</CenterMsg>;
  if (!maaRettes && aabnet !== post) {
    const slaegterKendt = slaegter.some((s) => s.id);
    return (
      <CenterMsg title={titel} onProevIgen={linjer === 'fejl' ? () => { setLinjer(null); setForsoeg((n) => n + 1); } : undefined}>
        {linjer === 'fejl' ? 'Linjerne kunne ikke hentes.'
          : slaegterFejl ? 'Slægterne kunne ikke hentes. Hent data igen, eller åbn appen på ny.'
            : !linjer || !slaegterKendt ? 'Henter…'
              : 'Teksten kan først skrives, når slægten er udgivet.'}
      </CenterMsg>
    );
  }

  return (
    // Nøglen: en ugemt biografi hører til brugeren og må ikke følge med til den næste (#552).
    <View key={brugerId ?? ''} style={{ flex: 1, backgroundColor: Colors.surfaceGround }}>
      <TopBar title={titel} />
      <ScrollView contentContainerStyle={{ padding: 16 }}>
        <Serif size={22} style={{ marginBottom: 4 }}>{titel}</Serif>

        {/* Billed-indsættelses-picker'en i NarrativEditor viser DENNE subjekts egne billeder —
            for lineage er det den samme liste som Materiale-galleriet nedenfor. */}
        <NarrativEditor subjektType={subjektType} subjektId={subjektId} media={media} mediaThumbUris={mediaThumbUris} />

        {erLinje && (
          <View style={{ marginTop: 20, paddingTop: 16, borderTopWidth: 1, borderTopColor: Colors.surfaceSunken }}>
            <Mono size={10} color={Colors.inkMuted} style={{ marginBottom: 6 }}>Materiale</Mono>
            <MaterialeSektion objektType="lineage" objektId={subjektId} onMediaChange={setMedia} />
          </View>
        )}
      </ScrollView>
    </View>
  );
}
