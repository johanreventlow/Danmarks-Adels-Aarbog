// »Du har ugemte ændringer« (#552). Monteres én gang af Redaktion; registret i data/ugemt.ts styrer, hvornår den vises.
import { useId, useRef, useSyncExternalStore } from 'react';
import { abonnerUgemt, hentUgemtSpoergsmaal, svarUgemt } from '../data/ugemt';
import { T } from '../theme';
import { Dialog } from './kortredaktoer/Dialog';
import { PanelGraense } from './PanelGraense';

export function UgemtDialog() {
  const spoergsmaal = useSyncExternalStore(abonnerUgemt, hentUgemtSpoergsmaal);
  const blivRef = useRef<HTMLButtonElement>(null);
  const tekstId = useId();
  if (!spoergsmaal) return null;
  const bliv = () => svarUgemt(false);
  // Grænsen ligger herinde (#860, R39-11): forsvandt hele komponenten, blev der ikke spurgt ved næste sideskift.
  return (
    <PanelGraense navn="Du har ugemte ændringer" noegle={spoergsmaal} onLuk={bliv} tegn={() => (
    <Dialog titel="Du har ugemte ændringer" onLuk={bliv} startFokus={blivRef} oeverst beskrevetAf={tekstId}>
      <div id={tekstId} style={{ fontSize: 14, marginTop: 10 }}>
        Dette går tabt, hvis du går videre uden at gemme:
        <ul style={{ margin: '6px 0 0', paddingLeft: 20 }}>
          {spoergsmaal.navne.map((navn, i) => <li key={i}>{navn}</li>)}
        </ul>
      </div>
      <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8, marginTop: 14 }}>
        <button ref={blivRef} type="button" onClick={bliv}>Bliv</button>
        <button type="button" onClick={() => svarUgemt(true)}
          style={{ background: T.danger, color: '#fff', border: `1px solid ${T.danger}`, borderRadius: 6 }}>Forlad uden at gemme</button>
      </div>
    </Dialog>
    )} />
  );
}
