// Søgning på tværs (#552, etape 3). Personer, familier, godser, organisationer og kilder kommer fra arbejdsbordet, som også
// ejer listerne; stederne hentes her.
import { useEffect, useMemo, useState } from 'react';
import { byggRaekker } from '../components/kortredaktoer/kortRaekke';
import { hentAlleNavneformer, hentKortredaktoerListe } from '../data/kortredaktoer';
import { byggGrupper, type SoegeKilde } from '../data/redaktionSoeg';
import { Link } from '../Link';
import { T } from '../theme';
import { useSmalSkaerm } from '../useSmalSkaerm';
import { postSti, skrivAdresse } from './adresse';
import { slagsFor } from './slags';

function useSteder(hentes: boolean, revision: number) {
  const [steder, setSteder] = useState<SoegeKilde>('henter');
  const [udenNavneformer, setUden] = useState(false);
  const [forsoeg, setForsoeg] = useState(0);
  useEffect(() => {
    if (!hentes) return;
    let alive = true;
    Promise.all([hentKortredaktoerListe(), hentAlleNavneformer().catch(() => null)]).then(([liste, former]) => {
      if (!alive) return;
      setUden(former === null);
      setSteder(byggRaekker(liste).filter((r) => r.kind === 'sted').map((r) => {
        const andre = former?.get(r.id) ?? [];
        return { id: r.id, navn: r.navn, noegle: r.sub, sted: andre.length ? `også ${andre.join(', ')}` : '', maerker: [], soegetekst: [r.navn, ...andre], aar: [] };
      }));
    }, () => { if (alive) setSteder('fejl'); });
    return () => { alive = false; };
  }, [hentes, revision, forsoeg]);
  return { steder, udenNavneformer, proevIgen: () => { setSteder('henter'); setForsoeg((n) => n + 1); } };
}

const dim = { fontSize: 14, color: T.inkMuted } as const;

export function Soegning({ kilder, medSteder, q, onSoeg, onProevIgen, revision }: {
  kilder: Partial<Record<string, SoegeKilde>>;
  /** Kun redaktører må hente stederne. */
  medSteder: boolean;
  q: string;
  onSoeg: (q: string) => void;
  onProevIgen: (slags: string) => void;
  revision: number;
}) {
  const { steder, udenNavneformer, proevIgen } = useSteder(medSteder, revision);
  const samlet = useSmalSkaerm() && medSteder; // på en telefon åbnes den samlede personside (R40-11); den er kun for redaktører
  const grupper = useMemo(() => byggGrupper(medSteder ? { ...kilder, steder } : kilder, q), [kilder, medSteder, steder, q]);
  return (
    <div style={{ padding: '22px 26px 40px', maxWidth: 820 }}>
      <h1 style={{ margin: '0 0 12px', fontFamily: T.serif, fontSize: 26, fontWeight: 600 }}>Søg</h1>
      <input type="search" autoFocus aria-label="Søg i redaktionen" placeholder="Navn eller årstal" value={q} onChange={(e) => onSoeg(e.target.value)}
        style={{ width: '100%', boxSizing: 'border-box', fontFamily: T.sans, fontSize: 16, padding: '10px 12px', border: `1px solid ${T.lineStrong}`, borderRadius: 8, background: T.surfaceRaised, color: T.ink }} />
      {!q.trim() ? <p style={dim}>Skriv et navn eller et årstal. Der søges i {grupper.map((g) => slagsFor(g.slags)!.flertal.toLowerCase()).join(', ').replace(/, ([^,]*)$/, ' og $1')}.</p> : grupper.map((g) => {
        const slags = slagsFor(g.slags)!;
        return (
          <section key={g.slags} aria-label={slags.flertal} style={{ marginTop: 22 }}>
            <h2 style={{ margin: '0 0 4px', fontFamily: T.serif, fontSize: 19, fontWeight: 600 }}>{slags.flertal}{g.tilstand === 'klar' && g.iAlt > 0 ? ` (${g.iAlt})` : ''}</h2>
            {g.tilstand === 'henter' ? <div role="status" style={dim}>Henter…</div>
              : g.tilstand === 'fejl' ? <div role="alert" style={{ ...dim, color: T.danger }}>Kunne ikke hentes. <button type="button" onClick={() => (g.slags === 'steder' ? proevIgen() : onProevIgen(g.slags))}>Prøv igen</button></div>
                : g.tilstand === 'ikkeMed' ? <div style={dim}>Har ingen årstal og er ikke med, når der kun søges på et årstal.</div>
                  : !g.iAlt ? <div style={dim}>Ingen fundet</div> : null}
            {g.slags === 'steder' && udenNavneformer && g.tilstand === 'klar' && <div role="status" style={dim}>Stedernes andre navne kunne ikke hentes, så der søges kun på stednavnet.</div>}
            <ul style={{ listStyle: 'none', margin: 0, padding: 0 }}>
              {g.traef.map((r) => (
                <li key={r.id} style={{ borderBottom: `1px solid ${T.line}` }}>
                  <Link href={postSti(g.slags, r.id, samlet)} style={{ display: 'flex', flexWrap: 'wrap', gap: '0 14px', alignItems: 'baseline', padding: '8px 0' }}>
                    <span style={{ fontFamily: T.serif, fontSize: 16.5, fontWeight: 600, color: T.bordeaux }}>{r.navn}</span>
                    <span style={{ fontSize: 13, color: T.inkSecondary }}>{[r.noegle, r.sted].filter(Boolean).join(' · ')}</span>
                  </Link>
                </li>
              ))}
            </ul>
            {g.iAlt > g.traef.length && <p style={{ margin: '8px 0 0', fontSize: 14 }}><Link href={skrivAdresse({ entity: g.slags, q })} style={{ fontWeight: 600, color: T.bordeaux }}>Vis alle {g.iAlt}</Link></p>}
          </section>
        );
      })}
    </div>
  );
}
