// Redaktionens fælles liste (#552, etape 3): alle slags poster vises ens. Bred (ingen post valgt) har alle kolonner; smal (ved
// siden af en post) har navn og nøgleoplysning.
import { useEffect, useRef, type CSSProperties, type ReactNode } from 'react';
import { Link } from '../Link';
import { initials } from '../data/format';
import { T } from '../theme';
import { skrivAdresse, type RedAdresse } from './adresse';
import type { ListeRaekke, Slags } from './slags';

const KOLONNER = 'minmax(0, 3fr) minmax(0, 2fr) minmax(0, 3fr) minmax(0, 2fr)';
const AFKORT: CSSProperties = { whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' };
const vaelger = (paa: boolean): CSSProperties => ({ border: 0, borderRadius: 6, padding: '5px 9px', cursor: 'pointer', fontFamily: T.sans, fontSize: 12.5,
  fontWeight: 600, background: paa ? T.bordeaux : T.surfaceSunken, color: paa ? T.onBordeaux : T.inkSecondary });

// Bred: knapper. Smal: en valgmenu, for dér ville et filter »Privat« stå som knap lige ved siden af postens egen »Privat«-knap.
function Valgrad({ navn, bred, valgt, valg, onVaelg }: { navn: string; bred: boolean; valgt: string; valg: readonly { key: string; label: string }[]; onVaelg: (key: string) => void }) {
  if (!bred) return (
    <select aria-label={navn} value={valgt} onChange={(e) => onVaelg(e.target.value)} style={{ flex: 1, minWidth: 0, fontSize: 12.5, padding: '5px 6px', borderRadius: 6, border: `1px solid ${T.lineStrong}`, background: T.surfaceRaised, color: T.ink }}>
      {valg.map((v) => <option key={v.key} value={v.key}>{v.label}</option>)}
    </select>
  );
  return (
    <div role="group" aria-label={navn} style={{ display: 'flex', flexWrap: 'wrap', gap: 6, ...(navn === 'Sortering' ? { marginLeft: 'auto' } : {}) }}>
      {valg.map((v) => <button key={v.key} type="button" aria-pressed={v.key === valgt} style={vaelger(v.key === valgt)} onClick={() => onVaelg(v.key)}>{v.label}</button>)}
    </div>
  );
}

export function PostListe({ slags, tilstand, raekker, ialt, adresse, valgtId, bred, postVisning = null, onProevIgen, onAabn, onSoeg, onSkift, handling, overListen, foerRaekke, besked, rul = 0, udenMaerke }: {
  slags: Slags;
  tilstand: 'henter' | 'fejl' | 'klar';
  /** Allerede søgt, filtreret og sorteret (data/redaktionLister.ts). */
  raekker: readonly ListeRaekke[];
  ialt: number;
  adresse: RedAdresse;
  valgtId: string | null;
  bred: boolean;
  /** Den side, en række åbner. */
  postVisning?: 'samlet' | null;
  onProevIgen: () => void;
  /** rul: hvor langt der er rullet, så listen kan genfindes samme sted (prop'en rul). */
  onAabn: (id: string, rul: number) => void;
  onSoeg: (q: string) => void;
  onSkift: (ret: Partial<RedAdresse>) => void;
  /** Ved søgefeltet: skift af visning og »+ Opret …«. */
  handling?: { titel?: ReactNode; opret?: ReactNode };
  overListen?: ReactNode;
  /** Overskrift foran en række, fx et bogstav eller en slægt. */
  foerRaekke?: (r: ListeRaekke, forrige: ListeRaekke | undefined) => ReactNode;
  besked?: ReactNode;
  rul?: number;
  /** Et mærke, brugeren ikke kan filtrere på. */
  udenMaerke?: string;
}) {
  const boks = useRef<HTMLDivElement>(null);
  const klar = tilstand === 'klar';
  // Tilbage til listen: samme sted som før. Ved siden af en post: postens egen række er synlig.
  useEffect(() => {
    if (!klar || !boks.current) return;
    if (!valgtId) boks.current.scrollTop = rul;
    else boks.current.querySelector('[aria-current="true"]')?.scrollIntoView?.({ block: 'nearest' });
    // rul gælder kun, når listen vises; senere rulning er brugerens egen.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [klar, bred, valgtId]);
  const navne = new Map(slags.liste?.maerker.map((m) => [m.key, m.label]));
  const maerkeTekst = (r: ListeRaekke) => r.maerker.map((m) => navne.get(m) ?? m).join(' · ');
  const afgraenset = adresse.q.trim() !== '' || adresse.filter !== null || raekker.length !== ialt;
  const flertal = slags.flertal.toLowerCase();
  const maerker = (slags.liste?.maerker ?? []).filter((m) => m.key !== udenMaerke);
  const sorteringer = slags.liste?.sorteringer ?? [];
  const midt: CSSProperties = { padding: '22px 10px', textAlign: 'center', fontSize: 13.5, color: T.inkMuted };
  const raekke = (r: ListeRaekke) => (
    <Link key={r.id} href={skrivAdresse({ ...adresse, recordId: r.id, visning: postVisning })} onNavigate={() => onAabn(r.id, boks.current?.scrollTop ?? 0)} aria-current={r.id === valgtId ? 'true' : undefined}
      style={{ display: 'flex', alignItems: 'center', gap: 11, padding: 9, borderRadius: 9, scrollMarginTop: 170, background: r.id === valgtId ? T.surfaceSunken : 'transparent' }}>
      <span aria-hidden style={{ width: 30, height: 30, borderRadius: slags.key === 'person' ? '50%' : 7, background: T.surfaceSunken, border: `1px solid ${T.line}`, display: 'flex', alignItems: 'center',
        justifyContent: 'center', fontFamily: T.serif, fontSize: 13, fontWeight: 600, color: T.bordeaux, flex: 'none' }}>{slags.key === 'person' ? initials(r.navn) : slags.ikon}</span>
      {bred ? (
        <span style={{ flex: 1, minWidth: 0, display: 'grid', gridTemplateColumns: KOLONNER, gap: 14, alignItems: 'baseline', fontSize: 13.5, color: T.inkSecondary }}>
          <span title={r.navn} style={{ ...AFKORT, fontFamily: T.serif, fontSize: 16.5, fontWeight: 600, color: T.ink }}>{r.navn}</span>
          <span title={r.noegle} style={AFKORT}>{r.noegle}</span>
          <span title={r.sted} style={AFKORT}>{r.sted}</span>
          <span title={maerkeTekst(r)} style={{ ...AFKORT, color: T.danger }}>{maerkeTekst(r)}</span>
        </span>
      ) : (
        <>
          <span style={{ flex: 1, minWidth: 0 }}>
            <span style={{ ...AFKORT, display: 'block', fontFamily: T.serif, fontSize: 16.5, fontWeight: 600, lineHeight: 1.05 }}>{r.navn}</span>
            {/* Samme person og samme par står ofte i to udgaver; i den smalle liste kan de kun kendes fra hinanden på udgaven. */}
            <span style={{ ...AFKORT, display: 'block', fontFamily: T.mono, fontSize: 10, color: T.inkMuted, marginTop: 1 }}>{(slags.key === 'family' ? [r.noegle, r.sted] : [r.noegle]).filter(Boolean).join(' · ')}</span>
            {slags.key === 'person' && r.sted && <span title={r.sted} style={{ ...AFKORT, display: 'block', fontFamily: T.mono, fontSize: 10, color: T.inkMuted, marginTop: 1 }}>{r.sted}</span>}
          </span>
          {r.maerker.includes('privat') && <span style={{ fontFamily: T.mono, fontSize: 9, letterSpacing: '.06em', textTransform: 'uppercase', color: T.danger, flex: 'none' }}>privat</span>}
        </>
      )}
    </Link>
  );
  return (
    <div ref={boks} data-scroll style={{ /* Uden en åben post ved siden af (telefon) har listen hele bredden. */ ...(bred || !valgtId ? { flex: 1, minWidth: 0 } : { flex: 'none', width: 286, maxWidth: '100%', borderRight: `1px solid ${T.line}` }), background: T.surfaceGround, overflowY: 'auto', display: 'flex', flexDirection: 'column' }}>
      <div style={{ padding: '16px 16px 10px', position: 'sticky', top: 0, background: T.surfaceGround, zIndex: 2 }}>
        <div style={{ display: 'flex', alignItems: 'baseline', justifyContent: 'space-between', flexWrap: 'wrap', marginBottom: 9, gap: 8 }}>
          <h1 style={{ margin: 0, fontFamily: T.serif, fontSize: 21, fontWeight: 600 }}>
            {slags.flertal}{tilstand === 'klar' && ` · ${afgraenset ? `${raekker.length} af ${ialt}` : ialt}`}
          </h1>
          {handling?.titel}
        </div>
        <input value={adresse.q} onChange={(e) => onSoeg(e.target.value)} placeholder="Søg…" aria-label={`Søg i ${flertal}`}
          style={{ width: '100%', maxWidth: 520, boxSizing: 'border-box', fontSize: 14, color: T.ink, background: T.surfaceRaised, border: `1px solid ${T.lineStrong}`, borderRadius: 8, padding: '9px 11px' }} />
        {handling?.opret}
        {(maerker.length > 0 || sorteringer.length > 1) && (
          <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6, marginTop: 10 }}>
            {maerker.length > 0 && <Valgrad navn="Filter" bred={bred} valgt={adresse.filter ?? ''} valg={bred ? maerker : [{ key: '', label: 'Alle' }, ...maerker]}
              onVaelg={(k) => onSkift({ filter: k === '' || k === adresse.filter ? null : k })} />}
            {sorteringer.length > 1 && <Valgrad navn="Sortering" bred={bred} valgt={adresse.sortering ?? sorteringer[0].key} valg={sorteringer}
              onVaelg={(k) => onSkift({ sortering: k === sorteringer[0].key ? null : k })} />}
          </div>
        )}
      </div>
      {besked}
      {overListen}
      <div style={{ padding: '2px 10px 12px' }}>
        {tilstand === 'henter' ? <div role="status" style={midt}>Henter…</div>
          : tilstand === 'fejl' ? <div role="alert" style={{ ...midt, color: T.danger }}>Kunne ikke hentes. <button type="button" onClick={onProevIgen}>Prøv igen</button></div>
            : raekker.length === 0 ? <div style={midt}>{afgraenset ? 'Ingen træffere' : `Ingen ${flertal} endnu`}</div>
              : raekker.map((r, i) => {
                const foer = foerRaekke?.(r, raekker[i - 1]);
                return foer ? <div key={`foer:${r.id}`}>{foer}{raekke(r)}</div> : raekke(r);
              })}
      </div>
    </div>
  );
}
