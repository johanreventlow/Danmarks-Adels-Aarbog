// Personvælger: et søgefelt med forslag (ARIA combobox). Feltet viser den valgte person, til man skriver.
// Bruges af »Er vi i familie?« (RelateView) og Min side (»Det er mig«).
// Smal skærm (fase 9): feltet viser kun navnet, og leveårene står under det — ellers skæres de af midt i datoen.
import { useEffect, useId, useMemo, useState, type CSSProperties, type KeyboardEvent } from 'react';
import { T } from '../theme';
import { delAarstal, ingenTitel, LEVENDE_SKJULT_TEKST, STANDARD_FILTRE } from '@daa/core';
import { personForslag, type PersonForslag } from '../data/slaegtskab';
import type { Model } from '../data/types';
import { slaegtOgLinje } from '../data/slaegter';
import { useSlaegter } from '../data/useSlaegter';

const etiket: CSSProperties = { margin: 0, fontFamily: T.mono, fontSize: 11, lineHeight: '14px', fontWeight: 500, letterSpacing: '0.16em', textTransform: 'uppercase' };

// Fra så mange træf siges antallet: listen viser omkring syv ad gangen, så resten skal findes ved at rulle eller afgrænse.
const MANGE = 8;
function besked(tekst: string, vist: number, iAlt: number, raad: string | undefined): string {
  if (iAlt === 0) return [`${ingenTitel({ ...STANDARD_FILTRE, q: tekst })}.`, LEVENDE_SKJULT_TEKST, raad].filter(Boolean).join(' ');
  if (iAlt <= MANGE) return '';
  const antal = vist < iAlt ? `Viser ${vist} af ${iAlt} personer.` : `${iAlt} personer.`;
  return delAarstal(tekst).aar.length ? antal : `${antal} Tilføj et årstal for at finde den rigtige.`;
}

export function PersonVaelger({ label, smal, model, valgtId, valgt, onVaelg, raadVedIngen }: {
  label: string; smal: boolean; model: Model | null; valgtId: string | null; valgt: Model['persons'][number] | null;
  onVaelg: (id: string) => void;
  raadVedIngen?: string; // lægges til beskeden, når ingen passer (kun »Er vi i familie?«)
}) {
  const id = useId();
  const { slaegter } = useSlaegter();
  const [tekst, setTekst] = useState<string | null>(null); // null = vis den valgte person
  const [aktiv, setAktiv] = useState(0);
  const { forslag, iAlt } = useMemo(() => (model && tekst ? personForslag(model, tekst) : { forslag: [], iAlt: 0 }), [model, tekst]);
  const aaben = tekst !== null && tekst.trim() !== '';
  // Den aktive række skal kunne ses: piletasterne kan gå ud over det synlige, og et ændret søgeord giver en ny liste, der
  // ellers blev stående nedrullet. aria-activedescendant ruller ikke selv.
  useEffect(() => { if (aaben) document.getElementById(`${id}-f${aktiv}`)?.scrollIntoView?.({ block: 'nearest' }); }, [id, aktiv, aaben, tekst]);
  const vist = tekst ?? (valgt ? `${valgt.name}${valgt.years && !smal ? ` (${valgt.years})` : ''}` : '');
  const aarUnder = smal && tekst === null && valgt?.years ? valgt.years : null;
  const statusTekst = aaben ? besked(tekst!, forslag.length, iAlt, raadVedIngen) : '';
  const vaelg = (f: PersonForslag) => { onVaelg(f.id); setTekst(null); setAktiv(0); };
  const tast = (e: KeyboardEvent<HTMLInputElement>) => {
    if (e.key === 'ArrowDown' && forslag.length) { e.preventDefault(); setAktiv((i) => (i + 1) % forslag.length); }
    else if (e.key === 'ArrowUp' && forslag.length) { e.preventDefault(); setAktiv((i) => (i - 1 + forslag.length) % forslag.length); }
    else if (e.key === 'Enter' && aaben && forslag[aktiv]) { e.preventDefault(); vaelg(forslag[aktiv]); }
    else if (e.key === 'Escape' && tekst !== null) { e.preventDefault(); setTekst(null); }
  };
  return (
    <div style={{ position: 'relative', display: 'flex', flexDirection: 'column', gap: 6, minWidth: 0 }}>
      <label htmlFor={`${id}-felt`} style={{ ...etiket, color: T.inkMuted }}>{label}</label>
      <input id={`${id}-felt`} type="text" role="combobox" autoComplete="off" aria-autocomplete="list"
        aria-expanded={aaben && forslag.length > 0} aria-controls={`${id}-liste`}
        aria-activedescendant={aaben && forslag[aktiv] ? `${id}-f${aktiv}` : undefined}
        aria-describedby={aarUnder ? `${id}-aar` : undefined}
        value={vist} placeholder="Skriv et navn" disabled={!model}
        // Feltet viser »Navn (leveår)«, til man skriver. Fokus markerer teksten, så det første tegn erstatter den;
        // står markøren alligevel efter navnet, tæller kun det nye.
        onFocus={(e) => e.currentTarget.select()}
        onChange={(e) => { const v = e.target.value; setTekst(tekst === null && vist && v.startsWith(vist) ? v.slice(vist.length) : v); setAktiv(0); }}
        onKeyDown={tast} onBlur={() => setTekst(null)}
        style={{ fontFamily: T.sans, fontSize: 16, lineHeight: '22px', padding: '12px 16px', borderRadius: 11, border: `1px solid ${T.lineStrong}`, background: T.surfaceRaised, color: T.ink, minWidth: 0 }} />
      {aarUnder && <span id={`${id}-aar`} style={{ fontFamily: T.mono, fontSize: 12, lineHeight: '16px', color: T.inkMuted }}>{aarUnder}</span>}
      {valgtId && model && !valgt && tekst === null && (
        <p role="note" style={{ margin: 0, fontSize: 13, color: T.danger }}>Personen i linket kan ikke vises. Vælg en anden.</p>
      )}
      {/* Rammen beholder fokus i feltet, også ved tryk på rullebjælken og beskeden; ellers lukkede listen. Den er altid i
          DOM'en, så beskeden (role=status) læses op, når den skifter. */}
      <div onMouseDown={(e) => e.preventDefault()}
        style={{ position: 'absolute', top: '100%', left: 0, right: 0, zIndex: 20, ...(aaben ? { marginTop: 4, background: T.surfaceRaised, border: `1px solid ${T.lineStrong}`, borderRadius: 11, boxShadow: '0 12px 30px rgba(20,17,13,.14)' } : {}) }}>
        <ul id={`${id}-liste`} role="listbox" aria-label={`Forslag til ${label.toLowerCase()}`} hidden={!aaben || forslag.length === 0}
          style={{ margin: 0, padding: 4, listStyle: 'none', maxHeight: 360, overflowY: 'auto' }}>
          {forslag.map((f, i) => (
            // onMouseMove, ikke onMouseEnter: ruller piletasterne listen under en stille mus, må musen ikke tage valget.
            <li key={f.id} id={`${id}-f${i}`} role="option" aria-selected={i === aktiv}
              onClick={() => vaelg(f)} onMouseMove={() => setAktiv(i)}
              style={{ padding: '9px 12px', borderRadius: 8, cursor: 'pointer', background: i === aktiv ? T.bordeauxTint : 'transparent', display: 'flex', flexDirection: 'column' }}>
              <span style={{ fontFamily: T.serif, fontSize: 18, fontWeight: 600, lineHeight: '22px' }}>{f.name}</span>
              <span style={{ fontFamily: T.mono, fontSize: 12, lineHeight: '16px', color: T.inkMuted }}>{[f.years, slaegtOgLinje(model, f.id, f.linje, slaegter)].filter(Boolean).join(' · ')}</span>
            </li>
          ))}
        </ul>
        <p role="status" style={{ margin: 0, ...(statusTekst ? { padding: '9px 16px', fontSize: 14, lineHeight: '20px', color: T.inkSecondary, borderTop: forslag.length ? `1px solid ${T.line}` : undefined } : {}) }}>{statusTekst}</p>
      </div>
    </div>
  );
}
