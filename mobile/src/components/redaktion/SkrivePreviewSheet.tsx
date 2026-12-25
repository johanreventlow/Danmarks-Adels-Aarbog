import { useEffect, useState } from 'react';
import { Modal, Pressable, ScrollView, StyleSheet, View } from 'react-native';
import { buildRpcCall, describeCall, erUafklaret, oversaetFejl, submitChange, type Change } from '../../data/redaktionWrite';
import { GemtUdenSvarFejl } from '../../data/handling';
import { useStore } from '../../store/useStore';
import { Border, Colors, Radius } from '../../theme/tokens';
import { BtnLabel, Mono, Serif } from '../Typography';

export function SkrivePreviewSheet({ change, onClose, onApplied, onError, onUafklaret }: {
  change: Change | null;
  onClose: () => void;
  onApplied: (result?: unknown) => void;
  // Ekstra hook (additiv, ingen ændring for eksisterende kaldere): rå fejlbesked,
  // før dansk oversættelse — bruges fx til at genkende DB-RAISE-mønstre (fortryd-konflikt).
  onError?: (rawMessage: string) => void;
  // Arket lukkes, efter at et kald ikke fik svar: kalderen henter igen. Kaldes før onClose. gemt: opslaget viste, at det står i
  // databasen, så formularen må ikke blive stående, som om det var uvist.
  onUafklaret?: (gemt: boolean) => void;
}) {
  const dryRun = useStore((s) => s.dryRun);
  const [status, setStatus] = useState<'idle' | 'busy' | 'ok' | 'err'>('idle');
  const [fejl, setFejl] = useState<string | null>(null);
  // Bliver stående, til ændringen er gemt eller skiftet: afvises et nyt forsøg, er det første kald stadig uafklaret.
  const [uafklaret, setUafklaret] = useState(false);
  const [gemtUdenSvar, setGemtUdenSvar] = useState(false); // gemt, men kalderen fik ikke det nye id: intet at prøve igen

  useEffect(() => {
    setStatus('idle');
    setFejl(null);
    setUafklaret(false);
    setGemtUdenSvar(false);
  }, [change]);

  if (!change) return null;

  const call = buildRpcCall(change);

  async function run() {
    setStatus('busy');
    setFejl(null);
    try {
      const res = await submitChange(change as Change, { dryRun });
      setStatus('ok');
      setUafklaret(false);
      if (!dryRun) onApplied('result' in res ? res.result : undefined);
    } catch (e) {
      const raw = e instanceof Error ? e.message : String(e);
      setFejl(oversaetFejl(raw));
      setStatus('err');
      if (e instanceof GemtUdenSvarFejl) setGemtUdenSvar(true);
      if (e instanceof GemtUdenSvarFejl || erUafklaret(raw)) setUafklaret(true);
      onError?.(raw);
    }
  }

  const seEfter = uafklaret && status !== 'busy';
  const lukArket = () => { if (uafklaret) onUafklaret?.(gemtUdenSvar); onClose(); };

  const btnLabel = seEfter
    ? 'Luk og se efter'
    : dryRun
    ? 'Forhåndsvis'
    : status === 'ok'
      ? 'Luk'
      : 'Skriv til basen';

  // Mens der skrives, kan arket ikke lukkes: et sent svar ville lukke det, der var åbnet imens, og en fejl gå tabt.
  const luk = status === 'busy' ? () => undefined : lukArket;

  return (
    <Modal visible transparent animationType="slide" onRequestClose={luk}>
      <Pressable testID="preview-baggrund" style={styles.backdrop} onPress={luk} />
      <View style={styles.sheet}>
        <Serif size={20} style={{ marginBottom: 10 }}>
          {dryRun ? 'Dry-run · skriver ikke' : 'LIVE · skriver til basen'}
        </Serif>
        <ScrollView style={{ maxHeight: 220 }}>
          <View style={styles.code}>
            <Mono size={11} color={Colors.inkOnInverse}>
              {call ? describeCall(call) : '(intet kald)'}
            </Mono>
          </View>
        </ScrollView>
        {fejl ? (
          <Mono size={11} color={Colors.bordeaux} style={{ marginTop: 8 }}>{fejl}</Mono>
        ) : null}
        {status === 'ok' ? (
          <Mono size={11} color={Colors.success} style={{ marginTop: 8 }}>
            {'✓ '}{dryRun ? 'Forhåndsvist' : 'Udført'}
          </Mono>
        ) : null}
        <Pressable
          style={[styles.btn, status === 'busy' && styles.btnDisabled]}
          disabled={status === 'busy'}
          onPress={seEfter ? lukArket : status === 'ok' && !dryRun ? onClose : run}
        >
          <BtnLabel color="#fff">{btnLabel}</BtnLabel>
        </Pressable>
        {status !== 'busy' && !gemtUdenSvar ? (
          <Pressable style={styles.cancelBtn} onPress={seEfter ? run : onClose}>
            <BtnLabel color={Colors.inkSecondary}>{seEfter ? 'Prøv igen' : 'Annullér'}</BtnLabel>
          </Pressable>
        ) : null}
      </View>
    </Modal>
  );
}

const styles = StyleSheet.create({
  backdrop: {
    flex: 1,
    backgroundColor: 'rgba(34,31,26,0.4)',
  },
  sheet: {
    backgroundColor: Colors.surfaceGround,
    borderTopLeftRadius: Radius.sheet,
    borderTopRightRadius: Radius.sheet,
    padding: 20,
    paddingBottom: 36,
    borderTopWidth: 1,
    borderColor: Border.light,
  },
  code: {
    backgroundColor: Colors.surfaceInverse,
    borderRadius: 8,
    padding: 12,
    marginBottom: 6,
  },
  btn: {
    backgroundColor: Colors.bordeaux,
    borderRadius: Radius.field,
    padding: 14,
    alignItems: 'center',
    marginTop: 12,
  },
  btnDisabled: {
    opacity: 0.5,
  },
  cancelBtn: {
    padding: 12,
    alignItems: 'center',
    marginTop: 4,
  },
});
