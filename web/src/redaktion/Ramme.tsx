// Redaktionens ramme (#552, etape 3): menuen med seks pladser, søgefeltet, øvetilstand og bunden på en telefon. Alle punkter er
// rigtige links, og al navigation går gennem vagten for ugemt tekst (router.ts).
import { useEffect, useRef, useState, type CSSProperties, type ReactNode } from 'react';
import { PanelGraense } from '../components/PanelGraense';
import { Link } from '../Link';
import { navigate } from '../router';
import { T } from '../theme';
import { useSmalSkaerm } from '../useSmalSkaerm';
import { redaktionPath, skrivAdresse, type RedAdresse } from './adresse';
import { SLAGS, slagsFor, type Plads } from './slags';

type Punkt = { key: string; label: string; plads: Plads };
const OVERBLIK: Punkt = { key: 'overblik', label: 'Overblik', plads: 'overblik' };
const TOP: Punkt[] = [
  { key: 'person', label: 'Personer', plads: 'personer' }, { key: 'estate', label: 'Godser', plads: 'godser' },
  { key: 'steder', label: 'Steder', plads: 'steder' }, { key: 'media', label: 'Billeder', plads: 'billeder' },
];
const punkter = (pladser: readonly Plads[]): Punkt[] => SLAGS.filter((s) => s.iMenu && pladser.includes(s.plads)).map((s) => ({ key: s.key, label: s.flertal, plads: s.plads }));
const punkt = (aktiv: boolean): CSSProperties => ({ padding: '7px 11px', borderRadius: 8, fontSize: 14, fontWeight: 600, whiteSpace: 'nowrap', color: aktiv ? T.onBordeaux : T.inkSecondary, background: aktiv ? T.bordeaux : 'transparent' });
const knap: CSSProperties = { border: 0, fontFamily: T.sans, cursor: 'pointer' };

/** Knappen »Mere« med sine punkter. Lukker ved valg, Escape og klik udenfor. */
function Mere({ punkter: liste, aktiv, slags, op = false }: { punkter: Punkt[]; aktiv: boolean; slags: string; op?: boolean }) {
  const [aaben, setAaben] = useState(false);
  const boks = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (!aaben) return;
    const klik = (e: MouseEvent) => { if (!boks.current?.contains(e.target as Node)) setAaben(false); };
    const tast = (e: KeyboardEvent) => { if (e.key === 'Escape') setAaben(false); };
    document.addEventListener('mousedown', klik);
    document.addEventListener('keydown', tast);
    return () => { document.removeEventListener('mousedown', klik); document.removeEventListener('keydown', tast); };
  }, [aaben]);
  return (
    <div ref={boks} style={{ position: 'relative' }}>
      <button type="button" aria-expanded={aaben} onClick={() => setAaben((v) => !v)} style={{ ...knap, ...punkt(aktiv) }}>Mere <span aria-hidden>{op ? '▴' : '▾'}</span></button>
      {aaben && (
        // Et valgt punkt lukker menuen, også når vagten for ugemt tekst spørger først.
        <div onClick={() => setAaben(false)} style={{ position: 'absolute', [op ? 'bottom' : 'top']: 'calc(100% + 8px)', right: 0, zIndex: 40, minWidth: 210, maxHeight: '70vh', overflowY: 'auto', display: 'flex', flexDirection: 'column', gap: 2, padding: 6, background: T.surfaceRaised, border: `1px solid ${T.lineStrong}`, borderRadius: 10, boxShadow: '0 8px 24px rgba(34,31,26,.18)' }}>
          {liste.map((p) => <Link key={p.key} href={redaktionPath(p.key, null)} aria-current={p.key === slags ? 'page' : undefined} style={punkt(p.key === slags)}>{p.label}</Link>)}
        </div>
      )}
    </div>
  );
}

function Soegefelt() {
  const [q, setQ] = useState('');
  return (
    <form role="search" onSubmit={(e) => { e.preventDefault(); navigate(skrivAdresse({ entity: 'soeg', q })); }}>
      <input type="search" aria-label="Søg på tværs" placeholder="Søg, og tryk Enter" value={q} onChange={(e) => setQ(e.target.value)}
        style={{ width: 150, fontFamily: T.sans, fontSize: 14, padding: '7px 10px', border: `1px solid ${T.lineStrong}`, borderRadius: 8, background: T.surfaceGround, color: T.ink }} />
    </form>
  );
}

export function Ramme({ adresse, rolle, bruger, dryRun, dryRunLaast, onDryRun, onLogout, children }: {
  adresse: RedAdresse;
  rolle: string;
  bruger: string;
  dryRun: boolean;
  /** Et billede er ved at blive lagt op: øvetilstanden kan ikke skiftes imens. */
  dryRunLaast: boolean;
  onDryRun: (til: boolean) => void;
  onLogout: () => void;
  children: ReactNode;
}) {
  const smal = useSmalSkaerm();
  const redaktoer = rolle === 'redaktion';
  const slags = slagsFor(adresse.entity);
  const plads: Plads | null = adresse.entity === 'overblik' ? 'overblik' : slags?.plads ?? null;
  // Andre end redaktører ser ikke Overblik, så arbejdskøerne står under »Mere« for dem.
  const koeer: Plads[] = redaktoer ? [] : ['overblik'];
  const top = redaktoer ? [OVERBLIK, ...TOP] : TOP;
  const faner = plads === 'personer' || plads === 'godser' ? punkter([plads]) : [];
  // Listerne og den samlede personside er lavet til en telefon.
  const bedstPaaComputer = smal && !!slags?.bedstPaaComputer && adresse.visning !== 'samlet' && !(slags.liste && !adresse.recordId && !adresse.visning);
  const link = (p: Punkt) => <Link key={p.key} href={redaktionPath(p.key, null)} aria-current={p.plads === plads ? 'page' : undefined} style={punkt(p.plads === plads)}>{p.label}</Link>;
  return (
    <div style={{ height: '100dvh', display: 'flex', flexDirection: 'column', background: T.surfaceGround, fontFamily: T.sans, color: T.ink, overflow: 'hidden' }}>
      <PanelGraense navn="Topbjælken" tegn={() => (
        <header style={{ flex: 'none', display: 'flex', flexWrap: 'wrap', alignItems: 'center', gap: smal ? '6px 9px' : '6px 14px', padding: smal ? '8px 12px' : '10px 22px', background: T.surfaceRaised, borderBottom: `1px solid ${T.line}`, zIndex: 30 }}>
          <span style={{ display: 'flex', alignItems: 'center', gap: 10, fontFamily: T.serif, fontSize: 20, fontWeight: 600 }}>
            {!smal && <img src="/daf-logo.png" alt="Dansk Adels Forening" style={{ width: 36, height: 36, objectFit: 'contain' }} />}Redaktionen
          </span>
          {!smal && (
            <PanelGraense navn="Menuen" tegn={() => (
              <nav aria-label="Redaktionen" style={{ display: 'flex', alignItems: 'center', gap: 2 }}>
                {top.map(link)}
                <Mere punkter={punkter(['mere', ...koeer])} aktiv={plads === 'mere' || (!redaktoer && plads === 'overblik')} slags={adresse.entity} />
              </nav>
            )} />
          )}
          <span style={{ marginLeft: 'auto' }}>{!smal && adresse.entity !== 'soeg' && <Soegefelt />}</span>
          <Link href="/" style={{ fontSize: 13, fontWeight: 600, color: T.bordeaux, whiteSpace: 'nowrap' }}>Til Aarbogen</Link>
          {/* Navnet er det samme i begge tilstande; tilstanden står i aria-pressed. Til: båndets gule og fyldt prik; fra: tom ring. */}
          <button type="button" aria-pressed={dryRun} disabled={dryRunLaast} title={dryRunLaast ? 'Vent, til billedet er lagt op' : undefined} onClick={() => onDryRun(!dryRun)} style={{ display: 'flex', alignItems: 'center', gap: 7, cursor: 'pointer', font: 'inherit', background: dryRun ? '#f6e6bd' : 'transparent', border: `1px solid ${dryRun ? '#e0c98a' : T.lineStrong}`, borderRadius: 8, padding: '5px 11px' }}>
            <span aria-hidden style={{ width: 9, height: 9, boxSizing: 'border-box', borderRadius: '50%', background: dryRun ? T.ink : 'transparent', border: `1.5px solid ${dryRun ? T.ink : T.inkMuted}` }} />
            <span style={{ fontSize: 12.5, fontWeight: dryRun ? 600 : 400, color: dryRun ? T.ink : T.inkMuted }}>Øvetilstand</span>
          </button>
          <span style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
            {(!smal || !redaktoer) && <span style={{ lineHeight: 1.2 }}>
              {!smal && <span title={bruger} style={{ display: 'block', fontSize: 12.5, fontWeight: 600, maxWidth: 150, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>{bruger}</span>}
              <span style={{ fontSize: 11.5, color: T.inkMuted }}>{redaktoer ? 'redaktion · skriver direkte' : `${rolle} · forslag (behandles ikke endnu)`}</span>
            </span>}
            <button type="button" onClick={onLogout} style={{ ...knap, background: 'transparent', padding: 0, fontSize: 13, fontWeight: 600, color: T.bordeaux }}>Log ud</button>
          </span>
        </header>
      )} />
      {dryRun && (
        <div role="region" aria-label="Øvetilstand" style={{ flex: 'none', display: 'flex', alignItems: 'center', justifyContent: 'center', gap: 14, padding: '7px 26px', background: '#f6e6bd', borderBottom: '1px solid #e0c98a', fontSize: 13.5, color: T.ink }}>
          <span>Øvetilstand: intet bliver gemt</span>
          <button type="button" disabled={dryRunLaast} onClick={() => onDryRun(false)} style={{ fontSize: 13, fontWeight: 600, color: T.bordeaux, background: 'transparent', border: `1px solid ${T.bordeaux}`, borderRadius: 7, padding: '3px 10px', cursor: 'pointer' }}>Slå fra</button>
        </div>
      )}
      {faner.length > 0 && (
        <PanelGraense navn="Fanerne" tegn={() => (
          <nav aria-label="Faner" style={{ flex: 'none', display: 'flex', gap: 20, padding: smal ? '0 14px' : '0 24px', background: T.surfaceRaised, borderBottom: `1px solid ${T.line}` }}>
            {faner.map((f) => {
              const aktiv = f.key === adresse.entity;
              return <Link key={f.key} href={redaktionPath(f.key, null)} aria-current={aktiv ? 'page' : undefined} style={{ padding: '8px 0 6px', fontSize: 13.5, fontWeight: 600, color: aktiv ? T.bordeaux : T.inkSecondary, borderBottom: `2px solid ${aktiv ? T.bordeaux : 'transparent'}` }}>{f.label}</Link>;
            })}
          </nav>
        )} />
      )}
      {bedstPaaComputer && <div role="note" style={{ flex: 'none', padding: '6px 14px', fontSize: 13, color: T.inkMuted, background: T.surfaceSunken }}>Bedst på computer</div>}
      {children}
      {smal && (
        <PanelGraense navn="Menuen" tegn={() => (
          <nav aria-label="Redaktionen" style={{ flex: 'none', display: 'flex', alignItems: 'center', justifyContent: 'space-around', padding: '8px 10px calc(8px + env(safe-area-inset-bottom))', background: T.surfaceRaised, borderTop: `1px solid ${T.line}`, zIndex: 30 }}>
            {link(redaktoer ? OVERBLIK : TOP[0])}
            <Link href={redaktionPath('soeg', null)} aria-current={adresse.entity === 'soeg' ? 'page' : undefined} style={punkt(adresse.entity === 'soeg')}>Søg</Link>
            <Mere op punkter={punkter(['personer', 'godser', 'steder', 'billeder', 'mere', 'overblik'])} aktiv={plads !== null && plads !== 'overblik'} slags={adresse.entity} />
          </nav>
        )} />
      )}
    </div>
  );
}
