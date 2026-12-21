import { useState } from 'react';
import type { HistPost } from '../../data/historik';
import { T } from '../../theme';
import type { FortrydUdfald } from '../HistorikPanel';

export type KvitteringData = {
  maalId: string;
  maalNavn: string;
  visMaal: boolean;
  linjer: string[];
  fortrydPost: HistPost | null;
  fortrudt?: boolean;
};

const knap: React.CSSProperties = {
  fontSize: 13, fontWeight: 600, color: T.bordeaux, border: 0, background: 'transparent', padding: 0,
};

export function Kvittering({ maalId, maalNavn, visMaal, linjer, fortrydPost, fortrudt, travl = false, onFortryd, onVisMaal }: KvitteringData & {
  travl?: boolean;
  onFortryd: (post: HistPost, force: boolean) => Promise<FortrydUdfald>;
  onVisMaal: (id: string) => void;
}) {
  const [konfliktId, setKonfliktId] = useState<string | null>(null);
  const [venter, setVenter] = useState(false);

  async function fortryd(force: boolean) {
    if (!fortrydPost || travl || venter) return;
    setVenter(true);
    setKonfliktId(null);
    try {
      if (await onFortryd(fortrydPost, force) === 'konflikt') setKonfliktId(fortrydPost.id);
    } finally {
      setVenter(false);
    }
  }

  return (
    <div style={{ margin: '12px 22px 0', padding: '10px 12px', border: `1px solid ${T.line}`, borderRadius: 8, background: T.surfaceGround, fontSize: 13, color: T.ink }}>
      <div role="status">
        <div>Ændring i ›{maalNavn}‹</div>
        <div style={fortrudt ? { color: T.inkMuted } : undefined}>
          {fortrudt ? <strong>Før fortrydelsen:</strong> : null}
          {linjer.map((linje, i) => <div key={i}>{linje}</div>)}
        </div>
      </div>
      {fortrydPost && konfliktId === fortrydPost.id ? (
        <div style={{ marginTop: 6 }}>Nyere ændring rører samme data — fortrydes der alligevel, overskrives den.</div>
      ) : null}
      <div style={{ display: 'flex', flexWrap: 'wrap', gap: '6px 14px', marginTop: 6 }}>
        {!fortrydPost ? <span>{fortrudt ? 'Fortrudt.' : `Fortryd i ›${maalNavn}‹s Historik`}</span> : konfliktId === fortrydPost.id ? (
          <>
            <button type="button" disabled={travl || venter} style={knap} onClick={() => void fortryd(true)}>Fortryd alligevel</button>
            <button type="button" disabled={travl || venter} style={knap} onClick={() => setKonfliktId(null)}>Annullér</button>
          </>
        ) : (
          <button type="button" disabled={travl || venter} style={knap} onClick={() => void fortryd(false)}>Fortryd</button>
        )}
        {visMaal ? <button type="button" style={knap} onClick={() => onVisMaal(maalId)}>Vis ›{maalNavn}‹</button> : null}
      </div>
    </div>
  );
}
