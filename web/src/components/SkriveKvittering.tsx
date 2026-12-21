// Kvittering nederst efter en skrivning (#552, etape 1). Almindeligt dansk; RPC-navn og JSON ligger foldet sammen under
// »Teknisk«. Læses op af skærmlæsere (role="status"), kan lukkes og bliver stående, til den lukkes eller næste skrivning.
// Ligger i en portal med zIndex 190, så den ses over billedvinduet, men under dialoger (200).
import { createPortal } from 'react-dom';
import { T } from '../theme';
import { aendringTekst, tekniskKald, type AendringTekst } from '../data/aendringTekst';
import type { Change, RpcCall } from '../data/redaktionWrite';

export type Kvittering = { slags: 'gemt' | 'oevelse' | 'forslag'; tekst: string; teknisk: string };

/**
 * Sætter kvitteringens tekst efter slags. Et forslag kaldes aldrig »gemt«; i øvetilstand er intet gemt (eller, for et
 * forslag, sendt: `forslagIOevelse`).
 */
export function byggKvittering(slags: Kvittering['slags'], t: AendringTekst, teknisk: string, forslagIOevelse = false): Kvittering {
  const tekst = slags === 'gemt' ? t.udfoert
    : slags === 'oevelse' ? (forslagIOevelse
      ? `Øvetilstand: ville sende forslag om at ${t.villeGoere}. Intet er sendt.`
      : `Øvetilstand: ville ${t.villeGoere}. Intet er gemt.`)
    : `Forslag sendt om at ${t.villeGoere}. Det behandles endnu ikke, så ændringen er ikke slået igennem.`;
  return { slags, tekst, teknisk };
}

/** Kvittering for et svar fra submitChange: dansk tekst ud fra ændringen, RPC-navn og JSON kun under »Teknisk«. */
export function kvitteringFraSvar(change: Change, res: { dryRun: boolean; direkte: boolean; call: RpcCall; result?: unknown }): Kvittering {
  const slags: Kvittering['slags'] = res.dryRun ? 'oevelse' : res.direkte ? 'gemt' : 'forslag';
  // RPC'ens svar bruges kun til en gemt skrivning (publicering melder det faktiske antal); et forslag og en øvelse har intet.
  return byggKvittering(slags, aendringTekst(change, slags === 'gemt' ? res.result : undefined), tekniskKald(res.call), res.dryRun && !res.direkte);
}

const PRIKKER: Record<Kvittering['slags'], string> = { gemt: '#1f8a5b', oevelse: '#e7c98f', forslag: '#c28a2c' };

// Selve regionen (role="status") er altid monteret, også tom: skærmlæsere melder pålideligt kun om indhold, der
// ændres i en live-region, som allerede fandtes (#552 M3). Kortet inde i den vises kun, når der er en kvittering.
export function SkriveKvittering({ kvittering, onLuk }: { kvittering: Kvittering | null; onLuk: () => void }) {
  return createPortal(
    <div data-kvittering role="status" style={{ position: 'fixed', left: 0, right: 0, bottom: 18, zIndex: 190, display: 'flex', justifyContent: 'center', pointerEvents: 'none', padding: '0 16px' }}>
      {kvittering ? <div style={{ pointerEvents: 'auto', maxWidth: 640, width: '100%', background: T.surfaceRaised, border: `1px solid ${T.lineStrong}`, borderRadius: 12, boxShadow: '0 12px 34px rgba(0,0,0,.25)', padding: '11px 14px' }}>
        <div style={{ display: 'flex', alignItems: 'flex-start', gap: 10 }}>
          <span aria-hidden style={{ width: 9, height: 9, borderRadius: '50%', background: PRIKKER[kvittering.slags], marginTop: 6, flex: 'none' }} />
          <div style={{ flex: 1, fontSize: 14, color: T.ink, lineHeight: 1.45 }}>{kvittering.tekst}</div>
          <button type="button" onClick={onLuk} style={{ border: 0, background: 'transparent', fontSize: 13, fontWeight: 600, color: T.inkMuted, cursor: 'pointer', padding: '2px 6px' }}>Luk</button>
        </div>
        {kvittering.teknisk.trim() !== '' && <details style={{ marginTop: 6, marginLeft: 19 }}>
          <summary style={{ fontSize: 12, color: T.inkMuted, cursor: 'pointer' }}>Teknisk</summary>
          <pre style={{ margin: '6px 0 0', fontFamily: T.mono, fontSize: 11.5, lineHeight: 1.45, color: T.inkSecondary, whiteSpace: 'pre-wrap', wordBreak: 'break-word', maxHeight: 220, overflowY: 'auto' }}>{kvittering.teknisk}</pre>
        </details>}
      </div> : null}
    </div>,
    document.body,
  );
}
