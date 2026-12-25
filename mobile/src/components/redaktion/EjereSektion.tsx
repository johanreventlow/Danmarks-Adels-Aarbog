import { useCallback, useEffect, useState } from 'react';
import { Pressable, View } from 'react-native';
import { EJERFORHOLD_ROLLER } from '@daa/core';
import { Body, BtnLabel, Mono } from '../Typography';
import { Colors } from '../../theme/tokens';
import { genindlaesRedaktion } from '../../store/genindlaesRedaktion';
import { useStore } from '../../store/useStore';
import { fetchGodsEjerforhold, type GodsEjerforhold } from '../../data/redaktionRead';
import { type Change } from '../../data/redaktionWrite';
import { SkrivePreviewSheet } from './SkrivePreviewSheet';
import { TilfoejEjerSheet } from './TilfoejEjerSheet';

// #749: godsets ejere (med udgave) og kildebundet »Tilføj ejer«. Selvstændig sektion som MaterialeSektion.
export function EjereSektion({ godsId, forvalgtPersonId }: { godsId: string; forvalgtPersonId?: string }) {
  const slags = useStore((s) => s.redaktionAux?.godsListe?.find((g) => g.id === godsId)?.slags);
  const model = useStore((s) => s.redaktionModel);
  const navnFor = (id: string) => model?.byId?.[id]?.name ?? `#${id}`;
  // Som web: navn (år) #id · privat. Ukendt person: kun #id. (levende sættes kun på web, så »nulevende« udelades her.)
  const personTekst = (id: string) => {
    const p = model?.byId?.[id];
    if (!p) return `#${id}`;
    return `${p.name}${p.years ? ` (${p.years})` : ''} #${id}${p.privat ? ' · privat' : ''}`;
  };
  const [ejere, setEjere] = useState<GodsEjerforhold[]>([]);
  const [fejl, setFejl] = useState(false);
  // false = lukket; true = åbent uden forvalgt person; 'forvalgt' = åbent med personen fra personsiden.
  // Arket åbner aldrig af sig selv (en Modal under skærmskift er upålidelig på iOS); redaktøren trykker.
  const [aaben, setAaben] = useState<false | true | 'forvalgt'>(false);
  const [pending, setPending] = useState<Change | null>(null);
  const [tilfoejet, setTilfoejet] = useState(false);
  const kanTilfoeje = slags !== undefined && slags !== 'ikke_gods';
  const visForvalgt = !!forvalgtPersonId && kanTilfoeje && !tilfoejet;

  const hent = useCallback(() => {
    setFejl(false);
    return fetchGodsEjerforhold(godsId).then(setEjere).catch(() => { setEjere([]); setFejl(true); });
  }, [godsId]);
  useEffect(() => { void hent(); }, [hent]);

  return <>
    <Mono size={10} color={Colors.inkMuted} style={{ marginTop: 18, marginBottom: 8 }}>Ejere</Mono>
    {fejl ? <Body color={Colors.danger}>Kunne ikke hente ejerne</Body> : null}
    {!fejl && ejere.length === 0 ? <Body size={13} color={Colors.inkMuted}>Ingen ejere registreret.</Body> : null}
    {ejere.map((e) => (
      <View key={e.relationId} style={{ paddingVertical: 4 }}>
        <Body size={13}>{personTekst(e.personId)} · {EJERFORHOLD_ROLLER.find((r) => r.kode === e.rolle)?.label ?? e.rolle}</Body>
        <Mono size={9} color={Colors.inkMuted}>{e.periode ?? '—'}</Mono>
        <Mono size={9} color={Colors.inkMuted}>Udgave: {e.udgave ?? '—'}</Mono>
      </View>
    ))}
    {visForvalgt ? (
      <Pressable style={{ paddingVertical: 10 }} onPress={() => setAaben('forvalgt')}>
        <BtnLabel color={Colors.bordeaux}>+ Tilføj {navnFor(forvalgtPersonId!)} som ejer</BtnLabel>
      </Pressable>
    ) : null}
    {kanTilfoeje ? (
      <Pressable style={{ paddingVertical: 6 }} onPress={() => setAaben(true)}>
        <Mono size={9} color={Colors.bordeaux}>+ Tilføj ejer</Mono>
      </Pressable>
    ) : null}
    {aaben ? (
      <TilfoejEjerSheet
        skjult={!!pending}
        forvalgtPerson={aaben === 'forvalgt' && forvalgtPersonId
          ? { personId: forvalgtPersonId, navn: navnFor(forvalgtPersonId) } : null}
        onClose={() => setAaben(false)}
        onGem={(payload) => {
          // Arket består (skjult) under preview, så felterne er intakte, hvis preview lukkes uden LIVE.
          setPending({ art: 'tilfoejEjerforhold', subjektType: 'estate', subjektId: godsId, payload });
        }} />
    ) : null}
    <SkrivePreviewSheet change={pending} onClose={() => setPending(null)}
      onUafklaret={() => { void genindlaesRedaktion(undefined, { uafklaret: true }); void hent(); }} onApplied={() => {
      setPending(null);
      setAaben(false);
      setTilfoejet(true);
      void genindlaesRedaktion();
      void hent();
    }} />
  </>;
}
