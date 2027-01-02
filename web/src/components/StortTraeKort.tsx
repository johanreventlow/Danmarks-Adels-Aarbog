// Kort, grene og streger i det store stamtræ (StortTrae.tsx). Kun tegning: placeringen kommer fra @daa/core.
import { memo } from 'react';
import { TRAE, konfTekst, parentsOf, udgaveUenighed, vaabenLinjeIder, type TraeGren, type TraeKort, type TraeStreg } from '@daa/core';
import { Link } from '../Link';
import { kunIAeldreTekst } from '../data/kunIAeldre';
import { useErForfar } from '../data/migRolle';
import type { Slaegt } from '../data/nav';
import { personSlaegter } from '../data/slaegter';
import type { Model } from '../data/types';
import { SlaegtsMaerke } from './SlaegtsMaerke';

const { hoejde: H, trin: TRIN, grenLed: GREN_LED } = TRAE;
type PersonSlaegter = ReturnType<typeof personSlaegter>;

// Våben i farve (projektejeren 1/1-2027). Har personen intet, eller flere slægter, står der en lille grå figur som i prøven.
const Figur = ({ size }: { size: number }) => <svg width={size} height={size} viewBox="-2 0 24 24" fill="#a89f8d" aria-hidden="true" style={{ flex: 'none' }}><circle cx="10" cy="7" r="4.5" /><path d="M2 22c0-6 3-9 8-9s8 3 8 9z" /></svg>;
export function Vaaben({ model, id, slaegt, size, ellers = <Figur size={size} /> }: { model: Model; id: string; slaegt: PersonSlaegter; size: number; ellers?: React.ReactNode }) {
  const linjeIder = vaabenLinjeIder(model, id);
  if (slaegt.length !== 1 || !linjeIder) return <>{ellers}</>;
  return <SlaegtsMaerke slaegt={slaegt[0].slaegt as Slaegt} linjeIder={linjeIder} size={size} monogram={ellers} />;
}

export function Kort({ model, kort: k, valgt, erMig, steder, slaegt, href, onTryk, onFold, onFocus }: {
  model: Model; kort: TraeKort; valgt: boolean; erMig: boolean; steder: number; slaegt: PersonSlaegter; href: string | null;
  onTryk: (id: string) => void; onFold: (r: 'o' | 'n' | 's', k: TraeKort) => void; onFocus: () => void;
}) {
  const { id } = k;
  const erForfar = useErForfar();
  if (!id || !href) return <div className="st-kort"><span className="ord"><b>{k.navn}</b></span></div>;
  const p = model.byId[id], uenig = udgaveUenighed(model, id), kunI = kunIAeldreTekst(model, id);
  const foraeldre = parentsOf(model, id).map((f) => ({ id: f.id, konf: konfTekst(model.indexes.konfByEdge?.[`${id}|${f.id}`]) }));
  const konf = foraeldre.find((f) => f.konf)?.konf;
  // Det, udgaverne er uenige om, siges af deres eget mærke; er en anden forælder usikker, står begge (#794).
  const ogsaaKonf = foraeldre.find((f) => f.konf && !uenig?.foraeldre.some((u) => u.id === f.id))?.konf;
  const maerker = ([
    ogsaaKonf && { tekst: `Forældre: ${ogsaaKonf}` }, uenig && { tekst: uenig.kortMaerke, mere: uenig.linje }, kunI && { tekst: kunI.maerke, mere: kunI.forklaring, fejl: kunI.fejl },
  ] as ({ tekst: string; mere?: string; fejl?: boolean } | null)[]).filter((m) => !!m);
  const fold = (r: 'o' | 'n' | 's', klasse: string, aaben: boolean | undefined, pil: string, tal: number, ord: string) => (
    <button type="button" className={`st-fold ${klasse}`} aria-expanded={!!aaben} aria-label={`${aaben ? 'Skjul' : 'Vis'} ${ord} til ${p.name}`} onClick={() => onFold(r, k)}>
      {valgt ? (aaben ? `Skjul ${ord.replace(/^\d+ /, '')}` : `${pil} ${ord}`) : aaben ? '−' : `${pil}${tal ? ` ${tal}` : ''}`}
    </button>
  );
  const beggeNede = !!k.boern && !!k.soeskende;
  return (
    <>
      <Link href={href} onNavigate={() => onTryk(id)} className="st-kort st-maal" aria-current={valgt || undefined} title={[p.name, p.years].filter(Boolean).join(', ')} onFocus={onFocus} draggable={false}
        style={{ borderStyle: konf || k.gentaget ? 'dashed' : undefined }}>
        <Vaaben model={model} id={id} slaegt={slaegt} size={28} />
        <span className="ord"><b>{p.name}</b>{p.years && <small>{p.years}</small>}{maerker.map((m) => <small key={m.tekst} className={m.fejl ? 'maerke fejl' : 'maerke'} title={m.mere}>{m.tekst}</small>)}</span>
      </Link>
      {erMig && <span className={`st-maerkat${erForfar && k.foraeldre ? ' over' : ''}`}>{erForfar ? 'Din forfar' : 'Dig'}</span>}
      {steder > 1 && <span className="st-maerkat steder">{steder} steder</span>}
      {k.foraeldre && fold('o', 'op', k.foraeldreAabne, '▲', 0, 'forældre')}
      {!!k.boern && fold('n', `ned${beggeNede ? ' h' : ''}`, k.boernAabne, '▼', k.boern, `${k.boern} ${k.boern === 1 ? 'barn' : 'børn'}`)}
      {!!k.soeskende && fold('s', `ned${beggeNede ? ' v' : ''}`, k.soeskendeAabne, k.hoejre ? '▶' : '◀', k.soeskende, `${k.soeskende} søskende`)}
    </>
  );
}

/** En sammenfoldet gren: et lille træ af våben med den rigtige form, og det, der er værd at åbne den for. */
export function Gren({ model, gren: g, navn, fuldtNavn, slaegter, onAabn, onFocus }: {
  model: Model; gren: TraeGren; navn: string; fuldtNavn: string; slaegter: readonly Slaegt[]; onAabn: () => void; onFocus: () => void;
}) {
  const h = g.led * GREN_LED + (g.medRod ? 30 : 8), fod = g.medRod ? 30 : 8;
  const X = (r: number, i: number) => ((i + 0.5) / 2 ** r) * g.w, Y = (r: number) => h - fod - (r - 0.5) * GREN_LED;
  const af = new Map(g.pladser.flat().map((a) => [a.id, personSlaegter(model, a.id, slaegter)]));
  const navne = [...new Set([...af.values()].flatMap((l) => l.map((s) => s.navn)))];
  const antal = (n: number, en: string, flere: string) => `${n} ${n === 1 ? en : flere}`;
  const maerker = [g.faelles.length && antal(g.faelles.length, 'fælles ane', 'fælles aner'), g.usikre && antal(g.usikre, 'usikkert led', 'usikre led')].filter(Boolean);
  const stoerrelse = (r: number) => Math.min([26, 24, 21, 17, 13][r] ?? 11, (g.w / 2 ** r) * 0.95);
  return (
    <button type="button" className="st-gren st-maal" aria-label={`${fuldtNavn}. Åbn grenen`} onClick={onAabn} onFocus={onFocus}>
      <b>{navn}</b>
      <small>{navne.slice(0, 2).join(' · ')}{navne.length > 2 ? ` +${navne.length - 2}` : ''}</small>
      {maerker.length > 0 && <small>{maerker.join(' · ')}</small>}
      <span className="st-mini" aria-hidden="true" style={{ width: g.w, height: h }}>
        <svg width={g.w} height={h}>
          {g.pladser.slice(1).flatMap((raekke, r0) => raekke.map((a) => {
            const r = r0 + 1, x = X(r, a.i), y = Y(r), x0 = X(r - 1, a.af!.i), y0 = r > 1 ? Y(r - 1) : h;
            return <path key={`${r}-${a.i}`} className={a.usikker ? 'usikker' : undefined} d={`M${x0} ${y0}V${(y0 + y) / 2}H${x}V${y}`} />;
          }))}
        </svg>
        {g.pladser.flatMap((raekke, r) => (r || g.medRod ? raekke : []).map((a) => (
          <span key={`${r}-${a.i}`} className={g.faelles.includes(a.id) ? 'faelles' : undefined} style={{ left: X(r, a.i), top: r ? Y(r) : h - 14 }}>
            <Vaaben model={model} id={a.id} slaegt={af.get(a.id)!} size={stoerrelse(r)} />
          </span>
        )))}
      </span>
    </button>
  );
}

/** Stregerne. `roede`: de led (»barn|forælder«), der er en del af den fremhævede vej. */
export const Streger = memo(function Streger({ streger, roede }: { streger: readonly TraeStreg[]; roede: ReadonlySet<string> | null }) {
  const graa: React.ReactNode[] = [], vej: React.ReactNode[] = [];
  streger.forEach((s, i) => {
    const y = s.y * TRIN, midt = y + H / 2, { x0, x1 } = s;
    if (s.slags === 'foraeldre') { graa.push(<path key={i} d={`M${x0} ${midt}H${x1}`} />); return; }
    if (s.slags === 'gift') {
      graa.push(<g key={i}><path d={s.bue == null ? `M${x0} ${midt}H${x1}` : `M${s.bue} ${y}V${y - 12}H${s.tekstX}V${midt}H${x1}`} />{s.aar && <text x={s.tekstX} y={midt - 8}>{s.aar}</text>}</g>);
      return;
    }
    const usikker = s.usikker ? 'usikker' : undefined;
    if (s.top) { graa.push(<path key={i} className={usikker} d={`M${x1} ${s.top[0]}V${s.top[1]}`} />); return; }
    const fra = s.midt ? midt : y + H, bus = y + H + (TRIN - H) / 2 - 4 + s.bus;
    graa.push(<path key={i} className={usikker} d={`M${x0} ${fra}V${bus}H${x1}V${y + TRIN}`} />);
    for (const f of s.fra) if (roede?.has(`${s.barn}|${f}`)) vej.push(<path key={`${i}-${f}`} className={`vej ${usikker ?? ''}`} d={`M${s.fraX[f]} ${fra}H${x0}V${bus}H${x1}V${y + TRIN}`} />);
  });
  return <svg className="st-streger" aria-hidden="true">{graa}{vej}</svg>;
});
