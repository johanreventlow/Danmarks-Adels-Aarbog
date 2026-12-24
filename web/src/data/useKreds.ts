// Hvornår personsiden bruger personens kreds, og hvilken (#622 trin 4, del B). Tabellen »Hvornår bruger klienten kredsen?« i
// docs/superpowers/plans/2026-12-22-egne-data-622-del-b.md bor her; Folgesvend spørger kun om tilstanden.
//
// En kreds hører til den person, den er hentet for: kun fokusId kan vises, og den gemmes under alle personens poster. glem() rydder den viste
// kreds, de gemte og alt, der er på vej. Den kaldes ved hvert sessionsskift, før noget nyt hentes, så en kreds aldrig når en anden læser.
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { supabase } from '../supabase';
import { hentKreds, navneramme, type KredsModel, type KredsSvar } from './kreds';
import { LEVETID_MS, MAKS_POSTER } from './personDetaljeCache';
import { personMemberIds } from './personMembers';
import type { Login } from './auth';
import { parseFolgesvendPath } from './nav';
import { gem, harKreds, kasser, tag } from './tidligKreds';

export const LANGSOMT_MS = 10_000; // så længe venter læseren, før siden siger, at det trækker ud

// fuld: siden bruger den fulde model (altid uden for personsiden). venter: læserens rolle er ikke kendt, eller et login er i gang.
export type KredsTilstand = 'fuld' | 'venter' | 'henter' | 'kreds' | 'findesIkke';

type Geo = KredsModel['geo'];
type LoadGeo = KredsModel['loadGeo'];
// forrige: den sidst viste kreds, så et klik videre straks kan vise navnet på den næste.
type Side = { id: string | null; svar: KredsSvar | null; forrige: KredsModel | null };

const hoererTil = (k: KredsModel, id: string) => personMemberIds(k.fokusId, k.byId[k.fokusId]).includes(id);
const kredsI = (svar: KredsSvar | null): KredsModel | null => (svar && 'kreds' in svar ? svar.kreds : null);
const medGeo = (k: KredsModel, loadGeo: LoadGeo, geo: Geo): KredsModel => (k.loadGeo === loadGeo ? { ...k, geo } : k);

function lavLager() {
  let gemte: { kreds: KredsModel; tid: number }[] = []; // ældste først
  const friske = () => gemte.filter((g) => Date.now() - g.tid <= LEVETID_MS);
  return {
    slaaOp: (id: string): KredsModel | null => friske().find((g) => hoererTil(g.kreds, id))?.kreds ?? null,
    gem: (kreds: KredsModel) => { gemte = [...friske().filter((g) => g.kreds.fokusId !== kreds.fokusId), { kreds, tid: Date.now() }].slice(-MAKS_POSTER); },
    saetGeo: (loadGeo: LoadGeo, geo: Geo) => { gemte = gemte.map((g) => ({ ...g, kreds: medGeo(g.kreds, loadGeo, geo) })); },
    ryd: () => { gemte = []; },
  };
}

/** Et medlems person hentes, mens rollen slås op (#622): svaret ligger klar i tidligKreds.ts, til rollen er kendt, og useKreds spørger. */
export function hentMensRollenSlaasOp({ userId, token }: Login): void {
  const { personId } = parseFolgesvendPath(window.location.pathname, window.location.search);
  if (!personId || harKreds(personId, userId)) return;
  // Med loginet, userId er læst sammen med: klienten kan imens have fået en anden brugers. En fejl er »intet svar«, og siden spørger selv.
  gem(personId, userId, Promise.resolve(supabase.rpc('public_person_kreds', { p_person_id: personId }).setHeader('Authorization', `Bearer ${token}`))
    .then(({ data, error }) => (error ? null : { data: data as unknown, error: null }), () => null));
}

export function useKreds({ id, klar, redaktoer, bruger, harModel }: {
  id: string | null; // personen i adressen; null uden for personsiden
  klar: boolean; // rollen er kendt, og intet login er i gang. Falsk: intet nyt hentes, og et svar på vej kasseres
  redaktoer: boolean;
  bruger: string | null; // null = gæst. Et tidligt svar bruges kun, når det er hentet for samme bruger
  harModel: boolean; // den fulde model er landet
}) {
  const [lager] = useState(lavLager);
  const [side, setSide] = useState<Side>({ id: null, svar: null, forrige: null });
  const [generation, setGeneration] = useState(0);
  const generationRef = useRef(0); // tælles op straks i glem(), så et svar mellem glem() og næste render kasseres
  const [langsomt, setLangsomt] = useState(false);

  // Ny adresse: afgøres under render, så den gemte kreds vises uden ét »Henter …«. Rettes adressen til personens rigtige id, er det samme side.
  const vist = kredsI(side.svar);
  if (side.id !== id && !(id && vist && hoererTil(vist, id))) {
    const gemt = id && klar && !redaktoer && !harModel ? lager.slaaOp(id) : null;
    setSide({ id, svar: gemt && { kreds: gemt }, forrige: id ? vist ?? side.forrige : null });
  }

  // Et svar står, til læseren går videre: lander den fulde model bagefter, skifter siden ikke grundlag.
  const tilstand: KredsTilstand = id === null || (klar && redaktoer) ? 'fuld'
    : side.svar ? ('kreds' in side.svar ? 'kreds' : 'findesIkke' in side.svar ? 'findesIkke' : 'fuld')
    : harModel ? 'fuld' : klar ? 'henter' : 'venter';

  const spoergRef = useRef<(() => void) | null>(null);
  // Det tidlige svar, taget én gang og holdt, til det er brugt: effekten kan køre igen for samme person, mens det er på vej.
  const tidligRef = useRef<{ id: string; bruger: string | null; svar: ReturnType<typeof tag> } | null>(null);
  const skalHente = tilstand === 'henter';
  useEffect(() => {
    if (!skalHente || id === null) return;
    const gen = generationRef.current;
    let aaben = true;
    let ur: ReturnType<typeof setTimeout> | undefined;
    if (tidligRef.current?.id !== id || tidligRef.current.bruger !== bruger) tidligRef.current = { id, bruger, svar: tag(id, bruger) };
    const spoerg = (tidlig: ReturnType<typeof tag>) => {
      setLangsomt(false);
      clearTimeout(ur);
      ur = setTimeout(() => setLangsomt(true), LANGSOMT_MS);
      void hentKreds(supabase, id, tidlig).then((svar) => {
        if (!aaben || gen !== generationRef.current) return;
        aaben = false; // første svar vinder
        if (tidligRef.current) tidligRef.current.svar = null;
        clearTimeout(ur);
        setLangsomt(false);
        if ('kreds' in svar) lager.gem(svar.kreds);
        setSide((s) => ({ id, svar, forrige: s.forrige }));
      });
    };
    spoergRef.current = () => spoerg(null);
    spoerg(tidligRef.current?.svar ?? null);
    return () => { aaben = false; clearTimeout(ur); spoergRef.current = null; setLangsomt(false); };
  }, [skalHente, id, bruger, generation, lager]);

  // Et tidligt svar, ingen skal bruge (redaktøren, eller læseren er gået til en anden slags side), må ikke dukke op senere.
  useEffect(() => { if (klar && (redaktoer || id === null)) kasser(); }, [klar, redaktoer, id]);

  // Også ventetiden på rollen siges, når den trækker ud; »Prøv igen« er da Folgesvends sag. Hver ny ventetid får sit eget ur.
  useEffect(() => {
    if (tilstand !== 'venter') return;
    const ur = setTimeout(() => setLangsomt(true), LANGSOMT_MS);
    return () => { clearTimeout(ur); setLangsomt(false); };
  }, [tilstand, id, generation]);

  const glem = useCallback(() => {
    generationRef.current += 1;
    lager.ryd();
    kasser();
    tidligRef.current = null;
    setGeneration(generationRef.current);
    setSide((s) => ({ id: s.id, svar: null, forrige: null }));
  }, [lager]);
  const proevIgen = useCallback(() => spoergRef.current?.(), []);
  // Svaret på loadGeo skrives til netop den kreds, det blev hentet for, også når læseren er gået videre.
  const saetGeo = useCallback((loadGeo: LoadGeo, geo: Geo) => {
    lager.saetGeo(loadGeo, geo);
    setSide((s) => { const k = kredsI(s.svar); return k && k.loadGeo === loadGeo ? { ...s, svar: { kreds: medGeo(k, loadGeo, geo) } } : s; });
  }, [lager]);

  const { forrige } = side;
  const ramme = useMemo(() => (skalHente && id && forrige ? navneramme(forrige, id) : null), [skalHente, id, forrige]);

  return { tilstand, kreds: tilstand === 'kreds' ? vist : null, ramme, langsomt, proevIgen, glem, saetGeo };
}
