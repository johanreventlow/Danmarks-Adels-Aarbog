// Sidehovedet: Slægter · Stamtræ · Kort og søgefeltet, samme punkter og rækkefølge som i appen (decisions 2027-01-01). Til højre Min side, login og
// »Redaktion ↗« kun for redaktionen. »Er vi i familie?« står på forsiden, i stamtræet og på personsiderne, ikke i menuen.
//
// Smal skærm (fase 9, tegningerne »Mobil – hovedside/personside«): én række med forsiden, »Din plads« og en menuknap.
// Menuen (søgefelt, hovedmenu, login, Redaktion) er en disclosure under sidehovedet med samme regler som slægtsvælgeren
// (»Skift slægt«). Er vælgeren åben, lukker menuknappen den.
import { useEffect, useRef, useState, type ReactNode, type RefObject } from 'react';
import { useSmalSkaerm } from '../useSmalSkaerm';
import { Link } from '../Link';
import { navigate } from '../router';
import { pathForMode, soegPath, stamtraePath, type Slaegt } from '../data/nav';
import { SlaegterMenu } from './SlaegterMenu';
import { T } from '../theme';
import { shadow } from '@daa/theme';

export type Hovedpunkt = 'slaegter' | 'stamtrae' | 'kort';
export type HovedpunktAktiv = Hovedpunkt | 'minSide' | null;

const punkter: { id: Hovedpunkt; navn: string; href: string }[] = [
  { id: 'slaegter', navn: 'Slægter', href: pathForMode('slaegter') },
  { id: 'stamtrae', navn: 'Stamtræ', href: stamtraePath(null) },
  { id: 'kort', navn: 'Kort', href: pathForMode('faelleskort') },
];

const MENU_ID = 'slaegter-menu';
const MOBILMENU_ID = 'mobilmenu';

export function Sidehoved({ aktiv, menuAaben, setMenuAaben, menuKnap, slaegter, senestSlaegt, aktivSlaegt, onVaelgSlaegt, slaegtHref,
  onGaaTil, onMinSide, onForside, loggetInd, onLogin, onLogout, visRedaktion, ekstra, sti }: {
  aktiv: HovedpunktAktiv;
  menuAaben: boolean;
  setMenuAaben: (aaben: boolean, returFokus?: boolean, aabner?: HTMLElement | null) => void;
  menuKnap: RefObject<HTMLButtonElement>;
  slaegter: readonly Slaegt[];
  senestSlaegt: string | null;
  aktivSlaegt: string | null;
  onVaelgSlaegt: (slug: string) => void;
  slaegtHref?: (slug: string) => string;
  onGaaTil: (p: Hovedpunkt) => void;
  onMinSide: () => void;
  onForside: () => void;
  loggetInd: boolean;
  onLogin: () => void;
  onLogout: () => void;
  visRedaktion: boolean;
  ekstra?: ReactNode; // fx »Det er mig«-monogrammet
  sti: string; // aktuel adresse; et skift lukker mobilmenuen (også browserens tilbage-knap)
}) {
  const [q, setQ] = useState('');
  const smal = useSmalSkaerm();
  const [mobilAaben, setMobilAaben] = useState(false);
  const mobilPanel = useRef<HTMLDivElement>(null);
  useEffect(() => { setMobilAaben(false); }, [sti, smal]);
  useEffect(() => {
    if (!mobilAaben) return;
    const onKey = (e: KeyboardEvent) => { if (e.key === 'Escape') { e.preventDefault(); setMobilAaben(false); menuKnap.current?.focus(); } };
    const onDown = (e: MouseEvent) => {
      const t = e.target as Node;
      if (mobilPanel.current?.contains(t) || menuKnap.current?.contains(t)) return;
      setMobilAaben(false);
    };
    document.addEventListener('keydown', onKey);
    document.addEventListener('mousedown', onDown);
    return () => { document.removeEventListener('keydown', onKey); document.removeEventListener('mousedown', onDown); };
  }, [mobilAaben, menuKnap]);
  const punkt = (on: boolean) => ({
    display: 'inline-flex', alignItems: 'center', gap: 6, fontFamily: T.sans, fontSize: 14, lineHeight: '20px', fontWeight: 600,
    color: on ? T.bordeaux : T.inkSecondary, background: on ? T.bordeauxTint : 'transparent',
    padding: '10px 14px', borderRadius: 11, border: 0, textDecoration: 'none', cursor: 'pointer',
  } as const);
  const sekundaer = { fontFamily: T.sans, fontSize: 14, lineHeight: '20px', fontWeight: 600, padding: '10px 18px', borderRadius: 11, border: `1px solid ${T.lineStrong}`, background: T.surfaceRaised, color: T.ink, cursor: 'pointer' } as const;

  const soegeform = (
    <form role="search" onSubmit={(e) => { e.preventDefault(); navigate(soegPath(q.trim())); setQ(''); setMobilAaben(false); }} style={{ display: 'flex' }}>
      <label htmlFor="sidehoved-soeg" style={{ position: 'absolute', left: -9999 }}>Søg i Aarbogen</label>
      <input id="sidehoved-soeg" type="search" value={q} onChange={(e) => setQ(e.target.value)} placeholder="Søg navn eller årstal"
        style={{ width: smal ? '100%' : 240, maxWidth: '100%', fontFamily: T.sans, fontSize: 14, lineHeight: '20px', padding: smal ? '12px 14px' : '10px 14px', borderRadius: 11, border: `1px solid ${T.lineStrong}`, background: T.surfaceGround, color: T.ink }} />
    </form>
  );
  // Smal skærm: login lukker menuen (ellers åbner dialogen oven på panelet, og Esc sender fokus bag dialogen), og
  // berøringsfladerne er mindst 44 px.
  const logind = loggetInd
    ? <button type="button" onClick={() => { setMobilAaben(false); onLogout(); }} style={{ ...sekundaer, ...(smal ? { minHeight: 44 } : null) }}>Log ud</button>
    : <button type="button" onClick={() => { setMobilAaben(false); onLogin(); }} style={{ ...sekundaer, ...(smal ? { minHeight: 44 } : null) }}>Log ind</button>;
  const redaktion = visRedaktion && <Link href="/redaktion" style={{ fontFamily: T.sans, fontSize: 13.5, fontWeight: 600, color: T.bordeaux, ...(smal ? { minHeight: 44, display: 'inline-flex', alignItems: 'center' } : null) }}>Redaktion ↗</Link>;
  const slaegterMenu = (
    <SlaegterMenu id={MENU_ID} open={menuAaben} onClose={(retur) => setMenuAaben(false, retur)} slaegter={slaegter}
      senest={senestSlaegt} aktiv={aktivSlaegt} onVaelg={onVaelgSlaegt} hrefFor={slaegtHref} opener={menuKnap} />
  );

  if (smal) {
    const mobilPunkt = (on: boolean) => ({ ...punkt(on), display: 'flex', width: '100%', minHeight: 44, textAlign: 'left' } as const);
    const lukOg = (f: () => void) => () => { setMobilAaben(false); f(); };
    return (
      <header style={{ flex: 'none', position: 'relative', zIndex: 30, background: T.surfaceRaised, borderBottom: `1px solid ${T.line}` }}>
        <div style={{ padding: '12px 16px', display: 'flex', alignItems: 'center', gap: 10 }}>
          <Link href="/" onNavigate={onForside} style={{ display: 'flex', alignItems: 'center', gap: 10, flex: 1, minWidth: 0, textDecoration: 'none', color: T.ink }}>
            <img src="/daf-logo.png" alt="" style={{ width: 32, height: 32, objectFit: 'contain', flex: 'none' }} />
            <span style={{ fontFamily: T.serif, fontSize: 19, fontWeight: 600, lineHeight: 1 }}>Danmarks Adels Aarbog</span>
          </Link>
          {ekstra}
          <button ref={menuKnap} type="button" aria-label="Menu" aria-expanded={mobilAaben || menuAaben}
            aria-controls={menuAaben ? MENU_ID : MOBILMENU_ID}
            onClick={() => { if (menuAaben) setMenuAaben(false); else setMobilAaben((a) => !a); }}
            style={{ flex: 'none', width: 44, height: 44, borderRadius: 11, border: `1px solid ${T.lineStrong}`, background: (mobilAaben || menuAaben) ? T.bordeauxTint : T.surfaceRaised, display: 'inline-flex', alignItems: 'center', justifyContent: 'center', cursor: 'pointer' }}>
            <svg width={20} height={20} viewBox="0 0 20 20" aria-hidden="true" fill="none" stroke={T.ink} strokeWidth={1.6} strokeLinecap="round">
              <path d={(mobilAaben || menuAaben) ? 'M5 5l10 10M15 5 5 15' : 'M3 6h14M3 10h14M3 14h14'} />
            </svg>
          </button>
        </div>
        {mobilAaben && (
          <div ref={mobilPanel} id={MOBILMENU_ID} data-overlay
            style={{ position: 'absolute', top: '100%', left: 0, right: 0, zIndex: 40, maxHeight: 'calc(100dvh - 64px)', overflowY: 'auto', background: T.surfaceRaised, borderBottom: `1px solid ${T.line}`, boxShadow: shadow.popover, padding: '16px 16px 20px', display: 'flex', flexDirection: 'column', gap: 14 }}>
            {soegeform}
            <nav aria-label="Hovedmenu" style={{ display: 'flex', flexDirection: 'column', gap: 2 }}>
              {punkter.map((p) => <Link key={p.id} href={p.href} onNavigate={lukOg(() => onGaaTil(p.id))} aria-current={aktiv === p.id ? 'page' : undefined} style={mobilPunkt(aktiv === p.id)}>{p.navn}</Link>)}
              <Link href="/min-side" onNavigate={lukOg(onMinSide)} aria-current={aktiv === 'minSide' ? 'page' : undefined} style={mobilPunkt(aktiv === 'minSide')}>Min side</Link>
            </nav>
            <div style={{ display: 'flex', flexWrap: 'wrap', alignItems: 'center', gap: 14, borderTop: `1px solid ${T.line}`, paddingTop: 14 }}>
              {logind}
              {redaktion}
            </div>
          </div>
        )}
        {slaegterMenu}
      </header>
    );
  }

  return (
    <header style={{ flex: 'none', position: 'relative', zIndex: 30, background: T.surfaceRaised, borderBottom: `1px solid ${T.line}` }}>
      <div style={{ maxWidth: 1440, margin: '0 auto', padding: '12px 24px', display: 'flex', flexWrap: 'wrap', alignItems: 'center', gap: '12px 28px' }}>
        <Link href="/" onNavigate={onForside} style={{ display: 'flex', alignItems: 'center', gap: 12, textDecoration: 'none', color: T.ink }}>
          <img src="/daf-logo.png" alt="" style={{ width: 40, height: 40, objectFit: 'contain' }} />
          <span style={{ fontFamily: T.serif, fontSize: 22, fontWeight: 600, lineHeight: 1 }}>Danmarks Adels Aarbog</span>
        </Link>
        <nav aria-label="Hovedmenu" style={{ display: 'flex', flexWrap: 'wrap', gap: 4, flex: '1 1 auto' }}>
          {punkter.map((p) => <Link key={p.id} href={p.href} onNavigate={() => onGaaTil(p.id)} aria-current={aktiv === p.id ? 'page' : undefined} style={punkt(aktiv === p.id)}>{p.navn}</Link>)}
        </nav>
        <div style={{ display: 'flex', flexWrap: 'wrap', alignItems: 'center', gap: 12 }}>
          {soegeform}
          <Link href="/min-side" onNavigate={onMinSide} aria-current={aktiv === 'minSide' ? 'page' : undefined} style={punkt(aktiv === 'minSide')}>Min side</Link>
          {logind}
          {ekstra}
          {redaktion}
        </div>
      </div>
      {slaegterMenu}
    </header>
  );
}
