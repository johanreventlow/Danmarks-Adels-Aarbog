// Slægtens kort — overbliks-kort (README kort-plan, 3. flade). Fuldskærms-kort over ALLE
// geo-punkter (personhændelser + godser), filtrerbart pr. linje. v1: kun linje-filter
// (type-filter/år-slider/"nær mig" er senere skiver). Lokal filter-tilstand — påvirker
// BEVIDST ikke den globale activeLinje (stamtræets linje-filter), da dette er en separat visning.
import { useRouter } from 'expo-router';
import { useMemo, useState } from 'react';
import { Pressable, StyleSheet, View } from 'react-native';
import { GeoMap } from '@/components/GeoMap';
import { LoadGate } from '@/components/LoadGate';
import { TabTopBar } from '@/components/TabTopBar';
import { TopBar } from '@/components/TopBar';
import { Body, BtnLabel } from '@/components/Typography';
import { filterByLineage, kanoniskeLinjerPrPerson, synligeLinjer } from '@daa/core';
import { useGeoOnMount } from '@/hooks/useGeoOnMount';
import { useStore } from '@/store/useStore';
import { Border, Colors } from '@/theme/tokens';

export default function KortScreen({ fane = false }: { fane?: boolean }) {
  const router = useRouter();
  const model = useStore((s) => s.model);
  const geo = useStore((s) => s.geo);
  const geoLoading = useStore((s) => s.geoLoading);
  const [linje, setLinje] = useState<string | null>(null);

  // Lazy geo-kæde (review 27 P3): dette ER kort-fladen — udløs geo-hentningen ved mount.
  useGeoOnMount();
  // Chippens nøgle er kanonisk (én pr. linje på tværs af udgaver); filtret slår op i samme nøglerum (som web).
  const linjeList = useMemo(() => synligeLinjer(model?.lineage?.list ?? []), [model]);
  const linjeByPerson = useMemo(() => kanoniskeLinjerPrPerson(model?.lineage), [model]);
  const points = linje ? filterByLineage(geo.points, linjeByPerson, linje, { includeNonPerson: true }) : geo.points;
  const linjeNavn = linjeList.find((l) => l.linje === linje)?.navn;

  return (
    <View style={{ flex: 1 }}>
      {fane ? <TabTopBar title="Kort" /> : <TopBar title="Slægtens kort" />}
      <LoadGate>
        <View style={{ flex: 1 }}>
          <View style={styles.chipRow}>
            <Pressable onPress={() => setLinje(null)} style={[styles.chip, !linje ? styles.chipActive : styles.chipIdle]}>
              <BtnLabel size={12} color={!linje ? Colors.inkOnInverse : Colors.inkMuted}>Hele slægten</BtnLabel>
            </Pressable>
            {linjeList.map((l) => (
              <Pressable key={l.linje} onPress={() => setLinje(l.linje)} style={[styles.chip, linje === l.linje ? styles.chipActive : styles.chipIdle]}>
                <BtnLabel size={12} color={linje === l.linje ? Colors.inkOnInverse : Colors.inkMuted}>{l.navn ?? `Linje ${l.linje}`}</BtnLabel>
              </Pressable>
            ))}
          </View>
          <Body size={12.5} color={Colors.inkMuted} style={{ paddingHorizontal: 18, marginBottom: 8 }}>
            {geoLoading ? 'Indlæser kortlagte steder…' : `${points.length} ${points.length === 1 ? 'sted' : 'steder'} kortlagt${linjeNavn ? ` for ${linjeNavn}` : ''}.`}
          </Body>
          {geoLoading ? (
            <View style={{ padding: 22 }}>
              <Body size={13} color={Colors.inkMuted}>Indlæser kort…</Body>
            </View>
          ) : points.length ? (
            <GeoMap
              points={points}
              mode="explorer"
              onPointPress={(p) => {
                if (p.personId) router.push(`/person/${p.personId}`);
                else if (p.estateId) router.push(`/besiddelse/${p.estateId}`);
              }}
            />
          ) : (
            <View style={{ padding: 22 }}>
              <Body size={13} color={Colors.inkMuted}>Ingen steder kortlagt endnu{linjeNavn ? ' for denne linje' : ''}.</Body>
            </View>
          )}
        </View>
      </LoadGate>
    </View>
  );
}

const styles = StyleSheet.create({
  chipRow: { flexDirection: 'row', flexWrap: 'wrap', gap: 7, paddingHorizontal: 18, paddingTop: 14, paddingBottom: 8 },
  chip: { paddingHorizontal: 13, paddingVertical: 6, borderRadius: 16, borderWidth: StyleSheet.hairlineWidth },
  chipActive: { backgroundColor: Colors.bordeaux, borderColor: Colors.bordeaux },
  chipIdle: { backgroundColor: Colors.surfaceSunken, borderColor: Border.light },
});
