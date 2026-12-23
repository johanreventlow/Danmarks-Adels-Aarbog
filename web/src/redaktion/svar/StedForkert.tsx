// »Stedet er forkert« (#552): flytter det sted, linjen viser, for hver udgaves faktum, der peger på det, i ét kald
// (red_flyt_fakta_sted). Holdes en udgave ude, bliver den stående. Ingen kilde: stedet er en kobling, ikke en påstand.
import { useEffect, useRef, useState } from 'react';
import { kanFortrydesTekst, type StedMaal } from '@daa/core';
import { STEDER_HREF, StedOgNavneform, type StedValg } from '../../components/SkiftStedDialog';
import { useMeldGemt, useUgemt } from '../../data/ugemt';
import { T } from '../../theme';
import type { SvarFormularProps, SvarProps } from '../HvadErGalt';
import { KNAP, LINK, NOTE } from '../udseende';
import { aendretImens } from './beskeder';

/** Grunden, når linjen intet sted har at rette. */
export function stedLukket({ linje, samlet }: SvarProps): string | null {
  if (linje.stedMaal.length) return null;
  return samlet.detail.stederUkendt ? 'Stederne kunne ikke hentes' : 'Der er intet sted på linjen';
}

const udgaveNavn = (m: StedMaal) => m.udgave?.label ?? 'Uden udgave';

export function StedForkert({ linje, kontrakt, navn, alt, vistUdgave, genhentFejl, onGemt, onLuk }: SvarFormularProps) {
  // Det forkerte sted er det, linjen viste, da formularen åbnede: flyttes det imens, må det nye ikke blive målet.
  const [forkert] = useState(() => linje.stedMaal[0]);
  const maal = linje.stedMaal.filter((m) => m.stedId === forkert?.stedId);
  const andre = linje.stedMaal.filter((m) => m.stedId !== forkert?.stedId);
  const [set] = useState(() => maal.map((m) => m.factId).join(','));
  const aendretMaal = maal.length > 0 && maal.map((m) => m.factId).join(',') !== set;

  // Hvad der står i den bog, målet kommer fra; et faktum, der kun har et sted, har ingen værdi.
  const grundTekst = (m: StedMaal) => {
    const r = alt.rows.find((x) => String(x.fact_id) === m.factId && x.chosen);
    return `${udgaveNavn(m)}: ${[r?.vaerdi_tekst ?? r?.date_raw, m.stedNavn].filter(Boolean).join(', ')}`;
  };
  const maalTekst = (m: StedMaal) => {
    const ens = maal.filter((x) => grundTekst(x) === grundTekst(m));
    return [`${grundTekst(m)}${ens.length > 1 ? ` (nr. ${ens.indexOf(m) + 1})` : ''}`,
      vistUdgave !== null && m.udgave && m.udgave.sourceId !== vistUdgave ? 'uden for den viste udgave' : null,
      m.harDetalje ? 'har en præcisering' : null].filter(Boolean).join(', ');
  };

  const [udeladt, setUdeladt] = useState<ReadonlySet<string>>(new Set());
  const valgte = maal.filter((m) => !udeladt.has(m.factId));
  const factIds = valgte.map((m) => m.factId);
  const [valg, setValg] = useState<StedValg | null>(null);
  const [nulstillet, setNulstillet] = useState(0); // vælger og navneform starter forfra
  const [gemmer, setGemmer] = useState(false);
  const gemmerRef = useRef(false); // to klik kan nå frem, før knappen er tegnet om

  // Sidens egne data kan kende en præcisering, før opslaget har svaret; de kan aldrig ophæve opslagets.
  const fraOpslag = typeof valg?.praecisering === 'string' && valg.praecisering !== 'fejl';
  const praeciseret = fraOpslag || valgte.some((m) => m.harDetalje);
  const klar = valg !== null && valg.noegle === factIds.join(',') && valg.klar && !praeciseret;

  // Den udfyldte navneform er det forkerte steds navn: kun en anden er redaktørens egen.
  const skrevet = [valg?.til?.navn, valg && valg.navneform !== forkert?.stedNavn ? valg.navneform : null].filter(Boolean).join(' · ');
  const [noegle] = useState(() => `samlet:${forkert?.factId}:forkert-sted`);
  const meldGemt = useMeldGemt();
  useUgemt({
    noegle, navn: `Sted for ${navn.toLocaleLowerCase('da-DK')}`,
    tekst: [skrevet, ...maal.filter((m) => udeladt.has(m.factId)).map((m) => `uden ${udgaveNavn(m)}`)].filter(Boolean).join(' · '),
    aendret: (valg?.aendret ?? false) || udeladt.size > 0,
    nulstil: () => { setUdeladt(new Set()); setValg(null); setNulstillet((n) => n + 1); },
  });

  // Et svar, der kommer efter at formularen er forladt, må ikke lukke den, der er åbnet imens.
  const monteret = useRef(true);
  useEffect(() => { monteret.current = true; return () => { monteret.current = false; }; }, []);

  async function gem() {
    if (!klar || !valg.til || gemmerRef.current) return;
    gemmerRef.current = true; setGemmer(true);
    try {
      const gemt = await kontrakt.gem({
        art: 'flytFaktaSted', subjektType: 'place', subjektId: valg.til.id,
        payload: { factIds, tilId: valg.til.id, navneform: valg.navneform, detalje: null },
      }, 'Skift sted');
      if (!gemt || gemt.dryRun) return; // fejlen er vist af arbejdsbordet; i øvetilstand er intet gemt
      // Svarede gemmet et ventende spørgsmål, er redaktøren på vej et andet sted hen, og intet skal lukkes.
      if (monteret.current && !meldGemt(noegle)) await onGemt();
    } finally {
      gemmerRef.current = false; setGemmer(false);
    }
  }

  const annuller = <button type="button" onClick={() => kontrakt.forladSikkert(onLuk)} style={KNAP}>Annuller</button>;
  const knapper = { display: 'flex', flexWrap: 'wrap', alignItems: 'center', gap: 8, marginTop: 12 } as const;

  if (!forkert || maal.length === 0) {
    return (
      <div style={{ marginTop: 12 }}>
        <p role="alert" style={{ ...NOTE, color: T.danger }}>
          {forkert ? `Ingen oplysning på linjen står længere med ${forkert.stedNavn}.` : 'Der er intet sted på linjen længere.'}
        </p>
        {skrevet && <p style={{ margin: '8px 0 0', userSelect: 'text' }}>Det, du valgte: {skrevet}</p>}
        <div style={knapper}>{annuller}</div>
      </div>
    );
  }

  return (
    <div style={{ marginTop: 12 }}>
      <div style={NOTE}>Linjen står med {forkert.stedNavn}. Vælg det rigtige sted. Ingen kilde kræves. {kanFortrydesTekst('sted_flyt_fakta')}</div>
      {aendretMaal && <p role="alert" style={{ margin: '10px 0 0', color: T.bordeaux }}>{aendretImens(genhentFejl, false)}</p>}
      <fieldset disabled={gemmer} style={{ border: 0, margin: 0, padding: 0, minWidth: 0 }}>
        <fieldset style={{ border: 0, margin: '10px 0 0', padding: 0 }}>
          <legend style={{ padding: 0, fontWeight: 600 }}>Hvilke oplysninger skal flyttes?</legend>
          {maal.map((m) => (
            <label key={m.factId} style={{ display: 'flex', gap: 8, marginTop: 6 }}>
              <input type="checkbox" checked={!udeladt.has(m.factId)}
                onChange={(e) => setUdeladt((u) => new Set(e.target.checked ? [...u].filter((id) => id !== m.factId) : [...u, m.factId]))} />
              {maalTekst(m)}
            </label>
          ))}
        </fieldset>
        {andre.length > 0 && (
          <p style={{ ...NOTE, margin: '6px 0 0' }}>Flyttes ikke herfra: {andre.map((m) => `${udgaveNavn(m)} står med ${m.stedNavn}`).join('; ')}.</p>
        )}
        {valgte.length === 0 && <p style={{ ...NOTE, margin: '6px 0 0', color: T.danger }}>Vælg mindst én oplysning.</p>}
        <StedOgNavneform key={nulstillet} stedId={forkert.stedId} stedNavn={forkert.stedNavn} factIds={factIds} onVaelg={setValg} />
        {praeciseret && !fraOpslag && <p>En af de valgte oplysninger har en præcisering. Skift sted i Steder-redaktionen, så præciseringen følger med.</p>}
      </fieldset>
      <div style={knapper}>
        {/* aria-disabled: en slået fra knap ville miste fokus, mens der gemmes. */}
        {praeciseret
          ? <a href={STEDER_HREF} target="_blank" rel="noopener noreferrer" style={{ ...LINK, marginTop: 0 }}>Åbn Steder-redaktionen</a>
          : (
            <button type="button" aria-disabled={!klar || gemmer} onClick={() => { void gem(); }}
              style={{ ...KNAP, background: T.bordeaux, color: T.onBordeaux, opacity: klar && !gemmer ? 1 : 0.45, cursor: klar && !gemmer ? 'pointer' : 'not-allowed' }}>Gem</button>
          )}
        {annuller}
      </div>
    </div>
  );
}
