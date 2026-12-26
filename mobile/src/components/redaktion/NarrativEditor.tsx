// Narrativ-editor (udgave-faner + tekstfelt + billed/link-indsættelse + forhåndsvisning) —
// selvstændig komponent (billeder-i-narrativer 2026-07-05, Slice C3), generaliseret fra person-
// editorens tidligere ENKELT-udgave-tilstand til ALLE udgaver af ethvert subjekt
// ('person'|'slaegt'|'lineage'). Ejer sin egen tilstand og eget skrive-flow (SkrivePreviewSheet)
// — kan droppes ind i person-editoren OG den nye slægts/linje-editor uden prop-drilling af parent-
// state, i modsætning til web's Redaktion.tsx (der løftede tilstanden til den store container-
// komponent; mobile har ingen tilsvarende ét-komponent-container at løfte ind i).
import { useCallback, useEffect, useRef, useState } from 'react';
import { Pressable, StyleSheet, Switch, TextInput, View } from 'react-native';
import { NarrativRenderer } from '../NarrativRenderer';
import { MediaMentionPicker } from './MediaMentionPicker';
import { MentionPicker } from './MentionPicker';
import { SkrivePreviewSheet } from './SkrivePreviewSheet';
import { Body, BtnLabel, Mono } from '../Typography';
import { Border, Colors, Radius } from '../../theme/tokens';
import { insertAt } from '@daa/core';
import { fetchNarrativeEditorState, fetchSources, type MobileNarrativeEditorState, type PersonNarrativ, type SourceRow, type PersonMedia } from '../../data/redaktionRead';
import { medTidsgraense, type Change } from '../../data/redaktionWrite';

export function NarrativEditor({ subjektType, subjektId, media, mediaThumbUris }: {
  subjektType: string;
  subjektId: string;
  media: PersonMedia[];
  mediaThumbUris: Record<string, string>;
}) {
  const [narrativer, setNarrativer] = useState<PersonNarrativ[]>([]);
  const [sources, setSources] = useState<SourceRow[]>([]);
  const [aktivSourceId, setAktivSourceId] = useState<number | null>(null);
  const [udkast, setUdkast] = useState({ tekst: '', privat: false, side: '' });
  const [status, setStatus] = useState<'loading' | 'ready' | 'error'>('loading');
  const [editorState, setEditorState] = useState<MobileNarrativeEditorState | null>(null);
  const [nyUdgave, setNyUdgave] = useState<{ titel: string; udgave: string } | null>(null);
  const [pending, setPending] = useState<Change | null>(null);
  const [pendingOwner, setPendingOwner] = useState<string | null>(null);
  // Et gem, der ikke fik svar: kladden står tilbage, til et nyt gem lykkes.
  const [uafklaret, setUafklaret] = useState(false);
  const [gemNote, setGemNote] = useState<string | null>(null);
  const tjekker = useRef(false);
  // Det, der er sendt uden at få svar: finder vi det i databasen, er det vores eget gem og ikke en andens.
  const sendtUdenSvar = useRef<{ tekst: string; privat: boolean }[]>([]);
  const selPos = useRef(0);
  const loadGeneration = useRef(0);
  const [mentionPickerÅben, setMentionPickerÅben] = useState(false);
  const [mediaMentionPickerÅben, setMediaMentionPickerÅben] = useState(false);

  const indlæs = useCallback(() => {
    const generation = ++loadGeneration.current;
    setPending(null);
    setPendingOwner(null);
    setUafklaret(false);
    setGemNote(null);
    sendtUdenSvar.current = [];
    setStatus('loading');
    fetchNarrativeEditorState(subjektType, Number(subjektId)).then((state) => {
      if (generation !== loadGeneration.current) return;
      setEditorState(state);
      const first = state.kind === 'legacy' ? state.narrativer[0] : undefined;
      setNarrativer(state.kind === 'legacy' ? state.narrativer : []);
      setAktivSourceId(state.kind === 'legacy' ? first?.sourceId ?? 1 : state.kind === 'editable' ? state.sourceId : null);
      setUdkast({ tekst: state.tekst, privat: state.privat, side: state.side });
      setStatus('ready');
    }).catch(() => {
      if (generation === loadGeneration.current) setStatus('error');
    });
  }, [subjektType, subjektId]);
  useEffect(indlæs, [indlæs]);
  useEffect(() => {
    if (editorState?.kind === 'legacy') fetchSources().then(setSources).catch(() => setSources([]));
  }, [editorState?.kind]);

  const vaelgUdgave = (sourceId: number | null) => {
    setAktivSourceId(sourceId); setNyUdgave(null); setUafklaret(false); setGemNote(null);
    const n = narrativer.find((x) => x.sourceId === sourceId) ?? null;
    setUdkast({ tekst: n?.tekst ?? '', privat: n?.privat ?? false, side: n?.side ?? '' });
  };
  const ledigeSources = sources.filter((s) => !narrativer.some((n) => n.sourceId === s.id));
  const isLegacyEditor = editorState?.kind === 'legacy';
  const isReadOnly = editorState?.kind === 'readonly';
  const editorOwner = `${subjektType}:${subjektId}`;
  // Læses efter et `await`, så det, der skrives imens, ikke tabes.
  const udkastNu = useRef(udkast);
  udkastNu.current = udkast;

  // En kildebiografi gemmes mod den tilstand, teksten blev hentet i. Efter et gem uden svar kendes den ikke, så den
  // hentes igen, uden at kladden overskrives. En gammel tilstand ville blive afvist, hvis det første gem nåede frem.
  async function gemRecord(state: Extract<MobileNarrativeEditorState, { kind: 'editable' }>) {
    let grundlag = state;
    if (uafklaret) {
      if (tjekker.current) return;
      tjekker.current = true;
      const generation = loadGeneration.current;
      setGemNote('Ser efter, hvad der er gemt…');
      // Uden en frist kunne et udeblevet svar gøre knappen død.
      const nu = await medTidsgraense(fetchNarrativeEditorState(subjektType, Number(subjektId)), 20_000).catch(() => null);
      tjekker.current = false;
      if (generation !== loadGeneration.current) return;
      if (nu?.kind === 'editable') {
        const er = (v: { tekst: string; privat: boolean }) => nu.tekst === v.tekst && nu.privat === v.privat;
        if (er(udkastNu.current)) {
          setEditorState(nu); setUafklaret(false); setGemNote('Teksten var allerede gemt.');
          return;
        }
        if (!er(state) && !sendtUdenSvar.current.some(er)) {
          setGemNote('Teksten er ændret, siden du hentede den. Kopiér din kladde, og åbn siden igen, før du gemmer.');
          return;
        }
        setEditorState(nu);
        grundlag = nu;
      }
    }
    setGemNote(null);
    const { tekst, privat } = udkastNu.current;
    setPending({ art: 'narrativRecord', subjektType: 'person', subjektId, vaerdi: tekst,
      recordKey: grundlag.recordKey, expectedStateSha256: grundlag.stateSha256,
      payload: { privat, sourceId: grundlag.sourceId } });
    setPendingOwner(editorOwner);
  }
  const uafklaretBesked = uafklaret ? (
    <Body size={12} color={Colors.danger} style={{ marginBottom: 6 }}>
      Vi ved ikke, om teksten er gemt. Det, du ser her, er din kladde. Gem igen.
    </Body>
  ) : null;

  return (
    <View style={styles.sektion}>
      <Mono size={10} color={Colors.inkMuted} style={{ marginBottom: 6 }}>Narrativ / biografi</Mono>
      {status === 'error' ? (
        <Mono size={11} color={Colors.live}>Kunne ikke hente narrativ. Genindlæs.</Mono>
      ) : status === 'loading' || editorState == null ? (
        <Mono size={11} color={Colors.inkMuted}>Henter narrativ…</Mono>
      ) : isReadOnly ? (
        <View>
          {!!editorState.label && <Mono size={10} color={Colors.inkMuted} style={{ marginBottom: 6 }}>{editorState.label}</Mono>}
          <Mono size={11} color={Colors.live} style={{ marginBottom: 8 }}>Brug webredaktionen</Mono>
          {(editorState.records.length ? editorState.records : [{ label: '', tekst: udkast.tekst, privat: udkast.privat, side: udkast.side }]).map((record, index) => (
            <View key={`${record.label}-${index}`} style={index ? { marginTop: 10 } : undefined}>
              {!!record.label && <Mono size={10} color={Colors.inkMuted} style={{ marginBottom: 4 }}>{record.label}</Mono>}
              <TextInput multiline editable={false} value={record.tekst} style={[styles.input, { opacity: 0.65 }]}
                placeholder="Skriv biografi her…" placeholderTextColor={Colors.inkMuted} textAlignVertical="top" />
              <View style={{ flexDirection: 'row', alignItems: 'center', gap: 12, marginTop: 9 }}>
                <View style={{ flexDirection: 'row', alignItems: 'center', gap: 6 }}>
                  <Switch disabled value={record.privat} thumbColor={record.privat ? Colors.bordeaux : Colors.inkMuted}
                    trackColor={{ false: Colors.surfaceSunken, true: Colors.bordeauxFillLight2 }} />
                  <Body size={11} color={Colors.inkMuted}>privat</Body>
                </View>
                <TextInput editable={false} value={record.side} placeholder="side, fx 209-211"
                  placeholderTextColor={Colors.inkMuted} style={[styles.sideInput, { opacity: 0.65 }]} />
              </View>
            </View>
          ))}
        </View>
      ) : (
        <>
          {isLegacyEditor && <>
            {/* Den generiske slægt/linje-editor beholder sine eksisterende kildefaner. */}
            <View style={{ flexDirection: 'row', flexWrap: 'wrap', gap: 6, marginBottom: 10 }}>
              {narrativer.map((n) => {
                const aktiv = n.sourceId === aktivSourceId;
                return (
                  <Pressable key={n.id} onPress={() => vaelgUdgave(n.sourceId)} style={[styles.fane, aktiv && styles.faneAktiv]}>
                    <Mono size={10.5} color={aktiv ? '#fff' : Colors.inkMuted}>
                      {(n.udgave ?? n.sourceTitel ?? `Kilde ${n.sourceId ?? '—'}`) + (n.privat ? ' · privat' : '')}
                    </Mono>
                  </Pressable>
                );
              })}
              {aktivSourceId != null && !narrativer.some((n) => n.sourceId === aktivSourceId) && (
                <View style={[styles.fane, styles.faneAktiv]}>
                  <Mono size={10.5} color="#fff">{(sources.find((s) => s.id === aktivSourceId)?.udgave ?? `Kilde ${aktivSourceId}`) + ' · ny'}</Mono>
                </View>
              )}
              <Pressable onPress={() => setNyUdgave({ titel: '', udgave: '' })} style={styles.faneNy}>
                <Mono size={10.5} color={Colors.inkMuted}>+ Ny udgave</Mono>
              </Pressable>
            </View>
          </>}

          {isLegacyEditor && nyUdgave != null && (
            <View style={styles.nyUdgaveBoks}>
              <Mono size={9.5} color={Colors.inkMuted}>Vælg en udgave subjektet ikke har endnu:</Mono>
              <View style={{ flexDirection: 'row', flexWrap: 'wrap', gap: 6, marginTop: 4 }}>
                {ledigeSources.map((s) => (
                  <Pressable key={s.id} onPress={() => vaelgUdgave(s.id)} style={styles.faneNy}>
                    <Mono size={10.5} color={Colors.inkMuted}>{s.udgave ?? s.titel ?? `Kilde ${s.id}`}</Mono>
                  </Pressable>
                ))}
                {ledigeSources.length === 0 && <Mono size={10} color={Colors.inkMuted}>(ingen ledige)</Mono>}
              </View>
              <Mono size={9.5} color={Colors.inkMuted} style={{ marginTop: 8 }}>… eller opret en ny DAA-udgave:</Mono>
              <TextInput value={nyUdgave.titel} onChangeText={(v) => setNyUdgave((u) => ({ ...u!, titel: v }))}
                placeholder="Titel" placeholderTextColor={Colors.inkMuted} style={styles.nyUdgaveInput} />
              <TextInput value={nyUdgave.udgave} onChangeText={(v) => setNyUdgave((u) => ({ ...u!, udgave: v }))}
                placeholder="Udgave (DAA 1982-84)" placeholderTextColor={Colors.inkMuted} style={styles.nyUdgaveInput} />
              <Pressable style={styles.nyUdgaveOpretKnap}
                onPress={() => {
                  if (!nyUdgave.titel.trim()) return;
                  setPending({ art: 'opretKilde', subjektType: 'source', subjektId: '',
                    payload: { titel: nyUdgave.titel.trim(), slags: 'DAA-udgave', udgave: nyUdgave.udgave.trim() || null } });
                  setPendingOwner(editorOwner);
                }}>
                <BtnLabel size={12} color="#fff">Opret</BtnLabel>
              </Pressable>
            </View>
          )}

          <View style={{ flexDirection: 'row', gap: 16, marginBottom: 6 }}>
            <Pressable disabled={status !== 'ready'} onPress={() => setMentionPickerÅben(true)}>
              <BtnLabel size={12.5} color={Colors.bordeaux}>🔗 Indsæt link</BtnLabel>
            </Pressable>
            <Pressable disabled={status !== 'ready'} onPress={() => setMediaMentionPickerÅben(true)}>
              <BtnLabel size={12.5} color={Colors.bordeaux}>🖼 Indsæt billede</BtnLabel>
            </Pressable>
          </View>
          {uafklaretBesked}
          <TextInput
            multiline
            editable
            value={udkast.tekst}
            onChangeText={(v) => { setUdkast((u) => ({ ...u, tekst: v })); setGemNote(null); }}
            onSelectionChange={(e) => { selPos.current = e.nativeEvent.selection.start; }}
            style={styles.input}
            placeholder="Skriv biografi her…"
            placeholderTextColor={Colors.inkMuted}
            textAlignVertical="top"
          />
          {/* Passiv forhåndsvisning — samme rolle som web's (review 12-mønster): viser hvordan
              [[type:id|tekst]]-tokens renderes for publikum, uden at gøre den selv klikbar. */}
          {!!udkast.tekst && (
            <View style={styles.previewBoks}>
              <Mono size={9} color={Colors.inkMuted} style={{ marginBottom: 4 }}>SÅDAN VISES DET FOR BESØGENDE</Mono>
              {uafklaretBesked}
              <NarrativRenderer tekst={udkast.tekst} size={12.5} color={Colors.inkMuted} />
            </View>
          )}
          <View style={{ flexDirection: 'row', alignItems: 'center', gap: 12, marginTop: 9 }}>
            <View style={{ flexDirection: 'row', alignItems: 'center', gap: 6 }}>
              <Switch value={udkast.privat} onValueChange={(v) => setUdkast((u) => ({ ...u, privat: v }))}
                thumbColor={udkast.privat ? Colors.bordeaux : Colors.inkMuted} trackColor={{ false: Colors.surfaceSunken, true: Colors.bordeauxFillLight2 }} />
              <Body size={11} color={Colors.inkMuted}>privat</Body>
            </View>
            <TextInput editable={isLegacyEditor} value={udkast.side} onChangeText={(v) => setUdkast((u) => ({ ...u, side: v }))}
              placeholder="side, fx 209-211" placeholderTextColor={Colors.inkMuted} style={styles.sideInput} />
          </View>
          <Pressable
            style={styles.gemKnap}
            disabled={false}
            onPress={() => {
              if (editorState.kind === 'editable') {
                void gemRecord(editorState);
              } else if (isLegacyEditor) {
                setPending({ art: 'narrativ', subjektType, subjektId, vaerdi: udkast.tekst,
                  payload: { privat: udkast.privat, sourceId: aktivSourceId, side: udkast.side.trim() || null,
                    narrativeRecordContractVersion: 1 } });
                setPendingOwner(editorOwner);
              }
            }}
          >
            <BtnLabel color="#fff">Gem narrativ</BtnLabel>
          </Pressable>

          {gemNote ? <Body size={12} color={Colors.inkMuted} style={{ marginTop: 8 }}>{gemNote}</Body> : null}

          {mentionPickerÅben ? (
            <MentionPicker
              onClose={() => setMentionPickerÅben(false)}
              onVælg={(token) => {
                const r = insertAt(udkast.tekst, selPos.current, token);
                setUdkast((u) => ({ ...u, tekst: r.text }));
                selPos.current = r.cursor;
              }}
            />
          ) : null}
          {mediaMentionPickerÅben ? (
            <MediaMentionPicker
              media={media.filter((m) => m.uploadStatus === 'klar')}
              thumbUris={mediaThumbUris}
              onClose={() => setMediaMentionPickerÅben(false)}
              onVælg={(token) => {
                const r = insertAt(udkast.tekst, selPos.current, token);
                setUdkast((u) => ({ ...u, tekst: r.text }));
                selPos.current = r.cursor;
              }}
            />
          ) : null}
        </>
      )}
      <SkrivePreviewSheet
        change={pendingOwner === editorOwner ? pending : null}
        onClose={() => { setPending(null); setPendingOwner(null); }}
        // Kun kildelisten hentes igen: indlæs() ville skrive den gemte tekst oven i den ugemte kladde.
        onUafklaret={(gemt) => {
          if (pending?.art === 'opretKilde') {
            if (gemt) setNyUdgave(null); // udgaven vælges på listen
            fetchSources().then(setSources).catch(() => {});
          }
          else {
            if (pending?.art === 'narrativRecord') {
              sendtUdenSvar.current.push({ tekst: pending.vaerdi ?? '', privat: Boolean(pending.payload?.privat) });
            }
            setUafklaret(true);
          }
        }}
        onApplied={(result) => {
          const art = pending?.art;
          setPending(null);
          setPendingOwner(null);
          if (art === 'opretKilde' && result != null) {
            // Ny udgave oprettet LIVE: brug den straks som aktiv (ugemt) fane, som web's opretUdgave.
            fetchSources().then(setSources).catch(() => {});
            setNyUdgave(null);
            setAktivSourceId(Number(result));
            setUdkast({ tekst: '', privat: false, side: '' });
            setUafklaret(false);
            setGemNote(null);
          } else if (art === 'narrativ' || art === 'narrativRecord') {
            indlæs();
          }
        }}
      />
    </View>
  );
}

const styles = StyleSheet.create({
  sektion: { marginTop: 20, paddingTop: 16, borderTopWidth: 1, borderTopColor: Border.light },
  fane: { paddingVertical: 5, paddingHorizontal: 10, borderRadius: 7, borderWidth: 1, borderColor: Border.medium },
  faneAktiv: { backgroundColor: Colors.bordeaux, borderColor: Colors.bordeaux },
  faneNy: { paddingVertical: 5, paddingHorizontal: 10, borderRadius: 7, borderWidth: 1, borderStyle: 'dashed', borderColor: Border.medium },
  nyUdgaveBoks: { backgroundColor: Colors.surfaceRaised, borderWidth: 1, borderColor: Border.light, borderRadius: Radius.field, padding: 10, marginBottom: 10 },
  nyUdgaveInput: { backgroundColor: '#fff', borderWidth: 1, borderColor: Border.light, borderRadius: 6, paddingHorizontal: 9, paddingVertical: 6, marginTop: 6, fontFamily: 'HankenGrotesk_400Regular', fontSize: 13.5, color: Colors.ink },
  nyUdgaveOpretKnap: { backgroundColor: Colors.bordeaux, borderRadius: 6, paddingVertical: 8, alignItems: 'center', marginTop: 8 },
  input: { backgroundColor: Colors.surfaceRaised, borderRadius: Radius.field, borderWidth: 1, borderColor: Border.medium, padding: 12, minHeight: 120, fontFamily: 'HankenGrotesk_400Regular', fontSize: 14, color: Colors.ink },
  previewBoks: { backgroundColor: Colors.surfaceRaised, borderWidth: 1, borderColor: Border.light, borderRadius: Radius.field, padding: 10, marginTop: 8 },
  sideInput: { backgroundColor: Colors.surfaceRaised, borderWidth: 1, borderColor: Border.light, borderRadius: 6, paddingHorizontal: 8, paddingVertical: 5, fontFamily: 'HankenGrotesk_400Regular', fontSize: 12, color: Colors.ink, minWidth: 110 },
  gemKnap: { backgroundColor: Colors.bordeaux, borderRadius: Radius.field, padding: 14, alignItems: 'center', marginTop: 10 },
});
