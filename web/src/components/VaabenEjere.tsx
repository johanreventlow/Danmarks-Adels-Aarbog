import { useState } from 'react';
import { T } from '../theme';
import { IkkeUdgivet } from './IkkeUdgivet';
import { forladSikkert, useMeldGemt, useUgemt } from '../data/ugemt';
import type { fetchVaabenEjere } from '../data/redaktionRead';

type EjerType = 'slaegt' | 'lineage';
type Ejer = { type: EjerType; id: string; navn: string; label: string; ikkeUdgivet?: boolean };
const linjeEjer = (l: { id: string; navn: string; kode: string | null }): Ejer =>
  ({ type: 'lineage', id: l.id, navn: l.navn, label: l.kode == null ? l.navn : `${l.navn} (${l.kode})` });
const noegle = (type: EjerType, id: string) => `${type}:${id}`;

export function VaabenEjere({ vaabenId, data, onSaet }: {
  vaabenId: string;
  data: Awaited<ReturnType<typeof fetchVaabenEjere>>;
  onSaet: (ejerType: EjerType, ejerId: string, vaabenId: string | null) => Promise<boolean | void>; // false = ikke gemt (øvelse eller fejl)
}) {
  const [bekraeft, setBekraeft] = useState<string | null>(null);
  const [gemmer, setGemmer] = useState(false);

  const ejere: Ejer[] = [
    ...data.slaegter.flatMap((s): Ejer[] => [
      { type: 'slaegt', id: s.id, navn: s.navn, label: `Slægten ${s.navn}`, ikkeUdgivet: s.ikkeUdgivet },
      ...data.linjer.filter((l) => l.slaegtId === s.id).map(linjeEjer),
    ]),
    ...data.linjer.filter((l) => !data.slaegter.some((s) => s.id === l.slaegtId)).map(linjeEjer),
  ];
  const koblinger = data.koblinger.flatMap((k) => (k.ejerType === 'person' ? [] : [k])); // personer: VaabenPersoner
  const valgte = new Set(koblinger.filter((k) => k.vaabenId === vaabenId).map((k) => noegle(k.ejerType, k.ejerId)));
  const harVaaben = new Set(koblinger.map((k) => noegle(k.ejerType, k.ejerId)));
  const delt = data.slaegter.some((s) => valgte.has(noegle('slaegt', s.id))
    && data.linjer.some((l) => l.slaegtId === s.id && valgte.has(noegle('lineage', l.id))));

  // Afkrydsningerne gemmes straks; det eneste ugemte er den åbne »Erstatter …«.
  const registerNoegle = `vaaben:${vaabenId}`;
  const meldGemt = useMeldGemt();
  useUgemt({ noegle: registerNoegle, navn: `Våben for ${ejere.find((e) => noegle(e.type, e.id) === bekraeft)?.navn ?? ''}`,
    aendret: bekraeft !== null, nulstil: () => setBekraeft(null) });

  async function gem(ejer: Ejer, valgtVaaben: string | null) {
    if (gemmer) return;
    setGemmer(true);
    try {
      if (await onSaet(ejer.type, ejer.id, valgtVaaben) === false) return; // bekræftelsen bliver stående
      setBekraeft(null);
      meldGemt(registerNoegle);
    } finally {
      setGemmer(false);
    }
  }

  return (
    <section>
      <h3 style={{ margin: '24px 0 10px', fontFamily: T.mono, fontSize: 10, letterSpacing: '.14em', textTransform: 'uppercase', color: T.goldInk }}>
        Våben for
      </h3>
      <div style={{ background: T.surfaceGround, border: `1px solid ${T.line}`, borderRadius: 12, padding: '14px 15px', display: 'grid', gap: 8 }}>
        {ejere.map((ejer) => {
          const key = noegle(ejer.type, ejer.id);
          const valgt = valgte.has(key);
          const afventerBekraeftelse = bekraeft === key && !valgt && harVaaben.has(key);
          return (
            <div key={key} style={ejer.type === 'lineage' ? { paddingLeft: 22 } : undefined}>
              <label style={{ display: 'flex', alignItems: 'center', gap: 8, fontSize: 14, color: T.ink }}>
                <input type="checkbox" checked={valgt} disabled={gemmer} onChange={(e) => {
                  if (afventerBekraeftelse) return; // »Erstatter …« er allerede åben for netop denne ejer
                  const til = e.target.checked;
                  forladSikkert(() => {
                    if (til && harVaaben.has(key)) setBekraeft(key);
                    else { setBekraeft(null); void gem(ejer, til ? vaabenId : null); }
                  }, registerNoegle);
                }} />
                {ejer.label}
              </label>
              {ejer.ikkeUdgivet && <div style={{ margin: '3px 0 0 22px' }}><IkkeUdgivet /></div>}
              {afventerBekraeftelse && (
                <div style={{ display: 'flex', alignItems: 'center', flexWrap: 'wrap', gap: 8, marginTop: 6, fontSize: 13, color: T.inkMuted }}>
                  <span>Erstatter {ejer.navn}s nuværende våben</span>
                  <button type="button" disabled={gemmer} onClick={() => void gem(ejer, vaabenId)}
                    style={{ border: 0, borderRadius: 7, padding: '6px 10px', cursor: 'pointer', color: T.onBordeaux, background: T.bordeaux }}>
                    Bekræft
                  </button>
                  <button type="button" disabled={gemmer} onClick={() => setBekraeft(null)}
                    style={{ border: `1px solid ${T.lineStrong}`, borderRadius: 7, padding: '6px 10px', cursor: 'pointer', color: T.ink, background: T.surfaceGround }}>
                    Annullér
                  </button>
                </div>
              )}
            </div>
          );
        })}
        {delt && <div style={{ fontSize: 13, color: T.inkMuted }}>Samme våben vises som slægtens og linjens</div>}
      </div>
    </section>
  );
}
