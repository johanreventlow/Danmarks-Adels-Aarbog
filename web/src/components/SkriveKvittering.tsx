// Kvittering nederst efter en skrivning (#552, etape 1). Almindeligt dansk; RPC-navn og JSON ligger foldet sammen under
// »Teknisk«. Læses op af skærmlæsere (role="status"), kan lukkes og bliver stående, til den lukkes eller næste skrivning.
// Ligger i en portal med zIndex 190, så den ses over billedvinduet, men under dialoger (200).
import { createPortal } from 'react-dom';
import { fortrydValg, type HistorikSaet } from '@daa/core';
import { T } from '../theme';
import { useSmalSkaerm } from '../useSmalSkaerm';
import { Link } from '../Link';
import { aendringTekst, tekniskKald, type AendringTekst } from '../data/aendringTekst';
import { oversaetFejl, type Change, type RpcCall } from '../data/redaktionWrite';

export type KvitteringPost = { entity: string; id: string };
export type Kvittering = {
  slags: 'gemt' | 'oevelse' | 'forslag' | 'konflikt'; // 'konflikt': en fortrydelse, databasen afviste uden tvang
  tekst: string;
  teknisk: string;
  linjer?: string[];
  /** Posten, der var åben, da skrivningen begyndte: »Se historik« går dertil. */
  post?: KvitteringPost;
  /** Det ene ændringssæt, opslaget fandt på handlingens nøgle. */
  saet?: HistorikSaet;
  /** Opslaget fejlede, og ændringen har ingen historik at gå til: »Prøv igen« slår op på samme nøgle. */
  opslagFejlet?: { noegle: string; henter: boolean };
  fortrudt?: boolean;
  /** En vej til det sted, ændringen endte på (Steder). */
  vis?: { tekst: string; post: { entity: 'steder'; id: string } };
  /** Teksten fra selve ændringen, når `tekst` er afløst af en konflikt: »Fortrudt: …« skal stadig nævne ændringen. */
  oprindeligTekst?: string;
};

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

/** Et svar, der gik tabt, men hvor ændringen blev fundet i databasen. */
export const medTabtSvar = (tekst: string, tabt?: true): string =>
  (tabt ? `${tekst.replace(/\.$/, '')}. Svaret gik tabt undervejs, men ændringen er gemt.` : tekst);

/** Kvittering for et svar fra submitChange: dansk tekst ud fra ændringen, RPC-navn og JSON kun under »Teknisk«. */
export function kvitteringFraSvar(change: Change, res: { dryRun: boolean; direkte: boolean; call: RpcCall; result?: unknown; svarTabt?: true }): Kvittering {
  const slags: Kvittering['slags'] = res.dryRun ? 'oevelse' : res.direkte ? 'gemt' : 'forslag';
  // RPC'ens svar bruges kun til en gemt skrivning (publicering melder det faktiske antal); et forslag og en øvelse har intet.
  const k = byggKvittering(slags, aendringTekst(change, slags === 'gemt' ? res.result : undefined), tekniskKald(res.call), res.dryRun && !res.direkte);
  return { ...k, tekst: medTabtSvar(k.tekst, res.svarTabt) };
}

const PRIKKER: Record<Kvittering['slags'], string> = { gemt: '#1f8a5b', oevelse: '#e7c98f', forslag: '#c28a2c', konflikt: '#c28a2c' };
const handlingKnap: React.CSSProperties = { border: 0, background: 'transparent', fontFamily: 'inherit', fontSize: 13, fontWeight: 600, color: T.bordeaux, cursor: 'pointer', padding: '2px 0' };

/** »Fortryd«, når sættet kan fortrydes, eller hvorfor ikke (når der er en grund), og vejen til historikken. */
function Handlinger({ k, onFortryd, onSeHistorik, onVis, onProevIgen }: {
  k: Kvittering; onProevIgen?: (noegle: string) => void; onFortryd?: (s: HistorikSaet) => void; onSeHistorik?: (p: KvitteringPost) => void; onVis?: (p: KvitteringPost) => void;
}) {
  if (k.fortrudt) return null;
  const valg = k.saet && k.slags !== 'konflikt' ? fortrydValg(k.saet) : null;
  const fortryd = valg?.slags === 'fortryd' && onFortryd;
  const grund = valg?.slags === 'ingen' && valg.tekst ? oversaetFejl(valg.tekst) : null;
  const historik = k.post && onSeHistorik;
  const vis = onVis ? k.vis : undefined;
  const igen = onProevIgen ? k.opslagFejlet : undefined;
  if (!fortryd && !grund && !historik && !vis && !igen) return null;
  return (
    <div style={{ display: 'flex', flexWrap: 'wrap', alignItems: 'center', gap: 14, marginTop: 6, marginLeft: 19 }}>
      {grund ? <span style={{ fontSize: 12.5, color: T.inkMuted }}>{grund}</span> : null}
      {igen ? <>
        <span style={{ fontSize: 12.5, color: T.inkMuted }}>Vi kunne ikke hente fortrydelsen.</span>
        <button type="button" disabled={igen.henter} onClick={() => onProevIgen!(igen.noegle)} style={handlingKnap}>Prøv igen</button>
      </> : null}
      {fortryd ? <button type="button" onClick={() => onFortryd(k.saet!)} style={handlingKnap}>Fortryd</button> : null}
      {historik ? <button type="button" onClick={() => onSeHistorik(k.post!)} style={handlingKnap}>Se historik</button> : null}
      {vis ? <button type="button" onClick={() => onVis!(vis.post)} style={handlingKnap}>{vis.tekst}</button> : null}
    </div>
  );
}

// Selve regionen (role="status") er altid monteret, også tom: skærmlæsere melder pålideligt kun om indhold, der
// ændres i en live-region, som allerede fandtes (#552 M3). Kortet inde i den vises kun, når der er en kvittering.
export function SkriveKvittering({ kvittering, onLuk, onFortryd, onSeHistorik, onVis, onProevIgen, tilbage }: {
  kvittering: Kvittering | null; onLuk: () => void; onProevIgen?: (noegle: string) => void;
  tilbage?: string | null; // siden, man kom fra via »Ret«
  onFortryd?: (s: HistorikSaet) => void; onSeHistorik?: (p: KvitteringPost) => void; onVis?: (p: KvitteringPost) => void;
}) {
  const smal = useSmalSkaerm(); // på en telefon står den over bundmenuen (redaktion/Ramme.tsx)
  return createPortal(
    <div data-kvittering role="status" style={{ position: 'fixed', left: 0, right: 0, bottom: smal ? 'calc(62px + env(safe-area-inset-bottom))' : 18, zIndex: 190, display: 'flex', justifyContent: 'center', pointerEvents: 'none', padding: '0 16px', fontFamily: T.sans }}>
      {kvittering ? <div style={{ pointerEvents: 'auto', maxWidth: 640, width: '100%', background: T.surfaceRaised, border: `1px solid ${T.lineStrong}`, borderRadius: 12, boxShadow: '0 12px 34px rgba(0,0,0,.25)', padding: '11px 14px' }}>
        <div style={{ display: 'flex', alignItems: 'flex-start', gap: 10 }}>
          <span aria-hidden style={{ width: 9, height: 9, borderRadius: '50%', background: PRIKKER[kvittering.slags], marginTop: 6, flex: 'none' }} />
          <div style={{ flex: 1, fontSize: 14, color: T.ink, lineHeight: 1.45 }}>
            <div data-testid="kvittering-tekst">{kvittering.tekst}</div>
            {kvittering.linjer?.map((linje, i) => <div key={i} style={{ fontSize: 13, color: T.inkSecondary }}>{linje}</div>)}
          </div>
          <button type="button" onClick={onLuk} style={{ border: 0, background: 'transparent', fontSize: 13, fontWeight: 600, color: T.inkMuted, cursor: 'pointer', padding: '2px 6px' }}>Luk</button>
        </div>
        <Handlinger k={kvittering} onFortryd={onFortryd} onSeHistorik={onSeHistorik} onVis={onVis} onProevIgen={onProevIgen} />
        {tilbage && <div style={{ marginTop: 6, marginLeft: 19 }}><Link href={tilbage} style={handlingKnap}>Tilbage til siden</Link></div>}
        {kvittering.teknisk.trim() !== '' && <details style={{ marginTop: 6, marginLeft: 19 }}>
          <summary style={{ fontSize: 12, color: T.inkMuted, cursor: 'pointer' }}>Teknisk</summary>
          <pre style={{ margin: '6px 0 0', fontFamily: T.mono, fontSize: 11.5, lineHeight: 1.45, color: T.inkSecondary, whiteSpace: 'pre-wrap', wordBreak: 'break-word', maxHeight: 220, overflowY: 'auto' }}>{kvittering.teknisk}</pre>
        </details>}
      </div> : null}
    </div>,
    document.body,
  );
}
