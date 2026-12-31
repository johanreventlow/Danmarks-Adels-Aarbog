// #883: hvad der sker med bogens tekst, når profilen slettes. Forhåndsvisningen (PurgePreview.bogtekst) siger, hvor mange
// poster der dækkes, hvad der bliver stående, og hvor redaktøren selv skal se efter (kontrollisten). Hvilke valg en linje
// har, følger designets afsnit 3b og private.bogtekst_ukendte_fund: kun linjer med kan_daekkes, og databasen afviser andre.
import { useEffect, useId, useRef, useState, type ReactNode } from 'react';
import type { BogFund, BogKontrol, BogSted, BogSvar, BogUddrag, BogValg, Bogtekst, KildetekstPreview, PostUdenProfil, UdenProfil } from '../data/personPurge';
import { T } from '../theme';

/** Poster, hvor hele posten kan vælges. */
const POST_GRUNDE = new Set(['navn_staar_stadig', 'omtale_uden_klausul', 'rettet_uden_binding', 'ligner_ikke_bundet']);
const FELT_GRUNDE = new Set(['biografi_aendret', 'biografi_uden_binding', 'haendelse_uden_position', 'aeldre_udgave', 'andens_note', 'anden_oplysning', 'bygger_paa_stykket']);
/** En post, der hører til en anden profil: kun det enkelte sted kan dækkes herfra, aldrig hele posten. */
const STED_GRUNDE = new Set(['anden_profil']);
/** Databasen ved ikke, præcis hvor personens stykke står i posten. Redaktøren læser hele teksten og kan selv markere det, der skal dækkes. */
const FRI_GRUNDE = new Set(['stykke_i_andens_post', 'anden_laesning']);
/** En person i listen uden profil: vælges med sit kildeperson-id. */
const PERSON_GRUNDE = new Set(['ubundet_person', 'tidligere_koblet']);
const KUN_OPLYSNING = new Set(['fri_tekst', 'navn_for_almindeligt', 'intet_navn', 'navn_ikke_soegt']);

const FORKLARING: Record<string, string> = {
  navn_staar_stadig: 'Et af personens navne står stadig her, hos den nærmeste familie.',
  omtale_uden_klausul: 'Posten omtaler personen uden for de stykker, der dækkes. Se, om der står mere om personen.',
  rettet_uden_binding: 'Posten er rettet, eller forbindelsen til personen er ændret eller afvist, så teksten her dækkes ikke af sig selv.',
  ligner_ikke_bundet: 'Et navn her ligner personens, men teksten er ikke knyttet til personen. Det kan være en anden.',
  ubundet_person: 'En person i listen, som ikke er koblet til en profil, ligner personen.',
  tidligere_koblet: 'Personen har før været koblet til denne post, men koblingen er væk, fx fordi en import er fortrudt eller profilen er oprettet igen. Se, om teksten handler om personen.',
  stykke_i_andens_post: 'Personens eget stykke står også i en andens post, men posten er rettet eller ikke helt ens, så alt om personen dækkes ikke af sig selv her. Læs hele posten, og dæk det, der handler om personen.',
  anden_laesning: 'Siden i bogen er læst to gange. Personens stykke er kun fundet i den ene læsning, og den anden er ikke sammenlignet med den. Læs teksten her, og dæk det, der handler om personen.',
  bygger_paa_stykket: 'En oplysning om en anden bygger helt eller delvis på det stykke af teksten, der dækkes. Se, om den siger noget om personen.',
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

// Uden grænser viser databasen kun de første 4.000 tegn af et felt; med dem kommer hele teksten.
const HELE_TEKSTEN: BogSted = { fra: 0, til: 99_999_999 };
/** De opslag, en linje skal bruge for at vise sin tekst: hvert sted for sig, ellers hele feltet. */
function opslag(l: BogKontrol): BogFund[] {
  const { tabel, pk, kolonne } = l;
  if (!tabel || !pk || !kolonne) return [];
  if (FRI_GRUNDE.has(l.grund)) return [{ tabel, pk, kolonne, ...HELE_TEKSTEN }];
  return l.steder?.length ? l.steder.map((s) => ({ tabel, pk, kolonne, fra: s.fra, til: s.til })) : [{ tabel, pk, kolonne }];
}

/** sted: det sted, valget dækker. marker: stedet er det, redaktøren markerer i teksten. */
type Valg = { id: string; tekst: string; valg: BogValg; sted?: BogSted; marker?: true };
const tom: BogValg = { personaer: [], helePoster: [], fund: [] };
function daekValg(l: BogKontrol): Valg[] {
  if (!harValg(l)) return [];
  if (PERSON_GRUNDE.has(l.grund)) {
    return l.persona_id ? [{ id: 'person', tekst: l.grund === 'ubundet_person' ? 'Dæk teksten om den ubundne person' : 'Dæk teksten om personen', valg: { ...tom, personaer: [l.persona_id] } }] : [];
  }
  const { tabel, pk, kolonne } = l;
  const post = POST_GRUNDE.has(l.grund);
  const fri = FRI_GRUNDE.has(l.grund);
  const ud: Valg[] = [];
  if (tabel && pk && kolonne) {
    // Stedet sendes, som databasen gav det. Overskrifter kan kun dækkes hele.
    if (post || fri || FELT_GRUNDE.has(l.grund) || STED_GRUNDE.has(l.grund)) {
      const n = l.steder?.length ?? 0;
      l.steder?.forEach((s: BogSted, i) => ud.push({ id: `sted-${i}`, tekst: n === 1 ? 'Dæk stedet' : `Dæk sted ${i + 1} af ${n}`,
        sted: s, valg: { ...tom, fund: [{ tabel, pk, kolonne, fra: s.fra, til: s.til }] } }));
    }
    if (fri) ud.push({ id: 'marker', tekst: 'Dæk det stykke, jeg markerer', marker: true, valg: tom });
    // Forekomsten uden for posten er andres og kan kun vælges på stedet.
    if ((FELT_GRUNDE.has(l.grund) || l.grund.startsWith('overskrift')) && tabel !== 'private.source_record_occurrence') {
      ud.push({ id: 'felt', tekst: 'Dæk hele feltet', valg: { ...tom, fund: [{ tabel, pk, kolonne }] } });
    }
  }
  if ((post || fri) && l.source_record_id) ud.push({ id: 'post', tekst: 'Dæk hele posten, også det om andre', valg: { ...tom, helePoster: [l.source_record_id] } });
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
const tusinder = (n: number) => n.toLocaleString('da-DK');
// Databasen tæller hele tegn; browseren tæller et tegn uden for grundplanet (fx et emoji) som to.
const tegnplads = (tekst: string, plads: number) => [...tekst.slice(0, plads)].length;
const udsnit = (tekst: string, s: BogSted) => [...tekst].slice(s.fra, s.til).join('');
const kort = (tekst: string) => ([...tekst].length > 60 ? `${[...tekst].slice(0, 60).join('')}…` : tekst);
/** Teksten i stykker, hvor stederne er fremhævet. Stederne kan ligge oven i hinanden. */
function fremhaev(tekst: string, steder: BogSted[]): { tekst: string; mark: boolean }[] {
  const ud: { tekst: string; mark: boolean }[] = [];
  [...tekst].forEach((c, i) => {
    const mark = steder.some((s) => i >= s.fra && i < s.til);
    const sidste = ud[ud.length - 1];
    if (sidste?.mark === mark) sidste.tekst += c; else ud.push({ tekst: c, mark });
  });
  return ud;
}
const boks = { border: `1px solid ${T.line}`, borderRadius: 9, padding: 12, margin: '8px 0' } as const;
const daempet = { fontSize: 12.5, color: T.inkSecondary } as const;

type Linjedata = { l: BogKontrol; noegle: string; fund: BogFund[] };
/** Linjernes tekster. De hører til det, linjerne kom fra: skifter `kilde`, hentes de forfra. */
function useUddrag(hentUddrag: (fund: BogFund[]) => Promise<BogUddrag[]>, kilde: unknown) {
  const [uddrag, setUddrag] = useState<ReadonlyMap<string, BogUddrag[]>>(new Map());
  const [fejlede, setFejlede] = useState<ReadonlyMap<string, Fejlet>>(new Map());
  const [henter, setHenter] = useState(false);
  const runde = useRef(0);
  useEffect(() => {
    setUddrag(new Map()); setFejlede(new Map()); setHenter(false);
    return () => { runde.current += 1; };
  }, [kilde]);
  const hent = async (linjer: Linjedata[]) => {
    const r = runde.current;
    const stadig = () => r === runde.current;
    setHenter(true);
    const prov = async (xs: Linjedata[]): Promise<void> => {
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
    await prov(linjer);
    if (stadig()) setHenter(false);
  };
  // Næste portion: de første linjer uden uddrag, højst 50 steder.
  const portion = (linjer: Linjedata[]) => {
    const ud: Linjedata[] = [];
    let antalSteder = 0;
    for (const x of linjer) {
      if (!x.fund.length || uddrag.has(x.noegle) || fejlede.get(x.noegle) === 'kan_ikke') continue;
      if (ud.length && antalSteder + x.fund.length > 50) break;
      ud.push(x); antalSteder += x.fund.length;
    }
    return ud;
  };
  return { uddrag, fejlede, henter, hent, portion };
}
/** Uden det vidste redaktøren det først bagefter: en liste, hvis tekst er dækket, kan ikke længere fortrydes samlet. */
function ImporterLukkes({ antal }: { antal?: number }) {
  return antal ? <p><b>{antal === 1 ? 'Én udgivet import' : `${antal} udgivne importer`} kan ikke længere fortrydes</b>, når teksten er dækket. Skal en hel liste fortrydes, så gør det først.</p> : null;
}

function PortionKnap({ portion, laast, hent }: { portion: Linjedata[]; laast: boolean; hent: () => void }) {
  return portion.length > 0 && <button type="button" disabled={laast} onClick={hent}>
    {portion.length === 1 ? 'Vis teksten i næste linje' : `Vis teksten i de næste ${portion.length} linjer`}</button>;
}

/** Et valg mere i den samme dækning. */
function laegTil(a: BogValg, b: BogValg): BogValg {
  const fund = new Map([...a.fund, ...b.fund].map((f) => [stabil(f), f]));
  return { personaer: [...new Set([...a.personaer, ...b.personaer])], helePoster: [...new Set([...a.helePoster, ...b.helePoster])], fund: [...fund.values()] };
}

type Props = {
  personId: string; bog: Bogtekst; udenProfil: UdenProfil | undefined; kildeNavn: (sourceId: number | string) => string;
  hentPreview: (personId: string, valg: BogValg) => Promise<KildetekstPreview>;
  hentUddrag: (fund: BogFund[]) => Promise<BogUddrag[]>;
  hentUdenProfil: (personId: string, sum: string, fra: number) => Promise<PostUdenProfil[]>;
  udfoer: ((valg: BogValg, staar: BogSvar[], previewSha256: string) => Promise<boolean>) | null; // sand, når teksten er dækket
  onFejl: (e: unknown) => void;
  laast: boolean; fokus: number; // tæller dækninger: flytter fokus til listen, når en er gennemført
  ladStaa: ReadonlySet<string>; svar: (noegle: string, ladStaa: boolean) => void;
};

export function BogtekstAfsnit({ personId, bog, udenProfil, kildeNavn, hentPreview, hentUddrag, hentUdenProfil, udfoer, onFejl, laast, fokus, ladStaa, svar }: Props) {
  // Uddragene og de valgte, endnu ikke udførte, dækninger hører til linjens indhold.
  const { uddrag, fejlede, henter, hent, portion: naestePortion } = useUddrag(hentUddrag, bog);
  const [valgte, setValgte] = useState<ReadonlyMap<string, string>>(new Map());
  const [bekraeft, setBekraeft] = useState<{ noegle: string; valg: BogValg; preview: KildetekstPreview | null } | null>(null);
  const overskrift = useRef<HTMLHeadingElement>(null);
  const aktiv = useRef(true);
  useEffect(() => { aktiv.current = true; return () => { aktiv.current = false; }; }, []);
  // En ny forhåndsvisning gør en ventende bekræftelse forældet.
  const generation = useRef(0);
  useEffect(() => { generation.current += 1; setBekraeft(null); }, [bog]);
  useEffect(() => { if (fokus > 0) overskrift.current?.focus(); }, [fokus]);

  const linjer: Linjedata[] = bog.kontrol.map((l) => ({ l, noegle: stabil(l), fund: opslag(l) }));
  const antalEgne = bog.lister.reduce((n, x) => n + x.egne_poster, 0);
  const antalAndres = bog.lister.reduce((n, x) => n + x.andres_poster, 0);
  const portion = naestePortion(linjer);

  const seForhaandsvisning = async (noegle: string, valg: BogValg) => {
    const g = generation.current;
    setBekraeft({ noegle, valg, preview: null });
    try {
      const preview = await hentPreview(personId, valg);
      if (aktiv.current && g === generation.current) setBekraeft((b) => b?.valg === valg ? { noegle, valg, preview } : b);
    } catch (e) {
      if (aktiv.current && g === generation.current) { setBekraeft(null); onFejl(e); }
    }
  };
  const bekraeftelse = bekraeft && <Bekraeft preview={bekraeft.preview} valg={bekraeft.valg} kildeNavn={kildeNavn} hentUddrag={hentUddrag} laast={laast}
    annuller={() => setBekraeft(null)} daekOgsaa={(valg) => void seForhaandsvisning(bekraeft.noegle, laegTil(bekraeft.valg, valg))}
    udfoer={(besvarede) => {
      if (!bekraeft.preview || !udfoer) return;
      // Står linjen uændret på kontrollisten bagefter, er den allerede set og besvaret. Er intet dækket, er heller intet besvaret.
      void udfoer(bekraeft.valg, besvarede.map((x) => ({ staar: x.noegle })), bekraeft.preview.sha256)
        .then((daekket) => { if (daekket) for (const x of besvarede) svar(stabil(x.l), true); });
    }} />;

  return <section aria-labelledby="bogtekst-titel">
    <h3 id="bogtekst-titel">Bogens tekst</h3>
    <p><b>Bogens tekst dækkes i {poster(antalEgne + antalAndres)}</b>, når profilen slettes: {antalEgne} af personens egne og {antalAndres} af andres.</p>
    {bog.lister.length > 0 && <ul>{bog.lister.map((x) => <li key={String(x.source_id)}>
      {kildeNavn(x.source_id)}: {x.egne_poster} {x.egne_poster === 1 ? 'egen' : 'egne'}, {x.andres_poster} andres</li>)}</ul>}
    {bog.bliver.map((x) => <p key={String(x.source_id)}><b>Teksten i {kildeNavn(x.source_id)} bliver stående</b> ({poster(x.poster)}).</p>)}
    <ImporterLukkes antal={bog.importer_lukkes} />
    {bog.aabne_importer.length > 0 && <p>Fortryd eller udgiv importen først.</p>}

    <h4 ref={overskrift} tabIndex={-1}>Kontrolliste for bogens tekst{linjer.length ? ` (${linjer.length})` : ''}</h4>
    <p style={daempet}>Søgningen finder ikke stavefejl, kælenavne, navne skrevet sammen med et andet ord og navne delt på andre måder end med bindestreg eller linjeskift. Den søger kun i bøger, der er godkendt til sletning af tekst, så andre bøger, også citater fra dem, kan stadig nævne personen.</p>
    {linjer.length === 0 && <p>Søgningen fandt ingen steder at se efter.</p>}
    <PortionKnap portion={portion} laast={henter || laast} hent={() => void hent(portion)} />
    <ol style={{ paddingLeft: 0, listStyle: 'none' }}>
      {linjer.map((x, i) => <Linje key={`${i}-${x.noegle}`} nr={i + 1} l={x.l} kildeNavn={kildeNavn}
        uddrag={uddrag.get(x.noegle)} fejlet={fejlede.get(x.noegle)} henter={henter} laast={laast || !!bekraeft}
        vis={x.fund.length ? () => void hent([x]) : null}
        valg={udfoer ? daekValg(x.l) : []} valgt={ladStaa.has(x.noegle) ? 'staa' : valgte.get(x.noegle) ?? ''}
        vaelg={(id) => { svar(x.noegle, id === 'staa'); setValgte((m) => new Map(m).set(x.noegle, id === 'staa' ? '' : id)); }}
        se={(v) => void seForhaandsvisning(x.noegle, v)}>
        {bekraeft?.noegle === x.noegle && bekraeftelse}
      </Linje>)}
    </ol>
    {udenProfil && <UdenProfilAfsnit personId={personId} u={udenProfil} kildeNavn={kildeNavn} hentUddrag={hentUddrag} hentPoster={hentUdenProfil} onFejl={onFejl}
      laast={laast || !!bekraeft} kanDaekke={!!udfoer}
      set={ladStaa.has(udenProfilNoegle(udenProfil))} saet={(til) => svar(udenProfilNoegle(udenProfil), til)}
      se={(id, valg) => void seForhaandsvisning(id, valg)} aaben={bekraeft?.noegle} bekraeft={bekraeftelse} />}
  </section>;
}

// Poster, ingen profil er koblet til. Databasen ved ikke, hvem de handler om, så de står uden for kontrollisten, og redaktøren ser selv efter.
/** Afsnittets indhold som nøgle: er en post kommet til eller faldet fra, er databasens sum en anden, og redaktøren skal se efter igen. */
export const udenProfilNoegle = (u: UdenProfil): string => `uden-profil:${u.sum}`;
const PORTION = 50;
const LOFT = 2000; // posterne pr. kald i red_slet_poster_uden_profil
function UdenProfilAfsnit({ personId, u, kildeNavn, hentUddrag, hentPoster, onFejl, laast, kanDaekke, set, saet, se, aaben, bekraeft }: {
  personId: string; u: UdenProfil; kildeNavn: Props['kildeNavn']; hentUddrag: Props['hentUddrag']; hentPoster: Props['hentUdenProfil']; onFejl: Props['onFejl'];
  laast: boolean; kanDaekke: boolean; set: boolean; saet: (til: boolean) => void; se: (noegle: string, valg: BogValg) => void; aaben: string | undefined; bekraeft: ReactNode;
}) {
  const [liste, setListe] = useState<PostUdenProfil[]>([]);
  const [tekster, setTekster] = useState<BogUddrag[]>([]);
  const [henter, setHenter] = useState(false);
  const [fejl, setFejl] = useState(false);
  const [soeg, setSoeg] = useState('');
  const runde = useRef(0);
  useEffect(() => { setListe([]); setTekster([]); setHenter(false); setFejl(false); setSoeg(''); return () => { runde.current += 1; }; }, [u]);
  // Annulleres bekræftelsen, går fokus tilbage til knappen, der åbnede den.
  const knapper = useRef(new Map<string, HTMLButtonElement | null>());
  const varAaben = useRef<string | undefined>(undefined);
  useEffect(() => { if (varAaben.current && !aaben) knapper.current.get(varAaben.current)?.focus(); varAaben.current = aaben; }, [aaben]);
  const rest = liste.length - tekster.length;
  const uhentede = u.antal - liste.length;
  // Databasen giver højst 50 tekster pr. kald, og hele teksten, så der søges i det hele. Det, der er hentet før en fejl, bliver stående.
  const hentTekster = async (poster: PostUdenProfil[], fra: number, antal: number, stadig: () => boolean) => {
    const til = Math.min(fra + antal, poster.length);
    for (let i = fra; i < til; i += PORTION) {
      const nye = await hentUddrag(poster.slice(i, Math.min(i + PORTION, til)).map((p) => ({ tabel: p.tabel, pk: p.pk, kolonne: 'verbatim_text', ...HELE_TEKSTEN })));
      if (!stadig()) return;
      setTekster((t) => [...t, ...nye]);
    }
  };
  const koer = async (arbejde: (stadig: () => boolean) => Promise<void>) => {
    const r = runde.current;
    const stadig = () => r === runde.current;
    setHenter(true); setFejl(false);
    try { await arbejde(stadig); } catch (e) {
      if (!stadig()) return;
      // Er listen ændret siden forhåndsvisningen, skal hele forhåndsvisningen hentes igen.
      if (/\bBOGTEKST_PREVIEW_AENDRET\b/.test(String((e as { message?: string })?.message))) onFejl(e); else setFejl(true);
    }
    if (stadig()) setHenter(false);
  };
  const visTekster = (antal: number) => void koer((stadig) => hentTekster(liste, tekster.length, antal, stadig));
  const hentListe = () => void koer(async (stadig) => {
    const nye = await hentPoster(personId, u.sum, liste.length);
    if (!stadig()) return;
    const alle = [...liste, ...nye];
    setListe(alle);
    await hentTekster(alle, tekster.length, PORTION, stadig);
  });
  const ord = soeg.trim().toLocaleLowerCase('da');
  const viste = liste.slice(0, tekster.length).map((p, i) => ({ p, i, t: tekster[i]! })).filter(({ t }) => !ord || (t.sted ?? '').toLocaleLowerCase('da').includes(ord));
  return <section aria-labelledby="uden-profil-titel">
    <h4 id="uden-profil-titel">Poster uden profil ({tusinder(u.antal)})</h4>
    <p>I de bøger, der er godkendt til sletning af tekst, er {u.antal === 1 ? 'der én post' : `der ${tusinder(u.antal)} poster`}, som ikke er koblet til en profil. Siden ved ikke, hvem de handler om, og de dækkes ikke af sig selv. En af dem kan handle om personen, fx hvis en import er fortrudt, eller profilen er oprettet igen.</p>
    {u.antal > LOFT && <p><b>Listen er lang og hentes {tusinder(LOFT)} poster ad gangen.</b> {liste.length > 0 && `${tusinder(liste.length)} af ${tusinder(u.antal)} er hentet.`}</p>}
    <ul>{u.lister.map((x) => <li key={String(x.source_id)}>{kildeNavn(x.source_id)}: {tusinder(x.antal)} {x.antal === 1 ? 'post' : 'poster'}</li>)}</ul>
    {liste.length === 0 && <button type="button" disabled={henter || laast} onClick={hentListe}>Åbn posterne uden profil</button>}
    {rest > 0 && <button type="button" disabled={henter || laast} onClick={() => visTekster(PORTION)}>
      {rest === 1 ? 'Vis teksten i den næste post' : `Vis teksten i de næste ${Math.min(rest, PORTION)} poster`}</button>}
    {rest > PORTION && <>{' '}<button type="button" disabled={henter || laast} onClick={() => visTekster(rest)}>Vis alle {tusinder(rest)}</button></>}
    {liste.length > 0 && rest === 0 && uhentede > 0 && <button type="button" disabled={henter || laast} onClick={hentListe}>
      Hent de næste {tusinder(Math.min(uhentede, LOFT))} poster</button>}
    {henter && <p role="status">{liste.length ? `Henter tekster (${tusinder(tekster.length)} af ${tusinder(liste.length)})…` : 'Henter posterne…'}</p>}
    {fejl && <p role="alert">Teksten kunne ikke hentes. Prøv igen.</p>}
    {tekster.length > 0 && <p><label>Søg i de {tusinder(tekster.length)} viste tekster{' '}
      <input type="search" value={soeg} disabled={laast} onChange={(e) => setSoeg(e.target.value)} autoComplete="off" /></label>{ord && ` ${viste.length} fundet`}</p>}
    <ol style={{ paddingLeft: 0, listStyle: 'none' }}>{viste.map(({ p, i, t }) => {
      const noegle = `uden-profil-${p.source_record_id}-${p.persona_id ?? ''}-${stabil(p.pk)}`;
      return <li key={noegle} style={boks} aria-label={`Post ${i + 1} uden profil`}>
        <p style={{ margin: 0 }}><b>{kildeNavn(p.source_id)}{p.side ? `, side ${p.side}` : ''}</b></p>
        {p.naevnt && <p style={{ margin: '4px 0' }}>Personen uden profil er kun nævnt i posten, som handler om en anden.</p>}
        <blockquote style={{ margin: '6px 0', padding: '6px 10px', borderLeft: `3px solid ${T.line}`, whiteSpace: 'pre-wrap', overflowWrap: 'anywhere' }}>{t.sted}</blockquote>
        {kanDaekke && <button type="button" ref={(e) => { knapper.current.set(noegle, e); }} disabled={laast} aria-label={`Post ${i + 1} handler om personen: se hvad der dækkes`}
          onClick={() => se(noegle, p.persona_id ? { ...tom, personaer: [p.persona_id] } : { ...tom, helePoster: [p.source_record_id] })}>
          Handler om personen: se hvad der dækkes</button>}
        {aaben === noegle && bekraeft}
      </li>;
    })}</ol>
    {liste.length === 0 && !set && <p>Åbn listen, og vis teksten i alle posterne, før du sætter krydset.</p>}
    {liste.length > 0 && tekster.length < u.antal && <p>Du har set teksten i {tusinder(tekster.length)} af {tusinder(u.antal)} poster.{!set && ' Krydset kan sættes, når du har set dem alle.'}</p>}
    <label style={{ display: 'block' }}><input type="checkbox" checked={set} disabled={laast || (!set && tekster.length < u.antal)} onChange={(e) => saet(e.target.checked)} /> Jeg har taget stilling til posterne uden profil</label>
  </section>;
}

function Linje({ nr, l, kildeNavn, uddrag, fejlet, henter, laast, vis, valg, valgt, vaelg, se, kraevet = false, children }: {
  nr: number; l: BogKontrol; kildeNavn: Props['kildeNavn']; uddrag: BogUddrag[] | undefined; fejlet: Fejlet | undefined; henter: boolean; laast: boolean;
  vis: (() => void) | null; valg: Valg[]; valgt: string; vaelg: (id: string) => void; se: (v: BogValg) => void;
  kraevet?: boolean; // linjen står i en dækning, og databasen kræver et svar, uanset hvad linjen er
  children?: ReactNode;
}) {
  const titelId = useId();
  const navn = `${kraevet ? 'dækningens linje' : 'linje'} ${nr}`;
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
  const hele = FRI_GRUNDE.has(l.grund) ? uddrag?.[0]?.sted ?? undefined : undefined;
  const [marker, setMarker] = useState<BogSted | null>(null);
  useEffect(() => { setMarker(null); }, [hele]);
  // Tekstfeltet gør \r\n til \n, så pladserne ville være forkerte.
  const muligeValg = valg.filter((v) => !v.marker || !hele?.includes('\r'));
  const chosen = muligeValg.find((v) => v.id === valgt);
  const { tabel, pk, kolonne } = l;
  const chosenValg = !chosen?.marker ? chosen?.valg : marker && tabel && pk && kolonne ? { ...tom, fund: [{ tabel, pk, kolonne, ...marker }] } : undefined;
  const kryds = skalSes(l) || (kraevet && !harValg(l));
  const krydsTekst = KUN_OPLYSNING.has(l.grund) ? 'Jeg har set det' : 'Jeg har set, at teksten bliver stående';
  return <li style={boks} aria-labelledby={titelId}>
    <p id={titelId} style={{ margin: 0 }}><b>{nr}. {sted}</b></p>
    <p style={{ margin: '4px 0' }}>{forklaring}</p>
    {ikkeDaekbar(l) && !udenKilde(l) && l.grund !== 'anden_profil' && <p style={{ margin: '4px 0' }}>Teksten er ikke fra en bog, der er godkendt til sletning, og kan ikke dækkes her.</p>}
    {nuvaerendeUdenKilde(l) && l.pk?.id != null && <p style={{ margin: '4px 0' }}>
      <a href={`/redaktion/narrative/${encodeURIComponent(String(l.pk.id))}`} target="_blank" rel="noreferrer">Åbn biografien</a></p>}
    {vis && !uddrag && <button type="button" disabled={henter} onClick={vis} aria-label={`Vis teksten i ${navn}`}>Vis teksten</button>}
    {fejlet !== undefined && !uddrag && <p role="alert" style={{ margin: '4px 0' }}>{FEJLET[fejlet]}</p>}
    {uddrag?.map((u, i) => <blockquote key={i} style={{ margin: '6px 0', padding: '6px 10px', borderLeft: `3px solid ${T.line}`, whiteSpace: 'pre-wrap', overflowWrap: 'anywhere' }}>
      {uddrag.length > 1 && <span style={daempet}>Sted {i + 1}: </span>}
      {hele !== undefined ? fremhaev(hele, l.steder ?? []).map((d, j) => (d.mark ? <mark key={j}>{d.tekst}</mark> : d.tekst))
        : u.fra == null ? u.sted : <>{u.foer}<mark>{u.sted}</mark>{u.efter}</>}
      {u.afkortet && <span style={daempet}> (kun de første 4.000 tegn vises)</span>}
    </blockquote>)}
    {kryds && <label style={{ display: 'block', margin: '6px 0 0' }}>
      <input type="checkbox" checked={valgt === 'staa'} disabled={lukket} onChange={(e) => vaelg(e.target.checked ? 'staa' : '')}
        aria-label={`${krydsTekst} i ${navn}`} /> {krydsTekst}</label>}
    {harValg(l) && <fieldset style={{ border: 0, padding: 0, margin: '6px 0 0' }} disabled={lukket}>
      <legend style={daempet}>Hvad skal der ske med {navn}?</legend>
      {[{ id: 'staa', tekst: 'Lad den stå' }, ...muligeValg].map((v: Pick<Valg, 'id' | 'tekst' | 'sted'>) => <label key={v.id} style={{ display: 'block' }}>
        <input type="radio" name={titelId} checked={valgt === v.id} disabled={uset && v.id !== 'staa'} onChange={() => vaelg(v.id)} /> {v.tekst}
        {hele !== undefined && v.sted && `: »${kort(udsnit(hele, v.sted))}«`}</label>)}
      {chosen?.marker && hele !== undefined && <div>
        <label>Markér det, der handler om personen, med musen eller med Shift og piletasterne
          <textarea readOnly value={hele} rows={6} style={{ display: 'block', width: '100%', boxSizing: 'border-box' }} onSelect={(e) => {
            const { selectionStart: a, selectionEnd: b } = e.currentTarget;
            setMarker(a < b ? { fra: tegnplads(hele, a), til: tegnplads(hele, b) } : null);
          }} /></label>
        <p role="status" style={{ margin: '4px 0' }}>{marker ? `Dette dækkes: »${kort(udsnit(hele, marker))}«` : 'Intet er markeret.'}</p>
      </div>}
      {chosen && <button type="button" ref={seKnap} disabled={aaben || uset || !chosenValg} onClick={() => { if (chosenValg) se(chosenValg); }}
        aria-label={`${kraevet ? 'Dæk også det' : 'Se hvad der dækkes'} i ${navn}`}>{kraevet ? 'Dæk også det' : 'Se hvad der dækkes'}</button>}
    </fieldset>}
    {children}
  </li>;
}

const FLEST_SVAR = 500; // loftet i private.bogtekst_fundsvar
function Bekraeft({ preview, valg, kildeNavn, hentUddrag, laast, annuller, daekOgsaa, udfoer }: {
  preview: KildetekstPreview | null; valg: BogValg; kildeNavn: Props['kildeNavn']; hentUddrag: Props['hentUddrag']; laast: boolean;
  annuller: () => void; daekOgsaa: (valg: BogValg) => void; udfoer: (besvarede: Linjedata[]) => void;
}) {
  const ref = useRef<HTMLDivElement>(null);
  // Også når et valg mere er lagt til, for knappen, der gjorde det, er væk.
  useEffect(() => { ref.current?.focus(); }, [valg]);
  const { uddrag, fejlede, henter, hent, portion: naestePortion } = useUddrag(hentUddrag, null);
  // Databasens nøgle er en sum af linjens indhold. Et svar gælder derfor stadig, når et valg mere er lagt til, medmindre linjen er blevet en anden.
  const [valgte, setValgte] = useState<ReadonlyMap<string, string>>(new Map());
  const linjer: Linjedata[] = (preview?.skal_besvares ?? []).map(({ noegle, ...l }) => ({ l, noegle, fund: opslag(l) }));
  const portion = naestePortion(linjer);
  const mangler = linjer.filter((x) => valgte.get(x.noegle) !== 'staa').length;
  const uventet = uventetSvar(linjer.map((x) => x.l));
  const forMange = linjer.length > FLEST_SVAR;
  const spaerret = !!preview && preview.aabne_importer.length + preview.aabne_koersler.length > 0;
  return <div ref={ref} tabIndex={-1} role="group" aria-label="Bekræft dækningen" style={{ ...boks, background: T.dangerTint }}>
    {!preview ? <p role="status">Henter forhåndsvisning af dækningen…</p> : <>
      {preview.lister.length
        ? <ul>{preview.lister.map((x) => <li key={String(x.source_id)}>{kildeNavn(x.source_id)}: teksten dækkes i {poster(x.egne_poster + x.andres_poster)}
          {x.egne_poster > 0 && ` (${x.egne_poster} helt)`}</li>)}</ul>
        : <p>Det valgte dækkes, også i de kopier af teksten, databasen kender. Ingen hele poster.</p>}
      {linjer.length > 0 && <>
        <p><b>{linjer.length === 1 ? 'Ét sted dækkes ikke og skal have et svar nu' : `${linjer.length} steder dækkes ikke og skal have et svar nu`}.</b> Når teksten er dækket, kan siden ikke altid finde dem igen. Teksten vises, som den står nu, også det, der bliver dækket.</p>
        <PortionKnap portion={portion} laast={henter || laast} hent={() => void hent(portion)} />
        <ol style={{ paddingLeft: 0, listStyle: 'none' }}>
          {linjer.map((x, i) => <Linje key={x.noegle} kraevet nr={i + 1} l={x.l} kildeNavn={kildeNavn} uddrag={uddrag.get(x.noegle)} fejlet={fejlede.get(x.noegle)}
            henter={henter} laast={laast} vis={x.fund.length ? () => void hent([x]) : null} valg={daekValg(x.l)} valgt={valgte.get(x.noegle) ?? ''}
            vaelg={(id) => setValgte((m) => new Map(m).set(x.noegle, id))} se={daekOgsaa} />)}
        </ol>
        {uventet && <p role="alert">Databasen svarer ikke, som siden forventer. Teksten kan ikke dækkes, før det er rettet.</p>}
        {forMange && <p role="alert">Der er flere end {FLEST_SVAR} steder at svare på. Dæk mindre ad gangen.</p>}
        {mangler > 0 && <p>{mangler === 1 ? '1 sted' : `${mangler} steder`} mangler et svar, før teksten kan dækkes.</p>}
      </>}
      <p><b>Det kan ikke fortrydes, heller ikke hvis profilen alligevel ikke slettes.</b></p>
      <ImporterLukkes antal={preview.importer_lukkes} />
      {preview.aabne_importer.length > 0 && <p>Fortryd eller udgiv importen først.</p>}
      {preview.aabne_koersler.length > 0 && <p>En batch er stadig åben.</p>}
    </>}
    <button type="button" disabled={laast} onClick={annuller}>Annullér</button>{' '}
    <button type="button" disabled={laast || !preview || spaerret || mangler > 0 || uventet || forMange} onClick={() => udfoer(linjer)}>Ja, dæk teksten</button>
  </div>;
}
