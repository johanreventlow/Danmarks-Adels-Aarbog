// Slægtsbjælken (navigation model 2, tegningen »Navigation model 2 · slægtsbjælken (web)«): vises
// under sidehovedet på /slaegt/<slug>/* og navigerer mellem slægtens sider. Ikke på /person,
// /slaegtskab, /soeg, /min-side.
//
// Mærket er slægtens våben i årbogstone (SlaegtsMaerke; projektejeren 8/12 — øvrige mærker i farver), ellers monogrammet. Præsenslisten vises kun
// for redaktionen (fase 0; medlemmer får den i fase 8). Artikler vises ikke, før siden findes.
import { Link } from '../Link';
import { pathForMode, slaegtPath, type Mode, type Slaegt } from '../data/nav';
import { T } from '../theme';
import { useSmalSkaerm } from '../useSmalSkaerm';
import { IkkeUdgivet } from './IkkeUdgivet';
import { SlaegtsMaerke } from './SlaegtsMaerke';

type Side = { mode: Mode; label: string; aktivFor: Mode[] };

export function Slaegtsbjaelke({ slaegt, aktivMode, visPraesens, onGaaTil, onSkiftSlaegt }: {
  slaegt: Slaegt;
  aktivMode: Mode;
  visPraesens: boolean;
  onGaaTil: (m: Mode) => void;
  onSkiftSlaegt: (knap: HTMLElement) => void;
}) {
  // Telefon: navn og »Skift slægt« på første linje, siderne på den anden (#820, lav 16).
  const smal = useSmalSkaerm('(max-width: 600px)'); // på en telefon på tværs er der bredde til én linje
  const skift = (
    <button type="button" onClick={(e) => onSkiftSlaegt(e.currentTarget)}
      style={{ fontFamily: T.sans, fontSize: 13.5, fontWeight: 600, color: T.bordeaux, background: 'transparent', border: 0, padding: '8px 4px', cursor: 'pointer', ...(smal ? { marginLeft: 'auto' } : null) }}>Skift slægt</button>
  );
  const sider: Side[] = [
    { mode: 'about', label: 'Forside', aktivFor: ['about'] },
    { mode: 'tree', label: 'Stamtræ', aktivFor: ['tree'] },
    ...(visPraesens ? [{ mode: 'praesens' as Mode, label: 'Præsensliste', aktivFor: ['praesens' as Mode] }] : []),
    { mode: 'estates', label: 'Besiddelser', aktivFor: ['estates', 'kort'] },
    { mode: 'arms', label: 'Våben', aktivFor: ['arms'] },
  ];
  return (
    <nav aria-label={`Slægten ${slaegt.navn}`} style={{ flex: 'none', background: T.surfaceSunken, borderBottom: `1px solid ${T.line}` }}>
      <div style={{ maxWidth: 1440, margin: '0 auto', padding: smal ? '6px 16px' : '8px 24px', display: 'flex', flexWrap: 'wrap', alignItems: 'center', gap: smal ? '2px 12px' : '8px 20px' }}>
        <Link href={slaegtPath(slaegt.slug)} onNavigate={() => onGaaTil('about')}
          style={{ display: 'flex', alignItems: 'center', gap: 10, textDecoration: 'none', color: T.ink, ...(smal ? null : { paddingRight: 16, borderRight: `1px solid ${T.lineStrong}` }) }}>
          <SlaegtsMaerke slaegt={slaegt} size={32} aarbogstone monogram={
            <span aria-hidden="true" style={{ width: 28, height: 28, margin: 2 /* samme 32 px som våbenmærket, så bjælken ikke rykker */, borderRadius: '50%', border: '1px solid rgba(136,26,51,.55)', boxShadow: `inset 0 0 0 2px ${T.surfaceSunken}, inset 0 0 0 2.5px rgba(136,26,51,.28)`, display: 'flex', alignItems: 'center', justifyContent: 'center', flex: 'none', fontFamily: T.serif, fontSize: 15, fontWeight: 600, color: T.bordeaux }}>{slaegt.navn[0]}</span>
          } />
          <span style={{ fontFamily: T.serif, fontSize: 21, fontWeight: 600 }}>{slaegt.navn}</span>
        </Link>
        {slaegt.ikkeUdgivet && <IkkeUdgivet />}
        {smal && skift}
        <div style={{ display: 'flex', gap: smal ? 0 : 2, ...(smal ? { flex: '1 0 100%', minWidth: 0, overflowX: 'auto', whiteSpace: 'nowrap' } as const : { flex: '1 1 auto', flexWrap: 'wrap' } as const) }}>
          {sider.map((s) => {
            const aktiv = s.aktivFor.includes(aktivMode);
            return (
              <Link key={s.mode} href={pathForMode(s.mode, slaegt.slug)} onNavigate={() => onGaaTil(s.mode)} aria-current={aktiv ? 'page' : undefined}
                style={{ fontFamily: T.sans, fontSize: 14, fontWeight: 600, lineHeight: '20px', textDecoration: 'none', flex: 'none', padding: smal ? '8px' : '8px 12px', borderRadius: 9,
                  color: aktiv ? T.bordeaux : T.inkSecondary, background: aktiv ? T.surfaceRaised : 'transparent' }}>{s.label}</Link>
            );
          })}
        </div>
        {!smal && skift}
      </div>
    </nav>
  );
}
