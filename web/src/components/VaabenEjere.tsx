import { useState } from 'react';
import { T } from '../theme';
import type { fetchVaabenEjere } from '../data/redaktionRead';

type EjerType = 'slaegt' | 'lineage';
type Ejer = { type: EjerType; id: string; navn: string; label: string };
const noegle = (type: EjerType, id: string) => `${type}:${id}`;

export function VaabenEjere({ vaabenId, data, onSaet }: {
  vaabenId: string;
  data: Awaited<ReturnType<typeof fetchVaabenEjere>>;
  onSaet: (ejerType: EjerType, ejerId: string, vaabenId: string | null) => Promise<void>;
}) {
  const [bekraeft, setBekraeft] = useState<string | null>(null);
  const [gemmer, setGemmer] = useState(false);

  const ejere: Ejer[] = [
    ...data.slaegter.map((s): Ejer => ({ type: 'slaegt', id: s.id, navn: s.navn, label: `Slægten ${s.navn}` })),
    ...data.linjer.map((l): Ejer => ({
      type: 'lineage', id: l.id, navn: l.navn, label: l.kode == null ? l.navn : `${l.navn} (${l.kode})`,
    })),
  ];
  const valgte = new Set(data.koblinger.filter((k) => k.vaabenId === vaabenId).map((k) => noegle(k.ejerType, k.ejerId)));
  const harVaaben = new Set(data.koblinger.map((k) => noegle(k.ejerType, k.ejerId)));
  const delt = data.slaegter.some((s) => valgte.has(noegle('slaegt', s.id)))
    && data.linjer.some((l) => valgte.has(noegle('lineage', l.id)));

  async function gem(ejer: Ejer, valgtVaaben: string | null) {
    setBekraeft(null);
    setGemmer(true);
    try {
      await onSaet(ejer.type, ejer.id, valgtVaaben);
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
            <div key={key}>
              <label style={{ display: 'flex', alignItems: 'center', gap: 8, fontSize: 14, color: T.ink }}>
                <input type="checkbox" checked={valgt} disabled={gemmer} onChange={(e) => {
                  if (e.target.checked && harVaaben.has(key)) setBekraeft(key);
                  else void gem(ejer, e.target.checked ? vaabenId : null);
                }} />
                {ejer.label}
              </label>
              {afventerBekraeftelse && (
                <div style={{ display: 'flex', alignItems: 'center', flexWrap: 'wrap', gap: 8, marginTop: 6, fontSize: 13, color: T.inkMuted }}>
                  <span>Erstatter {ejer.navn}s nuværende våben</span>
                  <button type="button" onClick={() => void gem(ejer, vaabenId)}
                    style={{ border: 0, borderRadius: 7, padding: '6px 10px', cursor: 'pointer', color: T.onBordeaux, background: T.bordeaux }}>
                    Bekræft
                  </button>
                  <button type="button" onClick={() => setBekraeft(null)}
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
