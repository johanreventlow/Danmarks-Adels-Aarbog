import { useCallback, useEffect, useState } from 'react';
import { Pressable, View } from 'react-native';
import { Body, Mono } from '../Typography';
import { Colors } from '../../theme/tokens';
import { useStore } from '../../store/useStore';
import { fetchGodsEjerforhold, type GodsEjerforhold } from '../../data/redaktionRead';
import { type Change } from '../../data/redaktionWrite';
import { SkrivePreviewSheet } from './SkrivePreviewSheet';
import { TilfoejEjerSheet } from './TilfoejEjerSheet';

// #749: godsets ejere (med udgave) og kildebundet »Tilføj ejer«. Selvstændig sektion som MaterialeSektion.
export function EjereSektion({ godsId, forvalgtPersonId }: { godsId: string; forvalgtPersonId?: string }) {
  const slags = useStore((s) => s.redaktionAux?.godsListe?.find((g) => g.id === godsId)?.slags);
  const model = useStore((s) => s.redaktionModel);
  const loadRedaktionModel = useStore((s) => s.loadRedaktionModel);
  const navnFor = (id: string) => (model as { byId?: Record<string, { name?: string }> } | null)?.byId?.[id]?.name ?? `#${id}`;
  const [ejere, setEjere] = useState<GodsEjerforhold[]>([]);
  const [fejl, setFejl] = useState(false);
  const [aaben, setAaben] = useState(!!forvalgtPersonId && slags !== 'ikke_gods');
  const [pending, setPending] = useState<Change | null>(null);

  const hent = useCallback(() => {
    setFejl(false);
    return fetchGodsEjerforhold(godsId).then(setEjere).catch(() => setFejl(true));
  }, [godsId]);
  useEffect(() => { void hent(); }, [hent]);

  return <>
    <Mono size={10} color={Colors.inkMuted} style={{ marginTop: 18, marginBottom: 8 }}>Ejere</Mono>
    {fejl ? <Body color={Colors.danger}>Kunne ikke hente ejerne</Body> : null}
    {!fejl && ejere.length === 0 ? <Body size={13} color={Colors.inkMuted}>Ingen ejere.</Body> : null}
    {ejere.map((e) => (
      <View key={e.relationId} style={{ paddingVertical: 4 }}>
        <Body size={13}>{navnFor(e.personId)} · {e.rolle}</Body>
        <Mono size={9} color={Colors.inkMuted}>{e.periode ?? '—'}</Mono>
        <Mono size={9} color={Colors.inkMuted}>{e.udgave ?? '—'}</Mono>
      </View>
    ))}
    {slags !== 'ikke_gods' ? (
      <Pressable style={{ paddingVertical: 6 }} onPress={() => setAaben(true)}>
        <Mono size={9} color={Colors.bordeaux}>+ Tilføj ejer</Mono>
      </Pressable>
    ) : null}
    {aaben ? (
      <TilfoejEjerSheet
        forvalgtPerson={forvalgtPersonId ? { personId: forvalgtPersonId, navn: navnFor(forvalgtPersonId) } : null}
        onClose={() => setAaben(false)}
        onGem={(payload) => {
          setPending({ art: 'tilfoejEjerforhold', subjektType: 'estate', subjektId: godsId, payload });
          setAaben(false);
        }} />
    ) : null}
    <SkrivePreviewSheet change={pending} onClose={() => setPending(null)} onApplied={() => {
      setPending(null);
      loadRedaktionModel(true).catch(() => {});
      void hent();
    }} />
  </>;
}
