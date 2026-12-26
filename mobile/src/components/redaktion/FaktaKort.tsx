import { useState } from 'react';
import { kildefeltTekst } from '@daa/core';
import { Pressable, StyleSheet, TextInput, View } from 'react-native';
import { FAKTATYPER_MED_STED, type FeltEvidens, type Oplysning } from '../../data/redaktionRead';
import { FELT_FAKTATYPE } from '../../data/redaktionWrite';
import { Border, Colors, Radius } from '../../theme/tokens';
import { Body, BtnLabel, Mono, Serif } from '../Typography';

export type FaktaAction =
  | { type: 'gørKonklusion'; assertionId: number }
  // dato: kun for felter med tekst + valgfri dato (#558, medDato); '' = tomt datofelt (databasen beholder den gamle dato).
  | { type: 'redigér'; assertionId: number; felt: string; vaerdi: string; kilde?: string; dato?: string }
  | { type: 'slet'; assertionId: number }
  // tilføj = operation A: ny oplysning til DETTE fact (fact-målrettet, fact-kardinalitet).
  | { type: 'tilføj'; factId: number; felt: string; vaerdi: string; kilde?: string; dato?: string }
  // skiftSted (#775): åbner stedarket for DETTE faktum; ingen kilde kræves.
  | { type: 'skiftSted'; factId: number; stedId: number | null; stedNavn: string | null; label: string };

// Inline-editor tilstand: hvilken oplysning redigeres (assertionId) eller 'ny'
type EditState = { mode: 'redigér'; assertionId: number } | { mode: 'tilføj' } | null;

export function FaktaKort({ felt, evidens, onAction, hideFeltLabel = false, label, medDato = false, skjult }: {
  felt: string; evidens?: FeltEvidens; onAction: (a: FaktaAction) => void; hideFeltLabel?: boolean;
  // label: visningsnavn i stedet for feltnøglen. medDato: feltet har tekst + en valgfri dato ved siden af (#558).
  label?: string; medDato?: boolean;
  skjult: boolean; // læserne kan ikke se personen
}) {
  const [open, setOpen] = useState(false);
  const [editState, setEditState] = useState<EditState>(null);
  const [scratch, setScratch] = useState({ vaerdi: '', kilde: '', dato: '' });
  const konkl = evidens?.oplysninger.find((o) => o.erKonklusion);

  function startRedigér(o: Oplysning) {
    setEditState({ mode: 'redigér', assertionId: o.assertionId });
    setScratch({ vaerdi: o.vaerdi, kilde: '', dato: o.dato?.raw ?? '' });
  }

  function startTilføj() {
    setEditState({ mode: 'tilføj' });
    setScratch({ vaerdi: '', kilde: '', dato: '' });
  }

  function annuller() { setEditState(null); }

  function gem() {
    if (!editState) return;
    if (editState.mode === 'redigér') {
      onAction({
        type: 'redigér',
        assertionId: editState.assertionId,
        felt,
        vaerdi: scratch.vaerdi,
        kilde: scratch.kilde || undefined,
        ...(medDato ? { dato: scratch.dato.trim() } : {}),
      });
    } else if (evidens) {
      onAction({
        type: 'tilføj',
        factId: evidens.factId,
        felt,
        vaerdi: scratch.vaerdi,
        kilde: scratch.kilde || undefined,
        ...(medDato ? { dato: scratch.dato.trim() } : {}),
      });
    }
    setEditState(null);
  }

  const isTilføjEdit = editState?.mode === 'tilføj';

  return (
    <View style={styles.card}>
      <Pressable style={styles.head} onPress={() => setOpen((v) => !v)}>
        <View style={{ flex: 1 }}>
          {hideFeltLabel ? null : <Mono size={9} color={Colors.inkMuted}>{(label ?? felt).toUpperCase()}</Mono>}
          <Serif size={19}>{konkl?.vaerdi ?? '—'}</Serif>
        </View>
        {evidens?.uenig ? <Mono size={8} color={Colors.bordeaux}>UENIGE</Mono> : null}
        <Mono size={9} color={Colors.inkMuted}>{evidens?.oplysninger.length ?? 0} oplysn.</Mono>
      </Pressable>
      {open ? (
        <View>
          {evidens && evidens.factId > 0 && FAKTATYPER_MED_STED.has(evidens.faktatype) ? (
            <View style={styles.stedRad}>
              <Body size={13} color={Colors.inkMuted} style={{ flex: 1 }}>
                {evidens.stedId != null ? `Sted: ${evidens.stedNavn ?? `#${evidens.stedId}`}` : 'Sted: intet'}
              </Body>
              <Pressable accessibilityRole="button" onPress={() => onAction({
                type: 'skiftSted', factId: evidens.factId, stedId: evidens.stedId ?? null, stedNavn: evidens.stedNavn ?? null,
                label: label ?? felt })}>
                <Mono size={10} color={Colors.bordeaux}>Skift sted</Mono>
              </Pressable>
            </View>
          ) : null}
          {(evidens?.oplysninger ?? []).map((o) => {
            const isEditing = editState?.mode === 'redigér' && editState.assertionId === o.assertionId;
            return (
              <View key={o.assertionId}>
                <OplysningRad
                  o={o}
                  medDato={medDato}
                  onGørKonklusion={() => onAction({ type: 'gørKonklusion', assertionId: o.assertionId })}
                  onRedigér={() => startRedigér(o)}
                  onSlet={() => onAction({ type: 'slet', assertionId: o.assertionId })}
                />
                {isEditing ? (
                  <InlineEditor
                    felt={felt} skjult={skjult}
                    vaerdi={scratch.vaerdi}
                    kilde={scratch.kilde}
                    label="Redigér oplysning"
                    dato={medDato ? scratch.dato : undefined}
                    gammelDato={o.dato?.raw ?? undefined}
                    onDato={(v) => setScratch((s) => ({ ...s, dato: v }))}
                    onVaerdi={(v) => setScratch((s) => ({ ...s, vaerdi: v }))}
                    onKilde={(v) => setScratch((s) => ({ ...s, kilde: v }))}
                    onGem={gem}
                    onAnnuller={annuller}
                  />
                ) : null}
              </View>
            );
          })}
          {isTilføjEdit ? (
            <InlineEditor
              felt={felt} skjult={skjult}
              vaerdi={scratch.vaerdi}
              kilde={scratch.kilde}
              label="Ny oplysning"
              dato={medDato ? scratch.dato : undefined}
              onDato={(v) => setScratch((s) => ({ ...s, dato: v }))}
              onVaerdi={(v) => setScratch((s) => ({ ...s, vaerdi: v }))}
              onKilde={(v) => setScratch((s) => ({ ...s, kilde: v }))}
              onGem={gem}
              onAnnuller={annuller}
            />
          ) : (
            <Pressable style={styles.addBtn} onPress={startTilføj}>
              <BtnLabel color={Colors.bordeaux}>+ Tilføj oplysning</BtnLabel>
            </Pressable>
          )}
        </View>
      ) : null}
    </View>
  );
}

// Redaktionelt tilføjede oplysninger har ALDRIG en linket source (source_id er hardkodet NULL i
// red_*_fakta-flowet — "PoC: kilde er fritekst") — deres eneste kilde-spor er citatTekst
// (fritekst-feltet redaktøren selv udfylder). At kun vise sourceTitel betød derfor at ALLE
// redaktionelt tilføjede oplysninger fremstod som "(kilde mangler)", selvom redaktøren rent
// faktisk havde indtastet en kildeangivelse (brugerfund 2026-07-23, spejler web-rettelsen).
export function kildeAf(o: Oplysning): string {
  const k = o.kilder[0];
  if (!k) return '(kilde mangler)';
  return [k.sourceTitel, k.side].filter(Boolean).join(', ') || k.citatTekst || '(kilde mangler)';
}

function OplysningRad({ o, medDato, onGørKonklusion, onRedigér, onSlet }: {
  o: Oplysning;
  medDato: boolean;
  onGørKonklusion: () => void;
  onRedigér: () => void;
  onSlet: () => void;
}) {
  return (
    <View style={[styles.opl, o.erKonklusion && styles.oplKonkl]}>
      <View style={{ flex: 1 }}>
        <Serif size={17}>{o.vaerdi}</Serif>
        <Mono size={8} color={Colors.inkMuted}>
          {o.erKonklusion ? 'konklusion' : 'oplysning'} · {kildeAf(o)}{medDato && o.dato?.raw && o.dato.raw !== o.vaerdi ? ` · dato: ${o.dato.raw}` : ''}
        </Mono>
      </View>
      <View style={{ flexDirection: 'row', gap: 8 }}>
        {!o.erKonklusion ? (
          <Pressable onPress={onGørKonklusion}>
            <Mono size={9} color={Colors.success}>Gør til konkl.</Mono>
          </Pressable>
        ) : null}
        <Pressable onPress={onRedigér}>
          <Mono size={9} color={Colors.inkMuted}>✎</Mono>
        </Pressable>
        <Pressable onPress={onSlet}>
          <Mono size={9} color={Colors.danger}>🗑</Mono>
        </Pressable>
      </View>
    </View>
  );
}

function InlineEditor({ felt, skjult, vaerdi, kilde, label, dato, gammelDato, onDato, onVaerdi, onKilde, onGem, onAnnuller }: {
  felt: string; skjult: boolean; vaerdi: string; kilde: string; label: string;
  dato?: string; onDato?: (v: string) => void; // dato: kun for felter med tekst + valgfri dato
  gammelDato?: string; // påstandens nuværende dato; databasen beholder den, når datofeltet tømmes
  onVaerdi: (v: string) => void; onKilde: (v: string) => void;
  onGem: () => void; onAnnuller: () => void;
}) {
  const laeserne = kildefeltTekst({ faktatype: FELT_FAKTATYPE[felt] ?? felt, kilde: 'ingen', skjult });
  return (
    <View style={styles.inlineEditor}>
      <Mono size={9} color={Colors.inkMuted} style={{ marginBottom: 6 }}>{label.toUpperCase()}</Mono>
      <TextInput
        style={styles.field}
        value={vaerdi}
        onChangeText={onVaerdi}
        placeholder="Værdi"
        placeholderTextColor={Colors.inkMuted}
        autoFocus
      />
      {dato !== undefined ? (
        <TextInput
          style={[styles.field, { marginTop: 6 }]}
          value={dato}
          onChangeText={onDato}
          placeholder="Dato, som kilden skriver den — valgfri"
          placeholderTextColor={Colors.inkMuted}
        />
      ) : null}
      {dato !== undefined && !dato.trim() && gammelDato ? (
        <Body size={12} color={Colors.inkMuted} style={{ marginTop: 6 }}>{`Tomt datofelt: den gamle dato (${gammelDato}) beholdes.`}</Body>
      ) : null}
      <TextInput
        style={[styles.field, { marginTop: 6 }]}
        value={kilde}
        onChangeText={onKilde}
        placeholder="Kilde (valgfri)"
        accessibilityHint={laeserne}
        placeholderTextColor={Colors.inkMuted}
      />
      <Body size={12} color={Colors.inkMuted} style={{ marginTop: 4 }}>{laeserne}</Body>
      <View style={{ flexDirection: 'row', gap: 8, marginTop: 10 }}>
        <Pressable style={[styles.gemBtn, { flex: 1 }]} onPress={onGem}>
          <BtnLabel color="#fff">Registrér</BtnLabel>
        </Pressable>
        <Pressable style={[styles.annullerBtn, { flex: 1 }]} onPress={onAnnuller}>
          <BtnLabel color={Colors.ink}>Annullér</BtnLabel>
        </Pressable>
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  card: { backgroundColor: Colors.surfaceRaised, borderWidth: 1, borderColor: Border.light,
    borderRadius: Radius.card, padding: 12, marginBottom: 8 },
  head: { flexDirection: 'row', alignItems: 'center', gap: 8 },
  opl: { flexDirection: 'row', alignItems: 'center', backgroundColor: Colors.surfaceGround,
    borderWidth: 1, borderColor: Border.light, borderRadius: Radius.badge + 1, padding: 10, marginTop: 8 },
  oplKonkl: { backgroundColor: Colors.successTint, borderColor: 'rgba(31,91,58,0.32)' },
  addBtn: { paddingVertical: 10, marginTop: 4 },
  stedRad: { flexDirection: 'row', alignItems: 'center', gap: 8, marginTop: 8 },
  inlineEditor: {
    backgroundColor: Colors.surfaceGround,
    borderWidth: 1,
    borderColor: Border.medium,
    borderRadius: Radius.card,
    padding: 12,
    marginTop: 8,
  },
  field: {
    backgroundColor: Colors.surfaceRaised,
    borderWidth: 1,
    borderColor: Border.light,
    borderRadius: Radius.field,
    padding: 10,
    fontSize: 15,
    color: Colors.ink,
    fontFamily: undefined, // sans default
  },
  gemBtn: {
    backgroundColor: Colors.success,
    borderRadius: Radius.field,
    padding: 12,
    alignItems: 'center',
  },
  annullerBtn: {
    backgroundColor: Colors.surfaceSunken,
    borderRadius: Radius.field,
    padding: 12,
    alignItems: 'center',
  },
});
