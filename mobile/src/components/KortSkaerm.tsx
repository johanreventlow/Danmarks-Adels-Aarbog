import { useRouter } from 'expo-router';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { FlatList, Pressable, StyleSheet, View } from 'react-native';
import { iNaerheden, stederIUdsnit, stedsnoegle, type KortSted } from '@/data/kort';
import { useKortData, useValgtSted } from '@/data/useKortData';
import { useMinPlacering } from '@/hooks/useMinPlacering';
import { useStore } from '@/store/useStore';
import { Colors, NavigationSize, Radius, Space } from '@/theme/tokens';
import { Body, BtnLabel, Kicker } from './Typography';
import { DaaKort, type DaaKortRef } from './kort/DaaKort';
import { KortArk, type ArkHoejde } from './kort/KortArk';
import { KortKnapper } from './kort/KortKnapper';
import { afstandOgRetning, StedIndholdHoved, StedIndholdVisning, StedRaekke } from './kort/StedIndholdVisning';
import { DANMARK_BBOX, KLYNGE_LOFT_ZOOM } from './kort/daaKortProtokol';

const [vest, syd, oest, nord] = DANMARK_BBOX;
const DANMARK_HJOERNER: KortSted[] = [{ lat: syd, lon: vest }, { lat: nord, lon: oest }].map((p) => ({
  ...p, noegle: stedsnoegle(p), navn: '', slags: 'sted', antal: 0, omtrentlig: 'ingen',
}));
const PLACERINGSZOOM = 11;

function erIDanmarksUdsnit({ lat, lon }: { lat: number; lon: number }) {
  return lat >= syd && lat <= nord && lon >= vest && lon <= oest;
}

export default function KortSkaerm({ fane = false }: { fane?: boolean }) {
  const router = useRouter();
  const kort = useRef<DaaKortRef>(null);
  const zoom = useRef(0);
  const { status, steder, indhold, genhent } = useKortData();
  const { placering, harTilladelse, find } = useMinPlacering();
  const identitet = useStore((s) => s.modelIdentitet);

  const [hoejde, saetHoejde] = useState<ArkHoejde>('lille');
  const [bundPadding, saetBundPadding] = useState(0);
  const [bbox, saetBbox] = useState(DANMARK_BBOX);
  const [visNaerhed, saetVisNaerhed] = useState(fane);
  const [valgt, vaelg] = useValgtSted(steder);
  const [klynge, saetKlynge] = useState<string[] | null>(null);
  const [sidsteIdentitet, saetSidsteIdentitet] = useState(identitet);
  if (sidsteIdentitet !== identitet) {
    saetSidsteIdentitet(identitet);
    vaelg(null);
    saetKlynge(null);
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

  const rydValg = useCallback(() => {
    vaelg(null);
    saetKlynge(null);
    saetHoejde((aktuel) => aktuel === 'skjult' ? aktuel : 'lille');
  }, [vaelg]);

  function findHer() {
    kamera.current.placering = 'manuel';
    rydValg();
    saetVisNaerhed(true);
    void find();
  }

  function visDanmark() {
    kort.current?.visUdsnit(DANMARK_HJOERNER);
    saetBbox(DANMARK_BBOX);
    saetVisNaerhed(false);
  }

  const stederIKlynge = useMemo(() => klynge ? steder.filter(({ noegle }) => klynge.includes(noegle)) : [], [klynge, steder]);
  const onTilbage = useCallback(() => {
    if (valgt === null && stederIKlynge.length === 0) return false;
    rydValg();
    return true;
  }, [rydValg, stederIKlynge.length, valgt]);

  const stederVedNoegle = useMemo(() => new Map(steder.map((sted) => [sted.noegle, sted])), [steder]);
  const valgtSted = valgt === null ? undefined : stederVedNoegle.get(valgt);
  const valgtIndhold = valgt === null ? null : indhold(valgt);

  function aabnSted(sted: KortSted) {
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
    kamera.current.placering = 'faerdig';
    vaelg(null);
    saetKlynge(aktuelle);
    saetHoejde('halv');
  }

  const naerhedsListe = useMemo(() => visNaerhed && afstandsPlacering
    ? iNaerheden(steder, afstandsPlacering) : null, [afstandsPlacering, steder, visNaerhed]);
  const udsnit = useMemo(() => stederIUdsnit(steder, bbox), [steder, bbox]);
  const andreSteder = useMemo(() => valgtSted && hoejde === 'hel'
    ? iNaerheden(steder.filter((sted) => sted !== valgtSted), { ...valgtSted, noejagtighedM: null }, { radiusKm: 10 })
    : [], [hoejde, steder, valgtSted]);

  const finder = placering.tilstand === 'spoerger';
  const placeringsHjaelp = placering.tilstand === 'afvist' ? 'Giv adgang til din placering i Indstillinger.'
    : placering.tilstand === 'slaaetFra' ? 'Slå placeringstjenester til i Indstillinger.'
    : null;

  function visArkIndhold() {
    if (status !== 'klar') {
      return { indhold: (
        <View>
          <Body accessibilityLiveRegion="polite">
            {status === 'henter' ? 'Henter steder…' : status === 'fejl' ? 'Kunne ikke hente steder' : 'Kortet kræver internet'}
          </Body>
          {status === 'fejl' && <ArkKnap tekst="Prøv igen" onTryk={genhent} />}
        </View>
      ) };
    }
    if (valgtSted && valgtIndhold) {
      const afstand = afstandsPlacering
        ? iNaerheden([valgtSted], afstandsPlacering, { radiusKm: Infinity })[0]
        : undefined;
      return {
        hoved: <StedIndholdHoved overskrift={valgtIndhold.overskrift} onLuk={rydValg} />,
        indhold: (
          <StedIndholdVisning
            key={valgtSted.noegle}
            sted={valgtSted}
            indhold={valgtIndhold}
            hoejde={hoejde}
            afstand={afstand && afstandOgRetning(afstand, afstandsPlacering?.noejagtighedM ?? null)}
            andreSteder={andreSteder}
            laesIndhold={indhold}
            onPerson={(id) => router.push(`/person/${id}`)}
            onGods={(id) => router.push(`/besiddelse/${id}`)}
            onSted={aabnStedFraListe}
          />
        ),
      };
    }

    const erKlynge = stederIKlynge.length > 0;
    const visNaerListe = !erKlynge && naerhedsListe !== null;
    const afstande = new Map(naerhedsListe?.map((naer) => [
      naer.sted.noegle, afstandOgRetning(naer, afstandsPlacering?.noejagtighedM ?? null),
    ]));
    const listeSteder = erKlynge ? stederIKlynge : naerhedsListe?.map(({ sted }) => sted) ?? udsnit.steder;
    const listeHoved = (
      <View style={styles.listeOverskrift}>
        <Kicker accessibilityRole="header">{erKlynge ? 'Steder i klyngen' : visNaerListe ? 'I nærheden' : 'Steder i udsnittet'}</Kicker>
        {erKlynge && <ArkKnap tekst="×" etiket="Luk klyngens steder" onTryk={rydValg} />}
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
          </>
        )}
        {visNaerListe && listeSteder.length === 0 && (
          <>
            <Body>Ingen steder fra Aarbogen inden for 50 km</Body>
            <ArkKnap tekst="Vis Danmark" onTryk={visDanmark} />
          </>
        )}
      </>
    );

    return {
      hoved: listeHoved,
      indhold: (
        <FlatList
          key={erKlynge ? 'klynge' : visNaerListe ? 'naerhed' : 'udsnit'}
          data={listeSteder}
          keyExtractor={(sted) => sted.noegle}
          ListHeaderComponent={listeHjaelp}
          renderItem={({ item }) => <StedRaekke sted={item} antalPersoner={indhold(item.noegle)?.antalPersoner ?? 0}
            afstand={visNaerListe ? afstande.get(item.noegle) : undefined} onTryk={aabnStedFraListe} />}
          ListFooterComponent={!erKlynge && !visNaerListe && udsnit.flere
            ? <Body color={Colors.inkMuted}>Zoom ind for at se flere</Body> : null}
          contentContainerStyle={styles.liste}
        />
      ),
    };
  }

  const { hoved, indhold: arkIndhold } = visArkIndhold();
  const offline = status === 'offline';
  return (
    <View style={styles.rod}>
      <View style={styles.kort} accessibilityElementsHidden={offline}
        importantForAccessibility={offline ? 'no-hide-descendants' : 'auto'}>
        <DaaKort
          ref={kort}
          steder={steder}
          valgt={valgt}
          minPlacering={minPlacering}
          bundPadding={bundPadding}
          onStedTryk={aabnStedFraKort}
          onKlyngeTryk={aabnKlynge}
          onUdsnitAendret={(nytBbox, nytZoom, bruger) => {
            if (bruger && kamera.current.placering === 'start') kamera.current.placering = 'faerdig';
            zoom.current = nytZoom;
            saetBbox(nytBbox);
          }}
        />
      </View>
      {offline && <View style={[StyleSheet.absoluteFill, styles.offline]} />}
      {hoejde !== 'hel' && <KortKnapper fane={fane} onFind={findHer} finder={finder} bundPadding={bundPadding} />}
      <KortArk hoejde={hoejde} onHoejde={saetHoejde} onFastHoejdePx={saetBundPadding} onTilbage={onTilbage} hoved={hoved}>
        {arkIndhold}
      </KortArk>
    </View>
  );
}

function ArkKnap({ tekst, etiket = tekst, onTryk, deaktiveret = false }: {
  tekst: string;
  etiket?: string;
  onTryk(): void;
  deaktiveret?: boolean;
}) {
  return (
    <Pressable accessibilityRole="button" accessibilityLabel={etiket} accessibilityState={{ disabled: deaktiveret }}
      disabled={deaktiveret} onPress={onTryk} style={styles.arkKnap}>
      <BtnLabel color={Colors.bordeaux}>{tekst}</BtnLabel>
    </Pressable>
  );
}

const styles = StyleSheet.create({
  rod: { flex: 1, backgroundColor: Colors.surfaceGround },
  kort: { flex: 1 },
  offline: { backgroundColor: Colors.surfaceGround },
  liste: { paddingBottom: Space[3] },
  listeOverskrift: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', paddingVertical: Space[1] },
  arkKnap: {
    alignSelf: 'flex-start', alignItems: 'center', justifyContent: 'center',
    minWidth: NavigationSize.pressTarget, minHeight: NavigationSize.pressTarget,
    paddingHorizontal: Space[2], borderRadius: Radius.field, backgroundColor: Colors.surfaceGround,
  },
});
