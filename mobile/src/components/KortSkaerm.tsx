import { ejefald, kortAfstand, KORT_LAG, LANDSDEL_MAX_ZOOM, landsdelAf, samlKortSteder, stederPrLandsdel, type KortAfstand, type Kortkreds } from '@daa/core';
import { useRouter } from 'expo-router';
import { useCallback, useDeferredValue, useEffect, useMemo, useRef, useState } from 'react';
import { FlatList, Keyboard, Pressable, StyleSheet, View } from 'react-native';
import { besiddelserVist } from '@/data/besiddelser';
import { slaegtensBesiddelser, slaegtsmodel } from '@/data/slaegter';
import { iNaerheden, stederIUdsnit, type KortSted } from '@/data/kort';
import { filtreAktive, godsHoererTilLinjen, STANDARD_KORTFILTRE, type KortFiltre } from '@/data/kortFiltre';
import { kortSoeg, personensPunkter, type KortSoegeresultat } from '@/data/kortSoegning';
import { useKortData, useValgtSted } from '@/data/useKortData';
import { useKortVaaben } from '@/data/useKortVaaben';
import { useMinPlacering } from '@/hooks/useMinPlacering';
import { useStore } from '@/store/useStore';
import { Border, Colors, NavigationSize, Radius, Space, Type } from '@/theme/tokens';
import { TastaturRamme } from './TastaturRamme';
import { Body, BtnLabel, Kicker, Serif } from './Typography';
import { supabaseEnabled } from '../lib/supabase';
import { HENTFEJL_TITEL, UDEN_OPSAETNING } from './HentFejl';
import { UfuldstaendigBesked } from './UfuldstaendigBesked';
import { DaaKort, type DaaKortRef } from './kort/DaaKort';
import { arkKanRulle, KortArk, type ArkHoejde } from './kort/KortArk';
import { KortKnapper } from './kort/KortKnapper';
import { KortPiller } from './kort/KortPiller';
import { KortSoegefelt } from './kort/KortSoegefelt';
import { KortSoegeresultater } from './kort/KortSoegeresultater';
import { linjeNavn } from './kort/LinjeArk';
import { StedFortaelling } from './kort/StedFortaelling';
import { afstandOgRetning, StedIndholdHoved, StedIndholdVisning, StedRaekke } from './kort/StedIndholdVisning';
import { DANMARK_BBOX, KLYNGE_LOFT_ZOOM, type KortOverblik } from './kort/daaKortProtokol';

const [vest, syd, oest, nord] = DANMARK_BBOX;
const DANMARK_HJOERNER = [{ lat: syd, lon: vest }, { lat: nord, lon: oest }];
const PLACERINGSZOOM = 11;
const OEVRIGE = 'oevrige'; // stederne uden for alle landsdele
const INGEN_SOEGNING = { art: 'tom' } as const;
type Soegning = typeof INGEN_SOEGNING | { art: 'tekst'; q: string } | { art: 'person'; id: string; kreds: Kortkreds } | { art: 'gods'; id: string };
const KREDSE: readonly { kreds: Kortkreds; navn: string }[] = [
  { kreds: 'egne', navn: 'Egne steder' }, { kreds: 'aner', navn: 'Aner' }, { kreds: 'familier', navn: 'Aner med familier' }];
const MAKS_SPOR = 30;
type Spor = {
  filtre: KortFiltre; soegning: Soegning; landsdelsvalg: { id: string; nr: number } | null; valgt: string | null; klynge: string[] | null;
  visNaerhed: boolean; hoejde: ArkHoejde; udsnit: { center: [number, number]; zoom: number } | null; tilpasNoegle: string | null;
};

function erIDanmarksUdsnit({ lat, lon }: { lat: number; lon: number }) {
  return lat >= syd && lat <= nord && lon >= vest && lon <= oest;
}

// Som webbens OverviewMapView: lag slået fra forklarer det tomme kort, medmindre kortet også er tomt med alle lag.
function tomTekst({ lag, periode, linje, slaegter }: KortFiltre, tomMedAlleLag: boolean) {
  if (lag.length < KORT_LAG.length && !tomMedAlleLag) return 'Ingen steder med de valgte lag.';
  return `Ingen steder kortlagt${periode ? ' i den valgte periode' : ' endnu'}${linje ? ' for denne linje' : slaegter.length > 0 ? ' for de valgte slægter' : ''}.`;
}

// Fokuslisten: personen HAR kortlagte steder, filtrene skjuler dem. Derfor aldrig »endnu«-teksten.
function skjulteStederTekst({ lag }: KortFiltre, tomMedAlleLag: boolean) {
  if (lag.length < KORT_LAG.length && !tomMedAlleLag) return 'Ingen steder med de valgte lag.';
  return 'Ingen steder med de valgte filtre';
}

export default function KortSkaerm({ fane = false, slug }: { fane?: boolean; slug?: string }) {
  const router = useRouter();
  const kort = useRef<DaaKortRef>(null);
  const zoom = useRef(0);
  const { placering, harTilladelse, find } = useMinPlacering();
  const identitet = useStore((s) => s.modelIdentitet);
  const model = useStore((s) => s.model);
  const slaegter = useStore((s) => s.slaegter);
  const aux = useStore((s) => s.aux);
  const geo = useStore((s) => s.geo);
  const [filtre, saetFiltre] = useState<KortFiltre>(STANDARD_KORTFILTRE);
  // Linjer kan vælges i netop én slægt: slægtens egen side, den ene valgte eller den eneste, læseren kan se.
  const linjeslug = slug ?? (filtre.slaegter.length === 1 ? filtre.slaegter[0] : null);
  const linjer = useMemo(() => (!model ? [] : linjeslug ? slaegtsmodel(model, slaegter, linjeslug).lineage?.list ?? []
    : slaegter.length > 1 ? null : model.lineage?.list ?? []), [model, slaegter, linjeslug]);
  const [soegning, saetSoegning] = useState<Soegning>(INGEN_SOEGNING);
  const fokusPerson = soegning.art === 'person' ? soegning.id : null;
  const kreds = soegning.art === 'person' ? soegning.kreds : 'egne';
  const meId = useStore((s) => s.meId);
  const erMig = useStore((s) => s.meRolle === 'mig');
  const mig = model && meId ? model.canonicalIdById?.[meId] ?? meId : null;
  const { status, steder, indhold, genhent, fokus, spaend, antalUdenAar, lagtal, tomMedAlleLag, vaaben: vaabenslugs } = useKortData({ filtre, fokusPerson, kreds, slug });
  const vaaben = useKortVaaben(aux, vaabenslugs, slaegter);
  const q = soegning.art === 'tekst' ? soegning.q : '';
  const harSoegetekst = q.trim().length > 0;
  const udskudtQ = useDeferredValue(q);
  const godser = useMemo(() => slug ? slaegtensBesiddelser(besiddelserVist(aux?.estateList ?? [], model), model, slaegter, slug)
    : besiddelserVist(aux?.estateList ?? [], model), [aux, model, slaegter, slug]);
  const valgbareSlaegter = slug ? undefined : slaegter;
  // Under et linjefilter er linjens godser dem, hvor mindst én synlig ejer hører til linjen (som på kortet).
  const linjensGodser = useMemo(() => filtre.linje === null || !model ? godser
    : godser.filter(({ ejerIds }) => godsHoererTilLinjen(ejerIds, model, filtre.linje!)), [filtre.linje, godser, model]);
  const soegeGods = soegning.art === 'gods' ? godser.find(({ id }) => id === soegning.id) : undefined;
  const resultater = useMemo(() => status === 'klar' && model && harSoegetekst && udskudtQ.trim()
    ? kortSoeg(udskudtQ, model, geo, filtre.lag.includes('gods') ? linjensGodser : [], steder, filtre.linje, filtre, valgbareSlaegter)
    : null, [status, model, harSoegetekst, udskudtQ, geo, filtre, linjensGodser, steder, valgbareSlaegter]);

  const [hoejde, saetHoejde] = useState<ArkHoejde>('lille');
  const [bundPadding, saetBundPadding] = useState(0);
  // Hvilken arkhøjde bundafstanden er målt for: arket melder først, når animationen er færdig.
  const [paddingHoejde, saetPaddingHoejde] = useState<ArkHoejde>('lille');
  const hoejdeRef = useRef(hoejde);
  hoejdeRef.current = hoejde;
  const meldBundPadding = useCallback((px: number) => {
    saetBundPadding(px);
    saetPaddingHoejde(hoejdeRef.current);
  }, []);
  const [bbox, saetBbox] = useState(DANMARK_BBOX);
  const [visNaerhed, saetVisNaerhed] = useState(fane);
  // Alle slægter begynder roligt (decisions.md 2027-01-02): tal pr. landsdel, så godserne, og alt tæt på.
  const [afstand, saetAfstand] = useState<KortAfstand>('landsdele');
  const [alleSlags, saetAlleSlags] = useState(false);
  // nr: et nyt tryk på samme landsdel flytter kortet dertil igen.
  const [landsdelsvalg, saetLandsdelsvalg] = useState<{ id: string; nr: number } | null>(null);
  const roligt = fane && status === 'klar' && !fokus && filtre.slaegter.length === 0 && filtre.linje === null;
  const stedgodser = useMemo(() => steder.filter(({ slags }) => slags === 'gods'), [steder]);
  // Har læseren selv valgt lag, er det dem, overblikket viser.
  const godserFoerst = roligt && filtre.lag.length === KORT_LAG.length && stedgodser.length > 0 && stedgodser.length < steder.length;
  // »Andre steder« har intet tal på kortet og kan ligge langt fra hinanden: så tegnes stederne selv på alle afstande.
  const visAndre = landsdelsvalg?.id === OEVRIGE;
  const kunGodser = godserFoerst && !alleSlags && !visAndre;
  const paaAfstand = kunGodser ? stedgodser : steder;
  const overblik = useMemo<KortOverblik | null>(() => roligt && !visAndre ? {
    kunGodser, landsdele: stederPrLandsdel(paaAfstand).landsdele.map(({ landsdel: { id, navn, lat, lon }, steder: s }) => ({ id, navn, lat, lon, antal: s.length })),
  } : null, [roligt, visAndre, kunGodser, paaAfstand]);
  const listensSteder = afstand === 'alt' ? steder : paaAfstand;
  const landsdele = useMemo(() => {
    if (!roligt) return [];
    const { landsdele: fundne, oevrige } = stederPrLandsdel(listensSteder);
    return [
      ...fundne.map(({ landsdel, steder: s }) => ({ id: landsdel.id, navn: landsdel.navn, udland: !!landsdel.udland, steder: s })),
      ...(oevrige.length > 0 ? [{ id: OEVRIGE, navn: 'Andre steder', udland: true, steder: oevrige }] : []),
    ];
  }, [listensSteder, roligt]);
  const valgtLandsdel = landsdelsvalg ? landsdele.find(({ id }) => id === landsdelsvalg.id) : undefined;
  const [valgt, vaelg] = useValgtSted(steder);
  const [klynge, saetKlynge] = useState<string[] | null>(null);
  const [spor, saetSpor] = useState<Spor[]>([]);
  const [sidsteIdentitet, saetSidsteIdentitet] = useState(identitet);
  const [sidsteValg, saetSidsteValg] = useState(valgt);
  const stederVedNoegle = useMemo(() => new Map(steder.map((sted) => [sted.noegle, sted])), [steder]);
  if (sidsteValg !== valgt) {
    saetSidsteValg(valgt);
    if (sidsteValg !== null && !stederVedNoegle.has(sidsteValg)) {
      saetSoegning(INGEN_SOEGNING);
      saetHoejde('lille');
    }
  }
  if (sidsteIdentitet !== identitet) {
    saetSidsteIdentitet(identitet);
    vaelg(null);
    saetKlynge(null);
    saetHoejde('lille');
    saetSoegning(INGEN_SOEGNING);
    saetFiltre(STANDARD_KORTFILTRE);
    saetAlleSlags(false);
    saetLandsdelsvalg(null);
    saetSpor([]);
  } else if ((soegning.art === 'person' && !fokus) || (soegning.art === 'gods' && !soegeGods)) {
    saetSoegning(INGEN_SOEGNING);
    saetHoejde('lille');
  }

  const vistPlacering = placering.tilstand === 'spoerger' ? placering.sidste
    : placering.tilstand === 'klar' ? placering : undefined;
  const minPlacering = useMemo(() => {
    if (!vistPlacering) return null;
    const { lat, lon, noejagtighedM } = vistPlacering;
    return { lat, lon, noejagtighedM };
  }, [vistPlacering]);
  const afstandsPlacering = useMemo(() => {
    if (!minPlacering || !vistPlacering?.omtrentlig) return minPlacering;
    // Grov tilladelse skal også skjule retningen, hvis OS returnerer en lille radius.
    return { ...minPlacering, noejagtighedM: Math.max(1001, minPlacering.noejagtighedM ?? 0) };
  }, [minPlacering, vistPlacering]);

  const kamera = useRef({ startet: false, startsoegning: false, placering: 'start' as 'start' | 'manuel' | 'faerdig' });
  useEffect(() => {
    const tilstand = kamera.current;
    const skalFlyve = placering.tilstand === 'klar' && (tilstand.placering === 'manuel'
      || (fane && tilstand.placering === 'start' && harTilladelse && erIDanmarksUdsnit(placering)));
    if (skalFlyve) {
      kort.current?.flyvTil(placering.lat, placering.lon, PLACERINGSZOOM);
    } else if (!tilstand.startet) {
      kort.current?.visUdsnit(DANMARK_HJOERNER);
    }
    tilstand.startet = true;
    if (placering.tilstand === 'klar') tilstand.placering = 'faerdig';

    if (harTilladelse && placering.tilstand === 'ukendt' && !tilstand.startsoegning) {
      tilstand.startsoegning = true;
      void find(false);
    }
  }, [fane, find, harTilladelse, placering]);

  // Tilpas kortet til personens steder én gang pr. person og stedsæt (ikke ved hver ny model-identitet),
  // og først når arket har meldt sin endelige, ikke-fulde højde.
  // Det samme gælder en valgt landsdel og valgte slægter; slægternes fjerneste steder trækker ikke kortet væk fra Danmark.
  const slaegternesSteder = useMemo(() => {
    if (kreds === 'egne' && (fokus || filtre.slaegter.length === 0)) return [];
    const naere = steder.filter((sted) => landsdelAf(sted));
    return naere.length > 0 ? naere : steder;
  }, [filtre.slaegter, fokus, kreds, steder]);
  const tilpasSteder = fokus && kreds === 'egne' ? steder : valgtLandsdel?.steder ?? slaegternesSteder;
  const tilpasNoegle = tilpasSteder.length === 0 ? null
    : fokus && kreds !== 'egne' ? `${kreds}|${fokus.personId}`
    : fokus ? `${fokus.personId}|${steder.map(({ noegle }) => noegle).join(',')}`
    : valgtLandsdel ? `landsdel|${valgtLandsdel.id}|${landsdelsvalg?.nr}` : `slaegter|${filtre.slaegter.join(',')}`;
  const tilpasMinZoom = !fokus && valgtLandsdel && valgtLandsdel.id !== OEVRIGE ? LANDSDEL_MAX_ZOOM + 0.1 : undefined;
  const ventendeTilpasning = useRef<string | null>(null);
  const gendanNoegle = useRef<string | null>(null); // Tilbage genskaber udsnittet selv, så dets tilpasning springes over
  useEffect(() => {
    ventendeTilpasning.current = tilpasNoegle === gendanNoegle.current ? null : tilpasNoegle;
    gendanNoegle.current = null;
  }, [tilpasNoegle]);
  useEffect(() => {
    if (!tilpasNoegle || ventendeTilpasning.current !== tilpasNoegle) return;
    if (hoejde === 'hel' || paddingHoejde !== hoejde) return;
    ventendeTilpasning.current = null;
    kort.current?.visUdsnit(tilpasSteder, bundPadding, tilpasMinZoom);
  }, [bundPadding, hoejde, paddingHoejde, tilpasMinZoom, tilpasNoegle, tilpasSteder]);

  // Tilbage: hvert valg gemmer det, læseren kom fra, med valg og udsnit.
  const udsnitRef = useRef<{ center: [number, number]; zoom: number } | null>(null);
  const gem = () => saetSpor((l) => [...l.slice(1 - MAKS_SPOR), {
    filtre, soegning, landsdelsvalg, valgt, klynge, visNaerhed, hoejde: hoejde === 'hel' ? 'halv' : hoejde, udsnit: udsnitRef.current, tilpasNoegle,
  }]);
  function gaaTilForrige() {
    const s = spor[spor.length - 1];
    if (!s) return;
    Keyboard.dismiss();
    kamera.current.placering = 'faerdig';
    gendanNoegle.current = s.tilpasNoegle === tilpasNoegle ? null : s.tilpasNoegle;
    saetSpor(spor.slice(0, -1));
    saetFiltre(s.filtre);
    saetSoegning(s.soegning);
    saetLandsdelsvalg(s.landsdelsvalg);
    vaelg(s.valgt);
    saetKlynge(s.klynge);
    saetVisNaerhed(s.visNaerhed);
    saetHoejde(s.hoejde);
    if (s.udsnit) kort.current?.flyvTil(s.udsnit.center[1], s.udsnit.center[0], s.udsnit.zoom);
  }

  const rydValg = useCallback(() => {
    vaelg(null);
    saetKlynge(null);
  }, [vaelg]);

  function lukValg() {
    rydValg();
    saetHoejde(fokus || valgtLandsdel ? 'halv' : q.trim() ? 'hel' : 'lille');
  }

  const rydSoegning = useCallback(() => {
    Keyboard.dismiss();
    saetSoegning(INGEN_SOEGNING);
  }, []);
  const skiftHoejde = useCallback((nyHoejde: ArkHoejde) => {
    if (nyHoejde !== 'hel') {
      Keyboard.dismiss();
      saetSoegning((aktuel) => aktuel.art === 'tekst' && !aktuel.q.trim() ? INGEN_SOEGNING : aktuel);
    }
    saetHoejde(nyHoejde);
  }, []);

  function findHer() {
    kamera.current.placering = 'manuel';
    rydValg();
    rydSoegning();
    saetHoejde((aktuel) => aktuel === 'skjult' ? aktuel : 'lille');
    saetVisNaerhed(true);
    saetLandsdelsvalg(null);
    void find();
  }

  const visDanmark = useCallback(() => {
    kort.current?.visUdsnit(DANMARK_HJOERNER);
    saetBbox(DANMARK_BBOX);
    saetVisNaerhed(false);
    saetLandsdelsvalg(null);
  }, []);

  function vaelgLandsdel(id: string) {
    gem();
    kamera.current.placering = 'faerdig';
    rydValg();
    saetVisNaerhed(false);
    saetHoejde((aktuel) => aktuel === 'hel' ? 'halv' : aktuel);
    saetLandsdelsvalg((aktuel) => ({ id, nr: (aktuel?.nr ?? 0) + 1 }));
  }

  function skiftFiltre(nye: KortFiltre) {
    gem();
    if (nye.slaegter !== filtre.slaegter) {
      kamera.current.placering = 'faerdig';
      saetVisNaerhed(false);
      saetLandsdelsvalg(null);
      if (kreds !== 'egne') rydSoegning(); // kortet viser enten slægter eller en persons aner
    }
    saetFiltre(nye);
  }

  function visSlaegt(valgt: string) {
    rydSoegning();
    saetHoejde('lille');
    skiftFiltre({ ...filtre, slaegter: [valgt], linje: null });
  }

  const stederIKlynge = useMemo(() => klynge ? steder.filter(({ noegle }) => klynge.includes(noegle)) : [], [klynge, steder]);
  const erKlynge = stederIKlynge.length > 0;
  const onTilbage = useCallback(() => {
    // En tom, åbnet søgning ser ud som udgangspunktet og må ikke koste et usynligt tilbage-tryk.
    if (soegning.art !== 'tom' && !(soegning.art === 'tekst' && !soegning.q.trim())) {
      rydSoegning();
      return true;
    }
    if (valgt !== null || erKlynge) {
      rydValg();
      return true;
    }
    if (valgtLandsdel) {
      visDanmark();
      return true;
    }
    if (hoejde === 'lille' || hoejde === 'skjult') return false;
    skiftHoejde('lille');
    return true;
  }, [erKlynge, hoejde, rydSoegning, rydValg, skiftHoejde, soegning, valgt, valgtLandsdel, visDanmark]);

  const valgtSted = valgt === null ? undefined : stederVedNoegle.get(valgt);
  const valgtIndhold = valgt === null ? null : indhold(valgt);

  function aabnSted(sted: KortSted) {
    if (sted.noegle !== valgt) gem();
    Keyboard.dismiss();
    kamera.current.placering = 'faerdig';
    saetKlynge(null);
    vaelg(sted.noegle);
    saetHoejde('halv');
  }

  function aabnStedFraKort(noegle: string) {
    const sted = stederVedNoegle.get(noegle);
    if (!sted) return;
    aabnSted(sted);
    kort.current?.flyvTil(sted.lat, sted.lon);
  }

  function aabnStedFraListe(sted: KortSted) {
    aabnSted(sted);
    // Ved klyngeloftet har hvert valgt sted sit eget tegn.
    kort.current?.flyvTil(sted.lat, sted.lon, Math.max(zoom.current, KLYNGE_LOFT_ZOOM));
  }

  function aabnKlynge(noegler: string[]) {
    const aktuelle = noegler.filter((noegle) => stederVedNoegle.has(noegle));
    if (aktuelle.length === 0) return;
    gem();
    Keyboard.dismiss();
    kamera.current.placering = 'faerdig';
    vaelg(null);
    saetKlynge(aktuelle);
    saetHoejde('halv');
  }

  function soegeFokus() {
    saetKlynge(null);
    saetSoegning((aktuel) => aktuel.art === 'tom' ? { art: 'tekst', q: '' } : aktuel);
    saetHoejde('hel');
  }

  function aabnFokusPerson(id: string, nyKreds: Kortkreds = 'egne') {
    if (!model?.byId[id]) return;
    gem();
    Keyboard.dismiss();
    kamera.current.placering = 'faerdig';
    rydValg();
    saetVisNaerhed(false);
    saetSoegning({ art: 'person', id, kreds: nyKreds });
    if (nyKreds !== 'egne') saetFiltre((f) => ({ ...f, linje: null })); // anerne hører til mange linjer
    saetHoejde('halv');
  }

  function vaelgSoegeGods({ id, sted }: KortSoegeresultat['godser'][number]) {
    if (sted) {
      aabnStedFraListe(sted);
      return;
    }
    Keyboard.dismiss();
    rydValg();
    saetSoegning({ art: 'gods', id });
    saetHoejde('halv');
  }

  // Genvejen til læserens egne aner; kun på det fælles kort.
  const aner = !slug && mig && model?.byId[mig] ? {
    navn: erMig ? 'Dine aner' : 'Din forfars aner', valgt: fokusPerson === mig && kreds !== 'egne',
    onVaelg: () => { aabnFokusPerson(mig, 'aner'); saetFiltre({ ...filtre, slaegter: [], linje: null }); },
  } : undefined;

  const naerhedsListe = useMemo(() => visNaerhed && afstandsPlacering
    ? iNaerheden(steder, afstandsPlacering) : null, [afstandsPlacering, steder, visNaerhed]);
  const udsnit = useMemo(() => stederIUdsnit(roligt ? listensSteder : steder, bbox), [bbox, listensSteder, roligt, steder]);
  const andreSteder = useMemo(() => valgtSted && hoejde === 'hel'
    ? iNaerheden(steder.filter((sted) => sted !== valgtSted), { ...valgtSted, noejagtighedM: null }, { radiusKm: 10 })
    : [], [hoejde, steder, valgtSted]);

  const finder = placering.tilstand === 'spoerger';
  const placeringsHjaelp = placering.tilstand === 'afvist' ? 'Giv adgang til din placering i Indstillinger.'
    : placering.tilstand === 'slaaetFra' ? 'Slå placeringstjenester til i Indstillinger.'
    : null;

  function visArkIndhold() {
    if (status !== 'klar') {
      return {
        hoved: (
          <Body accessibilityLiveRegion="polite">
            {status === 'henter' ? 'Henter steder…' : status === 'fejl' ? 'Kunne ikke hente steder' : supabaseEnabled ? HENTFEJL_TITEL : UDEN_OPSAETNING}
          </Body>
        ),
        indhold: status === 'fejl' || (status === 'offline' && supabaseEnabled) ? <ArkKnap tekst="Prøv igen" onTryk={genhent} /> : null,
      };
    }
    if (valgtSted && valgtIndhold) {
      const afstand = afstandsPlacering
        ? iNaerheden([valgtSted], afstandsPlacering, { radiusKm: Infinity })[0]
        : undefined;
      return {
        hoved: <StedIndholdHoved overskrift={valgtIndhold.overskrift} onLuk={lukValg} />,
        indhold: (
          <StedIndholdVisning
            key={valgtSted.noegle}
            sted={valgtSted}
            indhold={valgtIndhold}
            hoejde={hoejde}
            afstand={afstand && afstandOgRetning(afstand, afstandsPlacering?.noejagtighedM ?? null)}
            andreSteder={andreSteder}
            fortaelling={<StedFortaelling indhold={valgtIndhold} personId={fokusPerson} slaegter={filtre.slaegter} onPerson={(id) => router.push(`/person/${id}`)} />}
            onPerson={(id) => router.push(`/person/${id}`)}
            onGods={(id) => router.push(`/besiddelse/${id}`)}
            onSted={aabnStedFraListe}
          />
        ),
      };
    }
    if (!erKlynge && fokus) {
      const { navn, personId } = fokus;
      const stedtal = stedantal(steder.length);
      const hvis = erMig && personId === mig ? 'Dine' : ejefald(navn);
      const overskrift = kreds === 'egne' ? navn : `${hvis} ${kreds === 'aner' ? 'aner' : 'aner med familier'}`;
      const skjulteSteder = steder.length === 0 && filtreAktive(filtre) > 0 && model && aux && (() => {
        if (kreds !== 'egne') return true;
        const alle = samlKortSteder(personensPunkter(personId, geo, aux), {});
        return alle.steder.length + alle.graa.length > 0;
      })();
      return {
        indhold: (
          <FlatList
            key="fokus"
            data={steder}
            scrollEnabled={arkKanRulle(hoejde)}
            keyExtractor={(sted) => sted.noegle}
            keyboardShouldPersistTaps="handled"
            contentContainerStyle={styles.liste}
            ListHeaderComponent={(
              <>
                <Serif accessibilityRole="header">{`${overskrift} · ${stedtal}`}</Serif>
                <View style={styles.kredse}>
                  {KREDSE.map((k) => (
                    <Pressable key={k.kreds} accessibilityRole="button" accessibilityState={{ selected: k.kreds === kreds }}
                      onPress={() => { if (k.kreds !== kreds) aabnFokusPerson(personId, k.kreds); }} style={[styles.kreds, k.kreds === kreds && styles.kredsValgt]}>
                      <BtnLabel color={k.kreds === kreds ? Colors.inkOnInverse : Colors.ink}>{k.navn}</BtnLabel>
                    </Pressable>
                  ))}
                </View>
              </>
            )}
            ListEmptyComponent={(
              <>
                <Body>{skjulteSteder ? skjulteStederTekst(filtre, tomMedAlleLag)
                  :`Ingen kortlagte steder registreret for ${hvis === 'Dine' && kreds !== 'egne' ? overskrift.toLowerCase() : overskrift}`}</Body>
                <ArkKnap tekst="Åbn personen" rolle="link" onTryk={() => router.push(`/person/${personId}`)} />
              </>
            )}
            renderItem={({ item }) => <StedRaekke sted={item} onTryk={aabnStedFraListe} />}
          />
        ),
      };
    }
    if (!erKlynge && soegeGods) {
      return {
        indhold: (
          <View style={styles.liste}>
            <Body>{geo.byEstate[soegeGods.id]
              ? `${soegeGods.navn} vises ikke med de valgte filtre`
              : `${soegeGods.navn} er ikke placeret på kortet endnu`}</Body>
            <ArkKnap tekst="Åbn godset" rolle="link" onTryk={() => router.push(`/besiddelse/${soegeGods.id}`)} />
          </View>
        ),
      };
    }
    if (!erKlynge && resultater) {
      return {
        indhold: (
          <KortSoegeresultater resultater={resultater} onSlaegt={visSlaegt} onPerson={aabnFokusPerson}
            onSted={aabnStedFraListe} onGods={vaelgSoegeGods} />
        ),
      };
    }

    const visNaerListe = !erKlynge && naerhedsListe !== null;
    const afstande = new Map(naerhedsListe?.map((naer) => [
      naer.sted.noegle, afstandOgRetning(naer, afstandsPlacering?.noejagtighedM ?? null),
    ]));
    const iLandsdelen = !erKlynge && !visNaerListe ? valgtLandsdel : undefined;
    const visLandsdele = !erKlynge && !visNaerListe && !iLandsdelen && roligt && afstand === 'landsdele' && landsdele.length > 0;
    const listeSteder = erKlynge ? stederIKlynge : naerhedsListe?.map(({ sted }) => sted) ?? iLandsdelen?.steder ?? udsnit.steder;
    const medGodsord = kunGodser && afstand !== 'alt';
    const listeHoved = (
      <View style={styles.listeOverskrift}>
        <Kicker accessibilityRole="header">{erKlynge ? 'Steder i klyngen' : visNaerListe ? 'I nærheden'
          : iLandsdelen ? `${iLandsdelen.navn} · ${stedantal(iLandsdelen.steder.length, medGodsord)}`
          : visLandsdele ? 'Landsdele' : 'Steder i udsnittet'}</Kicker>
        {erKlynge && <ArkKnap tekst="×" etiket="Luk klyngens steder" onTryk={lukValg} />}
        {iLandsdelen && <ArkKnap tekst="Vis hele Danmark" onTryk={visDanmark} />}
      </View>
    );
    const listeHjaelp = (
      <>
        {!erKlynge && (
          <>
            {placeringsHjaelp && <Body accessibilityLiveRegion="polite">{placeringsHjaelp}</Body>}
            {placering.tilstand === 'ingenPosition' ? (
              <>
                <Body accessibilityLiveRegion="polite">Kunne ikke finde din placering</Body>
                <ArkKnap tekst="Prøv igen" onTryk={findHer} />
              </>
            ) : !minPlacering && (
              <ArkKnap tekst="Vis steder nær mig" onTryk={findHer} deaktiveret={finder} />
            )}
            {godserFoerst && afstand !== 'alt' && !visNaerListe && (
              <ArkKnap tekst={alleSlags ? 'Vis kun godser på afstand' : 'Vis alle slags steder'} onTryk={() => saetAlleSlags(!alleSlags)} />
            )}
          </>
        )}
        {status === 'klar' && steder.length === 0 && (
          <Body accessibilityLiveRegion="polite">{tomTekst(filtre, tomMedAlleLag)}</Body>
        )}
        {visNaerListe && listeSteder.length === 0 && steder.length > 0 && (
          <>
            <Body>Ingen registrerede steder inden for 50 km</Body>
            <ArkKnap tekst="Vis Danmark" onTryk={visDanmark} />
          </>
        )}
      </>
    );

    if (visLandsdele) {
      const foersteUdland = landsdele.find(({ udland }) => udland)?.id;
      return {
        hoved: listeHoved,
        indhold: (
          <FlatList
            key="landsdele"
            data={landsdele}
            scrollEnabled={arkKanRulle(hoejde)}
            keyboardShouldPersistTaps="handled"
            keyExtractor={({ id }) => id}
            ListHeaderComponent={listeHjaelp}
            renderItem={({ item: { id, navn, steder: s } }) => (
              <>
                {id === foersteUdland && <Kicker accessibilityRole="header" style={styles.udland}>Uden for Danmark</Kicker>}
                <Pressable accessibilityRole="button" accessibilityLabel={`${navn}, ${stedantal(s.length, medGodsord)}`}
                  onPress={() => vaelgLandsdel(id)} style={styles.landsdel}>
                  <Serif size={Type.name.fontSize}>{navn}</Serif>
                  <Body size={Type.label.fontSize} color={Colors.inkMuted}>{stedantal(s.length, medGodsord)}</Body>
                </Pressable>
              </>
            )}
            contentContainerStyle={styles.liste}
          />
        ),
      };
    }

    return {
      hoved: listeHoved,
      indhold: (
        <FlatList
          key={erKlynge ? 'klynge' : visNaerListe ? 'naerhed' : iLandsdelen ? `landsdel:${iLandsdelen.id}` : 'udsnit'}
          data={listeSteder}
          scrollEnabled={arkKanRulle(hoejde)}
          keyboardShouldPersistTaps="handled"
          keyExtractor={(sted) => sted.noegle}
          ListHeaderComponent={listeHjaelp}
          renderItem={({ item }) => <StedRaekke sted={item}
            afstand={visNaerListe ? afstande.get(item.noegle) : undefined} onTryk={aabnStedFraListe} />}
          ListFooterComponent={!erKlynge && !visNaerListe && !iLandsdelen && udsnit.flere
            ? <Body color={Colors.inkMuted}>Zoom ind for at se flere</Body> : undefined}
          contentContainerStyle={styles.liste}
        />
      ),
    };
  }

  const { hoved, indhold: arkIndhold } = visArkIndhold();
  const offline = status === 'offline';
  // Fortæl, hvad filteret har gjort: slægternes eller linjens personers steder og de godser, de ejede.
  const valgtLinje = filtre.linje === null ? undefined
    : linjer?.find(({ linje }) => linje === filtre.linje);
  const filterNavne = [
    slaegter.filter(({ slug: s }) => filtre.slaegter.includes(s)).map(({ navn }) => navn).join(', '),
    valgtLinje && linjeNavn(valgtLinje),
    filtre.periode && `${filtre.periode.fra}–${filtre.periode.til}`,
  ].filter(Boolean);
  const filterForklaring = filterNavne.length > 0 && status === 'klar' ? (() => {
    const antalGodser = steder.filter(({ slags }) => slags === 'gods').length;
    const godstal = antalGodser > 0 ? `, heraf ${stedantal(antalGodser, true)}` : '';
    return `${filterNavne.join(' · ')} · ${stedantal(steder.length)}${godstal}`;
  })() : null;
  const arkHoved = valgtSted && valgtIndhold ? hoved : (
    <View key={String(identitet)}>
      <KortSoegefelt vaerdi={fokus?.navn ?? soegeGods?.navn ?? q}
        kanRydde={!!(q || fokus || soegeGods)} onFokus={soegeFokus}
        onTekst={(tekst) => saetSoegning({ art: 'tekst', q: tekst })}
        onRyd={() => { rydSoegning(); saetHoejde('lille'); }} />
      <KortPiller filtre={filtre} linjer={linjer} slaegter={valgbareSlaegter} aner={aner} spaend={spaend} antalUdenAar={antalUdenAar} lagtal={lagtal} onFiltre={skiftFiltre} />
      {filterForklaring && (
        <Body size={13} color={Colors.inkMuted} accessibilityLiveRegion="polite" style={styles.linjeForklaring}>
          {filterForklaring}
        </Body>
      )}
      {kunGodser && afstand !== 'alt' && (
        <Body size={13} color={Colors.inkMuted} accessibilityLiveRegion="polite" style={styles.linjeForklaring}>
          Kun godser vises på afstand. Zoom ind for at se resten.
        </Body>
      )}
      {hoved}
    </View>
  );
  return (
    <TastaturRamme>
      <View style={styles.rod}>
        <View style={styles.kort} accessibilityElementsHidden={offline}
          importantForAccessibility={offline ? 'no-hide-descendants' : 'auto'}>
          <DaaKort
            ref={kort}
            steder={steder}
            vaaben={vaaben} overblik={overblik}
            valgt={valgt}
            minPlacering={minPlacering}
            bundPadding={bundPadding}
            onStedTryk={aabnStedFraKort}
            onKlyngeTryk={aabnKlynge}
            onLandsdelTryk={vaelgLandsdel}
            onUdsnitAendret={(nytBbox, nytZoom, bruger, center) => {
              if (bruger && kamera.current.placering === 'start') kamera.current.placering = 'faerdig';
              zoom.current = nytZoom;
              if (center) udsnitRef.current = { center, zoom: nytZoom };
              saetBbox(nytBbox);
              saetAfstand(kortAfstand(nytZoom));
            }}
          />
        </View>
        {offline && <View style={[StyleSheet.absoluteFill, styles.offline]} />}
        {hoejde !== 'hel' && (
          <KortKnapper fane={fane} onTilbage={() => router.back()} onForrige={spor.length > 0 ? gaaTilForrige : undefined}
            onFind={findHer} finder={finder} bundPadding={bundPadding} />
        )}
        <KortArk hoejde={hoejde} onHoejde={skiftHoejde} onFastHoejdePx={meldBundPadding} onTilbage={onTilbage} hoved={<><UfuldstaendigBesked />{arkHoved}</>}>
          {arkIndhold}
        </KortArk>
      </View>
    </TastaturRamme>
  );
}

const stedantal = (antal: number, godser = false) => `${antal} ${godser ? (antal === 1 ? 'gods' : 'godser') : antal === 1 ? 'sted' : 'steder'}`;

function ArkKnap({ tekst, etiket = tekst, rolle = 'button', onTryk, deaktiveret = false }: {
  tekst: string;
  etiket?: string;
  rolle?: 'button' | 'link';
  onTryk(): void;
  deaktiveret?: boolean;
}) {
  return (
    <Pressable accessibilityRole={rolle} accessibilityLabel={etiket} accessibilityState={{ disabled: deaktiveret }}
      disabled={deaktiveret} onPress={onTryk} style={styles.arkKnap}>
      <BtnLabel color={Colors.bordeaux}>{tekst}</BtnLabel>
    </Pressable>
  );
}

const styles = StyleSheet.create({
  kredse: { flexDirection: 'row', flexWrap: 'wrap', gap: Space[2], paddingVertical: Space[2] },
  kreds: {
    minHeight: NavigationSize.pressTarget, justifyContent: 'center', paddingHorizontal: Space[3],
    borderRadius: Radius.round, borderWidth: StyleSheet.hairlineWidth, borderColor: Border.medium,
  },
  kredsValgt: { backgroundColor: Colors.bordeaux, borderColor: Colors.bordeaux },
  linjeForklaring: { paddingBottom: Space[1] },
  rod: { flex: 1, backgroundColor: Colors.surfaceGround },
  kort: { flex: 1 },
  offline: { backgroundColor: Colors.surfaceGround },
  liste: { paddingBottom: Space[3] },
  listeOverskrift: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', paddingVertical: Space[1] },
  udland: { paddingTop: Space[3] },
  landsdel: {
    flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', minHeight: NavigationSize.pressTarget,
    borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: Border.faint,
  },
  arkKnap: {
    alignSelf: 'flex-start', alignItems: 'center', justifyContent: 'center',
    minWidth: NavigationSize.pressTarget, minHeight: NavigationSize.pressTarget,
    paddingHorizontal: Space[2], borderRadius: Radius.field, backgroundColor: Colors.surfaceGround,
  },
});
