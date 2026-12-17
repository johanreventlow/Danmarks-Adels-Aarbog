import { useEffect, useId, useRef, useState } from 'react';
import type { RegisterSted } from '../../data/kortredaktoer';
import { T } from '../../theme';
import { dialogFelt, dialogLabel } from './Dialog';
import { stedEtiket } from './stedRedaktion';

const normaliser = (tekst: string) => tekst.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase();

// Søgefelt med listbox (combobox-mønstret): fokus bliver i feltet, piletaster flytter det aktive hit, Enter vælger.
export function StedVaelger({ register, udelad, udeladTyper, valgt, onVaelg, label }: {
  register: Map<string, RegisterSted>;
  udelad?: Set<string>;
  udeladTyper?: Set<string>;
  valgt: string | null;
  onVaelg: (id: string | null) => void;
  label: string;
}) {
  const [soegning, setSoegning] = useState('');
  const [aktiv, setAktiv] = useState(-1);
  const inputId = useId();
  const listeId = `${inputId}-liste`;
  const soegefelt = useRef<HTMLInputElement>(null);
  const soeg = normaliser(soegning.trim());
  const hits: RegisterSted[] = [];
  if (soeg) {
    for (const sted of register.values()) {
      if (udelad?.has(sted.id) || (sted.type !== null && udeladTyper?.has(sted.type))) continue;
      if (normaliser(sted.navn || 'Uden navn').includes(soeg)) hits.push(sted);
      if (hits.length === 20) break;
    }
  }

  const valgtSted = valgt === null ? undefined : register.get(valgt);
  const aktivtHit = aktiv >= 0 && aktiv < hits.length ? hits[aktiv] : undefined;
  const optionId = (id: string) => `${inputId}-hit-${id}`;
  function vaelg(id: string | null) {
    setSoegning('');
    setAktiv(-1);
    onVaelg(id);
    soegefelt.current?.focus();
  }

  // Det aktive hit skal være synligt i den rullende liste.
  const aktivtId = aktivtHit ? optionId(aktivtHit.id) : null;
  useEffect(() => {
    if (aktivtId) document.getElementById(aktivtId)?.scrollIntoView?.({ block: 'nearest' });
  }, [aktivtId]);

  function taster(e: React.KeyboardEvent<HTMLInputElement>) {
    // Esc rydder først søgningen og det aktive hit; først et Esc uden søgning lukker dialogen.
    if (e.key === 'Escape' && (soegning || aktiv >= 0)) {
      e.preventDefault();
      e.stopPropagation();
      setSoegning('');
      setAktiv(-1);
      return;
    }
    if (hits.length === 0) return;
    if (e.key === 'ArrowDown') {
      e.preventDefault();
      setAktiv((i) => (i + 1) % hits.length);
    } else if (e.key === 'ArrowUp') {
      e.preventDefault();
      setAktiv((i) => (i <= 0 ? hits.length - 1 : i - 1));
    } else if (e.key === 'Enter' && aktivtHit) {
      e.preventDefault();
      vaelg(aktivtHit.id);
    }
  }

  return (
    <div>
      <label htmlFor={inputId} style={dialogLabel}>{label}</label>
      {valgt !== null ? (
        <div style={{ fontSize: 13, marginBottom: 4 }}>
          <span>{valgtSted ? stedEtiket(valgtSted, register) : `#${valgt}`}</span>{' '}
          <button type="button" onClick={() => vaelg(null)}>Ryd valg</button>
        </div>
      ) : null}
      <input id={inputId} ref={soegefelt} value={soegning} placeholder="Søg på navn" style={dialogFelt}
        role="combobox" aria-autocomplete="list" aria-expanded={hits.length > 0} aria-controls={listeId}
        aria-activedescendant={aktivtHit ? optionId(aktivtHit.id) : undefined}
        onChange={(e) => { setSoegning(e.target.value); setAktiv(-1); }} onKeyDown={taster} />
      <ul id={listeId} role="listbox" aria-label={`Forslag til ${label}`} hidden={hits.length === 0}
        style={{ listStyle: 'none', margin: '4px 0', padding: 0, maxHeight: 180, overflowY: 'auto' }}>
        {hits.map((sted, i) => (
          <li key={sted.id} id={optionId(sted.id)} role="option" aria-selected={i === aktiv}
            onMouseDown={(e) => e.preventDefault()}
            onClick={() => { if (!soegefelt.current?.matches(':disabled')) vaelg(sted.id); }}
            style={{
              marginBlock: 3, padding: '3px 6px', cursor: 'pointer', borderRadius: 6, fontSize: 13,
              border: `1px solid ${T.lineStrong}`, background: i === aktiv ? T.surfaceRaised : '#fff',
            }}>
            {stedEtiket(sted, register)}
          </li>
        ))}
      </ul>
      {hits.length === 0 && soeg ? <div role="status" style={{ fontSize: 13 }}>Ingen steder fundet.</div> : null}
    </div>
  );
}
