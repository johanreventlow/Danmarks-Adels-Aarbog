// B11 (spec 2026-10-29-5c2-b11-laeserflade-design.md §4.4): personens fakta med kilde. Kildeteksten alene skelner
// visningerne: bundet til bogens post bærer postens koordinat (»DAA 2018-20, s. 201-202 · V-1«), den oprindelige
// import kun bogen og evt. side (»DAA 2018-20«), og uden kilde står »Kilde ikke registreret«. Mærkerne »bundet til
// bogens post«/»fra den oprindelige import« er fjernet (decisions 2026-11-12): de beskrev vores arbejdsgang, ikke bogen.
// 2026-11-19 (projektejeren): kilden står ikke længere under hvert faktum; personsidens »Kilde i Aarbogen« nederst er
// nok. Kun »Andre udsagn« (omstridte fakta) beholder kilden, fordi den dér skelner udsagnene (invariant 7).
import { useId, useState, type ReactNode } from 'react';
import { bogensNavnTekst, faktaLinjeVaerdi, faktaTypeNavn as typeNavn, grupperKunI, ogsaaSomTekst, redaktionensMaerke, redaktionensTekst, udgaveNoteTekst, vaerdierMedSted, visningForFoedtISlaegten, VURDERING_FORKLARING } from '@daa/core';
import type { PersonFactStatement, RedaktionensKilde, RedaktionensOplysning, UdgaveFaktaLinje, UdgaveFaktaVisning, UdgaveNote } from '@daa/core';
import { T } from '../theme';
import { Label } from './primitives';

// Faktanavnene, noteteksten og »Kun i …«-grupperingen er flyttet til @daa/core (mobil-paritet, batch 7).

// #389 (projektejeren 1/12): ⓘ efter »jf. …« forklarer, at værdien er redaktionens vurdering. Rigtig <button> (fokus og
// tastatur). Klik skifter åben/lukket og dækker mus, touch (ingen hover; `title` alene rækker ikke) og Enter/Space
// (browseren sender et klik). Mus-hover åbner; Escape og blur lukker. Fokus alene åbner IKKE: ellers ville Enter/Space
// efter Tab lukke forklaringen igen (klik uden pointerdown). aria-describedby peger på forklaringen, mens den er åben,
// så skærmlæsere læser den op (role="tooltip" alene refereres ikke).
export const VURDERING_INFO_NAVN = 'Hvad betyder »jf.«?';
function VurderingInfo() {
  const id = useId();
  const [hover, setHover] = useState(false);
  const [aaben, setAaben] = useState(false);
  const vist = hover || aaben;
  return (
    <span style={{ position: 'relative', display: 'inline-block', marginLeft: 4 }}>
      <button type="button" aria-label={VURDERING_INFO_NAVN} aria-expanded={vist} aria-controls={vist ? id : undefined}
        aria-describedby={vist ? id : undefined}
        onPointerEnter={(e) => { if (e.pointerType === 'mouse') setHover(true); }}
        onPointerLeave={(e) => { if (e.pointerType === 'mouse') setHover(false); }}
        onBlur={() => { setAaben(false); setHover(false); }}
        onClick={() => setAaben((a) => !a)}
        onKeyDown={(e) => { if (e.key === 'Escape') { setAaben(false); setHover(false); } }}
        style={{ background: 'none', border: 'none', padding: '0 2px', cursor: 'pointer', font: 'inherit', color: T.inkMuted, lineHeight: 1 }}>
        ⓘ
      </button>
      {vist ? (
        <span id={id} role="tooltip" style={{ position: 'absolute', left: 0, top: '100%', zIndex: 5, marginTop: 4, width: 240,
          padding: '6px 8px', background: T.surfaceRaised, border: `1px solid ${T.lineStrong}`, borderRadius: 4,
          fontFamily: T.sans, fontSize: 12, lineHeight: 1.35, color: T.inkSecondary, boxShadow: '0 2px 6px rgba(34,31,26,.12)' }}>
          {VURDERING_FORKLARING}
        </span>
      ) : null}
    </span>
  );
}

function Kilde({ source }: { source: { label: string; vurdering?: boolean } }) {
  return (
    <div style={{ fontFamily: T.mono, fontSize: 11, color: T.inkMuted, marginTop: 2 }}>
      {source.label}{source.vurdering ? <VurderingInfo /> : null}
    </div>
  );
}

function Udsagn({ st }: { st: PersonFactStatement }) {
  return (
    <div>
      <div style={{ fontSize: 14, color: T.inkSecondary, lineHeight: 1.3 }}>{st.value}</div>
      <Kilde source={st.source} />
    </div>
  );
}

// #552: redaktionens kilder, hver på sin linje.
const redaktionensKildelinjer = (kilder: RedaktionensKilde[]) =>
  kilder.map((k) => <Kilde key={`${k.tekst}:${k.vurdering}`} source={{ label: k.tekst, vurdering: k.vurdering }} />);

// #552: redaktionens oplysning under bogens ord, i notens skrift og farve; oplysning og kilde står samlet.
function Redaktionens({ oplysninger, ret }: { oplysninger: RedaktionensOplysning[]; ret?: (o: RedaktionensOplysning) => ReactNode }) {
  return oplysninger.map((o) => (
    <div key={`${o.ved ?? ''}:${o.vaerdi}`}>
      <div style={{ fontFamily: T.sans, fontSize: 12, color: T.bordeaux, lineHeight: 1.35 }}>{redaktionensTekst(o)}</div>
      {redaktionensKildelinjer(o.kilder)}
      {ret?.(o)}
    </div>
  ));
}

const DAEMPET = { fontFamily: T.sans, fontSize: 12, color: T.inkMuted, lineHeight: 1.35 } as const;

function Note({ note, linje }: { note: UdgaveNote; linje: UdgaveFaktaLinje }) {
  const tekst = udgaveNoteTekst(note, linje);
  return <div style={{ fontFamily: T.sans, fontSize: 12, color: note.art === 'enig' ? T.inkMuted : T.bordeaux, lineHeight: 1.35 }}>{tekst}</div>;
}

// #607 pkt 3a: fakta-boksens plads, mens personens detalje hentes, med samme overskrift og rækkehøjde som listen
// nedenfor. Uden den dukkede boksen op over biografien, når detaljen kom, og skubbede teksten ned. Kun til øjet
// (aria-hidden); biografiens »Henter …« siger det med ord.
export function FaktaPladsholder({ raekker }: { raekker: number }) {
  return (
    <div data-testid="fakta-pladsholder" aria-hidden="true">
      <Label>Fakta</Label>
      <div style={{ display: 'flex', flexDirection: 'column' }}>
        {Array.from({ length: raekker }, (_, i) => (
          <div key={i} data-testid="fakta-pladsholder-raekke"
            style={{ display: 'flex', gap: 12, padding: '8px 0', borderBottom: '1px solid rgba(34,31,26,.07)' }}>
            <span style={{ flex: 'none', width: 104, height: 18, paddingTop: 2 }}>
              <span style={{ display: 'block', width: 64, height: 10, marginTop: 3, borderRadius: 2, background: T.surfaceSunken }} />
            </span>
            <span style={{ flex: 1, minWidth: 0, height: 18 }}>
              <span style={{ display: 'block', width: `${55 - (i % 3) * 12}%`, height: 12, marginTop: 3, borderRadius: 2, background: T.surfaceSunken }} />
            </span>
          </div>
        ))}
      </div>
    </div>
  );
}

// 6e-1 (spec 2026-11-12 §5.2-5.3): den valgte udgaves fakta forrest; den anden udgave som note under linjen og
// det, kun den anden udgave har, samlet til sidst under »Kun i <udgave>«.
// `foedtISlaegten`: navne-rækken hedder »Fornavne« for født i slægten og for en ingift med udskilte fornavne (#537,
// `l.fornavne`; fødenavnet står da i egen række), ellers »Navn« (core faktaTypeNavn).
// `renderRet` (#552): redaktionens »Ret« ved linjen, »Kun i«-rækken, noten og redaktionens oplysning. Udeladt = uændret.
export type RenderRet = (ider: string[], navn: string, faktatype?: string) => ReactNode;

export function PersonFakta({ visning, error, foedtISlaegten = false, koen = null, renderRet }: {
  visning: UdgaveFaktaVisning | null; error: boolean; foedtISlaegten?: boolean; koen?: string | null; renderRet?: RenderRet;
}) {
  if (error) {
    return (
      <>
        <Label>Fakta</Label>
        <div style={{ fontSize: 13, color: T.inkMuted }}>Fakta kunne ikke hentes</div>
      </>
    );
  }
  if (!visning) return null;
  // født i slægten: ingen Fødenavn-række og ingen deling (projektejeren 30/11, #537 variant A)
  if (foedtISlaegten) visning = visningForFoedtISlaegten(visning);
  if (!visning.linjer.length && !visning.kunI.length) return null;
  // »Kun i …« grupperet pr. udgave i core's rækkefølge (nyeste udgave først).
  const kunI = grupperKunI(visning.kunI);
  const linjeNavn = (l: UdgaveFaktaLinje) => typeNavn(l.faktatype, { foedtISlaegten, fornavne: l.fornavne != null, medSlaegtsnavn: l.valgtNavn?.medSlaegtsnavn === true });
  const navne = visning.linjer.map(linjeNavn);
  // Navnet til skærmlæsere: værdien med, når flere linjer hedder det samme.
  const retNavn = (l: UdgaveFaktaLinje) => {
    const navn = linjeNavn(l);
    return navne.filter((n) => n === navn).length > 1 ? `${navn}: ${l.vaerdi}` : navn;
  };
  // Værdien kommer kun med, når navnet ellers ville gå igen.
  const redaktionensRet = (navn: string, faktatype: string, flere: boolean) => renderRet
    && ((o: RedaktionensOplysning) => renderRet(o.factIds ?? [], `redaktionens oplysning: ${navn}${flere && o.vaerdi ? `, ${o.vaerdi}` : ''}`, faktatype));
  return (
    <>
      <Label>Fakta</Label>
      <div style={{ display: 'flex', flexDirection: 'column' }}>
        {visning.linjer.map((l) => (
          <div key={l.noegle} style={{ display: 'flex', gap: 12, padding: '8px 0', borderBottom: '1px solid rgba(34,31,26,.07)' }}>
            <span style={{ flex: 'none', width: 104, fontFamily: T.mono, fontSize: 11, letterSpacing: '.06em', textTransform: 'uppercase', color: T.inkMuted, paddingTop: 2 }}>
              {linjeNavn(l)}
            </span>
            <div style={{ flex: 1, minWidth: 0, display: 'flex', flexDirection: 'column', gap: 6 }}>
              {l.omstridt && (
                <span style={{ alignSelf: 'flex-start', fontFamily: T.mono, fontSize: 11, color: T.bordeaux, border: `1px solid ${T.bordeaux}`, borderRadius: 4, padding: '0 5px' }}>omstridt</span>
              )}
              {/* #541: hele linjen er en dæmpet note (hovedopslaget mangler typen) */}
              {l.daempet && <div style={DAEMPET}>{ogsaaSomTekst(l.daempet, koen)}</div>}
              {!l.daempet && l.vaerdi !== '' && (
                <div>
                  <div style={{ fontSize: 14, color: T.inkSecondary, lineHeight: 1.3 }}>
                    {faktaLinjeVaerdi(l)}
                    {/* #687: hvor det skete, dæmpet efter værdien */}
                    {l.sted && <span data-testid="fakta-sted" style={DAEMPET}>{` · ${l.sted}`}</span>}
                  </div>
                  {/* #537/#521/#543: navnet er taget fra det rensede navn — bogens egen tekst står under */}
                  {bogensNavnTekst(l) && (
                    <div style={{ fontFamily: T.sans, fontSize: 12, color: T.inkMuted, lineHeight: 1.35 }}>{bogensNavnTekst(l)}</div>
                  )}
                  {/* #552: linjens egen værdi er redaktionens */}
                  {l.erRedaktionens && redaktionensKildelinjer(redaktionensMaerke(l.erRedaktionens))}
                </div>
              )}
              {l.ogsaaSom?.map((o) => (
                <div key={`${o.udgave.sourceId}:${o.frase}:${o.vaerdi}`} style={DAEMPET}>
                  {ogsaaSomTekst(o, koen)}
                  {o.factIds && renderRet && <> {renderRet(o.factIds, `noten om ${linjeNavn(l)} i ${o.udgave.label}${l.ogsaaSom!.filter((x) => x.udgave.sourceId === o.udgave.sourceId).length > 1 ? `, ${o.vaerdi}` : ''}`, l.faktatype)}</>}
                </div>
              ))}
              {/* Kun uenighed vises (»… skriver: …«); enighed (»✓ også i …«) er støj (projektejeren 2026-11-19). */}
              {l.vaerdi !== '' && l.noter.filter((n) => n.art !== 'enig').map((n) => <Note key={`${n.art}:${n.udgave.sourceId}`} note={n} linje={l} />)}
              {l.andre.length > 0 && (
                <div style={{ display: 'flex', flexDirection: 'column', gap: 4 }}>
                  <span style={{ fontFamily: T.mono, fontSize: 11, color: T.inkMuted }}>Andre udsagn</span>
                  {l.andre.map((o, i) => <Udsagn key={`${o.assertionId}:${i}`} st={o} />)}
                </div>
              )}
              {l.redaktionens && <Redaktionens oplysninger={l.redaktionens} ret={redaktionensRet(retNavn(l), l.faktatype, !!l.erRedaktionens || l.redaktionens.length > 1)} />}
            </div>
            {renderRet?.(l.factIds ?? [], l.erRedaktionens ? `redaktionens oplysning: ${retNavn(l)}` : retNavn(l), l.faktatype)}
          </div>
        ))}
        {kunI.map((g) => (
          <div key={g.udgave.sourceId} style={{ padding: '10px 0 2px', display: 'flex', flexDirection: 'column', gap: 3 }}>
            <span style={{ fontFamily: T.mono, fontSize: 11, letterSpacing: '.06em', textTransform: 'uppercase', color: T.inkMuted }}>{`Kun i ${g.udgave.label}`}</span>
            {g.raekker.map((k) => {
              const navn = typeNavn(k.faktatype, { foedtISlaegten });
              const raekke = (
                <div key={k.faktatype} style={{ fontSize: 13, color: T.inkSecondary, lineHeight: 1.35 }}>
                  {`${navn}: ${vaerdierMedSted(k.vaerdier, k.steder).join('; ')}`}
                  {renderRet && !!k.factIds?.length && <> {renderRet(k.factIds, `${navn}, kun i ${g.udgave.label}`, k.faktatype)}</>}
                </div>
              );
              return k.redaktionens ? <div key={k.faktatype}>{raekke}<Redaktionens oplysninger={k.redaktionens} ret={redaktionensRet(`${navn}, kun i ${g.udgave.label}`, k.faktatype, k.redaktionens.length > 1)} /></div> : raekke;
            })}
          </div>
        ))}
      </div>
    </>
  );
}
