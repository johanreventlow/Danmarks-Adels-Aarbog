import { KORT_LAG, samlKortSteder } from '@daa/core';
import { useRouter } from 'expo-router';
import { useCallback, useDeferredValue, useEffect, useMemo, useRef, useState } from 'react';
import { FlatList, Keyboard, Pressable, StyleSheet, View } from 'react-native';
import { besiddelserVist } from '@/data/besiddelser';
import { linjerMedSlaegt, slaegtensBesiddelser, slaegtsmodel } from '@/data/slaegter';
import { iNaerheden, stederIUdsnit, type KortSted } from '@/data/kort';
import { filtreAktive, godsHoererTilLinjen, STANDARD_KORTFILTRE, type KortFiltre } from '@/data/kortFiltre';
import { kortSoeg, personensPunkter, type KortSoegeresultat } from '@/data/kortSoegning';
import { useKortData, useValgtSted } from '@/data/useKortData';
import { useMinPlacering } from '@/hooks/useMinPlacering';
import { useStore } from '@/store/useStore';
import { Colors, NavigationSize, Radius, Space } from '@/theme/tokens';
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
import { afstandOgRetning, StedIndholdHoved, StedIndholdVisning, StedRaekke } from './kort/StedIndholdVisning';
import { DANMARK_BBOX, KLYNGE_LOFT_ZOOM } from './kort/daaKortProtokol';

const [vest, syd, oest, nord] = DANMARK_BBOX;
const DANMARK_HJOERNER = [{ lat: syd, lon: vest }, { lat: nord, lon: oest }];
const PLACERINGSZOOM = 11;
const INGEN_SOEGNING = { art: 'tom' } as const;
type Soegning = typeof INGEN_SOEGNING | { art: 'tekst'; q: string } | { art: 'person' | 'gods'; id: string };

function erIDanmarksUdsnit({ lat, lon }: { lat: number; lon: number }) {
  return lat >= syd && lat <= nord && lon >= vest && lon <= oest;
}

// Som webbens OverviewMapView: lag slået fra forklarer det tomme kort, medmindre kortet også er tomt med alle lag.
function tomTekst({ lag, periode, linje }: KortFiltre, tomMedAlleLag: boolean) {
  if (lag.length < KORT_LAG.length && !tomMedAlleLag) return 'Ingen steder med de valgte lag.';
  return `Ingen steder kortlagt${periode ? ' i den valgte periode' : ' endnu'}${linje ? ' for denne linje' : ''}.`;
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
  // På en slægts side kun dens egne linjer; på det fælles kort alle, med slægten nævnt.
  const linjer = useMemo(() => (!model ? [] : slug ? slaegtsmodel(model, slaegter, slug).lineage?.list ?? []
    : linjerMedSlaegt(model.lineage?.list ?? [], slaegter)), [model, slaegter, slug]);
  const aux = useStore((s) => s.aux);
  const geo = useStore((s) => s.geo);
  const [filtre, saetFiltre] = useState<KortFiltre>(STANDARD_KORTFILTRE);
  const { periode, visUdenAar } = filtre;
  const [soegning, saetSoegning] = useState<Soegning>(INGEN_SOEGNING);
  const fokusPerson = soegning.art === 'person' ? soegning.id : null;
  const { status, steder, indhold, genhent, fokus, spaend, antalUdenAar, lagtal, tomMedAlleLag } = useKortData({ filtre, fokusPerson, slug });
  const q = soegning.art === 'tekst' ? soegning.q : '';
  const harSoegetekst = q.trim().length > 0;
  const udskudtQ = useDeferredValue(q);
  const godser = useMemo(() => slug ? slaegtensBesiddelser(besiddelserVist(aux?.estateList ?? [], model), model, slaegter, slug)
    : besiddelserVist(aux?.estateList ?? [], model), [aux, model, slaegter, slug]);
  // Under et linjefilter er linjens godser dem, hvor mindst én synlig ejer hører til linjen (som på kortet).
  const linjensGodser = useMemo(() => filtre.linje === null || !model ? godser
    : godser.filter(({ ejerIds }) => godsHoererTilLinjen(ejerIds, model, filtre.linje!)), [filtre.linje, godser, model]);
  const soegeGods = soegning.art === 'gods' ? godser.find(({ id }) => id === soegning.id) : undefined;
  const resultater = useMemo(() => status === 'klar' && model && harSoegetekst && udskudtQ.trim()
    ? kortSoeg(udskudtQ, model, geo, filtre.lag.includes('gods') ? linjensGodser : [], steder, filtre.linje, { periode, visUdenAar })
    : null, [status, model, harSoegetekst, udskudtQ, geo, filtre.lag, filtre.linje, linjensGodser, steder, periode, visUdenAar]);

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
  const [valgt, vaelg] = useValgtSted(steder);
  const [klynge, saetKlynge] = useState<string[] | null>(null);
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
  const tilpasNoegle = fokus && steder.length > 0 ? `${fokus.personId}|${steder.map(({ noegle }) => noegle).join(',')}` : null;
  const ventendeTilpasning = useRef<string | null>(null);
  useEffect(() => { ventendeTilpasning.current = tilpasNoegle; }, [tilpasNoegle]);
  useEffect(() => {
    if (!tilpasNoegle || ventendeTilpasning.current !== tilpasNoegle) return;
    if (hoejde === 'hel' || paddingHoejde !== hoejde) return;
    ventendeTilpasning.current = null;
    kort.current?.visUdsnit(steder, bundPadding);
  }, [bundPadding, hoejde, paddingHoejde, steder, tilpasNoegle]);

  const rydValg = useCallback(() => {
    vaelg(null);
    saetKlynge(null);
  }, [vaelg]);

  function lukValg() {
    rydValg();
    saetHoejde(fokus ? 'halv' : q.trim() ? 'hel' : 'lille');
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
    void find();
  }

  function visDanmark() {
    kort.current?.visUdsnit(DANMARK_HJOERNER);
    saetBbox(DANMARK_BBOX);
    saetVisNaerhed(false);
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
    if (hoejde === 'lille' || hoejde === 'skjult') return false;
    skiftHoejde('lille');
    return true;
  }, [erKlynge, hoejde, rydSoegning, rydValg, skiftHoejde, soegning, valgt]);

  const valgtSted = valgt === null ? undefined : stederVedNoegle.get(valgt);
  const valgtIndhold = valgt === null ? null : indhold(valgt);

  function aabnSted(sted: KortSted) {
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

  function aabnFokusPerson(id: string) {
    if (!model?.byId[id]) return;
    Keyboard.dismiss();
    kamera.current.placering = 'faerdig';
    rydValg();
    saetSoegning({ art: 'person', id });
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
            onPerson={(id) => router.push(`/person/${id}`)}
            onGods={(id) => router.push(`/besiddelse/${id}`)}
            onSted={aabnStedFraListe}
          />
        ),
      };
    }
    if (!erKlynge && fokus) {
      const { navn, personId } = fokus;
      const stedtal = `${steder.length} ${steder.length === 1 ? 'sted' : 'steder'}`;
      const skjulteSteder = steder.length === 0 && filtreAktive(filtre) > 0 && model && aux && (() => {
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
            ListHeaderComponent={<Serif accessibilityRole="header">{`${navn} · ${stedtal}`}</Serif>}
            ListEmptyComponent={(
              <>
                <Body>{skjulteSteder ? skjulteStederTekst(filtre, tomMedAlleLag)
                  :`Ingen kortlagte steder registreret for ${navn}`}</Body>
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
          <KortSoegeresultater resultater={resultater} onPerson={aabnFokusPerson}
            onSted={aabnStedFraListe} onGods={vaelgSoegeGods} />
        ),
      };
    }

    const visNaerListe = !erKlynge && naerhedsListe !== null;
    const afstande = new Map(naerhedsListe?.map((naer) => [
      naer.sted.noegle, afstandOgRetning(naer, afstandsPlacering?.noejagtighedM ?? null),
    ]));
    const listeSteder = erKlynge ? stederIKlynge : naerhedsListe?.map(({ sted }) => sted) ?? udsnit.steder;
    const listeHoved = (
      <View style={styles.listeOverskrift}>
        <Kicker accessibilityRole="header">{erKlynge ? 'Steder i klyngen' : visNaerListe ? 'I nærheden' : 'Steder i udsnittet'}</Kicker>
        {erKlynge && <ArkKnap tekst="×" etiket="Luk klyngens steder" onTryk={lukValg} />}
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

    return {
      hoved: listeHoved,
      indhold: (
        <FlatList
          key={erKlynge ? 'klynge' : visNaerListe ? 'naerhed' : 'udsnit'}
          data={listeSteder}
          scrollEnabled={arkKanRulle(hoejde)}
          keyboardShouldPersistTaps="handled"
          keyExtractor={(sted) => sted.noegle}
          ListHeaderComponent={listeHjaelp}
          renderItem={({ item }) => <StedRaekke sted={item}
            afstand={visNaerListe ? afstande.get(item.noegle) : undefined} onTryk={aabnStedFraListe} />}
          ListFooterComponent={!erKlynge && !visNaerListe && udsnit.flere
            ? <Body color={Colors.inkMuted}>Zoom ind for at se flere</Body> : undefined}
          contentContainerStyle={styles.liste}
        />
      ),
    };
  }

  const { hoved, indhold: arkIndhold } = visArkIndhold();
  const offline = status === 'offline';
  // Fortæl, hvad linjefilteret har gjort: linjens personers steder og de godser, linjen ejede.
  const valgtLinje = filtre.linje === null ? undefined
    : linjer.find(({ linje }) => linje === filtre.linje);
  const filterNavne = [
    valgtLinje && linjeNavn(valgtLinje),
    filtre.periode && `${filtre.periode.fra}–${filtre.periode.til}`,
  ].filter(Boolean);
  const filterForklaring = filterNavne.length > 0 && status === 'klar' ? (() => {
    const antalGodser = steder.filter(({ slags }) => slags === 'gods').length;
    const stedtal = `${steder.length} ${steder.length === 1 ? 'sted' : 'steder'}`;
    const godstal = antalGodser > 0 ? `, heraf ${antalGodser} ${antalGodser === 1 ? 'gods' : 'godser'}` : '';
    return `${filterNavne.join(' · ')} · ${stedtal}${godstal}`;
  })() : null;
  const arkHoved = valgtSted && valgtIndhold ? hoved : (
    <View key={String(identitet)}>
      <KortSoegefelt vaerdi={fokus?.navn ?? soegeGods?.navn ?? q}
        kanRydde={!!(q || fokus || soegeGods)} onFokus={soegeFokus}
        onTekst={(tekst) => saetSoegning({ art: 'tekst', q: tekst })}
        onRyd={() => { rydSoegning(); saetHoejde('lille'); }} />
      <KortPiller filtre={filtre} linjer={linjer} spaend={spaend} antalUdenAar={antalUdenAar} lagtal={lagtal} onFiltre={saetFiltre} />
      {filterForklaring && (
        <Body size={13} color={Colors.inkMuted} accessibilityLiveRegion="polite" style={styles.linjeForklaring}>
          {filterForklaring}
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
        {hoejde !== 'hel' && (
          <KortKnapper fane={fane} onTilbage={() => router.back()}
            onFind={findHer} finder={finder} bundPadding={bundPadding} />
        )}
        <KortArk hoejde={hoejde} onHoejde={skiftHoejde} onFastHoejdePx={meldBundPadding} onTilbage={onTilbage} hoved={<><UfuldstaendigBesked />{arkHoved}</>}>
          {arkIndhold}
        </KortArk>
      </View>
    </TastaturRamme>
  );
}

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
  linjeForklaring: { paddingBottom: Space[1] },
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
