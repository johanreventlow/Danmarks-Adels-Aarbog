// Webfeedet på hovedsiden og slægtens forside. Bygger sin egen FeedAux af gods- og våbendata
// fra Folgesvend og henter biografi, livsdato, hændelser, historier og nævnt-grundlag ved mount.
// Blade uddeles løbende nær bunden og placeres i et murværk med op til to spalter.
import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react';
import {
  bookmarkPersonId, createFeedStream, kanBliveForsideVaerdig, resumeStream, TEMP_DISABLED_KINDS,
  type FeedCard, type FeedPinInput, type FeedStream, type HaendelserBy, type LivsdatoBy,
  type NaevntGrundlag, type StorieBy,
} from '@daa/feed';
import { vaabenLinjeIder, vaabenPersonIder } from '@daa/core';
import { radius } from '@daa/theme';
import { buildFeedBioSubjectIds, buildWebFeedAux, withFeedBios } from '../../data/feedAux';
import { hentFeedBios } from '../../data/feedBios';
import { hentForsideData } from '../../data/forside/klient';
import type { ForsideData } from '../../data/forside/format';
import { hentPersonerMedBillede } from '../../data/personerMedBilledeFeed';
import { udpakForsideData } from '../../data/forside/udpak';
import { fetchNaevntGrundlag } from '../../data/feedGrundlag';
import { BLADE_PR_UDDELING, delUd } from '../../data/feedUddeling';
import { epochDay, newSeed, todayISO } from '../../data/feedSession';
import { loadLivsdatoBy } from '../../data/livsdato';
import { loadHaendelserBy } from '../../data/haendelseFeed';
import { loadStorieBy } from '../../data/story';
import { preserveShownForResume } from '../../data/feedResume';
import { createSeenStore, toSeenWeights } from '../../data/seenCards';
import {
  fetchFeedMediaCandidates, resolveFeedMediaForCards,
  type FeedMediaCandidatesByPerson, type FeedMediaRequest, type WebFeedMediaByCard,
} from '../../data/feedMedia';
import { T } from '../../theme';
import { personPath, estatePath, pathForMode } from '../../data/nav';
import { personSlaegter } from '../../data/slaegter';
import { useSlaegter } from '../../data/useSlaegter';
import type { ArmsItem, EstateItem } from '../../data/public';
import type { Model } from '../../data/types';
import { AarbogsfotoFilter, VAABENBLAEK_FILTER_ID } from './AarbogsfotoFilter';
import { FeedCardView } from './FeedCardView';
import { Murvaerk } from './Murvaerk';

const HENTE_AFSTAND = 800;
const SEEN_EXCLUDED_KINDS = new Set<FeedCard['kind']>(['slaegt', 'dagensperson', 'samle']);
// Loftet for første uddeling: før #421 fejlede biografierne efter gæsternes 3 s-loft, så feedet kom
// reelt frem efter ~3 s. Nu lykkes de, men først efter ~10-12 s — fristen holder den gamle ventetid.
export const FEED_FOERSTE_UDDELING_FRIST_MS = 2500;

// Hvor peger et feed-kort hen, som en adresserbar sti? null = målet ligger bevidst uden for
// URL-grammatikken (Slægtskabsfanens A/B-par, browse-tilstand), og så får kortet intet anker —
// et href ville love en side der ikke findes.
export function hrefForCard(card: FeedCard, vaabenSlug?: string): string | null {
  switch (card.kind) {
    case 'portrait': case 'citat': case 'arkiv': case 'historie': case 'embede':
    case 'jubilaeum': case 'paadennedag': case 'dagensperson': case 'naevnt':
      return personPath(card.personId);
    case 'gods': return estatePath(card.estateId);
    case 'vaaben': return pathForMode('arms', vaabenSlug);
    case 'slaegt': case 'forbundet': case 'samle': return null;
  }
}

function laesStroemStatus(stream: FeedStream, alleAfgjort: boolean) {
  const harFlere = !stream.done();
  return { harFlere, done: alleAfgjort && !harFlere, total: alleAfgjort ? stream.total() : -1 };
}

export function FeedStreamView({
  model, estates, arms, meId, focusId, feedPins, bookmarkedIds,
  bookmarksReady, bookmarkHydrationVersion, bookmarkOwnerId,
  hasBookmark, onSaveBookmark,
  onOpenPerson, onOpenEstate, onOpenArms, onOpenSlaegt, onBrowseAll,
}: {
  model: Model;
  estates: EstateItem[] | null;
  arms: ArmsItem[] | null;
  meId: string | null;
  focusId: string | null;
  feedPins: FeedPinInput[];
  bookmarkedIds: string[];
  bookmarksReady: boolean;
  bookmarkHydrationVersion: number;
  bookmarkOwnerId: string | null;
  hasBookmark: (id: string) => boolean;
  onSaveBookmark: (id: string) => void;
  onOpenPerson: (id: string) => void;
  onOpenEstate: (id: string) => void;
  onOpenArms: (slug?: string) => void;
  onOpenSlaegt: (aId: string, bId: string) => void;
  onBrowseAll: () => void;
}) {
  const { slaegter } = useSlaegter();
  const aux = useMemo(() => buildWebFeedAux(estates, arms), [estates, arms]);
  const today = useMemo(() => todayISO(), []);
  const [seed] = useState(() => newSeed(today));

  // Frys bogmærker EFTER repository-hydrering. En live toggle må ikke omordne en igangværende
  // strøm, men et bruger-/login-skift skal have sit eget snapshot og må aldrig genbruge den
  // forrige brugers personalisering.
  const [bookmarkSnapshot, setBookmarkSnapshot] = useState<{
    ownerId: string | null;
    hydrationVersion: number;
    ids: string[];
  } | null>(null);
  const bookmarkSnapshotReady = bookmarksReady
    && bookmarkSnapshot?.ownerId === bookmarkOwnerId
    && bookmarkSnapshot.hydrationVersion === bookmarkHydrationVersion;
  useEffect(() => {
    if (!bookmarksReady) return;
    setBookmarkSnapshot((prev) => (
      prev?.ownerId === bookmarkOwnerId && prev.hydrationVersion === bookmarkHydrationVersion
        ? prev
        : {
            ownerId: bookmarkOwnerId,
            hydrationVersion: bookmarkHydrationVersion,
            ids: [...bookmarkedIds],
          }
    ));
  }, [bookmarksReady, bookmarkOwnerId, bookmarkHydrationVersion, bookmarkedIds]);

  // Bio + livsdato + hændelser + stories + nævnt-grundlag hentes ved mount (§7.3). Første
  // uddeling venter, til ALLE er afgjort (hentet eller fejlet) — dog højst FEED_FOERSTE_UDDELING_FRIST_MS:
  // efter #421 tager biografierne ~10-12 s i prod, og gæsten må ikke stirre på »Henter blade« så
  // længe. null = venter. Sene ankomster genopbygger med samme seed og resume-kontrakten nedenfor —
  // viste kort nulstilles aldrig, så de første blade kan mangle biografi; de næste har den.
  const [bios, setBios] = useState<Record<string, string> | null>(null);
  const [bioError, setBioError] = useState<string | null>(null);
  // Falsk, når en bid af biografierne blev ved med at fejle: feedet viser resten uden fejlbanner, men bruger ikke
  // biografierne som bevis for fravær (nævnt-kort).
  const [biosKomplet, setBiosKomplet] = useState(false);
  const [livsdatoBy, setLivsdatoBy] = useState<LivsdatoBy | null>(null);
  const [haendelserBy, setHaendelserBy] = useState<HaendelserBy | null>(null);
  const [storieBy, setStorieBy] = useState<StorieBy | null>(null);
  const [naevntGrundlag, setNaevntGrundlag] = useState<NaevntGrundlag | 'fejlet' | null>(null);
  // Personer med mindst ét gæste-synligt billede (spor 2). undefined = venter; null = fejlet (billed-reglen udelades).
  const [personerMedBillede, setPersonerMedBillede] = useState<ReadonlySet<string> | null | undefined>(undefined);
  const [fristUdloebet, setFristUdloebet] = useState(false);
  useEffect(() => {
    let alive = true;
    const canon = model.canonicalIdById ?? {};
    setFristUdloebet(false);
    // Fristen gælder kun den direkte hentning og regnes fra dens start: kommer filen, er alt afgjort straks; giver
    // filen op (op til 2 s), får den direkte hentning stadig hele fristen (review: ellers kun ~0,5 s og næsten intet).
    let frist: ReturnType<typeof setTimeout> | undefined;
    setBios(null);
    setBioError(null);
    setBiosKomplet(false);
    setLivsdatoBy(null);
    setHaendelserBy(null);
    setStorieBy(null);
    setNaevntGrundlag(null);
    setPersonerMedBillede(undefined);
    // Er filen brugt, ignoreres den direkte hentnings senere svar, så de ikke overskriver filens data.
    let filBrugt = false;
    // Den direkte hentnings seks kilder; null = ikke startet. Når alle er afgjort, er en sen fil overflødig.
    let direkteUdestaar: number | null = null;
    // Den direkte hentning: i dag kun tilbagefald, når den færdigpakkede fil mangler (kold cache, fejl, for gammel).
    const direkte = () => {
      direkteUdestaar = 6;
      const afgjort = () => { if (direkteUdestaar !== null) direkteUdestaar -= 1; };
      const aktiv = () => alive && !filBrugt;
      frist = setTimeout(() => { if (alive) setFristUdloebet(true); }, FEED_FOERSTE_UDDELING_FRIST_MS);
      // Biografier og livsdatoer kun for personer, der kan komme på forsiden (krav 1-3; #607 pkt 1c): feedet bygger
      // kun kort om forsideværdige personer (forsideKrav nedenfor), så de andres tekst ville aldrig blive brugt.
      const kandidater = model.persons.filter((p) => kanBliveForsideVaerdig(p, Number(today.slice(0, 4)))).map((p) => p.id);
      void hentFeedBios(canon, kandidater).then(
        (b) => { if (aktiv()) { setBios(b.bioBy); setBiosKomplet(b.komplet); } },
        (e) => { if (aktiv()) { console.warn('[feed] biografier fejlede:', e); setBioError(String((e as Error)?.message ?? e)); } },
      ).finally(afgjort);
      // Loaderne sluger selv deres fejl (tomt = degraderet feed); .catch er kun et værn, så en
      // uventet afvisning aldrig lader første uddeling vente for evigt.
      void loadLivsdatoBy(canon, new Set(buildFeedBioSubjectIds(canon, kandidater))).catch(() => ({})).then((ld) => { if (aktiv()) setLivsdatoBy(ld); }).finally(afgjort);
      void loadHaendelserBy(canon).catch(() => ({})).then((hs) => { if (aktiv()) setHaendelserBy(hs); }).finally(afgjort);
      void loadStorieBy(canon).catch(() => ({})).then((stories) => { if (aktiv()) setStorieBy(stories); }).finally(afgjort);
      void hentPersonerMedBillede(canon).then((s) => { if (aktiv()) setPersonerMedBillede(s); }).finally(afgjort);
      void fetchNaevntGrundlag(canon).then(
        (g) => { if (aktiv()) setNaevntGrundlag(g); },
        (e) => { if (aktiv()) { console.warn('[feed] nævnt-grundlag fejlede — ingen nævnt-kort:', e); setNaevntGrundlag('fejlet'); } },
      ).finally(afgjort);
    };
    const pakUd = (fd: ForsideData): ReturnType<typeof udpakForsideData> | null => {
      try {
        return udpakForsideData(fd, { canonicalIdById: canon, persons: model.persons });
      } catch (e) {
        console.warn('[feed] forside-filen kunne ikke pakkes ud — henter direkte:', e);
        return null;
      }
    };
    const brugFil = (u: ReturnType<typeof udpakForsideData>) => {
      filBrugt = true;
      if (u.bios) { setBios(u.bios.bioBy); setBiosKomplet(u.bios.komplet); } else setBioError('PUBLIC_BIO_SOURCE_VERSIONS_UNAVAILABLE');
      setLivsdatoBy(u.livsdatoBy);
      setHaendelserBy(u.haendelserBy);
      setStorieBy(u.storieBy);
      setNaevntGrundlag(u.naevntGrundlag);
      setPersonerMedBillede(u.personerMedBillede ?? null);
    };
    // #607 pkt 1b: kommer filen efter fristen, mens den direkte hentning stadig kører (første besøg efter en deploy:
    // filen er bygget på 11–16 s, den direkte hentning tager 18–28 s), overtager filen. Uden biografier i filen
    // fortsætter den direkte hentning; ellers ville filen erstatte hentede biografier med en fejl.
    const naarSent = (fd: ForsideData) => {
      if (!alive || filBrugt || direkteUdestaar === 0) return;
      const u = pakUd(fd);
      if (u?.bios) brugFil(u);
    };
    // Forsidens færdigpakkede fil (spec 2026-11-24-forside-data-cache-design.md): én fil fra Vercels CDN i stedet for
    // 100+ kald. Kommer den inden for 2 s, er alle kilder afgjort med det samme; ellers hentes som før.
    void hentForsideData({ naarSent }).then((fd) => {
      if (!alive) return;
      const u = fd ? pakUd(fd) : null;
      if (u) brugFil(u); else direkte();
    });
    return () => { alive = false; clearTimeout(frist); };
  }, [model, today]);
  const alleAfgjort = (bios !== null || bioError !== null)
    && livsdatoBy !== null && haendelserBy !== null && storieBy !== null && naevntGrundlag !== null
    && personerMedBillede !== undefined;
  const dataAfgjort = fristUdloebet || alleAfgjort;
  const alleAfgjortRef = useRef(alleAfgjort);
  alleAfgjortRef.current = alleAfgjort;
  // Nævnt-kort kræver, at hver kilde til fravær er hentet komplet. En tom bio-mængde tæller som
  // fejlet (hentFeedBios kan give {} ved en fejl i den gamle kontrakt), ikke som »ingen har tekst«; det samme gør et
  // ufuldstændigt resultat (en bid ramte gæsteloftet).
  const naevntInput = bios !== null && biosKomplet && Object.keys(bios).length > 0 && naevntGrundlag !== null
    && naevntGrundlag !== 'fejlet'
    ? naevntGrundlag
    : undefined;

  // Set-hukommelse: hentes ÉN gang ved mount og fryses for hele visningens levetid (§5.3).
  const [seenWeights, setSeenWeights] = useState<Record<string, number> | null>(null);
  const seenStoreRef = useRef(createSeenStore());
  useEffect(() => {
    let alive = true;
    void seenStoreRef.current.load().then((seen) => { if (alive) setSeenWeights(toSeenWeights(seen, epochDay())); });
    return () => { alive = false; };
  }, []);

  const [shown, setShown] = useState<FeedCard[]>([]);
  const shownRef = useRef<FeedCard[]>([]);
  const uddelerRef = useRef(false);
  const [uddeler, setUddeler] = useState(false);
  const opdaterViste = useCallback((kort: FeedCard[]) => {
    shownRef.current = kort;
    uddelerRef.current = true;
    setUddeler(true);
    setShown(kort);
  }, []);
  const feedMediaRequests = useMemo<FeedMediaRequest[]>(() => shown.flatMap((card) => {
    // Et nævnt-kort er netop personen uden mere end navnet — intet billede på det blad.
    if (!('personId' in card) || card.kind === 'naevnt') return [];
    return [{ cardId: card.id, kind: card.kind, personId: model.canonicalIdById?.[card.personId] ?? card.personId }];
  }), [shown, model.canonicalIdById]);
  const feedMediaPersonIds = useMemo(() => [...new Set(feedMediaRequests.map((request) => request.personId))], [feedMediaRequests]);
  const [mediaCandidatesByPerson, setMediaCandidatesByPerson] = useState<FeedMediaCandidatesByPerson>({});
  const [mediaByCard, setMediaByCard] = useState<WebFeedMediaByCard>({});
  const requestedPersonIdsRef = useRef<Set<string>>(new Set());
  const mediaContextVersionRef = useRef(0);

  // Medier følger den viste side, men må aldrig deltage i streamens opbygning eller resume.
  // Ved ejerskifte nulstilles både cache og allerede reserverede id'er før næste auth-kontekst
  // må hente; hvert asynkront løb annulleres desuden lokalt mod sene svar.
  useEffect(() => {
    const contextVersion = ++mediaContextVersionRef.current;
    setMediaCandidatesByPerson({});
    setMediaByCard({});
    requestedPersonIdsRef.current.clear();
    return () => {
      if (mediaContextVersionRef.current === contextVersion) mediaContextVersionRef.current += 1;
    };
  }, [bookmarkOwnerId]);

  useEffect(() => {
    const missingIds = feedMediaPersonIds.filter((personId) => !requestedPersonIdsRef.current.has(personId));
    if (missingIds.length === 0) return;
    missingIds.forEach((personId) => requestedPersonIdsRef.current.add(personId));
    const contextVersion = mediaContextVersionRef.current;
    void fetchFeedMediaCandidates(missingIds, model.canonicalIdById ?? {}).then((received) => {
      if (mediaContextVersionRef.current === contextVersion) {
        setMediaCandidatesByPerson((current) => ({ ...current, ...received }));
      }
    });
  }, [feedMediaPersonIds, model.canonicalIdById, bookmarkOwnerId]);

  useEffect(() => {
    let alive = true;
    void resolveFeedMediaForCards(feedMediaRequests, mediaCandidatesByPerson).then((resolved) => {
      if (alive) setMediaByCard(resolved);
    });
    return () => { alive = false; };
  }, [feedMediaRequests, mediaCandidatesByPerson, bookmarkOwnerId]);
  const markedIdsRef = useRef<Set<string>>(new Set());
  // streamRef holder DEN STRØM der aktuelt doseres fra — genopbygget (via resumeStream, se
  // nedenfor) ved sene ændringer i input, uden at nulstille viste kort.
  const streamRef = useRef<FeedStream | null>(null);
  const streamOwnerRef = useRef<string | null | undefined>(undefined);
  const [stroemStatus, setStroemStatus] = useState({ harFlere: false, done: false, total: -1 });
  const { harFlere, done, total } = stroemStatus;
  const saetstoerrelse = done ? shown.length : total >= shown.length ? total : -1;

  // Et blad regnes som set, når mindst halvdelen af det har været på skærmen (observatøren
  // nedenfor) — ikke allerede ved uddelingen, så et feed under skærmkanten ikke markerer noget
  // (projektejerens valg 12/11). Hukommelsen er frosset for denne visning (§5.3), så markeringen
  // påvirker først næste besøg — derfor »fortsætter hvor du slap«.
  const markAsSeen = useCallback((cards: readonly FeedCard[]) => {
    const ids = cards
      .filter((c) => !SEEN_EXCLUDED_KINDS.has(c.kind) && !markedIdsRef.current.has(c.id))
      .map((c) => c.id);
    if (ids.length === 0) return;
    ids.forEach((id) => markedIdsRef.current.add(id));
    seenStoreRef.current.markSeen(ids, epochDay());
  }, []);

  useEffect(() => {
    if (!dataAfgjort || seenWeights === null || !bookmarkSnapshotReady || !bookmarkSnapshot) return;
    const enrichedModel = bios ? withFeedBios(model, bios) : model;
    const built = createFeedStream(enrichedModel, aux, {
      seed, todayISO: today, meId, focusId,
      bookmarkedIds: bookmarkSnapshot.ids,
      seenWeights,
      livsdatoBy: livsdatoBy ?? {}, haendelserBy: haendelserBy ?? {}, storieBy: storieBy ?? {},
      pins: feedPins,
      disabledKinds: TEMP_DISABLED_KINDS,
      naevntGrundlag: naevntInput,
      // Forsidens minimumskrav (spec 2026-11-24-forside-minimumskrav-design.md): forsideværdige personer, ét kort hver.
      forsideKrav: true,
      personerMedBillede: personerMedBillede ?? undefined,
    });
    if (streamRef.current === null || streamOwnerRef.current !== bookmarkSnapshot.ownerId) {
      // En tidlig uddeling (fristen, før alle kilder er afgjort) viser kun egentlige blade. Samlekortet beskriver
      // den endelige pulje og fjernes alligevel ved genopbygningen; er der intet andet, ventes der på næste kilde —
      // ellers står feedet med 0 blade efter genopbygningen (prod 22/11).
      const first = alleAfgjort ? delUd(built, []) : delUd(built, []).filter((c) => c.kind !== 'samle');
      if (first.length === 0 && !alleAfgjort) return;
      streamRef.current = built;
      streamOwnerRef.current = bookmarkSnapshot.ownerId;
      markedIdsRef.current.clear();
      opdaterViste(first);
    } else {
      // Rebuild pga. bio/livsdato/hændelses-ankomst (SAMME seed) — resume, aldrig nulstil.
      const preserved = preserveShownForResume(shownRef.current);
      if (preserved.length !== shownRef.current.length) opdaterViste(preserved);
      // Også de viste personer: en genopbygget ordning kan vælge et andet kort for en person, der allerede er vist.
      streamRef.current = resumeStream(
        built,
        new Set(preserved.map((c) => c.id)),
        new Set(preserved.map(bookmarkPersonId).filter((id): id is string => id != null)),
      );
      if (preserved.length < BLADE_PR_UDDELING) {
        // En tidlig uddeling kan have givet færre end en hel portion (puljen var tynd uden biografier og hændelser).
        // Fyld første portion op, når data kommer — ellers bliver gæsten stående med de få blade fra fristen.
        const fyld = delUd(streamRef.current, preserved, BLADE_PR_UDDELING - preserved.length)
          .filter((c) => alleAfgjort || c.kind !== 'samle');
        if (fyld.length > 0) {
          opdaterViste([...preserved, ...fyld]);
        }
      }
    }
    // »Du har vendt alle dagens blade« først, når alle kilder er afgjort — en tidlig pulje er ikke dagens pulje.
    setStroemStatus(laesStroemStatus(streamRef.current, alleAfgjort));
    // Live bookmarkedIds er bevidst ikke input her: bookmarkSnapshot fryses efter hydrering,
    // så et toggle midt i læsningen ikke omordner strømmen. shownRef læses tilsvarende via ref.
  }, [model, bios, aux, seed, today, meId, focusId, bookmarkSnapshotReady, bookmarkSnapshot, seenWeights, livsdatoBy, haendelserBy, storieBy, feedPins, dataAfgjort, alleAfgjort, naevntInput, personerMedBillede, opdaterViste]);

  const feedRef = useRef<HTMLDivElement>(null);
  const fokusKortRef = useRef<string | null>(null);
  const visFlere = useCallback((flytFokus: boolean) => {
    const stream = streamRef.current;
    if (!stream || stream.done() || uddelerRef.current) return;
    // Samlekortet beskriver dagens endelige pulje.
    const alleKilderKlar = alleAfgjortRef.current;
    // Den automatiske påfyldning venter på alle kilder: viste blade nulstilles aldrig, så blade
    // trukket fra den tidlige pulje ville stå uden biografi resten af besøget. Knappen virker altid.
    if (!flytFokus && !alleKilderKlar) return;
    const next = delUd(stream, shownRef.current).filter((c) => alleKilderKlar || c.kind !== 'samle');
    if (next.length > 0) {
      if (flytFokus) fokusKortRef.current = next[0].id;
      opdaterViste([...shownRef.current, ...next]);
    }
    setStroemStatus(laesStroemStatus(stream, alleKilderKlar));
  }, [opdaterViste]);

  useLayoutEffect(() => {
    if (!uddeler) return;
    uddelerRef.current = false;
    const fokusId = fokusKortRef.current;
    fokusKortRef.current = null;
    if (fokusId !== null) {
      const kort = feedRef.current?.querySelectorAll<HTMLDivElement>('[data-kort-id]');
      if (kort) [...kort].find((el) => el.dataset.kortId === fokusId)?.focus();
    }
    setUddeler(false);
  }, [shown, uddeler]);

  // Folgesvend ruller i den indre [data-scroll]-container. Brug vinduet på sider uden den.
  const bundRef = useRef<HTMLDivElement>(null);
  const tjekBund = useCallback(() => {
    const bund = bundRef.current;
    if (!bund) return;
    const rullefelt = bund.closest('[data-scroll]');
    const udsnit = rullefelt?.getBoundingClientRect() ?? { top: 0, bottom: window.innerHeight };
    const placering = bund.getBoundingClientRect();
    if (placering.top <= udsnit.bottom + HENTE_AFSTAND && placering.bottom >= udsnit.top - HENTE_AFSTAND) {
      visFlere(false);
    }
  }, [visFlere]);

  useEffect(() => {
    const rullefelt = bundRef.current?.closest('[data-scroll]') ?? window;
    rullefelt.addEventListener('scroll', tjekBund, { passive: true });
    window.addEventListener('resize', tjekBund);
    return () => {
      rullefelt.removeEventListener('scroll', tjekBund);
      window.removeEventListener('resize', tjekBund);
    };
  }, [tjekBund]);

  // Fyld også skærmen uden en rullehændelse, når der er kommet nye blade eller kilder.
  useEffect(() => {
    tjekBund();
  }, [shown, stroemStatus, tjekBund]);

  const harSetFoer = seenWeights !== null && Object.keys(seenWeights).length > 0;

  // Synligheds-observatør: markerer et blad som set, første gang mindst halvdelen er på skærmen.
  // Den implicitte rod (viewport) tager højde for den indre rulle-containers beskæring. Uden
  // IntersectionObserver (fx jsdom) markeres intet — hellere for lidt »set« end for meget.
  // Genskabes ved ejerskifte, så den nye ejer får sine egne markeringer.
  const observerRef = useRef<IntersectionObserver | null>(null);
  useEffect(() => {
    if (typeof IntersectionObserver === 'undefined') return;
    const obs = new IntersectionObserver((entries) => {
      const synlige = entries.filter((e) => e.isIntersecting && e.intersectionRatio >= 0.5);
      if (synlige.length === 0) return;
      const ids = new Set(synlige.map((e) => (e.target as HTMLElement).dataset.kortId));
      synlige.forEach((e) => obs.unobserve(e.target));
      markAsSeen(shownRef.current.filter((c) => ids.has(c.id)));
    }, { threshold: 0.5 });
    observerRef.current = obs;
    feedRef.current?.querySelectorAll('[data-kort-id]').forEach((el) => obs.observe(el));
    return () => { obs.disconnect(); observerRef.current = null; };
  }, [markAsSeen, bookmarkOwnerId]);
  const observerKort = useCallback((el: HTMLDivElement | null) => {
    if (el) observerRef.current?.observe(el);
  }, []);

  const slugForVaaben = useCallback((id: string) => arms?.find((v) => v.id === id)?.slaegtSlug, [arms]);
  const openCard = useCallback((card: FeedCard) => {
    switch (card.kind) {
      case 'portrait': case 'citat': case 'arkiv': case 'historie': case 'embede': case 'jubilaeum': case 'paadennedag': case 'dagensperson': case 'naevnt':
        onOpenPerson(card.personId); break;
      case 'gods': onOpenEstate(card.estateId); break;
      case 'vaaben': onOpenArms(slugForVaaben(card.armsId)); break;
      case 'slaegt': onOpenSlaegt(card.aId, card.bId); break;
      case 'forbundet': case 'samle': onBrowseAll(); break;
    }
  }, [slugForVaaben, onOpenPerson, onOpenEstate, onOpenArms, onOpenSlaegt, onBrowseAll]);

  return (
    <div ref={feedRef}>
      <AarbogsfotoFilter />
      <AarbogsfotoFilter id={VAABENBLAEK_FILTER_ID} vaaben />
      {bioError ? (
        <div role="alert" style={{ marginBottom: 14, padding: 14, color: T.bordeaux, background: T.surfaceRaised, border: '1px solid rgba(136,26,51,.25)' }}>
          <strong>Kunne ikke hente feedets biografier</strong>
          <div style={{ marginTop: 4 }}>Nogle blade vises uden biografi. Prøv at genindlæse siden om lidt.</div>
        </div>
      ) : null}
      {shown.length === 0 && !done ? (
        <p role="status" style={{ margin: '18px 0', fontSize: 14, color: T.inkMuted }}>Henter blade fra Aarbogen …</p>
      ) : null}
      <Murvaerk uddeler={uddeler} onStoerrelsesaendring={tjekBund}>
        {shown.map((card, i) => {
          const pid = bookmarkPersonId(card);
          const modelPerson = 'personId' in card ? model.byId[card.personId] : null;
          const personId = 'personId' in card ? model.canonicalIdById?.[card.personId] ?? card.personId : null;
          const egne = personId ? personSlaegter(model, personId, slaegter) : [];
          const fallbackName = 'personId' in card && 'name' in card ? card.name : ('personId' in card ? `#${card.personId}` : '');
          const fallbackYears = 'personId' in card && 'years' in card ? card.years : '';
          return (
            <div key={card.id} ref={observerKort} data-kort-id={card.id}
              role="article" tabIndex={-1} aria-posinset={i + 1} aria-setsize={saetstoerrelse}>
              <FeedCardView
                card={card}
                person={'personId' in card ? {
                  name: modelPerson?.name ?? fallbackName,
                  years: modelPerson?.years ?? fallbackYears,
                  linjeIder: vaabenLinjeIder(model, personId!),
                  personIder: vaabenPersonIder(model, personId!),
                  slaegt: egne.length === 1 ? egne[0].slaegt : null,
                } : undefined}
                media={mediaByCard[card.id] ?? []}
                bookmarked={pid ? hasBookmark(pid) : false}
                onSave={onSaveBookmark}
                onOpen={openCard}
                href={hrefForCard(card, card.kind === 'vaaben' ? slugForVaaben(card.armsId) : undefined)}
              />
            </div>
          );
        })}
      </Murvaerk>
      <div ref={bundRef} aria-hidden="true" />
      {shown.length > 0 ? (
        <div style={{ padding: '28px 0', textAlign: 'center' }}>
          {done ? (
            <p style={{ margin: 0, fontSize: 14, color: T.inkMuted }}>
              Du har vendt alle dagens blade.{' '}
              <button type="button" onClick={onBrowseAll} style={{ ...tekstKnap }}>Se hele registret</button>
            </p>
          ) : (
            <>
              {harFlere ? (
                <button type="button" onClick={() => visFlere(true)} style={vendKnap}>Vis flere blade</button>
              ) : null}
              {harSetFoer ? (
                <p style={{ margin: '8px 0 0', fontSize: 13, color: T.inkMuted }}>Feedet fortsætter, hvor du slap.</p>
              ) : null}
            </>
          )}
        </div>
      ) : null}
    </div>
  );
}

const vendKnap = { fontFamily: T.sans, fontSize: 14, lineHeight: '20px', fontWeight: 600, padding: '12px 22px', borderRadius: radius.field, border: `1px solid ${T.lineStrong}`, background: T.surfaceRaised, color: T.ink, cursor: 'pointer' } as const;
const tekstKnap = { font: 'inherit', padding: 0, border: 0, background: 'none', color: T.bordeaux, textDecoration: 'underline', cursor: 'pointer' } as const;
