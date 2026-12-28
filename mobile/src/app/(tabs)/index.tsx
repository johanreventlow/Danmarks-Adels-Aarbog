// Hjem — årbogens hoved, Dine slægter og den doserede strøm fra @daa/feed.
import { Image } from 'expo-image';
import { useRouter } from 'expo-router';
import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react';
import {
  AppState, FlatList, type ListRenderItem, Pressable, RefreshControl, ScrollView, StyleSheet, View,
  type ListViewToken,
} from 'react-native';
import { SignedImage } from '../../components/SignedImage';
import { CrestRing } from '../../components/CrestRing';
import { IkkeUdgivet } from '../../components/IkkeUdgivet';
import { LoadGate } from '../../components/LoadGate';
import { Rise } from '../../components/Rise';
import { useAabnSlaegtArk } from '../../components/SlaegtArk';
import { slaegtEtiket, SlaegtsNavn } from '../../components/SlaegtsNavn';
import { TabTopBar } from '../../components/TabTopBar';
import { FeedCardView } from '../../components/feed/FeedCardView';
import { BtnLabel, Kicker, Serif } from '../../components/Typography';
import {
  bookmarkPersonId, type FeedCard, type FeedStream,
} from '@daa/feed';
import { useAarbogFeedgrundlag } from '../../data/aarbog';
import { useSlaegtsVaaben } from '../../data/vaaben';
import { STANDARD_SLAEGT, type Slaegt } from '../../data/slaegter';
import { epochDay, newSeed, todayISO } from '../../lib/feedSession';
import { beholdGyldige, FEED_FOERSTE_UDDELING_FRIST_MS, foersteUddeling, frisktKortgrundlag, genoptag, naesteSide } from '../../lib/feedUddeling';
import { createSeenStore, toSeenWeights } from '../../lib/seenCards';
import { useFaellesBogmaerker } from '../../navigation/BogmaerkerProvider';
import { appStartMs, selectDitFokus, selectMeId, useStore } from '../../store/useStore';
import { Border, Colors, Fonts, HomeSize, NavigationSize, Radius, Space, Type } from '../../theme/tokens';

const AARBOGEN = 'Danmarks Adels Aarbog';
const DAF_LOGO = require('../../../assets/daf-logo.png');
const PAGE_SIZE = 12;
// Kort af disse kinds er positionslåst (slaegt) eller rent talbaseret uden
// egen identitet (samle) — registreres ikke i set-hukommelsen (spec §5.3).
const SEEN_EXCLUDED_KINDS = new Set<FeedCard['kind']>(['slaegt', 'samle']);

let foersteKortLogget = false; // én målelinje pr. appproces

export default function HomeScreen() {
  const router = useRouter();
  const { harModel, biosStatus, loadEpoch, fornyetEpoch, bygFeed, personTilKort, vaabenTilSlug } = useAarbogFeedgrundlag();
  const meId = useStore(selectMeId);
  // Forsiden følger kun Dit stamtræ, aldrig slægtens stamtræ.
  const focusId = useStore(selectDitFokus);
  const session = useStore((s) => s.session);
  const [showBrand, setShowBrand] = useState(false);

  const bookmarkOwnerId = session?.user?.id ?? null;
  const {
    has, toggle, canSave, ready: bookmarksReady,
    hydrationVersion: bookmarkHydrationVersion, ids: bookmarkedIdSet,
  } = useFaellesBogmaerker();
  const saveOrPrompt = useCallback(
    (id: string) => { if (canSave) toggle(id); else router.push('/min-side'); },
    [canSave, toggle, router],
  );

  // Bogmærke-id'er indgår som et FASTFROSSET SNAPSHOT (§4.1's "personal"-vægt), ikke en
  // live-reaktiv værdi: en stream må ALDRIG genopbygges bare fordi brugeren toggler et
  // bogmærke midt i scroll — det ville omordne resten af strømmen. Snapshottet
  // opdateres kun ved afsluttet repository-/kanon-map-hydrering eller når et NYT seed
  // vælges eksplicit (pull-to-refresh, se handleRefresh).
  const [bookmarkedSnapshot, setBookmarkedSnapshot] = useState<{
    ownerId: string | null;
    hydrationVersion: number;
    ids: string[];
  } | null>(null);
  const bookmarkSnapshotReady = bookmarksReady
    && bookmarkedSnapshot?.ownerId === bookmarkOwnerId
    && bookmarkedSnapshot.hydrationVersion === bookmarkHydrationVersion;
  useEffect(() => {
    if (!bookmarksReady) return;
    // eslint-disable-next-line react-hooks/set-state-in-effect -- frys ét hydreret snapshot pr. bruger
    setBookmarkedSnapshot((prev) => (
      prev?.ownerId === bookmarkOwnerId && prev.hydrationVersion === bookmarkHydrationVersion
        ? prev
        : {
            ownerId: bookmarkOwnerId,
            hydrationVersion: bookmarkHydrationVersion,
            ids: [...bookmarkedIdSet],
          }
    ));
  }, [bookmarksReady, bookmarkOwnerId, bookmarkHydrationVersion, bookmarkedIdSet]);

  // Set-hukommelse: hentes ÉN gang ved mount og fryses for hele skærmens levetid (spec
  // §5.3) — også på tværs af senere reseeds (pull-to-refresh). null = endnu ikke hydreret.
  const [seenWeights, setSeenWeights] = useState<Record<string, number> | null>(null);
  const seenStoreRef = useRef(createSeenStore());
  useEffect(() => {
    let alive = true;
    void seenStoreRef.current.load().then((seen) => {
      if (alive) setSeenWeights(toSeenWeights(seen, epochDay()));
    });
    return () => { alive = false; };
  }, []);

  // Seed + dagsdato: dagsdatoen hentes ét sted (injicerbar via feedSession.ts); seedet er
  // sessions-lokalt og skifter kun ved mount eller eksplicit pull-to-refresh (§5.2).
  const [today, setToday] = useState(() => todayISO());
  const [seed, setSeed] = useState(() => newSeed(today));
  const [refreshing, setRefreshing] = useState(false);
  // Har appen ligget åben natten over, skal »På denne dag« følge med, når den kommer frem igen (#820, lav 6).
  // Skiftet deler nye kort ud, så det sker kun øverst; er læseren midt i listen, venter det, til toppen er nået igen.
  const oeverst = useRef(true);
  const foelgDagen = useCallback(() => {
    const nu = todayISO();
    if (nu === today || !oeverst.current) return;
    setToday(nu);
    setSeed(newSeed(nu));
  }, [today]);
  useEffect(() => {
    const sub = AppState.addEventListener('change', (tilstand) => { if (tilstand === 'active') foelgDagen(); });
    return () => sub.remove();
  }, [foelgDagen]);

  // Første uddeling venter højst FEED_FOERSTE_UDDELING_FRIST_MS på biografierne (spejl af web bfef23bb): de tager
  // ~10 s i prod efter modellen, og læseren må ikke stirre på en tom forside så længe. Fristen regnes fra, at
  // bio-hentningen starter (biosStatus 'loading'), ikke fra modellen — dens identitet skifter, når biografierne
  // stemples ind. Den nulstilles ikke: efter første uddeling genoptages strømmen alligevel (se nedenfor).
  const alleAfgjort = biosStatus === 'komplet' || biosStatus === 'delvis' || biosStatus === 'fejl';
  // Fristen hører til én indlæsning: efter »Prøv igen« (ny loadEpoch) gælder en ny frist.
  const [fristUdloebetEpoch, setFristUdloebetEpoch] = useState<number | null>(null);
  const fristUdloebet = fristUdloebetEpoch === loadEpoch;
  useEffect(() => {
    if (biosStatus !== 'loading') return;
    const epoch = loadEpoch;
    const t = setTimeout(() => setFristUdloebetEpoch(epoch), FEED_FOERSTE_UDDELING_FRIST_MS);
    return () => clearTimeout(t);
  }, [biosStatus, loadEpoch]);

  // streamRef holder DEN strøm, der doseres fra. FeedStream.next() MUTERER cursoren, så strømmen er en ref, ikke en
  // afledt værdi. Nyt seed (pull-to-refresh) eller ny bogmærke-ejer = ny strøm fra toppen; enhver anden ændring i
  // input (biografierne kommer, pins, fokus, bogmærke-hydrering) genopbygger med SAMME seed og genoptager efter de
  // viste kort — kortene under læserens finger nulstilles aldrig midt i scroll.
  const streamRef = useRef<FeedStream | null>(null);
  const streamNoegleRef = useRef<string | null>(null);
  const streamFornyetEpochRef = useRef(fornyetEpoch);
  const shownRef = useRef<readonly FeedCard[]>([]);
  const [shown, setShown] = useState<readonly FeedCard[]>([]);
  const [done, setDone] = useState(false);
  const appendingRef = useRef(false);
  const [appending, setAppending] = useState(false);

  // Modellen ryddes ved logout/brugerskift (review 37 M5): de viste kort hører til den forrige models personer (evt.
  // redaktørens levende) og må ikke stå, til den nye model har biografier nok til en uddeling.
  useEffect(() => {
    if (harModel) return;
    streamRef.current = null;
    streamNoegleRef.current = null;
    shownRef.current = [];
    // eslint-disable-next-line react-hooks/set-state-in-effect -- ryd de viste kort sammen med den eksterne strøm
    setShown([]);
    setDone(false);
  }, [harModel]);

  // Fjern tilbagekaldte kort ved epokeskiftet, også hvis bogmærkesnapshottet endnu ikke er klar til genoptagelse.
  useLayoutEffect(() => {
    if (streamRef.current === null || streamFornyetEpochRef.current === fornyetEpoch) return;
    if (shownRef.current.length > 0) {
      const grundlag = frisktKortgrundlag(useStore.getState());
      const beholdt = beholdGyldige(shownRef.current, grundlag, grundlag.bioTom);
      if (beholdt !== shownRef.current) {
        shownRef.current = beholdt;
        setShown(beholdt);
      }
    }
    setDone(false);
  }, [fornyetEpoch]);

  useEffect(() => {
    if (!harModel || seenWeights === null || !bookmarkSnapshotReady || !bookmarkedSnapshot) return;
    // Intet at uddele endnu: stop en evt. pull-to-refresh-spinner; de viste kort bliver stående (review fund 2).
    // eslint-disable-next-line react-hooks/set-state-in-effect -- synkronisering med den eksterne strøm, som nedenfor
    if (!alleAfgjort && !fristUdloebet) { setRefreshing(false); return; }
    const feed = bygFeed({
      seed, todayISO: today, meId, focusId,
      bookmarkedIds: bookmarkedSnapshot.ids,
      seenWeights,
    });
    if (!feed) return;
    const { stream: built } = feed;
    // loadEpoch i nøglen: en ny indlæsning (fx efter log-ud) starter forfra, så den gamle models kort
    // ikke bliver hængende i det levende feed (review fund 1). Biografierne skifter ikke epoken og genoptager blot.
    const noegle = `${seed}|${bookmarkedSnapshot.ownerId ?? ''}|${loadEpoch}`;
    if (streamRef.current === null || streamNoegleRef.current !== noegle) {
      // Uden biografier kvalificerer få personer sig til forsiden; finder fristen ingen egentlige blade, ventes der
      // på biografierne i stedet for at låse en tom strøm fast (web 79c0adc0).
      const first = foersteUddeling(built, PAGE_SIZE, alleAfgjort);
      if (first === null) { setRefreshing(false); return; }
      streamRef.current = built;
      streamNoegleRef.current = noegle;
      shownRef.current = first;
    } else {
      const r = genoptag(built, shownRef.current, PAGE_SIZE, alleAfgjort, streamRef.current.done());
      streamRef.current = r.stream;
      shownRef.current = r.shown;
    }
    streamFornyetEpochRef.current = fornyetEpoch;
    // Måling (lokal kopi, Task 12): tid fra appstart til første forsidekort og datakilden. Kun i dev, kun tal.
    if (typeof __DEV__ !== 'undefined' && __DEV__ && !foersteKortLogget && shownRef.current.length > 0) {
      foersteKortLogget = true;
      console.log(`forside: første kort efter ${Date.now() - appStartMs} ms (kilde ${useStore.getState().source})`);
    }
    // Ægte synkronisering med en ekstern, tilstandsfuld cursor — en effekt er det rigtige værktøj her.
    setShown(shownRef.current);
    // Slutmarkeringen vises først, når biografierne er afgjort.
    setDone(alleAfgjort && streamRef.current.done());
    setRefreshing(false);
  }, [harModel, bygFeed, seed, today, meId, focusId, bookmarkSnapshotReady, bookmarkedSnapshot, seenWeights, alleAfgjort, fristUdloebet, biosStatus, loadEpoch, fornyetEpoch]);

  const handleEndReached = useCallback(() => {
    if (!streamRef.current || appendingRef.current || streamRef.current.done()) return;
    if (streamFornyetEpochRef.current !== useStore.getState().fornyetEpoch) return;
    appendingRef.current = true;
    setAppending(true);
    // stream.next() er synkron (ordningen er allerede beregnet, spec §3.5) — rAF giver blot
    // UI'et en renderet "henter"-frame frem for et usynligt 0ms-flip. Strømmen læses først i rAF: en
    // genopbygning imellem har måske skiftet den.
    requestAnimationFrame(() => {
      const stream = streamRef.current;
      if (stream && streamFornyetEpochRef.current === useStore.getState().fornyetEpoch) {
        shownRef.current = [...shownRef.current, ...naesteSide(stream, PAGE_SIZE, alleAfgjort)];
        setShown(shownRef.current);
        setDone(alleAfgjort && stream.done());
      }
      appendingRef.current = false;
      setAppending(false);
    });
  }, [alleAfgjort]);

  const handleRefresh = useCallback(() => {
    setRefreshing(true);
    setBookmarkedSnapshot({
      ownerId: bookmarkOwnerId,
      hydrationVersion: bookmarkHydrationVersion,
      ids: [...bookmarkedIdSet],
    });
    const nu = todayISO();
    setToday(nu);
    setSeed(newSeed(nu));
    void useStore.getState().genhentVaaben({ tving: true }); // slægternes mærker følger redaktionen uden genstart
  }, [bookmarkOwnerId, bookmarkHydrationVersion, bookmarkedIdSet]);

  const openCard = useCallback(
    (card: FeedCard) => {
      switch (card.kind) {
        case 'portrait':
        case 'citat':
        case 'arkiv':
        case 'historie':
        case 'embede':
        case 'jubilaeum':
        case 'paadennedag':
        case 'dagensperson':
        case 'naevnt':
          router.push(`/person/${card.personId}`);
          break;
        case 'gods':
          router.push(`/besiddelse/${card.estateId}`);
          break;
        case 'vaaben':
          router.push(`/slaegt/${vaabenTilSlug(card.armsId) ?? STANDARD_SLAEGT}/vaaben`);
          break;
        case 'slaegt':
          router.push({ pathname: '/slaegtskab', params: { a: card.aId, b: card.bId } });
          break;
        case 'forbundet':
        case 'samle':
          router.push('/soeg');
          break;
      }
    },
    [router, vaabenTilSlug],
  );

  const renderItem = useCallback<ListRenderItem<FeedCard>>(
    ({ item }) => {
      const pid = bookmarkPersonId(item);
      const { person, rawMedia, linjeIder, slaegtSlug } = personTilKort(pid);
      return (
        <View style={styles.row}>
          <FeedCardView
            card={item}
            person={person ? { name: person.name, years: person.years, linjeIder, slaegtSlug } : undefined}
            rawMedia={rawMedia}
            bookmarked={pid ? has(pid) : false}
            onSave={saveOrPrompt}
            onOpen={openCard}
          />
        </View>
      );
    },
    [personTilKort, bookmarkOwnerId, has, saveOrPrompt, openCard],
  );

  // Stabile referencer til FlatList's viewabilityConfig/onViewableItemsChanged-props (RN
  // advarer/degraderer hvis disse skifter identitet mellem renders). useState-lazy-init
  // giver en stabil objekt-reference uden ref-læsning under render; useCallback m. tomme
  // deps giver en stabil funktion — seenStoreRef.current læses inde i callback-kroppen,
  // som kun kører når FlatList selv kalder den (event-kontekst, ikke render).
  const [viewabilityConfig] = useState({ itemVisiblePercentThreshold: 60, minimumViewTime: 500 });
  const onViewableItemsChanged = useCallback(({ viewableItems }: { viewableItems: ListViewToken[] }) => {
    const ids = viewableItems
      .map((v) => v.item as FeedCard)
      .filter((card) => !SEEN_EXCLUDED_KINDS.has(card.kind))
      .map((card) => card.id);
    if (ids.length > 0) seenStoreRef.current.markSeen(ids, epochDay());
  }, []);

  return (
    <View style={styles.screen}>
      <TabTopBar
        title={AARBOGEN}
        brand={{
          synligt: showBrand,
          ikon: <Image source={DAF_LOGO} style={styles.brandLogo} contentFit="contain" />,
        }}
      />
      <LoadGate>
        <FlatList
          data={harModel ? shown : []}
          keyExtractor={(item) => item.id}
          onScroll={(e) => {
            const { y } = e.nativeEvent.contentOffset;
            setShowBrand(y > NavigationSize.homeBrandScroll);
            const varOeverst = oeverst.current;
            oeverst.current = y <= 0;
            if (oeverst.current && !varOeverst) foelgDagen();
          }}
          scrollEventThrottle={32}
          refreshControl={<RefreshControl refreshing={refreshing} onRefresh={handleRefresh} tintColor={Colors.bordeaux} />}
          onEndReached={handleEndReached}
          onEndReachedThreshold={0.6}
          viewabilityConfig={viewabilityConfig}
          onViewableItemsChanged={onViewableItemsChanged}
          ListHeaderComponent={
            <>
              <AarbogensHoved />
              <DineSlaegter />
            </>
          }
          ListFooterComponent={<Footer state={appending ? 'appending' : done ? 'done' : 'more'} />}
          renderItem={renderItem}
        />
      </LoadGate>
    </View>
  );
}

function AarbogensHoved() {
  return (
    <View style={styles.hero}>
      <Rise index={0}>
        <Image source={DAF_LOGO} style={styles.heroLogo} contentFit="contain" />
      </Rise>
      <Rise index={1}>
        <Serif accessibilityRole="header" size={Type.displayXl.fontSize} style={styles.heroTitle}>{AARBOGEN}</Serif>
      </Rise>
      <View style={styles.heroRule} />
      <Rise index={2}>
        <Serif italic size={Type.lead.fontSize} color={Colors.inkSecondary} numberOfLines={1} style={styles.heroLead}>
          Slægterne, personerne og stederne fra bogen
        </Serif>
      </Rise>
    </View>
  );
}

function DineSlaegter() {
  const router = useRouter();
  const aabnArk = useAabnSlaegtArk();
  const slaegter = useStore((s) => s.slaegter);

  return (
    <View style={styles.families}>
      <View style={styles.familyHeading}>
        <Kicker accessibilityRole="header" color={Colors.goldInk}>DINE SLÆGTER</Kicker>
        <Pressable accessibilityRole="button" onPress={aabnArk} style={styles.allFamilies}>
          <BtnLabel color={Colors.bordeaux}>Alle slægter ›</BtnLabel>
        </Pressable>
      </View>
      <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={styles.familyRow}>
        {slaegter.map((slaegt) => (
          <Pressable key={slaegt.slug} accessibilityRole="link" accessibilityLabel={slaegtEtiket(slaegt)}
            onPress={() => router.push(`/slaegt/${slaegt.slug}`)} style={styles.familyCard}>
            <SlaegtsMaerke slaegt={slaegt} />
            <SlaegtsNavn slaegt={slaegt} size={HomeSize.familyName} style={styles.familyName} />
            {slaegt.ikkeUdgivet && <IkkeUdgivet />}
          </Pressable>
        ))}
        <Pressable accessibilityRole="button" onPress={aabnArk} style={[styles.familyCard, styles.pinCard]}>
          <BtnLabel color={Colors.bordeaux} style={styles.familyName}>Fastgør en slægt</BtnLabel>
        </Pressable>
      </ScrollView>
    </View>
  );
}

function SlaegtsMaerke({ slaegt }: { slaegt: Slaegt }) {
  const aux = useStore((s) => s.aux);
  const maerke = useSlaegtsVaaben(aux, slaegt.slug)?.maerke;
  return maerke ? (
    <SignedImage uri={maerke.thumbUri} style={styles.familyCrest} contentFit="contain" accessible={false} />
  ) : (
    <CrestRing letter={slaegt.navn[0]} size={NavigationSize.pressTarget} />
  );
}

// Footer med tre reelle tilstande (spec §5.1): 'appending' mens næste side hentes, 'done'
// når strømmen er udtømt (ærligt slutkort — ikke bare et loft), ellers 'more' (der ER mere,
// scroll for at hente det).
function Footer({ state }: { state: 'appending' | 'done' | 'more' }) {
  return (
    <View style={styles.footer}>
      <Kicker style={styles.footerLabel}>
        {state === 'done' ? 'Du har set dagens blade' : state === 'appending' ? 'Henter flere blade …' : 'Rul for flere blade'}
      </Kicker>
    </View>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: Colors.surfaceGround },
  brandLogo: { width: NavigationSize.smallCrest, height: NavigationSize.smallCrest },
  hero: { paddingHorizontal: Space[5], paddingTop: Space[1], paddingBottom: Space[5], alignItems: 'center' },
  heroLogo: { width: HomeSize.logo, height: HomeSize.logo },
  heroTitle: { marginTop: Space[3], lineHeight: Type.displayXl.lineHeight, textAlign: 'center', fontFamily: Fonts.serif },
  heroRule: { width: HomeSize.ruleWidth, height: HomeSize.ruleHeight, backgroundColor: Colors.gold, marginVertical: Space[3] },
  heroLead: { lineHeight: Type.lead.lineHeight, textAlign: 'center' },
  families: { marginTop: Space[3], marginBottom: Space[2] },
  familyHeading: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', paddingHorizontal: Space[4] },
  allFamilies: { minHeight: NavigationSize.pressTarget, justifyContent: 'center' },
  familyRow: { paddingHorizontal: Space[4], gap: NavigationSize.cardGap },
  familyCard: {
    width: HomeSize.familyCard, minHeight: NavigationSize.card, alignItems: 'center', justifyContent: 'center',
    paddingVertical: Space[3], paddingHorizontal: Space[2], gap: Space[1],
    borderWidth: 1, borderColor: Border.light, borderRadius: Radius.card, backgroundColor: Colors.surfaceRaised,
  },
  familyCrest: { width: NavigationSize.pressTarget, height: NavigationSize.pressTarget },
  familyName: { textAlign: 'center' },
  pinCard: { borderStyle: 'dashed', borderColor: Colors.lineStrong, backgroundColor: Colors.surfaceGround },
  row: { paddingHorizontal: Space[4], paddingTop: Space[3] },
  footer: { padding: Space[5], alignItems: 'center' },
  footerLabel: { textAlign: 'center' },
});
