// #883: hvad der sker med bogens tekst, når profilen slettes. Forhåndsvisningen (PurgePreview.bogtekst) siger, hvor mange
// poster der dækkes, hvad der bliver stående, og hvor redaktøren selv skal se efter (kontrollisten). Hvilke valg en linje
// har, følger designets afsnit 3b og private.bogtekst_ukendte_fund: kun linjer med kan_daekkes, og databasen afviser andre.
import { useEffect, useId, useRef, useState, type ReactNode } from 'react';
import type { BogFund, BogKontrol, BogSted, BogUddrag, BogValg, Bogtekst, KildetekstPreview } from '../data/personPurge';
import { T } from '../theme';

/** Poster, hvor hele posten kan vælges. */
const POST_GRUNDE = new Set(['navn_staar_stadig', 'omtale_uden_klausul', 'rettet_uden_binding', 'ligner_ikke_bundet']);
const FELT_GRUNDE = new Set(['biografi_aendret', 'biografi_uden_binding', 'haendelse_uden_position', 'aeldre_udgave', 'andens_note', 'anden_oplysning']);
/** En andens post: kun det enkelte sted kan dækkes herfra, aldrig hele posten. */
const STED_GRUNDE = new Set(['anden_profil']);
const KUN_OPLYSNING = new Set(['fri_tekst', 'navn_for_almindeligt', 'intet_navn', 'navn_ikke_soegt']);

const FORKLARING: Record<string, string> = {
  navn_staar_stadig: 'Et af personens navne står stadig her, hos den nærmeste familie.',
  omtale_uden_klausul: 'Posten omtaler personen uden for de stykker, der dækkes. Se, om der står mere om personen.',
  rettet_uden_binding: 'Posten er rettet, eller forbindelsen til personen er ændret eller afvist, så teksten her dækkes ikke af sig selv.',
  ligner_ikke_bundet: 'Et navn her ligner personens, men teksten er ikke knyttet til personen. Det kan være en anden.',
  ubundet_person: 'En person i listen, som ikke er koblet til en profil, ligner personen.',
  anden_profil: 'En person i listen ligner personen, men hører til en anden profil. Teksten om den person slettes gennem den profil.',
  overskrift: 'En overskrift nævner navnet. Det er ofte en stamfader eller en navnefælle.',
  overskrift_kopi: 'Et linjenavn, kuld eller en etiket har samme ordlyd som en overskrift, der dækkes.',
  biografi_aendret: 'Biografien er ikke længere ens med bogens tekst, så den dækkes ikke af sig selv.',
  biografi_uden_binding: 'Biografien er ikke knyttet til en post i bogen, så den dækkes ikke af sig selv.',
  haendelse_uden_position: 'En hændelses tekststykke passer ikke længere til et sted i biografien.',
  aeldre_udgave: 'En ældre udgave af teksten kan nævne personen. En fortrydelse kan bringe teksten tilbage, hvis den ikke dækkes.',
  andens_note: 'En note eller begrundelse om en anden kan nævne personen.',
  anden_oplysning: 'En anden oplysning kan nævne personen.',
  fri_tekst: 'Redaktionens eller en brugers egne ord. De dækkes ikke her, men rettes, hvor de er skrevet.',
  intet_navn: 'Der er intet navn at søge efter, så kontrollisten kan mangle steder.',
};
// En ny grund i databasen må ikke vises som en kode.
const UKENDT_GRUND = 'Siden kender ikke grunden til, at stedet er på listen. Se teksten igennem.';

// Databasen afgør med kan_daekkes, hvad der kan dækkes. Grunde, der kun er oplysning, har hverken valg eller kryds.
const harValg = (l: BogKontrol) => !KUN_OPLYSNING.has(l.grund) && l.kan_daekkes === true;
const ikkeDaekbar = (l: BogKontrol) => !KUN_OPLYSNING.has(l.grund) && l.kan_daekkes === false;
// To særtilfælde har deres egen tekst: en biografi uden kilde, nu eller som ældre udgave i ændringsloggen.
const udenKilde = (l: BogKontrol) => ikkeDaekbar(l) && l.source_id == null
  && (l.tabel === 'public.narrative' || (l.tabel === 'public.change_event' && l.pk?.tabel === 'narrative'));
// Den nuværende biografi uden kilde rettes, hvor den er skrevet. Alt andet, der ikke kan dækkes, skal være set, før profilen slettes.
const nuvaerendeUdenKilde = (l: BogKontrol) => udenKilde(l) && l.tabel === 'public.narrative';
const skalSes = (l: BogKontrol) => ikkeDaekbar(l) && !nuvaerendeUdenKilde(l);
/** Linjens indhold som nøgle: en ændret linje er en ny linje og skal besvares igen. */
const stabil = (x: unknown): string => x && typeof x === 'object'
  ? Array.isArray(x) ? `[${x.map(stabil).join(',')}]`
    : `{${Object.keys(x).sort().map((k) => `${JSON.stringify(k)}:${stabil((x as Record<string, unknown>)[k])}`).join(',')}}`
  : JSON.stringify(x);
// Mangler feltet, eller er det ikke sandt eller falsk, ved siden ikke, hvad databasen mener. Så kan intet kryds gøre ud for
// et svar, og profilen kan ikke slettes.
export const uventetSvar = (kontrol: BogKontrol[]): boolean =>
  kontrol.some((l) => !KUN_OPLYSNING.has(l.grund) && typeof l.kan_daekkes !== 'boolean');
export const ubesvarede = (kontrol: BogKontrol[], ladStaa: ReadonlySet<string>): number =>
  kontrol.filter((l) => (harValg(l) || skalSes(l)) && !ladStaa.has(stabil(l))).length;

/** De opslag, en linje skal bruge for at vise sin tekst: hvert sted for sig, ellers hele feltet. */
function opslag(l: BogKontrol): BogFund[] {
  const { tabel, pk, kolonne } = l;
  if (!tabel || !pk || !kolonne) return [];
  return l.steder?.length ? l.steder.map((s) => ({ tabel, pk, kolonne, fra: s.fra, til: s.til })) : [{ tabel, pk, kolonne }];
}

type Valg = { id: string; tekst: string; valg: BogValg };
function daekValg(l: BogKontrol): Valg[] {
  const tom: BogValg = { personaer: [], helePoster: [], fund: [] };
  if (!harValg(l)) return [];
  if (l.grund === 'ubundet_person') {
    return l.persona_id ? [{ id: 'person', tekst: 'Dæk teksten om den ubundne person', valg: { ...tom, personaer: [l.persona_id] } }] : [];
  }
  const { tabel, pk, kolonne } = l;
  const post = POST_GRUNDE.has(l.grund);
  const ud: Valg[] = [];
  if (tabel && pk && kolonne) {
    // Stedet sendes, som databasen gav det. Overskrifter kan kun dækkes hele.
    if (post || FELT_GRUNDE.has(l.grund) || STED_GRUNDE.has(l.grund)) {
      const n = l.steder?.length ?? 0;
      l.steder?.forEach((s: BogSted, i) => ud.push({ id: `sted-${i}`, tekst: n === 1 ? 'Dæk stedet' : `Dæk sted ${i + 1} af ${n}`,
        valg: { ...tom, fund: [{ tabel, pk, kolonne, fra: s.fra, til: s.til }] } }));
    }
    // Forekomsten uden for posten er andres og kan kun vælges på stedet.
    if ((FELT_GRUNDE.has(l.grund) || l.grund.startsWith('overskrift')) && tabel !== 'private.source_record_occurrence') {
      ud.push({ id: 'felt', tekst: 'Dæk hele feltet', valg: { ...tom, fund: [{ tabel, pk, kolonne }] } });
    }
  }
  if (post && l.source_record_id) ud.push({ id: 'post', tekst: 'Dæk hele posten', valg: { ...tom, helePoster: [l.source_record_id] } });
  return ud;
}

// Hvorfor en linjes tekst ikke blev vist. kan_ikke: den kan slet ikke vises, så valgene åbnes. afvist: databasen svarede med
// en fejl, så linjen kan lades stå uset, men ikke dækkes. net: intet svar; alt forbliver låst.
type Fejlet = 'kan_ikke' | 'afvist' | 'net';
const FEJLET: Record<Fejlet, string> = {
  kan_ikke: 'Teksten kan ikke vises her.',
  afvist: 'Teksten kunne ikke hentes og er ikke set. Prøv igen, eller lad den stå.',
  net: 'Teksten kunne ikke hentes. Prøv igen.',
};
const poster = (n: number) => `${n} ${n === 1 ? 'post' : 'poster'}`;
const boks = { border: `1px solid ${T.line}`, borderRadius: 9, padding: 12, margin: '8px 0' } as const;
const daempet = { fontSize: 12.5, color: T.inkSecondary } as const;

type Props = {
  personId: string; bog: Bogtekst; kildeNavn: (sourceId: number | string) => string;
  hentPreview: (personId: string, valg: BogValg) => Promise<KildetekstPreview>;
  hentUddrag: (fund: BogFund[]) => Promise<BogUddrag[]>;
  udfoer: ((valg: BogValg, previewSha256: string) => Promise<void>) | null;
  onFejl: (e: unknown) => void;
  laast: boolean; fokus: number; // tæller dækninger: flytter fokus til listen, når en er gennemført
  ladStaa: ReadonlySet<string>; svar: (noegle: string, ladStaa: boolean) => void;
};

export function BogtekstAfsnit({ personId, bog, kildeNavn, hentPreview, hentUddrag, udfoer, onFejl, laast, fokus, ladStaa, svar }: Props) {
  // Uddragene og de valgte, endnu ikke udførte, dækninger hører til linjens indhold.
  const [uddrag, setUddrag] = useState<ReadonlyMap<string, BogUddrag[]>>(new Map());
  const [fejlede, setFejlede] = useState<ReadonlyMap<string, Fejlet>>(new Map());
  const [henter, setHenter] = useState(false);
  const [valgte, setValgte] = useState<ReadonlyMap<string, string>>(new Map());
  const [bekraeft, setBekraeft] = useState<{ noegle: string; valg: BogValg; preview: KildetekstPreview | null } | null>(null);
  const overskrift = useRef<HTMLHeadingElement>(null);
  const aktiv = useRef(true);
  useEffect(() => { aktiv.current = true; return () => { aktiv.current = false; }; }, []);
  // En ny forhåndsvisning gør en ventende bekræftelse og de hentede uddrag forældede.
  const generation = useRef(0);
  useEffect(() => { generation.current += 1; setBekraeft(null); setUddrag(new Map()); setFejlede(new Map()); setHenter(false); }, [bog]);
  useEffect(() => { if (fokus > 0) overskrift.current?.focus(); }, [fokus]);

  const linjer = bog.kontrol.map((l) => ({ l, noegle: stabil(l), fund: opslag(l) }));
  const antalEgne = bog.lister.reduce((n, x) => n + x.egne_poster, 0);
  const antalAndres = bog.lister.reduce((n, x) => n + x.andres_poster, 0);

  const hent = async (valgteLinjer: typeof linjer) => {
    const g = generation.current;
    const stadig = () => aktiv.current && g === generation.current;
    setHenter(true);
    const prov = async (xs: typeof linjer): Promise<void> => {
      const alle = xs.flatMap((x) => x.fund);
      try {
        const svarene: BogUddrag[] = [];
        for (let i = 0; i < alle.length; i += 50) {
          svarene.push(...await hentUddrag(alle.slice(i, i + 50)));
          if (!stadig()) return;
        }
        let fra = 0;
        const nye = xs.map((x) => [x.noegle, svarene.slice(fra, fra += x.fund.length)] as const);
        setUddrag((m) => new Map([...m, ...nye]));
        setFejlede((m) => new Map([...m].filter(([k]) => !xs.some((x) => x.noegle === k))));
      } catch (e) {
        if (!stadig()) return;
        // Et samlet opslag fejler helt, hvis ét sted ikke kan vises. Så prøves linjerne enkeltvis.
        const kanIkkeVises = /\bBOGTEKST_IKKE_SLETBAR\b/.test(String((e as { message?: string })?.message));
        if (kanIkkeVises && xs.length > 1) { for (const x of xs) await prov([x]); return; }
        const art: Fejlet = kanIkkeVises ? 'kan_ikke' : (e as { code?: string })?.code ? 'afvist' : 'net';
        setFejlede((m) => new Map([...m, ...xs.map((x) => [x.noegle, art] as const)]));
      }
    };
    await prov(valgteLinjer);
    if (stadig()) setHenter(false);
  };
  // Næste portion: de første linjer uden uddrag, højst 50 steder.
  const portion: typeof linjer = [];
  let antalSteder = 0;
  for (const x of linjer) {
    if (!x.fund.length || uddrag.has(x.noegle) || fejlede.get(x.noegle) === 'kan_ikke') continue;
    if (portion.length && antalSteder + x.fund.length > 50) break;
    portion.push(x); antalSteder += x.fund.length;
  }

  const seForhaandsvisning = async (noegle: string, valg: BogValg) => {
    const g = generation.current;
    setBekraeft({ noegle, valg, preview: null });
    try {
      const preview = await hentPreview(personId, valg);
      if (aktiv.current && g === generation.current) setBekraeft((b) => b && b.noegle === noegle ? { noegle, valg, preview } : b);
    } catch (e) {
      if (aktiv.current && g === generation.current) { setBekraeft(null); onFejl(e); }
    }
  };

  return <section aria-labelledby="bogtekst-titel">
    <h3 id="bogtekst-titel">Bogens tekst</h3>
    <p><b>Bogens tekst dækkes i {poster(antalEgne + antalAndres)}</b>, når profilen slettes: {antalEgne} af personens egne og {antalAndres} af andres.</p>
    {bog.lister.length > 0 && <ul>{bog.lister.map((x) => <li key={String(x.source_id)}>
      {kildeNavn(x.source_id)}: {x.egne_poster} {x.egne_poster === 1 ? 'egen' : 'egne'}, {x.andres_poster} andres</li>)}</ul>}
    {bog.bliver.map((x) => <p key={String(x.source_id)}><b>Teksten i {kildeNavn(x.source_id)} bliver stående</b> ({poster(x.poster)}).</p>)}
    {bog.aabne_importer.length > 0 && <p>Fortryd eller udgiv importen først.</p>}

    <h4 ref={overskrift} tabIndex={-1}>Kontrolliste for bogens tekst{linjer.length ? ` (${linjer.length})` : ''}</h4>
    <p style={daempet}>Søgningen finder ikke stavefejl, kælenavne, navne skrevet sammen med et andet ord og navne delt på andre måder end med bindestreg eller linjeskift. Den søger kun i bøger, der er godkendt til sletning af tekst, så andre bøger, også citater fra dem, kan stadig nævne personen.</p>
    {linjer.length === 0 && <p>Søgningen fandt ingen steder at se efter.</p>}
    {portion.length > 0 && <button type="button" disabled={henter || laast} onClick={() => void hent(portion)}>
      {portion.length === 1 ? 'Vis teksten i næste linje' : `Vis teksten i de næste ${portion.length} linjer`}</button>}
    <ol style={{ paddingLeft: 0, listStyle: 'none' }}>
      {linjer.map(({ l, noegle, fund }, i) => <Linje key={`${i}-${noegle}`} nr={i + 1} l={l} kildeNavn={kildeNavn}
        uddrag={uddrag.get(noegle)} fejlet={fejlede.get(noegle)} henter={henter} laast={laast || !!bekraeft}
        vis={fund.length ? () => void hent([{ l, noegle, fund }]) : null}
        valg={udfoer ? daekValg(l) : []} valgt={ladStaa.has(noegle) ? 'staa' : valgte.get(noegle) ?? ''}
        vaelg={(id) => { svar(noegle, id === 'staa'); setValgte((m) => new Map(m).set(noegle, id === 'staa' ? '' : id)); }}
        se={(v) => void seForhaandsvisning(noegle, v)}>
        {bekraeft?.noegle === noegle && <Bekraeft preview={bekraeft.preview} kildeNavn={kildeNavn} laast={laast}
          annuller={() => setBekraeft(null)}
          udfoer={() => { if (bekraeft.preview && udfoer) void udfoer(bekraeft.valg, bekraeft.preview.sha256); }} />}
      </Linje>)}
    </ol>
  </section>;
}

function Linje({ nr, l, kildeNavn, uddrag, fejlet, henter, laast, vis, valg, valgt, vaelg, se, children }: {
  nr: number; l: BogKontrol; kildeNavn: Props['kildeNavn']; uddrag: BogUddrag[] | undefined; fejlet: Fejlet | undefined; henter: boolean; laast: boolean;
  vis: (() => void) | null; valg: Valg[]; valgt: string; vaelg: (id: string) => void; se: (v: BogValg) => void; children: ReactNode;
}) {
  const titelId = useId();
  const sted = l.source_id == null && !l.tabel ? 'Om søgningen'
    : `${l.source_id == null ? 'Uden kilde i en bog' : kildeNavn(l.source_id)}${l.side ? `, side ${l.side}` : ''}`;
  const forklaring = nuvaerendeUdenKilde(l) ? 'Biografien har ingen kilde og kan ikke dækkes her. Ret den, hvor den er skrevet.'
    : udenKilde(l)
      ? 'En ældre udgave af en biografi uden kilde kan nævne personen. Den ligger kun i ændringsloggen og kan ikke dækkes her, heller ikke ved at rette biografien. En fortrydelse kan bringe teksten tilbage.'
    : l.grund === 'navn_for_almindeligt'
    ? `Navnet står ${l.antal} steder, hvor det kun er ét fornavn. De er ikke set efter.`
    : l.grund === 'navn_ikke_soegt' ? `Der er ikke søgt på forbogstaver og romertal i navnet (${l.antal}).`
      : FORKLARING[l.grund] ?? UKENDT_GRUND;
  // Et valg kræver, at stedet er set (eller ikke kan vises).
  const uset = !!vis && !uddrag && fejlet !== 'kan_ikke';
  const lukket = laast || (uset && fejlet !== 'afvist');
  // Annulleres bekræftelsen, går fokus tilbage til knappen, der åbnede den.
  const seKnap = useRef<HTMLButtonElement>(null);
  const aaben = !!children;
  const varAaben = useRef(false);
  useEffect(() => { if (varAaben.current && !aaben) seKnap.current?.focus(); varAaben.current = aaben; }, [aaben]);
  const chosen = valg.find((v) => v.id === valgt);
  return <li style={boks} aria-labelledby={titelId}>
    <p id={titelId} style={{ margin: 0 }}><b>{nr}. {sted}</b></p>
    <p style={{ margin: '4px 0' }}>{forklaring}</p>
    {ikkeDaekbar(l) && !udenKilde(l) && l.grund !== 'anden_profil' && <p style={{ margin: '4px 0' }}>Teksten er ikke fra en bog, der er godkendt til sletning, og kan ikke dækkes her.</p>}
    {nuvaerendeUdenKilde(l) && l.pk?.id != null && <p style={{ margin: '4px 0' }}>
      <a href={`/redaktion/narrative/${encodeURIComponent(String(l.pk.id))}`} target="_blank" rel="noreferrer">Åbn biografien</a></p>}
    {vis && !uddrag && <button type="button" disabled={henter} onClick={vis} aria-label={`Vis teksten i linje ${nr}`}>Vis teksten</button>}
    {fejlet !== undefined && !uddrag && <p role="alert" style={{ margin: '4px 0' }}>{FEJLET[fejlet]}</p>}
    {uddrag?.map((u, i) => <blockquote key={i} style={{ margin: '6px 0', padding: '6px 10px', borderLeft: `3px solid ${T.line}`, whiteSpace: 'pre-wrap', overflowWrap: 'anywhere' }}>
      {uddrag.length > 1 && <span style={daempet}>Sted {i + 1}: </span>}
      {u.fra == null ? u.sted : <>{u.foer}<mark>{u.sted}</mark>{u.efter}</>}
      {u.afkortet && <span style={daempet}> (kun de første 4.000 tegn vises)</span>}
    </blockquote>)}
    {skalSes(l) && <label style={{ display: 'block', margin: '6px 0 0' }}>
      <input type="checkbox" checked={valgt === 'staa'} disabled={lukket} onChange={(e) => vaelg(e.target.checked ? 'staa' : '')}
        aria-label={`Jeg har set, at teksten bliver stående i linje ${nr}`} /> Jeg har set, at teksten bliver stående</label>}
    {harValg(l) && <fieldset style={{ border: 0, padding: 0, margin: '6px 0 0' }} disabled={lukket}>
      <legend style={daempet}>Hvad skal der ske med linje {nr}?</legend>
      {[{ id: 'staa', tekst: 'Lad den stå' }, ...valg].map((v) => <label key={v.id} style={{ display: 'block' }}>
        <input type="radio" name={titelId} checked={valgt === v.id} disabled={uset && v.id !== 'staa'} onChange={() => vaelg(v.id)} /> {v.tekst}</label>)}
      {chosen && <button type="button" ref={seKnap} disabled={aaben || uset} onClick={() => se(chosen.valg)} aria-label={`Se hvad der dækkes i linje ${nr}`}>Se hvad der dækkes</button>}
    </fieldset>}
    {children}
  </li>;
}

function Bekraeft({ preview, kildeNavn, laast, annuller, udfoer }: {
  preview: KildetekstPreview | null; kildeNavn: Props['kildeNavn']; laast: boolean; annuller: () => void; udfoer: () => void;
}) {
  const ref = useRef<HTMLDivElement>(null);
  useEffect(() => { ref.current?.focus(); }, []);
  const spaerret = !!preview && preview.aabne_importer.length + preview.aabne_koersler.length > 0;
  return <div ref={ref} tabIndex={-1} role="group" aria-label="Bekræft dækningen" style={{ ...boks, background: T.dangerTint }}>
    {!preview ? <p role="status">Henter forhåndsvisning af dækningen…</p> : <>
      {preview.lister.length
        ? <ul>{preview.lister.map((x) => <li key={String(x.source_id)}>{kildeNavn(x.source_id)}: teksten dækkes i {poster(x.egne_poster + x.andres_poster)}
          {x.egne_poster > 0 && ` (${x.egne_poster} helt)`}</li>)}</ul>
        : <p>Det valgte dækkes, også i de kopier af teksten, databasen kender. Ingen hele poster.</p>}
      <p><b>Det kan ikke fortrydes, heller ikke hvis profilen alligevel ikke slettes.</b></p>
      {preview.aabne_importer.length > 0 && <p>Fortryd eller udgiv importen først.</p>}
      {preview.aabne_koersler.length > 0 && <p>En batch er stadig åben.</p>}
    </>}
    <button type="button" disabled={laast} onClick={annuller}>Annullér</button>{' '}
    <button type="button" disabled={laast || !preview || spaerret} onClick={udfoer}>Ja, dæk teksten</button>
  </div>;
}
