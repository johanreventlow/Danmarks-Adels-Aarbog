// »Stedet er forkert« (#552): flytter det sted, linjen viser, for hver udgaves faktum, der peger på det, i ét kald
// (red_flyt_fakta_sted). Holdes en udgave ude, bliver den stående. Ingen kilde: stedet er en kobling, ikke en påstand.
import { useEffect, useRef, useState } from 'react';
import { kanFortrydesTekst, type StedMaal } from '@daa/core';
import { STEDER_HREF, StedOgNavneform, type StedValg } from '../../components/SkiftStedDialog';
import { useMeldGemt, useUgemt } from '../../data/ugemt';
import { LoggetUdFejl } from '../../data/handling';
import { oversaetFejl } from '../../data/redaktionWrite';
import { T } from '../../theme';
import type { SvarFormularProps, SvarProps } from '../HvadErGalt';
import { gentjekSted, type Samlet } from '../samletData';
import { KNAP, LINK, NOTE } from '../udseende';
import { aendretImens } from './beskeder';

/** Grunden, når linjen intet sted har at rette. */
export function stedLukket({ linje, samlet }: SvarProps): string | null {
  if (linje.stedMaal.length) return null;
  return samlet.detail.stederUkendt ? 'Stederne kunne ikke hentes.' : 'Der er intet sted på linjen.';
}

const udgaveNavn = (m: StedMaal) => m.udgave?.label ?? 'Uden udgave';

export function StedForkert({ linje, samlet, kontrakt, navn, alt, vistUdgave, genhentFejl, henter, genhent, onGemt, onLuk }: SvarFormularProps) {
  // Kunne stederne ikke hentes igen, vises de senest hentede, så valget ikke går tabt. Der kan ikke gemmes imens.
  const ukendt = samlet.detail.stederUkendt === true;
  const senest = useRef(linje.stedMaal);
  if (!ukendt) senest.current = linje.stedMaal;
  const stedMaal = senest.current;
  // Linjens egne fakta (ikke de andre udgavers) kan stå med hver sit sted: så vælger redaktøren det forkerte.
  const [egne] = useState(() => {
    const ids = new Set(linje.maal.filter((m) => m.rolle === 'linje' || m.rolle === 'kun-i').map((m) => m.factId));
    return linje.stedMaal.filter((m) => ids.has(m.factId));
  });
  const [muligheder] = useState(() => egne.filter((m, i) => egne.findIndex((x) => x.stedId === m.stedId) === i));
  // Det forkerte sted er det, linjen viste, da det blev valgt: flyttes det imens, må det nye ikke blive målet.
  const paaStedet = (stedId: number) => ({ forkert: stedMaal.find((m) => m.stedId === stedId)!, set: stedMaal.filter((m) => m.stedId === stedId).map((m) => m.factId).join(',') });
  const [{ forkert, set }, setForkert] = useState<{ forkert: StedMaal | undefined; set: string }>(
    () => (muligheder.length > 1 || !stedMaal[0] ? { forkert: undefined, set: '' } : paaStedet(stedMaal[0].stedId)));
  const maal = stedMaal.filter((m) => m.stedId === forkert?.stedId);
  const andre = stedMaal.filter((m) => m.stedId !== forkert?.stedId);
  const aendretMaal = maal.length > 0 && maal.map((m) => m.factId).join(',') !== set;
  // Kun et sted, en anden udgave har for sig selv, kan nås ved at vælge den udgave øverst.
  const kanVaelgesOeverst = andre.length > 0 && andre.every((m) => m.udgave !== null && m.udgave.sourceId !== vistUdgave && !egne.some((e) => e.factId === m.factId));

  // Hvad der står i den bog, målet kommer fra; et faktum, der kun har et sted, har ingen værdi.
  const grundTekst = (m: StedMaal) => {
    const r = alt.rows.find((x) => String(x.fact_id) === m.factId && x.chosen);
    return `${udgaveNavn(m)}: ${[r?.vaerdi_tekst ?? r?.date_raw, m.stedNavn].filter(Boolean).join(', ')}`;
  };
  const maalTekst = (m: StedMaal) => {
    const ens = maal.filter((x) => grundTekst(x) === grundTekst(m));
    return [`${grundTekst(m)}${ens.length > 1 ? ` (nr. ${ens.indexOf(m) + 1})` : ''}`,
      vistUdgave !== null && m.udgave && m.udgave.sourceId !== vistUdgave ? 'uden for den viste udgave' : null,
      harPraecisering(m) ? 'har en præcisering' : null].filter(Boolean).join(', ');
  };

  const [udeladt, setUdeladt] = useState<ReadonlySet<string>>(new Set());
  const valgte = maal.filter((m) => !udeladt.has(m.factId));
  const factIds = valgte.map((m) => m.factId);
  const [valg, setValg] = useState<StedValg | null>(null);
  // Hvad opslaget har fundet, huskes, når fluebenet fjernes, så oplysningen stadig kan kendes.
  const fundne = useRef(new Set<string>());
  if (valg && valg.praecisering !== undefined && valg.praecisering !== 'fejl') {
    for (const id of valg.noegle.split(',')) {
      if (valg.praeciseredeIds.includes(id)) fundne.current.add(id); else fundne.current.delete(id);
    }
  }
  const harPraecisering = (m: StedMaal) => m.harDetalje || fundne.current.has(m.factId);
  const [nulstillet, setNulstillet] = useState(0); // vælger og navneform starter forfra
  const [gemmer, setGemmer] = useState(false);
  const gemmerRef = useRef(false); // to klik kan nå frem, før knappen er tegnet om

  // Sidens egne data kan kende en præcisering, før opslaget har svaret; de kan aldrig ophæve opslagets.
  const fraOpslag = typeof valg?.praecisering === 'string' && valg.praecisering !== 'fejl';
  const praeciseret = fraOpslag || valgte.some((m) => m.harDetalje);
  const klar = !ukendt && valg !== null && valg.noegle === factIds.join(',') && valg.klar && !praeciseret;
  const antalPraeciserede = valgte.filter(harPraecisering).length;
  const restKanFlyttes = praeciseret && antalPraeciserede > 0 && antalPraeciserede < valgte.length;
  const [aendret, setAendret] = useState<{ foer: Samlet } | null>(null); // fundet lige før »Gem«
  const [fejl, setFejl] = useState<string | null>(null);

  const skrevet = [valg?.til?.navn, valg?.navneform].filter(Boolean).join(' · ');
  const [noegle] = useState(() => `samlet:${linje.stedMaal[0]?.factId}:forkert-sted`);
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
    gemmerRef.current = true; setGemmer(true); setFejl(null); setAendret(null);
    try {
      let status: 'uaendret' | 'aendret';
      try {
        status = await gentjekSted(valgte);
      } catch (e) {
        setFejl(`Det kunne ikke kontrolleres, om oplysningen er ændret imens, så intet er sendt. ${oversaetFejl(String((e as Error)?.message ?? e))}`);
        return;
      }
      if (!monteret.current) return; // forladt imens: så skal intet gemmes
      if (status === 'aendret') { setAendret({ foer: samlet }); genhent(); return; }
      const gemt = await kontrakt.gem({
        art: 'flytFaktaSted', subjektType: 'place', subjektId: valg.til.id,
        payload: { factIds, tilId: valg.til.id, navneform: valg.navneform, detalje: null },
      }, 'Skift sted', { personId: valgte[0].personId });
      if (!gemt || gemt.dryRun) return; // fejlen er vist af arbejdsbordet; i øvetilstand er intet gemt
      // Svarede gemmet et ventende spørgsmål, er redaktøren på vej et andet sted hen, og intet skal lukkes.
      if (monteret.current && !meldGemt(noegle)) await onGemt();
    } catch (e) {
      setFejl(e instanceof LoggetUdFejl ? e.message : oversaetFejl(String((e as Error)?.message ?? e)));
    } finally {
      gemmerRef.current = false; setGemmer(false);
    }
  }

  const annuller = <button type="button" onClick={() => kontrakt.forladSikkert(onLuk)} style={KNAP}>Annullér</button>;
  const knapper = { display: 'flex', flexWrap: 'wrap', alignItems: 'center', gap: 8, marginTop: 12 } as const;

  // Et andet forkert sted forlader det valgte.
  const skiftSted = (stedId: number) => kontrakt.forladSikkert(() => {
    setForkert(paaStedet(stedId)); setUdeladt(new Set()); setValg(null); setAendret(null); setFejl(null);
  });
  const hentIgen = ukendt && (
    <p role="alert" style={{ ...NOTE, margin: '10px 0 0', color: T.danger }}>
      Stederne kunne ikke hentes. <button type="button" aria-disabled={henter} onClick={() => { if (!henter) genhent(); }} style={KNAP}>{henter ? 'Henter…' : 'Prøv igen'}</button>
    </p>
  );
  const aendretBesked = (aendret || aendretMaal) && (
    <p role="alert" style={{ margin: '10px 0 0', color: T.bordeaux }}>{aendretImens(genhentFejl, aendret?.foer === samlet)}</p>
  );
  const stedValg = muligheder.length > 1 && (
    <fieldset disabled={gemmer} style={{ border: 0, margin: '10px 0 0', padding: 0 }}>
      <legend style={{ padding: 0, fontWeight: 600 }}>Hvilket sted er forkert?</legend>
      {muligheder.map((m) => (
        <label key={m.stedId} style={{ display: 'flex', gap: 8, marginTop: 6 }}>
          <input type="radio" name="forkert-sted-valg" checked={forkert?.stedId === m.stedId} onChange={() => skiftSted(m.stedId)} />
          {m.stedNavn}
        </label>
      ))}
    </fieldset>
  );

  if (!forkert || maal.length === 0) {
    const vaelger = !forkert && muligheder.length > 1;
    return (
      <div style={{ marginTop: 12 }}>
        {hentIgen}
        {!vaelger && (
          <p role="alert" style={{ ...NOTE, color: T.danger }}>
            {forkert ? `Ingen oplysning på linjen står længere med ${forkert.stedNavn}.` : 'Der er intet sted på linjen længere.'}
          </p>
        )}
        {stedValg}
        {skrevet && <p style={{ margin: '8px 0 0', userSelect: 'text' }}>Det, du valgte: {skrevet}</p>}
        <div style={knapper}>{annuller}</div>
      </div>
    );
  }
  return (
    <div style={{ marginTop: 12 }}>
      {hentIgen}
      {stedValg}
      <div style={{ ...NOTE, marginTop: stedValg ? 10 : 0 }}>{muligheder.length > 1 ? null : `Linjen står med ${forkert.stedNavn}. `}Vælg det rigtige sted. Ingen kilde kræves. {kanFortrydesTekst('sted_flyt_fakta')}</div>
      {aendretBesked}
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
          <p style={{ ...NOTE, margin: '6px 0 0' }}>
            {andre.map((m) => `${udgaveNavn(m)} (${m.stedNavn})`).join(' og ')} flyttes ikke herfra.
            {kanVaelgesOeverst && ' Vælg udgaven øverst på siden for at rette den.'}
          </p>
        )}
        {valgte.length === 0 && <p role="status" style={{ ...NOTE, margin: '6px 0 0', color: T.danger }}>Vælg mindst én oplysning.</p>}
        {/* Ingen forudfyldt navneform: det forkerte steds navn ville blive et opslagsnavn på det rigtige sted. */}
        <StedOgNavneform key={`${nulstillet}:${forkert.stedId}`} stedId={forkert.stedId} forudfyldt={null} tomHjaelp="Lader du feltet stå tomt, følger bogens stavemåde af stedet ikke med." factIds={factIds} onVaelg={setValg} />
        {praeciseret && !fraOpslag && <p role="status">En af de valgte oplysninger har en præcisering. Skift sted i Steder-redaktionen, så præciseringen følger med.</p>}
        {restKanFlyttes && (
          <p>{antalPraeciserede > 1 ? 'Flere af dem har en præcisering og kan ikke flyttes her. Fjern fluebenet ved dem, så kan resten flyttes.'
            : 'Én af dem har en præcisering og kan ikke flyttes her. Fjern fluebenet ved den, så kan resten flyttes.'}</p>
        )}
      </fieldset>
      {fejl && <p role="alert" style={{ margin: '8px 0 0', color: T.danger }}>{fejl}</p>}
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
