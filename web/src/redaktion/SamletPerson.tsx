// Personen samlet på én side for redaktionen (#552, etape 2): alle trykte udgaver af samme person i læserens rækkefølge, med
// bøgernes egne ord ved siden af. Siden viser; rettelserne sker gennem kontrakten med arbejdsbordet (Redaktion.tsx).
import { useEffect, useRef, useState, type ReactNode } from 'react';
import { leveaarForGruppe, type BioSourceVersionV2, type RedaktionsLinje } from '@daa/core';
import { Link } from '../Link';
import { navigate } from '../router';
import { HistorikPanel } from '../components/HistorikPanel';
import { NarrativRenderer } from '../components/NarrativRenderer';
import type { RetOcrFeltInput } from '../components/OcrKildepanel';
import { byggFaktaInput } from '../components/personVisning';
import type { useFortryd } from '../components/useFortryd';
import type { AendringTekst } from '../data/aendringTekst';
import { konfTekst } from '../data/format';
import { childrenOf, parentsOf } from '../data/model';
import { personPath, redaktionPersonPath, redaktionSamletPath } from '../data/nav';
import type { SourceRow } from '../data/redaktionRead';
import { oversaetFejl, type Change } from '../data/redaktionWrite';
import type { AppModel } from '../data/types';
import { T } from '../theme';
import { useSmalSkaerm } from '../useSmalSkaerm';
import { Embeder, Godser } from './Forhold';
import { HvadErGalt } from './HvadErGalt';
import { laeserensUdgaver, laeserGrundlag, synligeRaekker } from './laeserneSer';
import { LinjeListe, redaktionsLinjer, tilRettelse } from './LinjeListe';
import { ugemteLinjer } from '../data/ugemt';
import { findGruppe, hentPersonStatus, hentSamlet, rettemaalMedEvidens, type Gruppe, type PersonStatus, type Samlet } from './samletData';
import { KNAP, LINK, LISTE, Maerke, NOTE, Sektion } from './udseende';

/** En skrivning, der er gennemført. `dryRun` sand = øvetilstand, intet er sendt. */
export type Gemt = {
  dryRun: boolean;
  /** Ekstra linje på netop denne skrivnings kvittering; gør intet, når den er lukket eller afløst af en nyere. */
  suppler: (tekst: string) => void;
};

/** Det, siden låner af arbejdsbordet: skrivning med kvittering, vagten over ugemt tekst og fortrydelse. */
export type SamletKontrakt = {
  dryRun: boolean; sources: SourceRow[]; kildelisteFejl: boolean;
  /** Tæller op efter hver skrivning (også en fortrydelse): siden henter personen igen. */
  revision: number;
  /** `onKonflikt`: oplysningen er ændret imens. Svarer den sand, viser formularen det selv, og der kommer intet fejlvindue. */
  gem: (c: Change, titel: string, valg?: { onKonflikt?: (tekst: string) => boolean }) => Promise<Gemt | undefined>;
  /** Fejl kastes til formularen. */
  gemOcrFelt: (i: RetOcrFeltInput, tekst: AendringTekst) => Promise<Gemt>;
  forladSikkert: (videre: () => void) => void;
  fortryd: ReturnType<typeof useFortryd>['fortryd'];
};

type Props = {
  id: string; // fra adressen: enhver af personens rækker
  model: AppModel | null; modelFejl: string | null; onProevIgen: () => void;
  kontrakt: SamletKontrakt;
  historikRaekke: string | null; // rækken, »Se historik« er på vej til: dens panel får ankeret
  onGammel: (id: string) => void;
};

const SIDE = { padding: '24px 30px 90px', maxWidth: 1240 } as const;
const ADVARSEL = { margin: '14px 0 0', padding: '9px 13px', border: `1px solid ${T.danger}`, borderRadius: 9, color: T.danger, fontSize: 13.5, display: 'flex', flexWrap: 'wrap', alignItems: 'center', gap: 12 } as const;

function GammelLink({ id, onGammel, children = 'Åbn den gamle visning' }: { id: string; onGammel: (id: string) => void; children?: ReactNode }) {
  return <Link href={redaktionPersonPath(id)} onNavigate={() => onGammel(id)} style={LINK}>{children}</Link>;
}

// Mens der hentes, bliver beskeden stående. Knappen slås ikke fra: så ville den miste fokus.
function Besked({ tekst, onIgen, knap = 'Prøv igen', henter = false, children }: { tekst: string; onIgen?: () => void; knap?: string; henter?: boolean; children?: ReactNode }) {
  return (
    <div role="alert" style={ADVARSEL}>
      <span style={{ flex: '1 1 260px' }}>{tekst}</span>
      {onIgen && <button type="button" aria-disabled={henter} onClick={() => { if (!henter) onIgen(); }} style={KNAP}>{henter ? 'Henter…' : knap}</button>}
      {children}
    </div>
  );
}

const Henter = () => <div role="status" style={{ marginTop: 20, fontSize: 14, color: T.inkMuted }}>Henter personen…</div>;

export function SamletPerson(p: Props) {
  if (!p.model) {
    return <div style={SIDE}>{p.modelFejl ? <Besked tekst={`Slægten kunne ikke hentes. ${p.modelFejl}`} onIgen={p.onProevIgen}><GammelLink id={p.id} onGammel={p.onGammel} /></Besked> : <Henter />}</div>;
  }
  const gruppe = findGruppe(p.model, p.id);
  if (!gruppe) return <div style={SIDE}><Besked tekst="Personen findes ikke på den samlede side."><GammelLink id={p.id} onGammel={p.onGammel} /></Besked></div>;
  // Ny person = ny side: intet fra den forrige kan blive stående.
  return <Person key={gruppe.nyesteId} {...p} model={p.model} gruppe={gruppe} />;
}

type Hentet = { samlet: Samlet; status: PersonStatus[] };

// Alt skiftes på én gang: fakta, evidens, leveår og synlighed fra to hentninger må aldrig stå sammen.
function useHentet(model: AppModel, gruppe: Gruppe, revision: number): { hentet: Hentet | null; fejl: string | null; henter: boolean; igen: () => void } {
  const [henter, setHenter] = useState(true);
  const [hentet, setHentet] = useState<Hentet | null>(null);
  const [fejl, setFejl] = useState<string | null>(null);
  const [forsoeg, setForsoeg] = useState(0);
  const gruppeRef = useRef(gruppe);
  gruppeRef.current = gruppe;
  useEffect(() => {
    let alive = true;
    const g = gruppeRef.current;
    setHenter(true);
    Promise.all([hentSamlet(model, g), hentPersonStatus(g.ids)]).then(
      ([samlet, status]) => { if (alive) { setHentet({ samlet, status }); setFejl(null); setHenter(false); } },
      (e) => { if (alive) { setFejl(oversaetFejl(String((e as Error)?.message ?? e))); setHenter(false); } },
    );
    return () => { alive = false; };
  }, [model, revision, forsoeg]); // gruppen følger af modellen og personen, og en ny person er en ny komponent
  return { hentet, fejl, henter, igen: () => setForsoeg((n) => n + 1) };
}

function Person({ id, model, gruppe, kontrakt, historikRaekke, onGammel, onProevIgen }: Props & { model: AppModel; gruppe: Gruppe }) {
  const smal = useSmalSkaerm('(max-width: 767px)');
  const { hentet, fejl, henter, igen } = useHentet(model, gruppe, kontrakt.revision);
  const [valg, setValg] = useState<string | null>(null); // null = Samlet
  const nyeste = gruppe.nyesteId;
  const navn = hentet?.status.find((s) => s.id === nyeste)?.navn ?? model.byId[nyeste].name;
  const udgaver = model.udgaver ?? [];
  const udgaveFor = (personId: string) => udgaver.find((u) => u.sourceId === model.udgaveForPersonRaekke?.[personId]) ?? null;
  // Linjen, »Ret« er åben på. Den findes igen på nøglen eller et af faktaene, når siden er hentet på ny.
  const [ret, setRet] = useState<{ nr: number; noegle: string; factIds: string[]; navn: string } | null>(null);
  const udloeser = useRef<HTMLElement | null>(null);
  const retNr = useRef(0);
  useEffect(() => { // lukket: fokus tilbage til den »Ret«, der åbnede (efter dialogens egen tilbagegivelse)
    if (ret) return;
    if (udloeser.current?.isConnected) udloeser.current.focus();
    udloeser.current = null;
  }, [ret]);
  // Faktummet forsvandt under en åben formular: det skrevne vises, så det kan kopieres.
  const [lukketMed, setLukketMed] = useState<{ navn: string; tekst: string[] } | null>(null);

  if (!hentet) {
    return (
      <div style={SIDE}>
        <Hoved navn={navn} aar="" id={id} laeserId={nyeste} onGammel={onGammel} />
        {fejl ? <Besked tekst={`Personen kunne ikke hentes. ${fejl}`} onIgen={igen} henter={henter} /> : <Henter />}
      </div>
    );
  }
  const { samlet, status } = hentet;
  const { detail } = samlet;
  const input = byggFaktaInput(model, nyeste, detail);
  // Samme udgaver og samme standard som læserens vælger.
  const { chips: kendte, standard } = laeserensUdgaver(input, detail.bioVersions, udgaver);
  // En række uden fakta og biografi har ingen chip, men dens embeder og godser skal også kunne vælges.
  const valgbare = [...kendte,
    ...gruppe.ids.map(udgaveFor).filter((u) => u !== null && !kendte.some((c) => c.sourceId === u.sourceId)).map((u) => ({ sourceId: u!.sourceId, label: u!.label }))]
    .filter((u, i, alle) => alle.findIndex((x) => x.sourceId === u.sourceId) === i);
  const grundlag = input && laeserGrundlag({ input, bioVersions: detail.bioVersions, raekker: samlet.livsraekker, status, udgaver, egne: samlet.egne });
  const valgt = valgbare.some((u) => u.sourceId === valg) ? valg : null;
  const flere = kendte.length > 1 || valgbare.length > 1;
  const linjer = input ? redaktionsLinjer(input, samlet.egne, valgt ?? standard, valgt !== null) : [];
  const fundet = ret && (linjer.find((l) => l.noegle === ret.noegle) ?? linjer.find((l) => l.maal.some((m) => ret.factIds.includes(m.factId))));
  const retLinje = fundet ? tilRettelse(fundet, valgt ?? standard, valgt !== null) : null;
  if (ret && !retLinje) { // formularen er stadig monteret her, så registret kender dens tekst
    setLukketMed({ navn: ret.navn, tekst: ugemteLinjer('samlet') });
    setRet(null);
  }
  const aabnRet = (l: RedaktionsLinje, knap: HTMLElement, navn: string) => {
    const factIds = rettemaalMedEvidens(l, samlet.evidens).map((m) => m.maal.factId);
    if (ret?.noegle === l.noegle) return;
    kontrakt.forladSikkert(() => { udloeser.current = knap; setLukketMed(null); setRet({ nr: ++retNr.current, noegle: l.noegle, factIds, navn }); });
  };
  const panelVedSiden = retLinje !== null && !smal;
  const relationer = valgt === null ? samlet.relationer : samlet.relationer.filter((r) => { const u = udgaveFor(r.personId); return !u || u.sourceId === valgt; });
  const udgaveNavn = (personId: string) => (flere ? udgaveFor(personId)?.label ?? null : null);
  const ord = (detail.bioVersions as (typeof detail.bioVersions[number] & Partial<BioSourceVersionV2>)[])
    .filter((v) => v.narrativeText.trim() !== '' && (valgt === null || (v.sourceId != null ? String(v.sourceId) === valgt : v.sourceLabel === valgbare.find((u) => u.sourceId === valgt)?.label)));
  const laeserId = synligeRaekker(status)[0] ?? nyeste;
  // Er den nyeste række ikke publiceret, ser gæster personen med de andre.
  const udenFor = status.filter((s) => s.upubliceret).map((s) => udgaveFor(s.id)?.label ?? 'en post uden udgave');
  const laeserNote = laeserId === nyeste ? null : `Gæster ser personen uden ${udenFor.join(' og ')}, som ikke er publiceret.`;

  const boegernesOrd = (
      <Sektion titel="Bøgernes egne ord">
        {ord.length === 0 && <p style={{ ...NOTE, margin: 0 }}>Ingen biografi.</p>}
        {ord.map((v, i) => (
          <article key={v.recordRef ?? `${v.sourceLabel}:${i}`} style={{ marginBottom: 20, fontFamily: T.serif, fontSize: 16.5, lineHeight: 1.5, color: T.ink }}>
            <h3 style={{ margin: '0 0 5px', fontFamily: T.sans, fontSize: 13, fontWeight: 600, color: T.inkSecondary }}>{v.citationLabel || v.sourceLabel}</h3>
            {v.kunRedaktion && <p style={{ ...NOTE, margin: '0 0 6px', color: T.bordeaux }}>Ikke udgivet — kun synlig for redaktionen.</p>}
            <NarrativRenderer tekst={v.narrativeText} onPickPerson={(pid) => navigate(redaktionSamletPath(pid))} hrefFor={redaktionSamletPath} linkColor={T.bordeaux} inactiveColor={T.inkMuted} />
          </article>
        ))}
      </Sektion>
  );

  return (
    <div style={retLinje && smal ? { ...SIDE, paddingBottom: '62vh' } : SIDE}>
      <Hoved navn={navn} aar={leveaarForGruppe(samlet.livsraekker).aar} id={id} laeserId={laeserId} laeserNote={laeserNote} onGammel={onGammel}>
        {flere && (
          <div role="group" aria-label="Udgave" style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
            {[{ sourceId: null, label: 'Samlet' }, ...valgbare].map((u) => (
              <button key={u.sourceId ?? 'samlet'} type="button" aria-pressed={u.sourceId === valgt} onClick={() => kontrakt.forladSikkert(() => { udloeser.current = null; setLukketMed(null); setRet(null); setValg(u.sourceId); })}
                style={{ ...KNAP, borderColor: u.sourceId === valgt ? T.bordeaux : T.lineStrong, background: u.sourceId === valgt ? T.bordeaux : 'transparent', color: u.sourceId === valgt ? T.onBordeaux : T.inkSecondary }}>
                {u.label}
              </button>
            ))}
          </div>
        )}
      </Hoved>
      <Synlighed status={status} udgaveNavn={(pid) => udgaveFor(pid)?.label ?? null} />
      {gruppe.uafklaret && (
        <p role="note" aria-label="Uafklaret sammenkædning" style={{ ...NOTE, marginBottom: 0, color: T.bordeaux }}>
          Personen er koblet til andre poster, men de kan ikke samles, før koblingen er rettet. Her vises kun denne post. Koblingen rettes i den gamle visning.
        </p>
      )}
      {fejl && <Besked tekst={`Personen kunne ikke hentes igen, så det, du ser, kan være forældet. ${fejl}`} onIgen={igen} henter={henter} knap="Hent igen" />}
      {lukketMed && (
        <div role="alert" aria-label="Formularen er lukket" style={ADVARSEL}>
          <div style={{ flex: '1 1 260px' }}>
            Formularen »Ret: {lukketMed.navn}« er lukket, fordi linjen ikke længere vises på siden.
            {lukketMed.tekst.map((t, i) => <div key={i} style={{ marginTop: 4, color: T.ink, userSelect: 'text' }}>{t}</div>)}
          </div>
          <button type="button" onClick={() => setLukketMed(null)} style={KNAP}>Luk besked</button>
        </div>
      )}
      {model.ufuldstaendig && <Besked tekst="Nogle af slægtens data kunne ikke hentes, så udgaver kan mangle på siden." onIgen={onProevIgen} />}
      {samlet.evidens === null && <Besked tekst="Redaktionens egne oplysninger kunne ikke hentes. De er ikke mærket på siden, og intet kan rettes her." onIgen={igen} henter={henter} />}
      <div style={{ display: 'grid', gridTemplateColumns: smal ? 'minmax(0, 1fr)' : 'minmax(0, 3fr) minmax(0, 2fr)', gap: smal ? 0 : 34, alignItems: 'start' }}>
        <div>
          <Sektion titel="Liv">
            {input ? <LinjeListe input={input} egne={samlet.egne} grundlag={grundlag} valgt={valgt ?? standard} kunDenne={valgt !== null} antalUdgaver={flere ? valgbare.length : 1} gammelId={nyeste} onGammel={onGammel} evidens={samlet.evidens} onRet={aabnRet} />
              : <p style={{ ...NOTE, margin: 0, color: T.danger }}>Fakta kunne ikke hentes.</p>}
            {input && detail.stederUkendt && <p style={{ ...NOTE, color: T.danger }}>Stederne kunne ikke hentes, så de mangler på linjerne.</p>}
          </Sektion>
          <Sektion titel="Familie"><Familie model={model} id={nyeste} /><GammelLink id={nyeste} onGammel={onGammel}>Se og ret familien i den gamle visning</GammelLink></Sektion>
          <Sektion titel="Embeder"><Embeder relationer={relationer} udgaveNavn={udgaveNavn} /><GammelLink id={nyeste} onGammel={onGammel}>Tilføj eller ret embeder i den gamle visning</GammelLink></Sektion>
          <Sektion titel="Godser"><Godser relationer={relationer} udgaveNavn={udgaveNavn} /><GammelLink id={nyeste} onGammel={onGammel}>Tilføj eller ret godser i den gamle visning</GammelLink></Sektion>
          <Sektion titel="Billeder, tidslinje og historier"><GammelLink id={nyeste} onGammel={onGammel}>Se dem i den gamle visning</GammelLink></Sektion>
        </div>
        {/* Mens der rettes, følger formularen og bogens ord med ned ad siden. Uden formular er ordene gitterets egen spalte. */}
        {ret && retLinje ? (
          <div style={panelVedSiden ? { position: 'sticky', top: 0, maxHeight: 'calc(100vh - 110px)', overflowY: 'auto' } : undefined}>
            <HvadErGalt key={ret.nr} navn={ret.navn} genhentFejl={fejl !== null} linje={retLinje} samlet={samlet} kontrakt={kontrakt}
              onGemt={async () => setRet(null)} onLuk={() => setRet(null)} onGammel={onGammel} />
            {boegernesOrd}
          </div>
        ) : boegernesOrd}
      </div>
      <Historik gruppe={gruppe} kontrakt={kontrakt} raekke={historikRaekke} udgaveNavn={(pid) => udgaveFor(pid)?.label ?? 'Uden udgave'} />
    </div>
  );
}

// `laeserId`: rækken, »Vis som læser« åbner; gæster skal kunne se den.
function Hoved({ navn, aar, id, laeserId, laeserNote, onGammel, children }: { navn: string; aar: string; id: string; laeserId: string; laeserNote?: string | null; onGammel: (id: string) => void; children?: ReactNode }) {
  return (
    <header style={{ display: 'flex', flexWrap: 'wrap', alignItems: 'flex-end', gap: '12px 26px' }}>
      <div style={{ flex: '1 1 280px', minWidth: 0 }}>
        <h1 style={{ margin: 0, fontFamily: T.serif, fontSize: 30, fontWeight: 600, lineHeight: 1.1, color: T.ink }}>{navn}</h1>
        {aar && <div style={{ marginTop: 5, fontSize: 14, color: T.inkMuted }}>{aar}</div>}
      </div>
      {children}
      <div>
        <Link href={personPath(laeserId)} style={LINK}>Vis som læser ↗</Link>
        {laeserNote && <div style={{ ...NOTE, maxWidth: 260 }}>{laeserNote}</div>}
      </div>
      <GammelLink id={id} onGammel={onGammel} />
    </header>
  );
}

function Synlighed({ status, udgaveNavn }: { status: PersonStatus[]; udgaveNavn: (id: string) => string | null }) {
  const upubliceret = status.filter((s) => s.upubliceret);
  const levende = status.some((s) => s.levende === true);
  const uvis = !levende && status.some((s) => s.levende === null);
  const privat = status.some((s) => s.privat);
  // Er kun nogle af rækkerne skjult, ser gæster personen med de andre.
  const skjult = synligeRaekker(status).length === 0;
  if (!skjult && !upubliceret.length) return null;
  return (
    <div style={{ marginTop: 12, display: 'flex', flexWrap: 'wrap', alignItems: 'center', gap: 8 }}>
      {levende && <Maerke staerk>Levende</Maerke>}
      {uvis && <Maerke staerk>Ikke oplyst, om personen lever</Maerke>}
      {privat && <Maerke staerk>Privat</Maerke>}
      {upubliceret.length > 0 && (
        <Maerke staerk>{upubliceret.length === status.length ? 'Ikke publiceret' : `Ikke publiceret: ${upubliceret.map((s) => udgaveNavn(s.id) ?? 'uden udgave').join(', ')}`}</Maerke>
      )}
      {skjult && <span style={NOTE}>Du ser siden som redaktør. Gæster ser den ikke.</span>}
    </div>
  );
}

function Familie({ model, id }: { model: AppModel; id: string }) {
  const usikker = (barn: string, foraelder: string) => konfTekst(model.indexes.konfByEdge?.[`${barn}|${foraelder}`]);
  const grupper: { titel: string; folk: { id?: string | null; navn: string; note: string | null | undefined }[] }[] = [
    { titel: 'Forældre', folk: parentsOf(model, id).map((f) => ({ id: f.id, navn: f.name, note: usikker(id, f.id) })) },
    { titel: 'Gift med', folk: (model.indexes.spousesBy[id] ?? []).map((s) => ({ id: s.id, navn: s.name, note: null })) },
    { titel: 'Børn', folk: childrenOf(model, id).map((b) => ({ id: b.id, navn: b.name, note: usikker(b.id, id) })) },
  ].filter((g) => g.folk.length > 0);
  if (!grupper.length) return <p style={{ ...NOTE, margin: 0 }}>Ingen familie.</p>;
  return (
    <dl style={{ margin: '0 0 6px', display: 'grid', gridTemplateColumns: '104px minmax(0, 1fr)', gap: '6px 12px' }}>
      {grupper.map((g) => [
        <dt key={g.titel} style={{ fontSize: 13, color: T.inkMuted, paddingTop: 1 }}>{g.titel}</dt>,
        <dd key={`${g.titel}:folk`} style={{ margin: 0 }}>
          <ul style={LISTE}>
            {g.folk.map((f, i) => (
              <li key={f.id ?? `${f.navn}:${i}`} style={{ fontSize: 15 }}>
                {f.id ? <Link href={redaktionSamletPath(f.id)} style={{ color: T.bordeaux }}>{f.navn}</Link> : f.navn}
                {f.note && <span style={{ ...NOTE, marginLeft: 8 }}>{f.note}</span>}
              </li>
            ))}
          </ul>
        </dd>,
      ])}
    </dl>
  );
}

function Historik({ gruppe, kontrakt, raekke, udgaveNavn }: { gruppe: Gruppe; kontrakt: SamletKontrakt; raekke: string | null; udgaveNavn: (id: string) => string }) {
  const flere = gruppe.ids.length > 1;
  return (
    <Sektion titel="Historik" anker={!flere && raekke === gruppe.ids[0]}>
      {gruppe.ids.map((id) => (
        <div key={id} style={{ marginBottom: 18 }}>
          {flere && <h3 {...(raekke === id ? { id: 'historik' } : {})} tabIndex={-1} style={{ margin: '0 0 6px', fontSize: 14, fontWeight: 600, color: T.inkSecondary }}>{udgaveNavn(id)}</h3>}
          <HistorikPanel type="person" id={id} revision={kontrakt.revision} fortryd={kontrakt.fortryd} />
        </div>
      ))}
    </Sektion>
  );
}
