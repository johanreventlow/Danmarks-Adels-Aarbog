// Slægts/linje-narrativ-editor — vælger-skærm (billeder-i-narrativer 2026-07-05, Slice C3).
// Viser den faste »Generelt om Reventlow« (subjekt_type='slaegt', subjekt_id=1 — en delt sentinel-
// konstant, IKKE en fremmednøgle) + én post pr. linje, samlet pr. slægt (subjekt_type='lineage',
// subjekt_id=<lineage.id>). Spejler web's Redaktion.tsx's tilsvarende slaegt-liste.
import { useRouter } from 'expo-router';
import { linjerTilTekst, linjevalg, STANDARDSLAEGT, type LaeserSlaegt } from '@daa/core';
import { Fragment, useEffect, useState } from 'react';
import { Pressable, ScrollView, View } from 'react-native';
import { TopBar } from '../../../components/TopBar';
import { SlaegtOverskrift } from '../../../components/redaktion/SlaegtOverskrift';
import { CenterMsg } from '../../../components/CenterMsg';
import { Body, Mono, Serif } from '../../../components/Typography';
import { fetchLineages, SLAEGT_SUBJEKT_ID, type LineageRow } from '../../../data/redaktionRead';
import { useStore } from '../../../store/useStore';
import { Border, Colors, Radius } from '../../../theme/tokens';

export default function SlaegtListe() {
  const router = useRouter();
  const rolle = useStore((s) => s.rolle);
  const slaegter = useStore((s) => s.slaegter);
  const slaegterFejl = useStore((s) => s.slaegterFejl);
  const [lineages, setLineages] = useState<LineageRow[]>([]);
  useEffect(() => { fetchLineages().then(setLineages).catch(() => setLineages([])); }, []);

  if (rolle !== 'redaktion') return <CenterMsg title="Slægten">Kræver redaktør-rolle.</CenterMsg>;

  const rows: { subjektType: string; subjektId: string; navn: string; under: string; slaegt: LaeserSlaegt | null }[] = [
    // Kun standardslægten har en indledning, der kan skrives her.
    { subjektType: 'slaegt', subjektId: String(SLAEGT_SUBJEKT_ID), navn: `Generelt om ${STANDARDSLAEGT.navn}`, under: 'hele slægten', slaegt: null },
    ...linjerTilTekst(lineages, slaegter).map((l) => ({ subjektType: 'lineage', subjektId: l.id, navn: l.label, under: l.kode ? 'linje' : l.sub, slaegt: l.slaegt })),
  ];

  return (
    <View style={{ flex: 1, backgroundColor: Colors.surfaceGround }}>
      <TopBar title="Slægten" showBack={false} />
      <ScrollView contentContainerStyle={{ padding: 16 }}>
        {rows.map((r, i) => (
          <Fragment key={`${r.subjektType}:${r.subjektId}`}>
          {r.slaegt && r.slaegt !== rows[i - 1]?.slaegt && <SlaegtOverskrift slaegt={r.slaegt} />}
          <Pressable
            onPress={() => router.push({ pathname: '/redaktion/entitet/slaegt-narrativ', params: { subjektType: r.subjektType, subjektId: r.subjektId, navn: r.navn } })}
            style={{ backgroundColor: Colors.surfaceRaised, borderWidth: 1, borderColor: Border.light, borderRadius: Radius.field, padding: 12, marginBottom: 7 }}>
            <Serif size={16}>{r.navn}</Serif>
            <Mono size={9} color={Colors.inkMuted}>{r.under}</Mono>
          </Pressable>
          </Fragment>
        ))}
        {slaegterFejl && linjevalg(lineages, slaegter).length > linjerTilTekst(lineages, slaegter).length && <Body color={Colors.inkMuted} style={{ marginTop: 8 }}>Slægterne kunne ikke hentes, så linjerne vises ikke. Hent data igen, eller åbn appen på ny.</Body>}
        {!lineages.length && <Body color={Colors.inkMuted} style={{ marginTop: 8 }}>Henter linjer…</Body>}
      </ScrollView>
    </View>
  );
}
