// Objekt-foto (mediehåndtering Slice 0h): minimal materiale-skærm for entiteter uden nogen
// detail-editor endnu (gods/våben). Bevidst IKKE en fuld editor — kun galleri + upload/fjern/slet
// via den delte MaterialeSektion (samme komponent som entitet/slaegt-narrativ.tsx bruger).
import { useLocalSearchParams } from 'expo-router';
import { ScrollView, View } from 'react-native';
import { TopBar } from '../../../components/TopBar';
import { CenterMsg } from '../../../components/CenterMsg';
import { Mono, Serif } from '../../../components/Typography';
import { MaterialeSektion } from '../../../components/redaktion/MaterialeSektion';
import { EjereSektion } from '../../../components/redaktion/EjereSektion';
import { useStore } from '../../../store/useStore';
import { Colors } from '../../../theme/tokens';

// UI-entitetsnøgle (matcher entitet/[type].tsx) → objekt_type i basen (matcher tabelnavnet, jf.
// red_upload_media/red_relation's polymorfe objekt_type-konvention: 'estate', 'organisation', ...).
const OBJEKT_TYPE: Record<string, string> = { gods: 'estate', vaaben: 'coat_of_arms' };

export default function ObjektMateriale() {
  const { type, id, navn, forvalgtPersonId } = useLocalSearchParams<{ type: string; id: string; navn?: string; forvalgtPersonId?: string }>();
  const rolle = useStore((s) => s.rolle);
  const brugerId = useStore((s) => s.session?.user?.id);
  const objektType = OBJEKT_TYPE[type ?? ''];
  const titel = navn ?? '(uden navn)';

  if (!objektType) return <CenterMsg title="Materiale">Ukendt entitetstype.</CenterMsg>;
  if (rolle !== 'redaktion') return <CenterMsg title={titel}>Kræver redaktør-rolle.</CenterMsg>;

  return (
    // Nøglen: en ventende ændring eller et udkast hører til brugeren og må ikke overleve et brugerskift (#552).
    <View key={brugerId ?? ''} style={{ flex: 1, backgroundColor: Colors.surfaceGround }}>
      <TopBar title={titel} />
      <ScrollView contentContainerStyle={{ padding: 16 }}>
        <Serif size={20} style={{ marginBottom: 4 }}>{titel}</Serif>
        <Mono size={10} color={Colors.inkMuted} style={{ marginBottom: 14 }}>Materiale</Mono>
        <MaterialeSektion objektType={objektType} objektId={id!} />
        {type === 'gods' ? <EjereSektion godsId={id!} forvalgtPersonId={forvalgtPersonId} /> : null}
      </ScrollView>
    </View>
  );
}
