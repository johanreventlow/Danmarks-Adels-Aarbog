import { useId, useRef, useState } from 'react';
import type { RegisterSted } from '../../data/kortredaktoer';
import { dialogFelt, dialogLabel } from './Dialog';
import { stedEtiket } from './stedRedaktion';

const normaliser = (tekst: string) => tekst.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase();

export function StedVaelger({ register, udelad, udeladTyper, valgt, onVaelg, label }: {
  register: Map<string, RegisterSted>;
  udelad?: Set<string>;
  udeladTyper?: Set<string>;
  valgt: string | null;
  onVaelg: (id: string | null) => void;
  label: string;
}) {
  const [soegning, setSoegning] = useState('');
  const inputId = useId();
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
  function vaelg(id: string | null) {
    setSoegning('');
    onVaelg(id);
    soegefelt.current?.focus();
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
      <input id={inputId} ref={soegefelt} value={soegning} onChange={(e) => setSoegning(e.target.value)}
        placeholder="Søg på navn" style={dialogFelt} />
      {hits.length ? (
        <ul style={{ listStyle: 'none', margin: '4px 0', padding: 0, maxHeight: 180, overflowY: 'auto' }}>
          {hits.map((sted) => (
            <li key={sted.id} style={{ marginBlock: 3 }}>
              <button type="button" onClick={() => vaelg(sted.id)} style={{ width: '100%', textAlign: 'left' }}>
                {stedEtiket(sted, register)}
              </button>
            </li>
          ))}
        </ul>
      ) : soeg ? <div role="status" style={{ fontSize: 13 }}>Ingen steder fundet.</div> : null}
    </div>
  );
}
