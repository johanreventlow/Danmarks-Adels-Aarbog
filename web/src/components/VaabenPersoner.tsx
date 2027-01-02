// Våben sat på en person: kun personen, eller også efterkommerne i mandslinjen (decisions 2027-01-02).
import { useState } from 'react';
import { baererTekst, type PersonVaabenKobling } from '@daa/core';
import { T } from '../theme';
import type { Change } from '../data/redaktionWrite';
import { boks, FELTGRUPPE, felt, hjaelp, knap, lbl, personMaerke, useFormular, type GodsPerson } from './GodsRedigering';

type Resultat = { dryRun: boolean } | undefined;

export function VaabenPersoner({ vaabenId, koblinger, personer, run, onAendret }: {
  vaabenId: string; koblinger: readonly PersonVaabenKobling[]; personer: readonly GodsPerson[];
  run: (c: Change, titel: string) => Promise<Resultat>; onAendret: () => void;
}) {
  const [soeg, setSoeg] = useState('');
  const [fjerner, setFjerner] = useState(false);
  const formular = useFormular(`vaaben-person:${vaabenId}`, 'Våben for en person', { personId: '', rolle: '' },
    (v) => [personer.find((p) => p.id === v.personId)?.navn ?? '']);
  const { v: { personId, rolle }, saet } = formular;
  const laast = formular.gemmer || fjerner;
  const baerere = koblinger.flatMap((k) => (k.baerer ? [{ personId: k.ejerId, vaabenId: k.vaabenId, baerer: k.baerer }] : []));
  const valgt = personId ? personer.find((p) => p.id === personId) : undefined;
  const q = soeg.trim().toLocaleLowerCase('da');
  const kandidater = q.length < 2 ? [] : personer.filter((p) => p.navn.toLocaleLowerCase('da').includes(q)).slice(0, 12);
  const gamle = baerere.filter((b) => b.personId === personId);
  const slet = (pid: string, relationId: string) =>
    run({ art: 'sletRelation', subjektType: 'person', subjektId: pid, relationId, relationsart: 'vaaben' }, 'Fjern våben fra person');

  const gem = () => {
    if (!valgt || !rolle || laast) return;
    void formular.gem(async () => {
      const res = await run({ art: 'relation', subjektType: 'person', subjektId: valgt.id,
        payload: { objektType: 'coat_of_arms', objektId: vaabenId, rolle } }, 'Sæt våben på person');
      // Det nye gælder, så snart det er gemt (nyeste vinder). Mislykkes oprydningen, står det gamle i listen og kan fjernes.
      if (res && !res.dryRun) for (const b of gamle) await slet(b.personId, b.baerer.relationId);
      return res;
    }, { personId: '', rolle: '' }, () => { setSoeg(''); onAendret(); });
  };
  const fjern = async (pid: string, relationId: string) => {
    if (laast) return;
    setFjerner(true);
    try {
      const res = await slet(pid, relationId);
      if (res && !res.dryRun) onAendret();
    } finally { setFjerner(false); }
  };

  return (
    <section>
      <h3 style={{ margin: '24px 0 10px', fontFamily: T.mono, fontSize: 10, letterSpacing: '.14em', textTransform: 'uppercase', color: T.goldInk }}>
        Våben for en person
      </h3>
      <fieldset disabled={laast} style={{ ...FELTGRUPPE, ...boks }}>
        {baerere.filter((b) => b.vaabenId === vaabenId).map(({ personId: pid, baerer }) => (
          <div key={baerer.relationId} style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 8, marginBottom: 10, fontSize: 14, color: T.ink }}>
            <span>{baererTekst(baerer)}</span>
            <button type="button" aria-label={`Fjern våbnet fra ${baerer.navn}`} onClick={() => void fjern(pid, baerer.relationId)}
              style={{ border: `1px solid ${T.lineStrong}`, borderRadius: 7, padding: '6px 10px', cursor: 'pointer', color: T.ink, background: T.surfaceGround }}>
              Fjern
            </button>
          </div>
        ))}
        <label htmlFor={`vp-person-${vaabenId}`} style={lbl}>Find person</label>
        <input id={`vp-person-${vaabenId}`} value={valgt?.navn ?? soeg} placeholder="Skriv mindst to bogstaver" style={felt}
          onChange={(e) => { setSoeg(e.target.value); saet({ personId: '' }); }} />
        {!valgt && kandidater.length > 0 && (
          <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6, marginTop: 8 }}>
            {kandidater.map((p) => (
              <button key={p.id} type="button" onClick={() => { saet({ personId: p.id }); setSoeg(p.navn); }}
                style={{ border: `1px solid ${T.lineStrong}`, background: '#fff', borderRadius: 7, padding: '5px 9px', fontSize: 13, cursor: 'pointer' }}>
                {p.navn} <span style={{ color: T.inkMuted, fontSize: 11.5 }}>· {p.aar || '—'} · #{p.id}{personMaerke(p) ? ` · ${personMaerke(p)}` : ''}</span>
              </button>
            ))}
          </div>
        )}
        {valgt && <div style={hjaelp}>Valgt: <b>{valgt.navn}</b>{valgt.aar ? ` (${valgt.aar})` : ''} #{valgt.id}{personMaerke(valgt) ? ` · ${personMaerke(valgt)}` : ''}</div>}
        <label htmlFor={`vp-rolle-${vaabenId}`} style={{ ...lbl, marginTop: 10 }}>Våbnet gælder</label>
        <select id={`vp-rolle-${vaabenId}`} value={rolle} onChange={(e) => saet({ rolle: e.target.value })} style={felt}>
          <option value="">Vælg …</option>
          <option value="vaaben">Personen og efterkommerne i mandslinjen</option>
          <option value="vaaben_personligt">Kun personen</option>
        </select>
        <div style={hjaelp}>Det nærmeste våben opad i mandslinjen vises. Er der intet, vises linjens, ellers slægtens.</div>
        {gamle.length > 0 && valgt && <div style={{ ...hjaelp, color: T.danger }}>Erstatter {valgt.navn}s nuværende våben.</div>}
        <div style={{ marginTop: 10 }}>
          <button type="button" disabled={!valgt || !rolle || laast} onClick={gem} style={knap(!!valgt && !!rolle && !laast)}>Sæt våben</button>
        </div>
      </fieldset>
    </section>
  );
}
