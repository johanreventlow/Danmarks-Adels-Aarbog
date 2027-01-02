// GeoMap — delt kort-komponent (godskort v1, kort spor 4: tegn og lag). MapLibre GL JS med DAA-kortstilen
// (@daa/map-style) på hostede Protomaps-fliser (nøgle: VITE_PROTOMAPS_KEY) og egen EB Garamond-skrift.
// Ét segl pr. sted (art efter lag, hult når stedet er omtrentligt) og klynger med antal steder.
// mode='mini': lille, statisk (ingen zoom/pan) forhåndsvisning uden tal og klynger — til gods-/person-detaljer.
// mode='explorer': fuld interaktiv, klynget oversigt — til gods-/overbliks-lister.
import type { Feature, FeatureCollection, Point } from 'geojson';
import maplibregl, { type ExpressionSpecification } from 'maplibre-gl';
import 'maplibre-gl/dist/maplibre-gl.css';
import { useCallback, useEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import {
  KORT_LAG, boundsOf, kortSkygger, kortStedEgenskaber, kortStedRaekker, samlKortSteder, stederIHjemomraadet,
  type KortLag, type KortSamling, type KortStedSamlet, type Periode,
} from '@daa/core';
import { KLYNGE_MAX_ZOOM, KLYNGE_RADIUS_PX, KORT_SKRIFTER, MINI_MAX_ZOOM, SKYGGE_ID, skyggeLag } from '@daa/map-style';
import { minitegnId, seglId } from '@daa/map-style/tegn';
import type { GeoPoint } from '../data/types';
import { T } from '../theme';
import { KortPynt } from './KortPynt';
import { KortStedBoks } from './KortStedBoks';
import { kortBoksPlacering, type BoksPlacering } from './kortBoksPlacering';
import { OVERBLIK_KLIKLAG, saetOverblik, tegnMaerker, tilfoejOverblik, tilfoejVaaben, VAABEN_KLYNGE, vaabenEgenskaber, type KortOverblik, type KortVaaben, type LoeftetSted } from './kortOverblik';
import { kortStedPopupTekst } from './kortPopupTekst';
import { kortValg } from './kortValg';
import { registrerSeglBilleder } from './kortSeglBilleder';
import { registrerTraeMoenster } from './traeMoenster';

const KORT_FORKLARING = 'Hult punkt = omtrentlig placering';
const KORT_FORKLARING_SKYGGE = 'Hult punkt = omtrentlig placering · skygge = et sted i området';
const OVERLAP = { 'icon-allow-overlap': true, 'text-allow-overlap': true, 'icon-ignore-placement': true } as const;
// Minitegnene står over det samlede segl og bærer samme stedsnøgle som seglet under dem, så et klik/hover på dem
// åbner samme sted.
const MINITEGN_LAGID = KORT_LAG.map((l) => `kort-minitegn-${l}`);
const KLIKLAG = ['kort-klynger', 'kort-steder', 'kort-graa', ...MINITEGN_LAGID];
const INGEN_VAABEN: readonly KortVaaben[] = [];
const INGEN_LOEFTEDE: readonly LoeftetSted[] = [];
const TOM: FeatureCollection = { type: 'FeatureCollection', features: [] };
// Minitegnene står i en række over det samlede segl, ét fast felt pr. lag.
const MINITEGN_OFFSET: Record<KortLag, [number, number]> = {
  foedsel: [-26, -26], vielse: [-13, -26], doed: [0, -26], begravelse: [13, -26], gods: [26, -26],
};

type AabenBoks = BoksPlacering & { sted: KortStedSamlet };

let advaretOmNoegle = false;
function advarHvisNoegleMangler(noegle: string | undefined): void {
  if (!import.meta.env.PROD || advaretOmNoegle || (noegle ?? '').trim() !== '') return;
  advaretOmNoegle = true;
  console.warn('VITE_PROTOMAPS_KEY mangler i dette build: kortene viser kun papirfladen uden kortdata.');
}

function stedFeature(s: KortStedSamlet, graa: boolean, visTal: boolean): Feature {
  // Egenskaberne kommer fra kernen (delt med mobil); navn/graa er nye felter, som lagene ikke læser.
  return { type: 'Feature', geometry: { type: 'Point', coordinates: [s.lon, s.lat] }, properties: kortStedEgenskaber(s, graa, visTal) };
}

const textFont = [...KORT_SKRIFTER.normal];
// Et tal på kortet er altid antal steder; hvor meget der er på ét sted, står i boksen (decisions.md 2027-01-02).
const klyngeTekst = (tallene: boolean): ExpressionSpecification | '' => (tallene ? ['to-string', ['get', 'point_count']] : '');

function tilfoejLag(map: maplibregl.Map, mode: 'mini' | 'explorer', tallene: boolean, faelles: boolean) {
  const klynger = mode === 'explorer';
  map.addSource('kort-steder', {
    type: 'geojson', data: TOM,
    // Ingen kildelinje for koordinaterne: Wikidata er CC0, og projektejeren vil ikke nævne den (4/12).
    cluster: klynger, clusterRadius: KLYNGE_RADIUS_PX, clusterMaxZoom: KLYNGE_MAX_ZOOM,
    ...(faelles ? { clusterProperties: VAABEN_KLYNGE } : {}),
  });
  map.addSource('kort-graa', { type: 'geojson', data: TOM, cluster: false });
  // Skyggen ligger under alle segllag (først tilføjet) og er ikke klikbar.
  map.addSource(SKYGGE_ID, { type: 'geojson', data: TOM, cluster: false });
  map.addLayer(skyggeLag(T.bordeaux));
  const billede: ExpressionSpecification = ['concat', 'segl-', ['get', 'art'], '-', ['get', 'variant']];
  map.addLayer({
    id: 'kort-graa', type: 'symbol', source: 'kort-graa',
    layout: { 'icon-image': billede, ...OVERLAP },
  });
  if (klynger) {
    map.addLayer({
      id: 'kort-klynger', type: 'symbol', source: 'kort-steder', filter: ['has', 'point_count'],
      layout: {
        'icon-image': seglId('samlet', 'fuld'), 'text-field': klyngeTekst(tallene),
        'text-size': 12, 'text-font': textFont, ...OVERLAP,
      },
      paint: { 'text-color': '#fff' },
    });
  }
  map.addLayer({
    id: 'kort-steder', type: 'symbol', source: 'kort-steder', filter: ['!', ['has', 'point_count']],
    layout: { 'icon-image': billede, ...OVERLAP },
  });
  for (const lag of KORT_LAG) {
    map.addLayer({
      id: `kort-minitegn-${lag}`, type: 'symbol', source: 'kort-steder',
      filter: ['all', ['==', ['get', 'art'], 'samlet'], ['get', `l_${lag}`]],
      layout: { 'icon-image': minitegnId(lag), 'icon-offset': MINITEGN_OFFSET[lag], ...OVERLAP },
    });
  }
  if (faelles) tilfoejOverblik(map, billede);
}

// Luft om stederne: fast på et stort kort, en andel af et lille. Uden mål (ikke lagt ud endnu) bruges det faste.
function luft(ramme: HTMLElement | null, bund = 0) {
  const h = ramme?.clientHeight ?? 0;
  const b = ramme?.clientWidth ?? 0;
  const hoejst = (px: number, andel: number, af: number) => (af ? Math.min(px, Math.round(af * andel)) : px);
  const side = hoejst(60, 0.12, b);
  return { top: hoejst(84, 0.35, h), bottom: hoejst(60, 0.1, h) + bund, left: side, right: side };
}

export function GeoMap({
  points, lag = KORT_LAG, periode, visUdenAar = true, visTal = true, mode = 'explorer', personNavn, fokusPersonId, onVaelgPerson, onVaelgGods, height, pynt,
  filtre, filtreAabne = false, onLukFiltre, tomTekst, fuldSkaerm = false, tilpasMaxZoom, onUdsnit, hjemomraadet, start = null,
  faelles = false, overblik = null, loeftede = INGEN_LOEFTEDE, onLandsdel, vaaben = INGEN_VAABEN, stedSlaegter, udsnit, hele,
}: {
  /** Linjefiltrerede punkter; lag og periode anvendes her via samlKortSteder. */
  points: GeoPoint[];
  lag?: readonly KortLag[];
  periode?: Periode | null;
  visUdenAar?: boolean;
  /** Klyngernes tal (slås altid fra i minikortet). */
  visTal?: boolean;
  mode?: 'mini' | 'explorer';
  /** Navn til boksen ved klik på et sted (null/udeladt → »Ukendt person«). */
  personNavn?: (personId: string) => string | null;
  /** Livsrejsen: personen, hvis side man står på. Et klik åbner altid boksen, og dennes egne begivenheder vises som tekst. */
  fokusPersonId?: string;
  /** Klik på et sted: er en af disse givet, åbner stedet en boks (eller går direkte, når stedet kun har én person- eller godsrække). */
  onVaelgPerson?: (personId: string) => void;
  onVaelgGods?: (estateId: string) => void;
  height?: number | string;
  /** Kortpynt (målestok, kompasrose, evt. kartouche). Ingen pynt uden prop. */
  pynt?: { kartouche?: string };
  /** Filterknapper i rammen (øverst til venstre); tegnes under stedboksen. */
  filtre?: ReactNode;
  /** Mens et filter er åbent, lukker ethvert kortklik kun filtrene (én ting åben ad gangen). */
  filtreAabne?: boolean;
  onLukFiltre?: () => void;
  /** Tekst inde på kortet, fx når lagvalget ikke levner nogen steder. */
  tomTekst?: string;
  /** Knap til fuld skærm for hele rammen (kun i explorer). */
  fuldSkaerm?: boolean;
  /** Loft for den automatiske tilpasning til punkterne (ikke for brugerens zoom); udeladt = minikortets loft i mini,
   *  15 i explorer. MapLightbox sætter minikortets loft, så det forstørrede kort åbner på landsdelsniveau (20/12). */
  tilpasMaxZoom?: number;
  /** Kaldes med [vest, syd, øst, nord] og zoom, når kortet er flyttet (listen under slægtens kort). */
  onUdsnit?: (bbox: [number, number, number, number], zoom: number) => void;
  /** Det fælles kort: lag til overblikket og våbnene oprettes. Læses kun, når kortet oprettes. */
  faelles?: boolean;
  /** Tal pr. landsdel og godserne først; null = alle steder på alle afstande. */
  overblik?: KortOverblik | null;
  /** Steder, der står for sig selv med navn og derfor ikke tæller med i klyngerne (kun det fælles kort). */
  loeftede?: readonly LoeftetSted[];
  onLandsdel?: (id: string) => void;
  /** Slægterne, hvis våben står ved stederne, og stedernes slægter (stedets nøgle → slug). */
  vaaben?: readonly KortVaaben[];
  stedSlaegter?: ReadonlyMap<string, readonly string[]>;
  /** Et nyt objekt flytter kortet dertil. `genskab`: bbox er et udsnit, læseren har haft, og vises uden ekstra luft. */
  udsnit?: { bbox: [number, number, number, number]; minZoom?: number; genskab?: boolean } | null;
  /** Kortet fylder siden (KortSide): ingen ramme, egne zoomknapper, plads i bunden og stedet i panelet i stedet for i en boks. */
  hele?: { bund?: ReactNode; bundHoejde: number; valgt: KortStedSamlet | null; onSted: (sted: KortStedSamlet) => void };
  /** true: tilpas til stederne i Danmark, Holsten og Skåne, hvis der er nogen. false: til alle steder, også dem uden
   *  årstal. Udeladt: til de daterede steder, og kun til dem uden årstal, når der ingen daterede er. */
  hjemomraadet?: boolean;
  /** Det udsnit, kortet begynder med, i stedet for alle steder. */
  start?: [number, number, number, number] | null;
}) {
  const containerRef = useRef<HTMLDivElement>(null);
  const mapRef = useRef<maplibregl.Map | null>(null);
  const callbacksRef = useRef({ onVaelgPerson, onVaelgGods, filtreAabne, onLukFiltre, fokusPersonId, onUdsnit, onLandsdel, hele });
  const saetVaabenRef = useRef<((v: readonly KortVaaben[]) => void) | null>(null);
  const vistVaaben = useRef<readonly KortVaaben[]>(INGEN_VAABEN);
  const rammeRef = useRef<HTMLDivElement>(null);
  // Var et filter åbent, da trykket begyndte? KortFiltre lukker sig selv på pointerdown, så MapLibres click (efter
  // pointerup) ville ellers se et allerede lukket filter og åbne sted/person.
  const aabneVedTryk = useRef(false);
  const [aaben, setAaben] = useState<AabenBoks | null>(null);
  const [fuld, setFuld] = useState(false);
  const periodeRef = useRef(periode);
  const tallRef = useRef(mode !== 'mini' && visTal);
  const popupRef = useRef<maplibregl.Popup | null>(null);
  const stedMapRef = useRef<Map<string, KortStedSamlet>>(new Map());
  const anvendRef = useRef<(() => void) | null>(null);
  // Sidste udsnit, kortet blev tilpasset til: lagskift og tal-skift må ikke kaste læseren tilbage til hele udsnittet.
  const tilpasRef = useRef<{ points: GeoPoint[]; periode: string; visUdenAar: boolean; hjemomraadet?: boolean } | null>(null);
  const tallene = mode !== 'mini' && visTal;
  const medFiltre = filtre != null;
  const bund = hele?.bundHoejde ?? 0;
  const samling: KortSamling = useMemo(
    () => samlKortSteder(points, { lag, periode, visUdenAar, medBegivenheder: true }),
    [points, lag, periode, visUdenAar],
  );
  // Ref-opdatering SKAL ske i en effect, ikke under render (react-hooks/refs).
  useEffect(() => {
    callbacksRef.current = { onVaelgPerson, onVaelgGods, filtreAabne, onLukFiltre, fokusPersonId, onUdsnit, onLandsdel, hele };
    periodeRef.current = periode; tallRef.current = tallene;
  });
  const lukBoks = useCallback(() => setAaben(null), []);
  const aabnBoks = useCallback((map: maplibregl.Map, sted: KortStedSamlet) => {
    const { x, y } = map.project([sted.lon, sted.lat]);
    setAaben({ sted, ...kortBoksPlacering(x, y, rammeRef.current?.clientWidth ?? 0, rammeRef.current?.clientHeight ?? 0) });
  }, []);
  // Én ting åben ad gangen: åbner et filter, lukker stedboksen.
  useEffect(() => { if (filtreAabne) setAaben(null); }, [filtreAabne]);

  // Kort oprettes ÉN gang pr. mount — data-opdateringer sker via separat effect.
  useEffect(() => {
    if (!containerRef.current) return;
    advarHvisNoegleMangler(import.meta.env.VITE_PROTOMAPS_KEY);
    const map = new maplibregl.Map({
      container: containerRef.current,
      ...kortValg(mode, import.meta.env.VITE_PROTOMAPS_KEY, location.origin),
      center: [10, 55.5], // Danmark/Holsten — slægtens kerneområde
      zoom: 5,
    });
    mapRef.current = map;
    let afmonteret = false;
    const ryddTrae = registrerTraeMoenster(map);
    if (mode === 'explorer' && !hele) map.addControl(new maplibregl.NavigationControl({ showCompass: false }), 'top-right');
    if (mode === 'explorer' && fuldSkaerm && rammeRef.current) {
      // Hele rammen (kort + filtre + pynt) går i fuld skærm; på iPhone falder MapLibre selv tilbage til CSS-fuldskærm.
      const fuldKontrol = new maplibregl.FullscreenControl({ container: rammeRef.current });
      fuldKontrol.on('fullscreenstart', () => setFuld(true));
      fuldKontrol.on('fullscreenend', () => setFuld(false));
      map.addControl(fuldKontrol, 'top-right');
    }
    // Fuld skærm og vinduesskift ændrer kortets størrelse: en åben boks står så forkert placeret.
    map.on('resize', () => setAaben(null));
    map.on('moveend', () => {
      if (!callbacksRef.current.onUdsnit) return;
      const b = map.getBounds();
      callbacksRef.current.onUdsnit([b.getWest(), b.getSouth(), b.getEast(), b.getNorth()], map.getZoom());
    });
    if (pynt) map.addControl(new maplibregl.ScaleControl({ unit: 'metric' }), 'bottom-right');

    // Hover-tekst: stedets navn (og antal ved flere). setText (ikke setHTML): navnene kommer fra databasen.
    const popup = new maplibregl.Popup({ closeButton: false, closeOnClick: false, offset: 10 });
    popupRef.current = popup;

    const kliklag = faelles ? [...KLIKLAG, ...OVERBLIK_KLIKLAG] : KLIKLAG;
    const tilfoejInteraktion = () => {
      // MapLibre giver det øverste hit først, så overlappende segl kun udløser ét klik.
      map.on('click', kliklag, (e) => {
        if (aabneVedTryk.current || callbacksRef.current.filtreAabne) { callbacksRef.current.onLukFiltre?.(); return; }
        const feature = e.features?.[0];
        if (!feature) return;
        const clusterId = feature.properties?.cluster_id;
        if (clusterId != null) {
          const source = map.getSource(feature.source) as maplibregl.GeoJSONSource;
          source.getClusterExpansionZoom(clusterId).then((zoom) => {
            map.easeTo({ center: (feature.geometry as Point).coordinates as [number, number], zoom });
          }).catch(() => {});
          return;
        }
        const sted = stedMapRef.current.get(feature.properties?.noegle);
        if (!sted) return;
        const { onVaelgPerson: vaelgPerson, onVaelgGods: vaelgGods } = callbacksRef.current;
        if (!vaelgPerson && !vaelgGods) return; // minikort og lightbox uden klik (godssidens minikort): ingen klik
        popup.remove();
        if (callbacksRef.current.hele) { callbacksRef.current.hele.onSted(sted); return; }
        // Med fokus (livsrejsen) åbner et klik altid boksen: genvejen ville sende læseren til siden, de står på.
        if (!callbacksRef.current.fokusPersonId) {
          const raekker = kortStedRaekker(sted, { navn: () => '' });
          // Præcis én person- eller godsrække: ingen boks, direkte til personen/godset. En vielse åbner boksen.
          if (raekker.length === 1 && raekker[0].art === 'person') { vaelgPerson?.(raekker[0].id); return; }
          if (raekker.length === 1 && raekker[0].art === 'gods') { vaelgGods?.(raekker[0].id); return; }
        }
        aabnBoks(map, sted);
      });
      // Klik på tomt kort lukker boksen (klik på et segl rammer sted-/klyngelaget og lader boksen være).
      const klikbare = mode === 'explorer' ? kliklag : kliklag.filter((l) => l !== 'kort-klynger');
      map.on('click', (e) => {
        // Dette er den sidste click-lytter: her nulstilles trykket (laglytteren har allerede set det).
        const varAabent = aabneVedTryk.current || callbacksRef.current.filtreAabne;
        aabneVedTryk.current = false;
        if (varAabent) { callbacksRef.current.onLukFiltre?.(); return; }
        if (map.queryRenderedFeatures(e.point, { layers: klikbare }).length === 0) setAaben(null);
      });
      map.on('movestart', () => setAaben(null));
      map.on('mouseenter', kliklag, () => { map.getCanvas().style.cursor = 'pointer'; });
      map.on('mouseleave', kliklag, () => {
        map.getCanvas().style.cursor = '';
        popup.remove();
      });
      // Hover følger det øverste segl og forsvinder, når musen rammer en klynge.
      map.on('mousemove', kliklag, (e) => {
        const feature = e.features?.[0];
        const sted = feature ? stedMapRef.current.get(feature.properties?.noegle) : undefined;
        if (!feature || !sted) {
          popup.remove();
          return;
        }
        popup.setLngLat((feature.geometry as Point).coordinates as [number, number])
          .setText(kortStedPopupTekst(sted, periodeRef.current, tallRef.current))
          .addTo(map);
      });
    };

    map.on('load', () => {
      // Lagene tilføjes først, når billederne er registreret (ellers kan MapLibre ikke finde ikonerne).
      registrerSeglBilleder(map).catch((err) => { console.warn('Kortets tegn kunne ikke indlæses', err); }).then(() => {
        if (afmonteret) return;
        tilfoejLag(map, mode, tallene, faelles);
        if (faelles) saetVaabenRef.current = tilfoejVaaben(map, 'kort-klynger');
        tilfoejInteraktion();
        anvendRef.current?.();
      });
    });

    if (mode === 'mini') {
      map.scrollZoom.disable(); map.dragPan.disable(); map.dragRotate.disable();
      map.doubleClickZoom.disable(); map.touchZoomRotate.disable();
    }

    return () => {
      afmonteret = true;
      ryddTrae(); popup.remove(); map.remove(); mapRef.current = null; popupRef.current = null; anvendRef.current = null; saetVaabenRef.current = null; vistVaaben.current = INGEN_VAABEN;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps -- kortet genskabes bevidst ikke ved mode-skift
  }, []);

  // Data-opdatering: separat fra opsætning, så en ny samling ikke genskaber hele kortet.
  useEffect(() => {
    const map = mapRef.current;
    if (!map) return;
    const anvend = () => {
      popupRef.current?.remove();
      setAaben(null); // nye data: stedet i boksen kan være væk eller ændret
      stedMapRef.current = new Map([...samling.steder, ...samling.graa].map((s) => [s.noegle, s]));
      const sted = map.getSource('kort-steder') as maplibregl.GeoJSONSource | undefined;
      const graa = map.getSource('kort-graa') as maplibregl.GeoJSONSource | undefined;
      const skygger = map.getSource(SKYGGE_ID) as maplibregl.GeoJSONSource | undefined;
      if (!sted || !graa || !skygger) return; // lagene er ikke tilføjet endnu; tilfoejLag-sporet kalder anvend bagefter
      // Klyngetallet er layout, ikke data: følg visTal også efter, at laget er oprettet.
      if (map.getLayer('kort-klynger')) map.setLayoutProperty('kort-klynger', 'text-field', klyngeTekst(tallene));
      const egne = new Set(loeftede.map((s) => s.noegle)); // har deres eget mærke
      const almindelige = samling.steder.filter((s) => !egne.has(s.noegle)).map((s) => stedFeature(s, false, tallene));
      if (saetVaabenRef.current) {
        for (const f of almindelige) Object.assign(f.properties!, vaabenEgenskaber(stedSlaegter?.get(f.properties!.noegle) ?? [], vaaben));
        if (vistVaaben.current !== vaaben) { vistVaaben.current = vaaben; saetVaabenRef.current(vaaben); }
        saetOverblik(map, overblik, almindelige);
      }
      sted.setData({ type: 'FeatureCollection', features: almindelige });
      graa.setData({ type: 'FeatureCollection', features: samling.graa.map((s) => stedFeature(s, true, tallene)) });
      skygger.setData({
        type: 'FeatureCollection',
        features: kortSkygger(samling.steder).map((k): Feature => ({
          type: 'Feature', geometry: { type: 'Point', coordinates: [k.lon, k.lat] }, properties: {},
        })),
      });
      const alle = hjemomraadet !== undefined ? [...samling.steder, ...samling.graa] : samling.steder.length ? samling.steder : samling.graa;
      const hjemme = hjemomraadet ? stederIHjemomraadet(alle) : [];
      const vist = hjemme.length ? hjemme : alle;
      const bounds = start && vist.length ? { minLon: start[0], minLat: start[1], maxLon: start[2], maxLat: start[3] } : boundsOf(vist.flatMap((s) => s.punkter));
      const periodeNoegle = periode ? `${periode.fra}-${periode.til}` : '';
      const sidste = tilpasRef.current;
      const skalTilpasses = !sidste || sidste.points !== points || sidste.periode !== periodeNoegle || sidste.visUdenAar !== visUdenAar || sidste.hjemomraadet !== hjemomraadet;
      if (bounds && skalTilpasses) {
        tilpasRef.current = { points, periode: periodeNoegle, visUdenAar, hjemomraadet };
        map.fitBounds(
          [[bounds.minLon, bounds.minLat], [bounds.maxLon, bounds.maxLat]],
          // Minikortet starter højst på landsdelsniveau (MINI_MAX_ZOOM, PE 20/12), så man ser, hvor i landet stedet ligger.
          // Med filterknapper i toppen skal det nordligste segl stå under dem; på et lavt kort må luften ikke tage pladsen.
          { padding: mode === 'mini' ? 36 : medFiltre ? luft(rammeRef.current, bund) : 60, maxZoom: tilpasMaxZoom ?? (mode === 'mini' ? MINI_MAX_ZOOM : 15), duration: 0 },
        );
      }
    };
    anvendRef.current = anvend;
    anvend();
  }, [samling, tallene, mode, points, periode, visUdenAar, tilpasMaxZoom, hjemomraadet, start, medFiltre, overblik, loeftede, vaaben, stedSlaegter, bund]);

  // Efter data, så et valgt udsnit vinder over den automatiske tilpasning.
  useEffect(() => {
    const map = mapRef.current;
    if (!map || !udsnit) return;
    const [v, s, o, n] = udsnit.bbox;
    const k = map.cameraForBounds([[v, s], [o, n]], { padding: udsnit.genskab ? 0 : luft(rammeRef.current, callbacksRef.current.hele?.bundHoejde), maxZoom: udsnit.genskab ? map.getMaxZoom() : 15 });
    if (k) map.jumpTo({ center: k.center, zoom: Math.max(k.zoom ?? 0, udsnit.minZoom ?? 0) });
  }, [udsnit]);

  // Landsdelenes tal og de løftede steder.
  useEffect(() => {
    const map = mapRef.current;
    if (!map || (!overblik && !loeftede.length)) return;
    return tegnMaerker(map, overblik, loeftede, (rammeRef.current?.clientWidth ?? 1000) < 500, (id) => callbacksRef.current.onLandsdel?.(id), (noegle) => {
      const s = stedMapRef.current.get(noegle);
      if (s) callbacksRef.current.hele?.onSted(s);
    });
  }, [overblik, loeftede]);

  // Ring om det sted, panelet fortæller om.
  const ringLon = hele?.valgt?.lon, ringLat = hele?.valgt?.lat;
  useEffect(() => {
    const map = mapRef.current;
    if (!map || ringLon == null || ringLat == null) return;
    const element = document.createElement('div');
    element.className = 'ks-ring';
    const ring = new maplibregl.Marker({ element }).setLngLat([ringLon, ringLat]).addTo(map);
    return () => { ring.remove(); };
  }, [ringLon, ringLat]);

  // Fast forklaring af de hule segl (PE 3/12, valg c): vises kun, når mindst ét vist sted er omtrentligt, og ikke i
  // minikortet (160 px, statisk), hvor teksten ville fylde mere end kortet kan bære. Også når et vist sted kun har en
  // skygge (en by eller et sogn med sikkert punkt, #627).
  const harSkygge = samling.steder.some((s) => s.skyggeM != null);
  const visForklaring = mode !== 'mini'
    && (harSkygge || [...samling.steder, ...samling.graa].some((s) => s.omtrentlig !== 'ingen'));

  return (
    <div
      ref={rammeRef}
      className={hele ? 'kort-ramme ks-hel' : 'kort-ramme'}
      // Capture på rammen kører før KortFiltres dokument-lytter og fanger altså filterets tilstand ved trykket.
      onPointerDownCapture={() => { aabneVedTryk.current = filtreAabne; }}
      // Escape med fokus på kortet lukker boksen (med fokus i boksen klarer den det selv); ikke et dokument-lyt.
      // preventDefault, så en omsluttende lightbox ikke lukker med; uden åben boks røres hændelsen ikke.
      onKeyDown={(e) => { if (e.key === 'Escape' && aaben) { e.preventDefault(); lukBoks(); } }}
      style={{
        position: 'relative',
        height: height ?? (mode === 'mini' ? 160 : '100%'),
        width: '100%',
        borderRadius: fuld || hele ? 0 : 14,
        overflow: 'hidden',
        ...(hele ? { '--ks-bund': `${bund}px` } : {}),
        border: fuld || hele ? 'none' : `1px solid ${T.line}`,
      }}
    >
      <div ref={containerRef} data-testid="kort-flade" style={{ position: 'absolute', inset: 0 }} />
      {pynt && <KortPynt kartouche={pynt.kartouche} underFiltre={filtre != null} />}
      {tomTekst && (
        <div
          data-testid="kort-tom"
          style={{
            position: 'absolute', left: '50%', top: '50%', transform: 'translate(-50%, -50%)', zIndex: 2,
            pointerEvents: 'none', background: '#f8f3e6', color: T.inkSecondary, fontFamily: T.serif,
            fontSize: 15, padding: '8px 14px', border: `1px solid ${T.line}`, borderRadius: 6, textAlign: 'center',
          }}
        >
          {tomTekst}
        </div>
      )}
      {filtre != null && (
        <div
          data-testid="kort-filtre"
          style={{
            position: 'absolute', left: hele ? 16 : 12, top: hele ? 14 : 12, bottom: bund + 12, right: hele ? 16 : 0, zIndex: hele ? 4 : 3, paddingRight: hele ? 0 : 52,
            display: 'flex', flexDirection: 'column', pointerEvents: 'none',
          }}
        >
          <div style={{ pointerEvents: 'auto', display: 'contents' }}>{filtre}</div>
        </div>
      )}
      {aaben && (
        <div style={{ position: 'absolute', left: aaben.venstre, top: aaben.top, bottom: aaben.bund, zIndex: 4 }}>
          <KortStedBoks
            key={aaben.sted.noegle} maxHoejde={aaben.maxHoejde} sted={aaben.sted} personNavn={personNavn} fokusPersonId={fokusPersonId} onVaelgPerson={onVaelgPerson} onVaelgGods={onVaelgGods} onLuk={lukBoks}
            fokusFallback={() => containerRef.current?.querySelector('canvas') ?? containerRef.current}
          />
        </div>
      )}
      {visForklaring && (
        <div
          data-testid="kort-forklaring"
          style={{
            position: 'absolute', left: hele ? 16 : 12, bottom: bund + 8, maxWidth: 'calc(100% - 130px)' /* plads til målestokken */, zIndex: 2, pointerEvents: 'none', // under filtrene (3) og stedboksen (4)
            background: 'rgba(248, 243, 230, 0.82)', color: T.inkSecondary, fontFamily: T.serif,
            fontSize: 11.5, lineHeight: 1.4, padding: '0 6px',
          }}
        >
          {harSkygge ? KORT_FORKLARING_SKYGGE : KORT_FORKLARING}
        </div>
      )}
      {hele && (
        <>
          <div className="ks-zoom">
            <button type="button" aria-label="Zoom ind" onClick={() => mapRef.current?.zoomIn()}>+</button>
            <button type="button" aria-label="Zoom ud" onClick={() => mapRef.current?.zoomOut()}>−</button>
            <button type="button" aria-label="Vis det hele" title="Vis det hele" onClick={() => { tilpasRef.current = null; anvendRef.current?.(); }}>
              <svg width="20" height="20" viewBox="0 0 20 20" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true"><path d="M2 7V2h5M13 2h5v5M18 13v5h-5M7 18H2v-5" /></svg>
            </button>
          </div>
          {hele.bund && <div className="ks-bund">{hele.bund}</div>}
        </>
      )}
    </div>
  );
}
