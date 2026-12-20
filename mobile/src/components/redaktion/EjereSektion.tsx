import { useCallback, useEffect, useRef, useState } from 'react';
import { InteractionManager, Pressable, View } from 'react-native';
import { EJERFORHOLD_ROLLER } from '@daa/core';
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
  const navnFor = (id: string) => model?.byId?.[id]?.name ?? `#${id}`;
  const [ejere, setEjere] = useState<GodsEjerforhold[]>([]);
  const [fejl, setFejl] = useState(false);
  const [aaben, setAaben] = useState(false);
  const [pending, setPending] = useState<Change | null>(null);
  const autoAabnet = useRef(false);

  // Auto-åbning (person valgt på personsiden): først når navigationen er færdig (iOS afviser en Modal, mens den
  // forrige stadig animerer ud), én gang pr. visning, og kun når aux er indlæst og godset ikke er »ikke et gods«.
  useEffect(() => {
    if (!forvalgtPersonId || autoAabnet.current || slags === undefined || slags === 'ikke_gods') return;
    const h = InteractionManager.runAfterInteractions(() => { autoAabnet.current = true; setAaben(true); });
    return () => h.cancel();
  }, [forvalgtPersonId, slags]);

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
        <Body size={13}>{navnFor(e.personId)} · {EJERFORHOLD_ROLLER.find((r) => r.kode === e.rolle)?.label ?? e.rolle}</Body>
        <Mono size={9} color={Colors.inkMuted}>{e.periode ?? '—'}</Mono>
        <Mono size={9} color={Colors.inkMuted}>Udgave: {e.udgave ?? '—'}</Mono>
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
