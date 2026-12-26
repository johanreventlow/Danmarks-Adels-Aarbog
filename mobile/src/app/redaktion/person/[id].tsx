import { useFocusEffect, useLocalSearchParams, useRouter } from 'expo-router';
import { useCallback, useMemo, useRef, useState } from 'react';
import { Alert, Modal, Pressable, ScrollView, StyleSheet, Switch, TextInput, View } from 'react-native';
import { InitialBadge } from '../../../components/InitialBadge';
import { TopBar } from '../../../components/TopBar';
import { SektionGraense } from '../../../components/Fejlgraense';
import { HenteFejl } from '../../../components/redaktion/HenteFejl';
import { CenterMsg } from '../../../components/CenterMsg';
import { FaktaKort, type FaktaAction } from '../../../components/redaktion/FaktaKort';
import { HaendelseTidslinje } from '../../../components/redaktion/HaendelseTidslinje';
import { SletBekraeftSheet } from '../../../components/redaktion/SletBekraeftSheet';
import { SkrivePreviewSheet } from '../../../components/redaktion/SkrivePreviewSheet';
import { EntitetPicker } from '../../../components/redaktion/EntitetPicker';
import { HvervSheet } from '../../../components/redaktion/HvervSheet';
import { PersonPicker } from '../../../components/redaktion/PersonPicker';
import { NarrativEditor } from '../../../components/redaktion/NarrativEditor';
import { MediaUploadSheet } from '../../../components/redaktion/MediaUploadSheet';
import { VaelgEksisterendeMedieSheet } from '../../../components/redaktion/VaelgEksisterendeMedieSheet';
import { MediaGallery } from '../../../components/redaktion/MediaGallery';
import { MediaDetaljeSheet } from '../../../components/redaktion/MediaDetaljeSheet';
import { KonfidensVaelger } from '../../../components/redaktion/KonfidensVaelger';
import { FamilieEditRad } from '../../../components/redaktion/FamilieEditRad';
import { ForaeldrePaastandePanel } from '../../../components/redaktion/ForaeldrePaastandePanel';
import { FlytBarnSheet } from '../../../components/redaktion/FlytBarnSheet';
import { UnionTypeSheet } from '../../../components/redaktion/UnionTypeSheet';
import { BarnSheet } from '../../../components/redaktion/BarnSheet';
import { SammeSomSheet } from '../../../components/redaktion/SammeSomSheet';
import { godsRuteMedForvalg } from '../../../components/redaktion/godsRute';
import { SkiftStedSheet } from '../../../components/redaktion/SkiftStedSheet';
import { personEditorSheetStyles } from '../../../components/redaktion/personEditorSheetStyles';
import { Body, BtnLabel, Mono, Serif } from '../../../components/Typography';
import { useHentning } from '../../../hooks/useHentning';
import { useMediaAndThumbUris } from '../../../lib/media';
import { buildVariants, pickImage } from '../../../lib/mediaUpload';
import { supabase } from '../../../lib/supabase';
import {
  buildTidslinje,
  fetchHaendelserForPerson,
  fetchStoriesForPerson,
  storyPrefillFraPost,
  fetchPersonEvidence,
  fetchPersonRelationer,
  fetchPersonFamilie,
  fetchPersonMedia,
  fetchSammeSomLinks,
  fetchSammeSomPar,
  fetchForaeldreUkendtMarkering,
  fetchPersonPrivat,
  fetchMediaAnvendelse,
  fetchUdrensPreview,
  nudgeOrdinal,
  type HaendelsePost,
  type StoryPost,
  type TidslinjePost,
  type PersonEvidence,
  type PersonRelation,
  type PersonFamilie,
  type PersonMedia,
  type MediaAnvendelse,
  type UdrensPreview,
  type SammeSomLink,
  type ForaeldreUkendtMarkering,
} from '../../../data/redaktionRead';
import { fetchExistingMediaBySha } from '../../../data/mediaDedup';
import { cleanupUdrensStorage } from '../../../data/mediaUdrens';
import { FAMILIE_ARTER, GRADE_FORAELDER_UKENDT, GRADE_INGEN_FORBINDELSE, foldePrognose, prognoseGrundlag, kildefeltTekst, type SameAsEdge } from '@daa/core';
import { eraAdvarsel } from '../../../data/eraAdvarsel';
import { FELT_FAKTATYPE, MANGE_FELT, type Change } from '../../../data/redaktionWrite';
import { EkstraOplysninger } from '../../../components/redaktion/EkstraOplysninger';
import { genindlaesRedaktion } from '../../../store/genindlaesRedaktion';
import { useStore } from '../../../store/useStore';
import { Border, Colors, Radius } from '../../../theme/tokens';

const FELTER = ['navn', 'foedenavn', 'foedt', 'doed', 'titel', 'daab', 'begravelse', 'floruit', 'naturalisering', 'overhoved']; // koen håndteres separat (ikke et fact)
const FELT_LABEL: Record<string, string> = {
  navn: 'navn', foedenavn: 'fødenavn', foedt: 'født', doed: 'død', titel: 'titel',
  daab: 'dåb', begravelse: 'begravelse', floruit: 'floruit', naturalisering: 'naturalisation',
  overhoved: 'overhoved (linje/gren)',
};

type StoryDraft = {
  storyId: number | null; titel: string; tekst: string; privat: boolean;
  haendelseId: number | null; dateMin: string; dateMax: string;
  dateQualifier: string; dateRaw: string;
  kilder: { sourceId: number; side: string }[];
  /** Gemmet fik intet svar: udkastet må ikke forsvinde, før det gemmes eller kasseres. */
  uafklaret?: boolean;
  /** Teksten er gemt, men den ændrede kildeliste er ikke. */
  kilderMangler?: boolean;
  /** Historien er gemt, men uden sit nye id her: kilderne kan kun gemmes fra listen. */
  gemtUdenId?: boolean;
};

// Tomme standardværdier med fast identitet (så memoiseringer ikke genberegnes ved hver render).
const INGEN_HAENDELSER: HaendelsePost[] = [];
const INGEN_STORIES: StoryPost[] = [];
const INGEN_RELATIONER: PersonRelation[] = [];
const INGEN_SAMME_SOM: SammeSomLink[] = [];
const INGEN_MEDIA: PersonMedia[] = [];
const INGEN_FAMILIE: PersonFamilie = { somPartner: [], somBarn: [] };

export default function PersonEditor() {
  const { id } = useLocalSearchParams<{ id: string }>();
  // #763: logout eller brugerskift fjerner også de hentede data og ugemte ark, ikke kun redaktions-modellen i storen.
  const brugerId = useStore((s) => s.session?.user?.id);
  if (!brugerId) return <CenterMsg title="Person">Log ind for at redigere.</CenterMsg>;
  // Ét komponent-liv pr. person (review 37 W1): router.push til en anden person lægger i dag en ny skærm på stakken,
  // men skulle skærmen nogensinde genbruges med nye params, nulstiller nøglen alle hentninger, åbne ark og en
  // ventende skrivning (`pending` bærer subjektId) — intet svar eller skriv kan ramme den forrige person.
  return <PersonEditorVisning key={`${brugerId}:${id ?? ''}`} id={id} />;
}

function PersonEditorVisning({ id }: { id: string | undefined }) {
  const router = useRouter();
  const redaktionModel = useStore((s) => s.redaktionModel);
  const redaktionAux = useStore((s) => s.redaktionAux);
  const redaktionStatus = useStore((s) => s.redaktionStatus);
  const loadRedaktionModel = useStore((s) => s.loadRedaktionModel);
  const showAnn = useStore((s) => s.showAnnotations);
  const dryRun = useStore((s) => s.dryRun);
  const setDryRun = useStore((s) => s.setDryRun);
  // Hver læsning har sin egen tilstand (henter/fejl/ok); en fejl vises som fejl med »Prøv igen«, ikke som tom sektion.
  const noegle = id ?? null;
  const evH = useHentning<PersonEvidence>(noegle, useCallback(() => fetchPersonEvidence(id!), [id]));
  const ev = evH.data;
  const haendelserH = useHentning<HaendelsePost[]>(noegle, useCallback(() => fetchHaendelserForPerson(id!), [id]));
  const haendelser = haendelserH.data ?? INGEN_HAENDELSER;
  const storiesH = useHentning<StoryPost[]>(noegle, useCallback(() => fetchStoriesForPerson(id!), [id]));
  const stories = storiesH.data ?? INGEN_STORIES;
  const [storyEditor, setStoryEditor] = useState<StoryDraft | null>(null);
  const [storyKilderEfterGem, setStoryKilderEfterGem] = useState<StoryDraft['kilder'] | null>(null);
  const [pending, setPending] = useState<Change | null>(null);
  // Udkast uden svar, som redaktøren har lukket for at se efter på listen.
  const [parkerede, setParkerede] = useState<StoryDraft[]>([]);
  const [addUafklaret, setAddUafklaret] = useState(false);
  const markeringH = useHentning<ForaeldreUkendtMarkering | null>(noegle, useCallback(() => fetchForaeldreUkendtMarkering(id!), [id]));
  const markering = markeringH.data;
  const [foraeldreReload, setForaeldreReload] = useState(0); // refetch forældre-slot efter vaelgForaeldre
  const [markGrade, setMarkGrade] = useState<string>(GRADE_FORAELDER_UKENDT);
  const [markKilde, setMarkKilde] = useState('');
  const [confirmDeleteOpen, setConfirmDeleteOpen] = useState(false);
  const person = id && redaktionModel ? redaktionModel.byId[id] : null;

  // Kontakten »Privat« viser den værdi, databasen sidst svarede (R39-14): en lokal kopi blev stående, når redaktøren
  // fortrød, og modellen hentes først igen i baggrunden. Derfor hentes værdien også, når skærmen får fokus igen (fx efter
  // »Fortryd« i Historik); første fokus springes over, fordi useHentning selv henter ved åbning. Mens der hentes igen,
  // kan den gamle værdi være forkert, så da vises »Henter…« (useHentning beholder ellers de gamle data).
  const privatH = useHentning<boolean>(noegle, useCallback(() => fetchPersonPrivat(id!), [id]));
  const genhentPrivatRaa = privatH.genhent;
  const [privatHentes, setPrivatHentes] = useState(0);
  const genhentPrivat = useCallback(() => {
    setPrivatHentes((n) => n + 1);
    void genhentPrivatRaa().finally(() => setPrivatHentes((n) => n - 1));
  }, [genhentPrivatRaa]);
  const genhentOplysninger = evH.genhent;
  const genhentHaendelser = haendelserH.genhent;
  const harHaftFokus = useRef(false);
  useFocusEffect(useCallback(() => {
    // Oplysninger og hændelser kan også være ændret af »Fortryd«; ellers modsiger de det navn, overskriften viser.
    if (harHaftFokus.current) { genhentPrivat(); void genhentOplysninger(); void genhentHaendelser(); }
    harHaftFokus.current = true;
  }, [genhentPrivat, genhentOplysninger, genhentHaendelser]));

  // Kan læserne ikke se personen, eller vides det ikke (heller ikke mens »Privat« hentes), ser de heller ikke oplysningerne.
  const skjult = privatHentes > 0 || privatH.data !== false || ev?.kanSes !== true;
  const markeringLaeserne = kildefeltTekst({ faktatype: 'forældre_ukendt', kilde: 'ingen', skjult });

  // Sektion-niveau "opret nyt fact"-form (operation B): hvilket felt + scratch-værdier.
  const [addFelt, setAddFelt] = useState<string | null>(null);
  const [addScratch, setAddScratch] = useState({ vaerdi: '', kilde: '' });

  const tidslinje = useMemo(() => buildTidslinje(haendelser, ev ?? { felter: {}, koen: null }), [haendelser, ev]);
  // En hentet markering forudfylder formularen — kun når det er en ANDEN markering (første hentning eller en ny
  // fact), så genindlæsningen efter en skrivning ikke overskriver tekst, redaktøren er i gang med at skrive.
  const markeringFactId = markering ? String(markering.factId) : null;
  const [forrigeMarkeringFactId, setForrigeMarkeringFactId] = useState<string | null>(null);
  if (markering && markeringFactId !== forrigeMarkeringFactId) {
    setForrigeMarkeringFactId(markeringFactId);
    setMarkGrade(markering.grade || GRADE_FORAELDER_UKENDT);
    setMarkKilde(markering.kilde ?? '');
  }

  // Navnene læses fra storen, når der hentes: gem-arket kan holde en ældre genhent-funktion, som ellers lagde gamle navne
  // tilbage. `??` holder modellen som ægte afhængighed (også for React Compiler), så der hentes igen, når den skifter.
  const relationerH = useHentning<PersonRelation[]>(noegle, useCallback(() => fetchPersonRelationer(id!, useStore.getState().redaktionAux ?? redaktionAux), [id, redaktionAux]));
  const relationer = relationerH.data ?? INGEN_RELATIONER;
  const [pickerType, setPickerType] = useState<'estate' | 'organisation' | null>(null);
  // »Tilføj hverv«: arket venter på forhåndsvisningen; hvervSvar siger, om der blev skrevet.
  const [hvervOrg, setHvervOrg] = useState<{ id: string; navn: string } | null>(null);
  const hvervSvar = useRef<{ svar: (gemt: boolean) => void; afvis: (fejl: Error) => void } | null>(null);
  const svarHverv = (gemt: boolean) => { hvervSvar.current?.svar(gemt); hvervSvar.current = null; };
  const valgtEntitet = useRef<{ objektType: string; objektId: string; navn: string } | null>(null);

  // Samme person (identitets-links, samme_som).
  const sammeSomH = useHentning<SammeSomLink[]>(noegle, useCallback(() => fetchSammeSomLinks(id!), [id]));
  const sammeSom = sammeSomH.data ?? INGEN_SAMME_SOM;
  // #775: »Skift sted« på et faktakort — arket åbnes for ét faktum og afløses af forhåndsvisningen.
  const [skiftSted, setSkiftSted] = useState<{ factId: number; stedId: number | null; stedNavn: string | null; label: string } | null>(null);
  const [ssPicker, setSsPicker] = useState(false);
  // scratch: den valgte person + retning (kanoniskId = den der beholdes/foldes ind i).
  const [ssScratch, setSsScratch] = useState<{ personId: string; navn: string; kanoniskId: string } | null>(null);
  // Rå-db til rådgivende pre-flight. Review 37 M11: samme grundlag som den rigtige sammenlægning (ægteskaber + alle forældrekanter).
  const ssRawDb = useMemo(() => (redaktionModel ? prognoseGrundlag(redaktionModel)
    : { persons: [], unions: [], parentChild: [] }), [redaktionModel]);
  // Alle eksisterende samme_som-kanter til arkets fold-prognose (null = hentes, 'fejl' = kunne ikke hentes).
  // Uden dem ligner forældre, der allerede er koblet på tværs af udgaverne, konkurrerende forældre.
  const ssPersonId = ssScratch?.personId ?? null;
  const ssKanterH = useHentning<SameAsEdge[]>(ssPersonId, useCallback(
    () => fetchSammeSomPar().then((par) => par.map((p) => ({ alias: p.aId, canonical: p.bId }))), []));
  const ssKanter: SameAsEdge[] | null | 'fejl' = ssKanterH.status === 'fejl' ? 'fejl' : ssKanterH.data;

  // Familie (2C-2b): redigerbar partner+barn-sektion.
  const familieH = useHentning<PersonFamilie>(noegle, useCallback(() => fetchPersonFamilie(id!, useStore.getState().redaktionModel ?? redaktionModel), [id, redaktionModel]));
  const familie = familieH.data ?? INGEN_FAMILIE;

  // Add-flow state for familie:
  const [partnerPicker, setPartnerPicker] = useState(false);
  const [barnPickerFam, setBarnPickerFam] = useState<string | null>(null);
  const [unionScratch, setUnionScratch] = useState<{ personId: string; navn: string } | null>(null);
  const [barnScratch, setBarnScratch] = useState<{ familyId: string; personId: string; navn: string } | null>(null);
  const [flytBarnScratch, setFlytBarnScratch] = useState<{ fraFamilyId: string; personId: string; rolle: string; navn: string } | null>(null);

  // Materiale (mediehåndtering Slice 0g).
  const mediaH = useHentning<PersonMedia[]>(noegle, useCallback(() => fetchPersonMedia(id!), [id]));
  const media = mediaH.data ?? INGEN_MEDIA;
  const [mediaDetalje, setMediaDetalje] = useState<PersonMedia | null>(null);
  // Anvendelser og udrens-forhåndsvisning for det åbne medie; starter forfra for hvert medie, der åbnes.
  const mediaDetaljeId = mediaDetalje?.id ?? null;
  const anvendelseH = useHentning<MediaAnvendelse>(mediaDetaljeId, useCallback(() => fetchMediaAnvendelse(mediaDetaljeId!), [mediaDetaljeId]));
  const mediaAnvendelse = anvendelseH.data ?? undefined;
  const mediaAnvendelseFejl = anvendelseH.status === 'fejl' ? 'Kunne ikke kontrollere anvendelser. Sletning er blokeret.' : '';
  const udrensId = mediaDetalje?.uploadStatus === 'fjernet' ? mediaDetalje.id : null;
  const udrensH = useHentning<UdrensPreview>(udrensId, useCallback(() => fetchUdrensPreview(udrensId!), [udrensId]));
  const udrensPreview = udrensH.data ?? undefined;
  const [uploadSheetOpen, setUploadSheetOpen] = useState(false);
  const [vaelgEksisterendeOpen, setVaelgEksisterendeOpen] = useState(false);
  const refreshMedia = mediaH.genhent;
  const { uris: mediaUris, thumbUris: mediaThumbUris } = useMediaAndThumbUris(
    media.map((m) => ({ id: m.id, storage_path: m.storagePath, thumb_storage_path: m.thumbStoragePath })),
    (m) => m.thumb_storage_path,
  );

  async function erstatMediaFil(m: PersonMedia) {
    try {
      const picked = await pickImage();
      if (!picked) return;
      const built = await buildVariants(picked);
      const existing = await fetchExistingMediaBySha(built.sha256);
      if (existing?.id === m.id) {
        Alert.alert('Erstat stoppet', 'Filen er identisk med den nuværende — ingen ændring.');
        return;
      }
      if (existing) {
        Alert.alert('Erstat stoppet', `Billedet findes allerede som medie ${existing.id}. Brug Tilknyt i stedet.`);
        return;
      }
      setPending({
        art: 'erstatMediaFil', subjektType: 'person', subjektId: id!, mediaId: m.id,
        payload: {
          localUri: built.large.uri, storagePath: built.large.storagePath,
          mimeType: built.large.mimeType, byteSize: built.large.byteSize,
          bredde: built.large.bredde, hoejde: built.large.hoejde,
          sha256: built.sha256, originalFilnavn: picked.fileName ?? undefined,
          varianter: [built.thumb, built.medium],
        },
      });
      setMediaDetalje(null);
    } catch (error) {
      Alert.alert('Erstat fil fejlede', String((error as Error)?.message ?? error));
    }
  }

  function onAction(a: FaktaAction) {
    if (a.type === 'skiftSted') {
      setSkiftSted({ factId: a.factId, stedId: a.stedId, stedNavn: a.stedNavn, label: a.label });
    } else if (a.type === 'gørKonklusion') {
      setPending({
        art: 'setKonklusion',
        subjektType: 'person',
        subjektId: id!,
        assertionId: String(a.assertionId),
      });
    } else if (a.type === 'slet') {
      setPending({
        art: 'sletOplysning',
        subjektType: 'person',
        subjektId: id!,
        assertionId: String(a.assertionId),
      });
    } else if (a.type === 'redigér') {
      setPending({
        art: 'redigerOplysning',
        subjektType: 'person',
        subjektId: id!,
        assertionId: String(a.assertionId),
        felt: a.felt,
        vaerdi: a.vaerdi,
        kildeFritekst: a.kilde,
        ...(a.dato !== undefined ? { payload: { dateRaw: a.dato } } : {}),
      });
    } else if (a.type === 'tilføj') {
      // Operation A: ny oplysning til DETTE fact (fact-målrettet).
      setPending({
        art: 'tilfoejOplysning',
        subjektType: 'person',
        subjektId: id!,
        factId: String(a.factId),
        felt: a.felt,
        vaerdi: a.vaerdi,
        kildeFritekst: a.kilde,
        ...(a.dato !== undefined ? { payload: { dateRaw: a.dato } } : {}),
      });
    }
  }

  // Operation B: opret nyt distinkt fact (fx ny titel) fra sektion-knappen.
  function opretFakta(felt: string, vaerdi: string, kilde: string) {
    setPending({
      art: 'opretFakta',
      subjektType: 'person',
      subjektId: id!,
      felt,
      vaerdi,
      kildeFritekst: kilde || undefined,
    });
  }

  // #558: ny sjælden oplysning. En ny dekoration er altid et nyt fakta (red_opret_fakta — red_upsert_fakta ville
  // overskrive den viste orden); de andre fire tilbydes kun, når personen mangler dem, og følger web (upsert).
  function opretEkstra(felt: string, vaerdi: string, dato: string, kilde: string) {
    setPending({
      art: MANGE_FELT.has(felt) ? 'opretFakta' : 'fakta',
      subjektType: 'person',
      subjektId: id!,
      felt,
      vaerdi,
      kildeFritekst: kilde || undefined,
      ...(dato ? { payload: { dateRaw: dato } } : {}),
    });
  }

  // Efter en skrivning, og efter et kald uden svar (ændringen kan være gemt).
  function genhentEfterSkrivning(applied: Change | null, uafklaret = false) {
    void genindlaesRedaktion(undefined, { uafklaret }); // navn og årstal kommer fra modellen (R39-10); skærmen og ugemt tekst bliver stående
    if (applied?.art === 'setPrivat') genhentPrivat();
    // Genindlæsningerne kasserer selv ældre svar; en fejl vises i sektionen med »Prøv igen«.
    void evH.genhent();
    void haendelserH.genhent();
    void storiesH.genhent();
    void markeringH.genhent();
    setForaeldreReload((k) => k + 1);
    void relationerH.genhent();
    void familieH.genhent();
    void sammeSomH.genhent();
    if (['uploadMedia','opdaterMedia','genopretMedia','mediaRettigheder','fjernMedia','sletRelation','tilknytMedia','erstatMediaFil','udrensMedia','saetPortraet'].includes(applied?.art ?? '')) {
      void refreshMedia();
    }
  }

  if (redaktionStatus === 'idle' || redaktionStatus === 'loading') return <CenterMsg title="Person">Henter…</CenterMsg>;
  if (redaktionStatus === 'error') return <CenterMsg title="Person" onProevIgen={() => { void loadRedaktionModel(); }}>Kunne ikke hente redaktion-data.</CenterMsg>;
  if (!person) return <CenterMsg title="Person" onProevIgen={() => { void genindlaesRedaktion(); }}>Personen blev ikke fundet.</CenterMsg>;

  // Kun efter en fejl i et ark: hvilket det var, vides ikke, så alle lukkes. De, der selv gemmer, har hver sin grænse.
  const lukArk = () => {
    setPickerType(null); setSkiftSted(null); setPartnerPicker(false); setUnionScratch(null); setBarnPickerFam(null);
    setBarnScratch(null); setFlytBarnScratch(null); setSsPicker(false); setSsScratch(null); setMediaDetalje(null);
    setVaelgEksisterendeOpen(false);
    // Et udkast, hvis gem ikke fik svar, må ikke forsvinde med arket.
    if (storyEditor?.uafklaret) setParkerede((alle) => [...alle, storyEditor]);
    setStoryEditor(null);
  };
  const datoeFor = (pid: string) => ({ foedsel: redaktionModel?.byId?.[pid]?.born ?? null, doed: redaktionModel?.byId?.[pid]?.died ?? null });

  return (
    <View style={{ flex: 1, backgroundColor: Colors.surfaceGround }}>
      <TopBar title={person.name} />
      <ScrollView contentContainerStyle={{ padding: 16 }}>
        <View style={{ alignItems: 'center', marginBottom: 16 }}>
          <InitialBadge name={person.name} size={56} bg={Colors.bordeauxTint} />
          <Serif size={25} style={{ marginTop: 8 }}>{person.name}</Serif>
          <Mono size={9} color={Colors.inkMuted}>id {String(person.id)} · {ev?.koen ?? '—'}</Mono>
          <Pressable onPress={() => router.push(`/redaktion/historik/${id}` as never)} style={{ marginTop: 6 }}>
            <BtnLabel size={12.5} color={Colors.bordeaux}>📜 Historik</BtnLabel>
          </Pressable>
        </View>

        {/* Skrivemode (global, samme state som dashboard/konto) — placeret her så man kan
            slå LIVE til lige hvor man skriver (in-app-nav til personer = plan 2). */}
        <View style={[editorStyles.skrivemode, dryRun ? editorStyles.skrivemodeDry : editorStyles.skrivemodeLive]}>
          <View style={{ flex: 1 }}>
            <Mono size={8} color={Colors.inkMuted}>SKRIVEMODE (HELE SESSIONEN)</Mono>
            <Mono size={11} color={dryRun ? Colors.inkMuted : Colors.live}>
              {dryRun ? 'Dry-run · skriver ikke' : 'LIVE · skriver til basen'}
            </Mono>
          </View>
          <Switch
            value={dryRun}
            onValueChange={setDryRun}
            thumbColor={dryRun ? Colors.inkMuted : Colors.live}
            trackColor={{ false: Colors.dangerTint, true: Colors.surfaceSunken }}
          />
        </View>

        {/* Handlingsrække: Privat-toggle + Slet-knap */}
        <View style={editorStyles.handlingsraekke}>
          <View style={editorStyles.privatRow}>
            {privatH.status === 'fejl' && !privatHentes ? (
              <HenteFejl hvad="om personen er privat" onProevIgen={genhentPrivat} />
            ) : (<>
              <Body size={13} style={{ marginRight: 8 }}>Privat</Body>
              {privatH.data === null || privatHentes ? <Mono size={9} color={Colors.inkMuted}>Henter…</Mono> : (
                <Switch
                  accessibilityLabel="Privat"
                  value={privatH.data}
                  onValueChange={(nyVaerdi) => setPending({
                    art: 'setPrivat',
                    subjektType: 'person',
                    subjektId: id!,
                    payload: { privat: nyVaerdi },
                  })}
                  thumbColor={privatH.data ? Colors.bordeaux : Colors.inkMuted}
                  trackColor={{ false: Colors.surfaceSunken, true: Colors.bordeauxFillLight2 }}
                />
              )}
            </>)}
          </View>
          <Pressable
            style={editorStyles.sletKnap}
            onPress={() => setConfirmDeleteOpen(true)}
          >
            <BtnLabel color={Colors.danger}>{'🗑 '}Slet person</BtnLabel>
          </Pressable>
        </View>

        {/* "Forældre ukendt"-markering (docs/reviews/25): kilden forbinder ikke opad → kandidat-kolonne. */}
        <View style={{ marginBottom: 12, borderWidth: 1, borderColor: markering ? Colors.bordeauxFillLight2 : Border.light, borderRadius: Radius.card, padding: 12, backgroundColor: markering ? '#faf1dc' : Colors.surfaceRaised }}>
          <Mono size={9} color={Colors.goldInk} style={{ marginBottom: 8, letterSpacing: 9 * 0.12, textTransform: 'uppercase' }}>Forældre ukendt — kilden forbinder ikke opad</Mono>
          {markeringH.status === 'fejl' ? (
            <HenteFejl hvad="markeringen" onProevIgen={markeringH.genhent} />
          ) : markeringH.status === 'henter' ? (
            <Mono size={9} color={Colors.inkMuted}>Henter…</Mono>
          ) : (<>
          {markering ? (
            <Body size={12.5} style={{ marginBottom: 8, lineHeight: 17 }}>
              Markeret: {markering.grade === GRADE_FORAELDER_UKENDT ? 'forælder findes, men ukendt' : 'ingen forbindelse angivet'}{markering.kilde ? ` · kilde: ${markering.kilde}` : ''}.
            </Body>
          ) : null}
          <View style={{ flexDirection: 'row', gap: 6, marginBottom: 8 }}>
            {[GRADE_FORAELDER_UKENDT, GRADE_INGEN_FORBINDELSE].map((g) => (
              <Pressable key={g} onPress={() => setMarkGrade(g)} style={{ flex: 1, paddingVertical: 7, borderRadius: Radius.field, borderWidth: 1.5, borderColor: markGrade === g ? Colors.bordeaux : Border.light, backgroundColor: markGrade === g ? Colors.bordeauxFillLight2 : Colors.surfaceRaised, alignItems: 'center' }}>
                <Mono size={9} color={markGrade === g ? Colors.bordeaux : Colors.inkMuted}>{g === GRADE_FORAELDER_UKENDT ? 'FORÆLDER UKENDT' : 'INGEN FORBINDELSE'}</Mono>
              </Pressable>
            ))}
          </View>
          <TextInput value={markKilde} onChangeText={setMarkKilde} placeholder="Kilde (fx DAA 1939 s.97)" placeholderTextColor={Colors.inkMuted} accessibilityHint={markeringLaeserne}
            style={{ fontSize: 13, paddingHorizontal: 10, paddingVertical: 8, borderRadius: Radius.field, borderWidth: 1, borderColor: Border.light, backgroundColor: Colors.surfaceRaised, color: Colors.ink, marginBottom: 8 }} />
          <Body size={12} color={Colors.inkMuted} style={{ marginBottom: 8 }}>{markeringLaeserne}</Body>
          <View style={{ flexDirection: 'row', gap: 8 }}>
            <Pressable onPress={() => setPending({ art: 'markerForaeldreUkendt', subjektType: 'person', subjektId: id!, vaerdi: markGrade, kildeFritekst: markKilde.trim() || undefined })}
              style={{ flex: 1, paddingVertical: 9, borderRadius: Radius.field, backgroundColor: Colors.bordeaux, alignItems: 'center' }}>
              <BtnLabel color={Colors.inkOnInverse}>{markering ? 'Opdatér markering' : 'Markér'}</BtnLabel>
            </Pressable>
            {markering ? (
              <Pressable onPress={() => setPending({ art: 'tilbagetraekFakta', subjektType: 'person', subjektId: id!, factId: String(markering.factId) })}
                style={{ paddingVertical: 9, paddingHorizontal: 14, borderRadius: Radius.field, borderWidth: 1, borderColor: Colors.danger, alignItems: 'center' }}>
                <BtnLabel color={Colors.danger}>Fjern</BtnLabel>
              </Pressable>
            ) : null}
          </View>
          </>)}
        </View>

        {/* Panelet bruger samme-person-links til at finde konkurrerende forældre; uden dem vises det ikke. */}
        <SektionGraense navn="Forældre" tegn={() => (<>
        {sammeSomH.status === 'fejl' ? (
          <HenteFejl hvad="forældre (samme-person-links mangler)" onProevIgen={sammeSomH.genhent} />
        ) : id ? <ForaeldrePaastandePanel personId={id} onChange={setPending} sammeSom={sammeSom} reloadKey={foraeldreReload} /> : null}
        </>)} />

        {showAnn ? (
          <Mono size={10} color={Colors.bordeaux} style={{ marginBottom: 12 }}>
            Konklusion ← oplysninger. Hver oplysning er én kildes udsagn.
          </Mono>
        ) : null}
        <SektionGraense navn="Oplysninger" tegn={() => (<>
        {/* Fejler en genhentning, bliver kortene stående under fejlen: de holder tekst, der ikke er gemt. */}
        {evH.status === 'fejl' ? <HenteFejl hvad="personens oplysninger" onProevIgen={evH.genhent} /> : null}
        {ev === null ? (evH.status === 'fejl' ? null : (
          <Mono size={9} color={Colors.inkMuted} style={{ marginVertical: 8 }}>Henter oplysninger…</Mono>
        )) : (<>
        {FELTER.map((felt) => {
          const facts = ev?.felter[felt] ?? [];
          return (
            <View key={felt} style={{ marginBottom: 6 }}>
              <Mono size={9} color={Colors.goldInk} style={{ marginTop: 6, marginBottom: 4 }}>
                {(FELT_LABEL[felt] ?? felt).toUpperCase()}
              </Mono>
              {facts.length === 0 ? (
                <Mono size={9} color={Colors.inkMuted} style={{ marginBottom: 8 }}>— ingen oplysninger</Mono>
              ) : (
                facts.map((fe) => (
                  <FaktaKort skjult={skjult} key={fe.factId} felt={felt} evidens={fe} hideFeltLabel label={FELT_LABEL[felt] ?? felt} onAction={onAction} />
                ))
              )}
              {/* Operation B: opret nyt distinkt fact under feltet (fx ny titel). */}
              {addFelt === felt ? (
                <View style={editorStyles.addForm}>
                  <TextInput
                    style={personEditorSheetStyles.addInput}
                    placeholder={`Ny ${FELT_LABEL[felt] ?? felt}…`}
                    placeholderTextColor={Colors.inkMuted}
                    value={addScratch.vaerdi}
                    onChangeText={(v) => setAddScratch((s) => ({ ...s, vaerdi: v }))}
                    autoFocus
                  />
                  <TextInput
                    style={personEditorSheetStyles.addInput}
                    placeholder="Kilde (valgfri)"
                    accessibilityHint={kildefeltTekst({ faktatype: FELT_FAKTATYPE[felt] ?? felt, kilde: 'ingen', skjult })}
                    placeholderTextColor={Colors.inkMuted}
                    value={addScratch.kilde}
                    onChangeText={(v) => setAddScratch((s) => ({ ...s, kilde: v }))}
                  />
                  <Body size={12} color={Colors.inkMuted} style={{ marginBottom: 8 }}>{kildefeltTekst({ faktatype: FELT_FAKTATYPE[felt] ?? felt, kilde: 'ingen', skjult })}</Body>
                  {addUafklaret ? (
                    <Body size={12} color={Colors.danger}>Vi fik intet svar. Se efter på listen, før du gemmer igen.</Body>
                  ) : null}
                  <View style={{ flexDirection: 'row', gap: 8 }}>
                    <Pressable
                      style={personEditorSheetStyles.addOpret}
                      onPress={() => {
                        if (!addScratch.vaerdi.trim()) return;
                        opretFakta(felt, addScratch.vaerdi.trim(), addScratch.kilde.trim());
                      }}
                    >
                      <BtnLabel color="#fff">Opret</BtnLabel>
                    </Pressable>
                    <Pressable style={personEditorSheetStyles.addAnnuller} onPress={() => setAddFelt(null)}>
                      <BtnLabel color={Colors.inkMuted}>Annullér</BtnLabel>
                    </Pressable>
                  </View>
                </View>
              ) : (
                <Pressable
                  onPress={() => { setAddFelt(felt); setAddScratch({ vaerdi: '', kilde: '' }); setAddUafklaret(false); }}
                  style={{ paddingVertical: 6 }}
                >
                  <Mono size={9} color={Colors.bordeaux}>+ Ny {FELT_LABEL[felt] ?? felt}</Mono>
                </Pressable>
              )}
            </View>
          );
        })}

        {/* #558: dekoration, tilnavn, adling, klosterindgang, dødsårsag — kun når personen har dem. */}
        <EkstraOplysninger skjult={skjult} felter={ev?.felter ?? {}} onAction={onAction} onOpret={opretEkstra} />

        {/* Køn (redigerbart — arbejdsværdi, ikke et fact) */}
        <View style={{ marginBottom: 6 }}>
          <Mono size={9} color={Colors.goldInk} style={{ marginTop: 6, marginBottom: 4 }}>KØN</Mono>
          <View style={{ flexDirection: 'row', gap: 8 }}>
            {(['mand', 'kvinde', 'ukendt'] as const).map((k) => {
              const aktiv = (ev?.koen ?? 'ukendt') === k;
              return (
                <Pressable key={k}
                  style={[personEditorSheetStyles.koenPille, aktiv && personEditorSheetStyles.koenPilleAktiv]}
                  onPress={() => setPending({ art: 'fakta', subjektType: 'person', subjektId: id!, felt: 'koen', vaerdi: k })}>
                  <BtnLabel size={12} color={aktiv ? '#fff' : Colors.inkMuted}>{k}</BtnLabel>
                </Pressable>
              );
            })}
          </View>
        </View>
        </>)}
        </>)} />

        <SektionGraense navn="Hændelser" tegn={() => (<>
        {haendelserH.status === 'fejl' ? (
          <HenteFejl hvad="hændelserne" onProevIgen={haendelserH.genhent} />
        ) : (
        <HaendelseTidslinje poster={tidslinje}
          onSetStatus={(haendelseId, status) => setPending({
            art: 'haendelseStatus', subjektType: 'person', subjektId: id!, haendelseId, status,
          })}
          onNyHistorie={(post) => {
            const prefill = storyPrefillFraPost(post);
            setStoryEditor({ storyId: null, titel: '', tekst: prefill.tekst, privat: false,
              haendelseId: prefill.haendelseId, dateMin: prefill.dateMin ?? '',
              dateMax: prefill.dateMax ?? '', dateQualifier: prefill.dateQualifier ?? '',
              dateRaw: prefill.dateRaw ?? '',
              kilder: prefill.kilder.map((k) => ({ sourceId: k.sourceId, side: k.side ?? '' })) });
          }} />
        )}
        </>)} />

        <SektionGraense navn="Minihistorier" tegn={() => (
        <View style={editorStyles.narrativSektion}>
          <Mono size={10} color={Colors.inkMuted} style={{ marginBottom: 7 }}>MINIHISTORIER · ALLE STATUSSER</Mono>
          {storiesH.status === 'fejl' ? <HenteFejl hvad="historierne" onProevIgen={storiesH.genhent} /> : null}
          {parkerede.map((udkast, index) => {
            const fjern = () => setParkerede((alle) => alle.filter((_, i) => i !== index));
            return (
              <View key={index} style={editorStyles.storyCard}>
                <Body size={12} color={Colors.danger}>Udkast, der måske ikke er gemt: {udkast.titel || udkast.tekst}</Body>
                <View style={editorStyles.storyStatusRow}>
                  <Pressable onPress={() => { fjern(); setStoryEditor(udkast); }}>
                    <BtnLabel size={10} color={Colors.bordeaux}>Åbn udkastet</BtnLabel>
                  </Pressable>
                  <Pressable onPress={fjern}>
                    <BtnLabel size={10} color={Colors.inkMuted}>Kassér</BtnLabel>
                  </Pressable>
                </View>
              </View>
            );
          })}
          {stories.map((story) => (
            <View key={story.id} style={editorStyles.storyCard}>
              <Serif size={17}>{story.titel || 'Historie uden titel'}</Serif>
              <Body size={13} color={Colors.inkSecondary} style={{ marginTop: 3 }}>{story.tekst}</Body>
              <View style={editorStyles.storyStatusRow}>
                {(['kladde', 'klar', 'publiceret', 'arkiveret'] as const).map((status) => {
                  const aktiv = story.status === status;
                  return <Pressable key={status}
                    style={[personEditorSheetStyles.koenPille, aktiv && personEditorSheetStyles.koenPilleAktiv]}
                    onPress={() => setPending({ art: 'setStoryStatus', subjektType: 'person', subjektId: id!,
                      storyId: story.id, storyStatus: status })}>
                    <BtnLabel size={9} color={aktiv ? '#fff' : Colors.inkMuted}>{status}</BtnLabel>
                  </Pressable>;
                })}
                <Pressable style={editorStyles.storyEditButton} onPress={() => setStoryEditor({
                  storyId: story.id, titel: story.titel ?? '', tekst: story.tekst, privat: story.privat,
                  haendelseId: story.haendelseId, dateMin: story.dato.min ?? '', dateMax: story.dato.max ?? '',
                  dateQualifier: story.dato.qualifier ?? '', dateRaw: story.dato.raw ?? '',
                  kilder: story.kilder.map((k) => ({ sourceId: k.sourceId, side: k.side ?? '' })),
                })}>
                  <BtnLabel size={10} color={Colors.bordeaux}>Redigér</BtnLabel>
                </Pressable>
              </View>
            </View>
          ))}
          {storiesH.status === 'ok' && !stories.length ? <Mono size={9} color={Colors.inkMuted}>Ingen historier endnu.</Mono> : null}
          {storiesH.status === 'henter' && !stories.length ? <Mono size={9} color={Colors.inkMuted}>Henter…</Mono> : null}
        </View>
        )} />

        <SektionGraense navn="Biografi">
          <NarrativEditor subjektType="person" subjektId={id!} media={media} mediaThumbUris={mediaThumbUris} />
        </SektionGraense>

        {/* Materiale (mediehåndtering Slice 0g+0h) */}
        <SektionGraense navn="Materiale" tegn={() => (
        <View style={editorStyles.narrativSektion}>
          <Mono size={10} color={Colors.inkMuted} style={{ marginBottom: 6 }}>Materiale</Mono>
          {mediaH.status === 'fejl' ? <HenteFejl hvad="materialet" onProevIgen={mediaH.genhent} /> : null}
          <MediaGallery
            media={media}
            mediaUris={mediaUris}
            mediaThumbUris={mediaThumbUris}
            onVaelg={setMediaDetalje}
            onFjern={(m) => setPending({ art: 'sletRelation', subjektType: 'person', subjektId: id!, relationId: m.relationId })}
            onGenopret={(m) => setPending({ art: 'genopretMedia', subjektType: 'person', subjektId: id!, mediaId: m.id })}
          />
          <View style={{ flexDirection: 'row', gap: 16 }}>
            <Pressable style={{ paddingVertical: 6 }} onPress={() => setUploadSheetOpen(true)}>
              <Mono size={9} color={Colors.bordeaux}>+ Tilføj billede</Mono>
            </Pressable>
            <Pressable style={{ paddingVertical: 6 }} onPress={() => setVaelgEksisterendeOpen(true)}>
              <Mono size={9} color={Colors.bordeaux}>Vælg eksisterende billede</Mono>
            </Pressable>
          </View>
        </View>
        )} />

        {/* Familie & relationer */}
        <SektionGraense navn="Familie og relationer" tegn={() => (redaktionModel ? (() => {
          const kld = redaktionAux?.sourcesBy[id!] ?? [];
          const PersonRad = ({ pid, navn }: { pid: string | null; navn: string }) => (
            <Pressable style={personEditorSheetStyles.relRad} disabled={!pid}
              onPress={() => pid && router.push(`/redaktion/person/${pid}` as never)}>
              <InitialBadge name={navn} size={28} />
              <Body size={14} style={{ marginLeft: 8 }}>{navn}</Body>
            </Pressable>
          );
          return (
            <View style={editorStyles.relSektion}>
              {familieH.status === 'fejl' ? <HenteFejl hvad="familien" onProevIgen={familieH.genhent} /> : null}
              {familieH.status === 'henter' && !familieH.data ? <Mono size={9} color={Colors.inkMuted}>Henter familie…</Mono> : null}
              {/* ÆGTEFÆLLER + BØRN (redigerbart, pr. union) */}
              {familie.somPartner.map((u) => (
                <View key={u.familyId}>
                  <Mono size={9} color={Colors.goldInk} style={editorStyles.relLabel}>{u.type === 'ugift union' ? 'MEDFORÆLDER' : 'ÆGTEFÆLLE'}</Mono>
                  <View style={{ flexDirection: 'row', gap: 4, flexWrap: 'wrap' }}>
                    {FAMILIE_ARTER.map(({ type, tekst }) => (
                      <Pressable key={type} style={[personEditorSheetStyles.koenPille, u.type === type && personEditorSheetStyles.koenPilleAktiv]}
                        onPress={() => { if (u.type !== type) setPending({ art: 'setFamilieType', subjektType: 'person', subjektId: id!, familyId: u.familyId, payload: { type } }); }}>
                        <BtnLabel size={10} color={u.type === type ? '#fff' : Colors.inkMuted}>{tekst}</BtnLabel>
                      </Pressable>
                    ))}
                  </View>
                  {u.partnere.map((pt) => (
                    <FamilieEditRad key={pt.personId} label={pt.navn} aar={pt.aar} konfidens={pt.konfidens}
                      onOpen={() => router.push(`/redaktion/person/${pt.personId}` as never)}
                      onKonfidens={(k) => setPending({ art: 'setFamilieKonfidens', subjektType: 'person', subjektId: id!, familyId: u.familyId, personId: pt.personId, rolle: 'partner', konfidens: k })}
                      onSlet={() => setPending({ art: 'sletFamilieLink', subjektType: 'person', subjektId: id!, familyId: u.familyId, personId: pt.personId, rolle: 'partner' })} />
                  ))}
                  <Mono size={9} color={Colors.goldInk} style={editorStyles.relLabel}>BØRN</Mono>
                  {u.boern.map((b, i) => {
                    const opOrdinal = nudgeOrdinal(u.boern, i, 'op');
                    const nedOrdinal = nudgeOrdinal(u.boern, i, 'ned');
                    return (
                      <FamilieEditRad key={`${b.personId}-${b.rolle}`} label={b.navn + (b.rolle !== 'barn' ? ' · ' + b.rolle : '')} aar={b.aar} konfidens={b.konfidens}
                        onOpen={() => router.push(`/redaktion/person/${b.personId}` as never)}
                        onKonfidens={(k) => setPending({ art: 'setFamilieKonfidens', subjektType: 'person', subjektId: id!, familyId: u.familyId, personId: b.personId, rolle: b.rolle, konfidens: k })}
                        onSlet={() => setPending({ art: 'sletFamilieLink', subjektType: 'person', subjektId: id!, familyId: u.familyId, personId: b.personId, rolle: b.rolle })}
                        onOp={opOrdinal == null ? undefined : () => setPending({ art: 'setFamilieOrdinal', subjektType: 'person', subjektId: id!, familyId: u.familyId, personId: b.personId, rolle: b.rolle, ordinal: opOrdinal })}
                        onNed={nedOrdinal == null ? undefined : () => setPending({ art: 'setFamilieOrdinal', subjektType: 'person', subjektId: id!, familyId: u.familyId, personId: b.personId, rolle: b.rolle, ordinal: nedOrdinal })}
                        onFlyt={() => setFlytBarnScratch({ fraFamilyId: u.familyId, personId: b.personId, rolle: b.rolle, navn: b.navn })} />
                    );
                  })}
                  <Pressable style={{ paddingVertical: 6 }} onPress={() => setBarnPickerFam(u.familyId)}>
                    <Mono size={9} color={Colors.bordeaux}>+ Tilføj barn</Mono>
                  </Pressable>
                </View>
              ))}
              {familieH.status === 'ok' ? (
                <Pressable style={{ paddingVertical: 6 }} onPress={() => setPartnerPicker(true)}>
                  <Mono size={9} color={Colors.bordeaux}>+ Tilføj partner (ny union)</Mono>
                </Pressable>
              ) : null}

              {/* FORÆLDRE (somBarn) — forældre read-only; konfidens+slet redigerbart */}
              {familie.somBarn.map((sb) => (
                <View key={sb.familyId}>
                  <Mono size={9} color={Colors.goldInk} style={editorStyles.relLabel}>FORÆLDRE{sb.rolle !== 'barn' ? ` · ${sb.rolle}` : ''}</Mono>
                  {sb.foraeldre.map((f) => <PersonRad key={f.personId} pid={f.personId} navn={f.navn} />)}
                  <View style={personEditorSheetStyles.relEditRad}>
                    <KonfidensVaelger vaerdi={sb.konfidens}
                      onVael={(k) => setPending({ art: 'setFamilieKonfidens', subjektType: 'person', subjektId: id!, familyId: sb.familyId, personId: id!, rolle: sb.rolle, konfidens: k })} />
                    {/* Fjerner barnets membership i HELE forældre-familien (begge forældre afkobles —
                        modellen kan ikke afkoble én forælder uden at flytte barnet). Dry-run-preview =
                        bekræftelses-gate (cycle 07 Codex H3: tidligere label "afkobl forælder" var misvisende). */}
                    <Pressable onPress={() => setPending({ art: 'sletFamilieLink', subjektType: 'person', subjektId: id!, familyId: sb.familyId, personId: id!, rolle: sb.rolle })}>
                      <Mono size={9} color={Colors.danger}>🗑 fjern fra denne forældre-familie</Mono>
                    </Pressable>
                  </View>
                </View>
              ))}

              {/* HVERV (redigerbart) */}
              <Mono size={9} color={Colors.goldInk} style={editorStyles.relLabel}>HVERV</Mono>
              {relationerH.status === 'fejl' ? <HenteFejl hvad="hverv og godser" onProevIgen={relationerH.genhent} /> : null}
              {relationer.filter((r) => r.art === 'hverv' || r.art === 'event').map((r) => (
                <View key={r.relationId} style={personEditorSheetStyles.relEditRad}>
                  <View style={{ flex: 1 }}>
                    <Body size={13}>{r.navn}{r.rolle ? ` · ${r.rolle}` : ''}</Body>
                    {r.periode ? <Mono size={9} color={Colors.inkMuted}>{r.periode}</Mono> : null}
                  </View>
                  {/* Kun hverv (organisation) er redigerbart; historical_event vises read-only
                      (cycle 06 NEW1 — undgå utilsigtet sletning af event-evidens uden for scope). */}
                  {r.art === 'hverv' ? (
                    <Pressable onPress={() => setPending({ art: 'sletRelation', subjektType: 'person', subjektId: id!, relationId: String(r.relationId) })}>
                      <Mono size={9} color={Colors.danger}>🗑</Mono>
                    </Pressable>
                  ) : null}
                </View>
              ))}
              <Pressable style={{ paddingVertical: 6 }} accessibilityRole="button" onPress={() => setPickerType('organisation')}>
                <Mono size={9} color={Colors.bordeaux}>+ Tilføj hverv</Mono>
              </Pressable>

              {/* GODSER (redigerbart) */}
              <Mono size={9} color={Colors.goldInk} style={editorStyles.relLabel}>GODSER</Mono>
              {relationer.filter((r) => r.art === 'gods').map((r) => (
                <View key={r.relationId} style={personEditorSheetStyles.relEditRad}>
                  <View style={{ flex: 1 }}>
                    <Body size={13}>{r.navn}{r.rolle ? ` · ${r.rolle}` : ''}</Body>
                    {r.periode ? <Mono size={9} color={Colors.inkMuted}>{r.periode}</Mono> : null}
                  </View>
                  <Pressable onPress={() => setPending({ art: 'sletRelation', subjektType: 'person', subjektId: id!, relationId: String(r.relationId) })}>
                    <Mono size={9} color={Colors.danger}>🗑</Mono>
                  </Pressable>
                </View>
              ))}
              <Pressable style={{ paddingVertical: 6 }} onPress={() => { setPickerType('estate'); }}>
                <Mono size={9} color={Colors.bordeaux}>+ Tilføj gods (med kilde)</Mono>
              </Pressable>

              {/* SAMME PERSON (identitets-links) */}
              <Mono size={9} color={Colors.goldInk} style={editorStyles.relLabel}>SAMME PERSON</Mono>
              {sammeSomH.status === 'fejl' ? <HenteFejl hvad="samme-person-links" onProevIgen={sammeSomH.genhent} /> : null}
              {sammeSom.map((l) => (
                <View key={l.relationId} style={personEditorSheetStyles.relEditRad}>
                  <View style={{ flex: 1 }}>
                    <Body size={13}>{redaktionModel?.byId?.[l.modpartId]?.name ?? `#${l.modpartId}`}</Body>
                    <Mono size={9} color={Colors.inkMuted}>{l.retning === 'alias' ? 'denne foldes ind i' : 'foldes ind i denne'}</Mono>
                  </View>
                  <Pressable onPress={() => setPending({ art: 'fjernSammeSom', subjektType: 'person', subjektId: id!, relationId: l.relationId })}>
                    <Mono size={9} color={Colors.danger}>🗑</Mono>
                  </Pressable>
                </View>
              ))}
              {sammeSomH.status === 'ok' ? (
                <Pressable style={{ paddingVertical: 6 }} onPress={() => setSsPicker(true)}>
                  <Mono size={9} color={Colors.bordeaux}>+ Marker som samme person</Mono>
                </Pressable>
              ) : null}

              {kld.length ? (<><Mono size={9} color={Colors.goldInk} style={editorStyles.relLabel}>KILDER</Mono>
                {kld.map((s, i) => <View key={i} style={editorStyles.sekRad}><Body size={13}>{s.work}</Body><Mono size={9} color={Colors.inkMuted}>{s.ref}</Mono></View>)}</>) : null}
            </View>
          );
        })() : null)} />
      </ScrollView>

      <SektionGraense navn="Arket" onLuk={lukArk} tegn={() => (<>
      {pickerType ? (
        <EntitetPicker type={pickerType}
          onClose={() => setPickerType(null)}
          onValg={(v) => { valgtEntitet.current = v; }}
          onLukket={() => {
            // Vælgerens Modal er nu væk (iOS onDismiss / Android en frame efter), så den næste skærm kan
            // præsenteres. #749: et ejerforhold kræver kilde — gods går via godsets skærm med personen forvalgt.
            const v = valgtEntitet.current;
            valgtEntitet.current = null;
            setPickerType(null);
            if (!v) return;
            if (v.objektType === 'organisation') { setHvervOrg({ id: v.objektId, navn: v.navn }); return; }
            router.push(godsRuteMedForvalg(id!, v) as never);
          }} />
      ) : null}
      {skiftSted ? (
        <SkiftStedSheet factId={skiftSted.factId} stedId={skiftSted.stedId} stedNavn={skiftSted.stedNavn} label={skiftSted.label}
          onClose={() => setSkiftSted(null)}
          onGem={(tilId, navneform) => {
            setPending({ art: 'flytFaktaSted', subjektType: 'place', subjektId: tilId,
              payload: { factIds: [String(skiftSted.factId)], tilId, navneform, detalje: null } });
            setSkiftSted(null);
          }} />
      ) : null}
      {partnerPicker ? (
        <PersonPicker excludeId={id} onClose={() => setPartnerPicker(false)}
          onValg={(v) => setUnionScratch(v)} />
      ) : null}
      {unionScratch ? (
        <UnionTypeSheet partner={unionScratch} onClose={() => setUnionScratch(null)}
          onGem={(type, ordinal) => {
            setPending({ art: 'opretUnion', subjektType: 'person', subjektId: id!,
              payload: { partnerA: id, partnerB: unionScratch.personId, type, ordinal } });
            setUnionScratch(null);
          }} />
      ) : null}
      {barnPickerFam ? (
        <PersonPicker excludeId={id} onClose={() => setBarnPickerFam(null)}
          onValg={(v) => { setBarnScratch({ familyId: barnPickerFam, personId: v.personId, navn: v.navn }); setBarnPickerFam(null); }} />
      ) : null}
      {barnScratch ? (
        <BarnSheet scratch={barnScratch}
          advarsel={eraAdvarsel(
            redaktionModel?.byId?.[barnScratch.personId]?.born ?? null,
            // Fokus-personen er selv en forælder i denne union, men mapFamilieRows filtrerer
            // den ud af `partnere` — medtag dens datoer eksplicit, ellers er era-tjekket dødt
            // for unioner med kun én registreret forælder (almindeligt i DAA).
            [datoeFor(id!), ...(familie.somPartner.find((u) => u.familyId === barnScratch.familyId)?.partnere ?? []).map((pt) => datoeFor(pt.personId))]
          )}
          onClose={() => setBarnScratch(null)}
          onGem={(rolle, konfidens) => {
            setPending({ art: 'tilfoejBarn', subjektType: 'person', subjektId: id!,
              payload: { familyId: barnScratch.familyId, barnId: barnScratch.personId, rolle, konfidens } });
            setBarnScratch(null);
          }} />
      ) : null}
      {flytBarnScratch ? (
        <FlytBarnSheet barnNavn={flytBarnScratch.navn}
          andreUnioner={familie.somPartner.filter((u) => u.familyId !== flytBarnScratch.fraFamilyId)}
          onClose={() => setFlytBarnScratch(null)}
          onVael={(tilFamilyId) => {
            setPending({ art: 'flytBarn', subjektType: 'person', subjektId: id!,
              familyId: flytBarnScratch.fraFamilyId, tilFamilyId, personId: flytBarnScratch.personId, rolle: flytBarnScratch.rolle });
            setFlytBarnScratch(null);
          }} />
      ) : null}
      {ssPicker ? (
        <PersonPicker excludeId={id} onClose={() => setSsPicker(false)}
          onValg={(v) => { setSsScratch({ personId: v.personId, navn: v.navn, kanoniskId: id! }); setSsPicker(false); }} />
      ) : null}
      {mediaDetalje ? (
        <MediaDetaljeSheet
          media={mediaDetalje}
          uri={mediaUris[mediaDetalje.id]}
          thumbUri={mediaThumbUris[mediaDetalje.id]}
          anvendelse={mediaAnvendelse}
          anvendelseFejl={mediaAnvendelseFejl}
          onClose={() => setMediaDetalje(null)}
          onGemMetadata={(payload) => { setPending({ art: 'opdaterMedia', subjektType: 'person', subjektId: id!, mediaId: mediaDetalje.id, payload }); setMediaDetalje(null); }}
          onGemRettigheder={(payload) => { setPending({ art: 'mediaRettigheder', subjektType: 'person', subjektId: id!, mediaId: mediaDetalje.id, payload }); setMediaDetalje(null); }}
          onFjern={() => { setPending({ art: 'sletRelation', subjektType: 'person', subjektId: id!, relationId: mediaDetalje.relationId }); setMediaDetalje(null); }}
          onFjernTilknytning={(relationId) => { setPending({ art: 'sletRelation', subjektType: 'media', subjektId: mediaDetalje.id, relationId }); setMediaDetalje(null); }}
          onTilknyt={() => { const mediaId = mediaDetalje.id; setMediaDetalje(null); router.push({ pathname: '/redaktion/entitet/medie/[id]', params: { id: mediaId } }); }}
          onErstatFil={() => erstatMediaFil(mediaDetalje)}
          onUdrens={() => { setPending({ art: 'udrensMedia', subjektType: 'media', subjektId: mediaDetalje.id, mediaId: mediaDetalje.id }); setMediaDetalje(null); }}
          udrensPreview={udrensPreview}
          onSaetPortraet={(personId, mediaId) => {
            setPending({ art: 'saetPortraet', subjektType: 'person', subjektId: personId, personId, mediaId: mediaId ?? undefined });
            setMediaDetalje(null);
          }}
          onSlet={() => { setPending({ art: 'fjernMedia', subjektType: 'person', subjektId: id!, mediaId: mediaDetalje.id }); setMediaDetalje(null); }}
          onGenopret={() => { setPending({ art: 'genopretMedia', subjektType: 'person', subjektId: id!, mediaId: mediaDetalje.id }); setMediaDetalje(null); }}
        />
      ) : null}
      {vaelgEksisterendeOpen ? (
        <VaelgEksisterendeMedieSheet maalType="person" maalId={id!} harAllerede={media.map((m) => m.id)}
          onClose={() => setVaelgEksisterendeOpen(false)}
          onVaelg={(c) => { setVaelgEksisterendeOpen(false); setPending(c); }} />
      ) : null}
      {storyEditor ? (
        <StoryEditorSheet
          draft={storyEditor}
          sources={redaktionAux?.kildeListe ?? []}
          skjult={pending != null}
          onChange={setStoryEditor}
          onClose={() => {
            if (storyEditor.uafklaret) setParkerede((alle) => [...alle, storyEditor]);
            setStoryEditor(null);
          }}
          onGem={() => {
            const payload = {
              titel: storyEditor.titel.trim() || null, tekst: storyEditor.tekst.trim(),
              haendelseId: storyEditor.haendelseId, dateMin: storyEditor.dateMin || null,
              dateMax: storyEditor.dateMax || null, dateQualifier: storyEditor.dateQualifier || null,
              dateRaw: storyEditor.dateRaw || null, privat: storyEditor.privat,
            };
            setStoryKilderEfterGem(storyEditor.kilder);
            setPending(storyEditor.storyId == null
              ? { art: 'opretStory', subjektType: 'person', subjektId: id!, payload }
              : { art: 'redigerStory', subjektType: 'person', subjektId: id!, storyId: storyEditor.storyId, payload });
          }}
        />
      ) : null}
      {ssScratch ? (
        <SammeSomSheet
          redigeret={{ id: id!, navn: redaktionModel?.byId?.[id!]?.name ?? id! }}
          valgt={{ id: ssScratch.personId, navn: ssScratch.navn }}
          kanoniskId={ssScratch.kanoniskId}
          onByt={() => setSsScratch({ ...ssScratch, kanoniskId: ssScratch.kanoniskId === id! ? ssScratch.personId : id! })}
          prognose={foldePrognose(
            ssRawDb,
            ssKanter,
            { alias: ssScratch.kanoniskId === id! ? ssScratch.personId : id!, canonical: ssScratch.kanoniskId },
          )}
          onClose={() => setSsScratch(null)}
          onGem={() => {
            const aliasId = ssScratch.kanoniskId === id! ? ssScratch.personId : id!;
            setPending({ art: 'sammeSom', subjektType: 'person', subjektId: id!,
              payload: { aliasId, objektId: ssScratch.kanoniskId } });
            setSsScratch(null);
          }} />
      ) : null}
      </>)} />
      <SektionGraense navn="Hverv" skriver onLuk={() => { setHvervOrg(null); svarHverv(false); }} tegn={() => (<>
      {hvervOrg ? (
        <HvervSheet organisation={hvervOrg} kilder={redaktionAux?.kildeListe ?? []}
          onClose={() => setHvervOrg(null)}
          onGem={(v) => new Promise<boolean>((resolve, reject) => {
            hvervSvar.current = { svar: resolve, afvis: reject };
            setPending({ art: 'tilfoejEmbede', subjektType: 'person', subjektId: id!, payload: {
              organisationId: hvervOrg.id, rolle: v.rolle, periodeRaw: v.periode, naevntSom: v.naevntSom,
              sourceId: v.sourceId, sideTrykt: v.sideTrykt, citat: v.citat } });
          })} />
      ) : null}
      </>)} />
      <SektionGraense navn="Upload" skriver onLuk={() => setUploadSheetOpen(false)}>
        {uploadSheetOpen ? (
          <MediaUploadSheet
            target={{ afbildetPersonId: id! }}
            onClose={() => setUploadSheetOpen(false)}
            onApplied={refreshMedia}
            onGem={(payload) => {
              setPending({ art: 'uploadMedia', subjektType: 'person', subjektId: id!, payload });
              setUploadSheetOpen(false);
            }}
          />
        ) : null}
      </SektionGraense>
      <SektionGraense navn="Gem ændringen" skriver onLuk={() => { setPending(null); svarHverv(false); }}>
      <SkrivePreviewSheet
        change={pending}
        onClose={() => { setPending(null); svarHverv(false); }}
        // Et fejlet gem kan være nået frem, uden at svaret kom tilbage: spørg databasen, hvad der står.
        onError={() => { if (pending?.art === 'setPrivat') genhentPrivat(); }}
        onUafklaret={(gemt) => {
          if (gemt && pending?.art === 'opretStory') {
            setStoryEditor((d) => (d?.kilder.length ? { ...d, uafklaret: false, gemtUdenId: true } : null));
          } else if (pending?.art === 'opretStory' || pending?.art === 'redigerStory' || pending?.art === 'setStoryKilder') {
            setStoryEditor((d) => d && { ...d, uafklaret: true });
          }
          if (pending?.art === 'opretFakta' && pending.felt === addFelt) {
            setAddUafklaret(!gemt);
            if (gemt) { setAddFelt(null); setAddScratch({ vaerdi: '', kilde: '' }); }
          }
          if (pending?.art === 'tilfoejEmbede') {
            hvervSvar.current?.afvis(new Error('Vi fik intet svar. Gem igen: står hvervet der allerede, bliver det ikke gemt to gange.'));
            hvervSvar.current = null;
          }
          genhentEfterSkrivning(pending, true);
        }}
        onApplied={async (result) => {
          const applied = pending;
          if (applied?.art === 'tilfoejEmbede') { setHvervOrg(null); svarHverv(true); }
          const storageWarning = applied?.art === 'udrensMedia'
            ? await cleanupUdrensStorage(result, async (bucket, stier) => {
                if (!supabase) return { error: { message: 'Supabase ikke konfigureret' } };
                return supabase.storage.from(bucket).remove(stier);
              })
            : null;
          genhentEfterSkrivning(applied);
          if (applied?.art === 'opretFakta' && applied.felt === addFelt) {
            setAddFelt(null); setAddScratch({ vaerdi: '', kilde: '' }); setAddUafklaret(false);
          }
          if ((applied?.art === 'opretStory' || applied?.art === 'redigerStory') && storyKilderEfterGem) {
            const storyId = applied.storyId ?? Number(result);
            setStoryKilderEfterGem(null);
            if (Number.isFinite(storyId)) {
              // Historien findes nu: et nyt gem af udkastet skal rette den, ikke oprette en til.
              const liste = (kilder: StoryDraft['kilder']) => JSON.stringify(kilder.map((k) => [k.sourceId, k.side.trim()]));
              const gemte = stories.find((s) => s.id === storyId)?.kilder ?? [];
              const aendret = liste(storyKilderEfterGem) !== liste(gemte.map((k) => ({ sourceId: k.sourceId, side: k.side ?? '' })));
              setStoryEditor((d) => d && { ...d, storyId, uafklaret: false, kilderMangler: aendret });
              setPending({ art: 'setStoryKilder', subjektType: 'person', subjektId: id!, storyId,
                kilder: storyKilderEfterGem.map((k) => ({ sourceId: k.sourceId,
                  ...(k.side.trim() ? { side: k.side.trim() } : {}) })) });
              return;
            }
          }
          if (applied?.art === 'opretStory' || applied?.art === 'redigerStory' || applied?.art === 'setStoryKilder') {
            setStoryEditor(null);
          }
          setPending(null);
          if (storageWarning) Alert.alert('Storage-advarsel', storageWarning);
        }}
      />
      </SektionGraense>
      <SektionGraense navn="Slet person" skriver onLuk={() => setConfirmDeleteOpen(false)} tegn={() => (<>
      {confirmDeleteOpen ? (
        <SletBekraeftSheet
          personId={id!}
          onClose={() => setConfirmDeleteOpen(false)}
          onDeleted={() => {
            setConfirmDeleteOpen(false);
            router.back();
            void genindlaesRedaktion(); // ellers står den slettede person stadig i listerne
          }}
          onUafklaret={() => {
            setConfirmDeleteOpen(false);
            router.back();
            void genindlaesRedaktion(undefined, { uafklaret: true });
          }}
        />
      ) : null}
      </>)} />
    </View>
  );
}

function StoryEditorSheet({ draft, sources, skjult, onChange, onClose, onGem }: {
  draft: StoryDraft;
  /** Forhåndsvisningen er åben (kun én native Modal ad gangen). */
  skjult: boolean;
  sources: { id: string; titel: string; slags: string; udgave: string }[];
  onChange: (draft: StoryDraft) => void;
  onClose: () => void;
  onGem: () => void;
}) {
  const ord = draft.tekst.trim() ? draft.tekst.trim().split(/\s+/).length : 0;
  const setKilde = (index: number, value: Partial<StoryDraft['kilder'][number]>) =>
    onChange({ ...draft, kilder: draft.kilder.map((k, i) => i === index ? { ...k, ...value } : k) });
  return (
    <Modal visible={!skjult} transparent animationType="slide" onRequestClose={onClose}>
      <View style={storySheetStyles.backdrop}>
        <View style={storySheetStyles.sheet}>
          <View style={storySheetStyles.header}>
            <Serif size={21}>{draft.storyId == null ? 'Ny minihistorie' : `Redigér historie #${draft.storyId}`}</Serif>
            <Pressable onPress={onClose}><BtnLabel color={Colors.inkMuted}>Luk</BtnLabel></Pressable>
          </View>
          <ScrollView keyboardShouldPersistTaps="handled">
            {draft.gemtUdenId ? (
              <Body size={12} color={Colors.danger} style={{ marginBottom: 8 }}>
                Historien er gemt, men kilderne her er ikke gemt. Notér dem, luk, og åbn historien fra listen for at tilføje dem.
              </Body>
            ) : draft.uafklaret ? (
              <Body size={12} color={Colors.danger} style={{ marginBottom: 8 }}>
                Vi fik intet svar. Se efter på listen, om historien er der, før du gemmer igen. Er den der, så kontrollér kilderne.
              </Body>
            ) : draft.kilderMangler ? (
              <Body size={12} color={Colors.danger} style={{ marginBottom: 8 }}>
                Teksten er gemt, men kildelisten her er ikke gemt. Tryk »Gem historie« for at gemme den.
              </Body>
            ) : null}
            <TextInput style={storySheetStyles.input} value={draft.titel} placeholder="Titel (valgfri)"
              placeholderTextColor={Colors.inkMuted} onChangeText={(titel) => onChange({ ...draft, titel })} />
            <TextInput style={[storySheetStyles.input, storySheetStyles.textarea]} value={draft.tekst}
              placeholder="Omskriv til cirka 40–90 ord" placeholderTextColor={Colors.inkMuted}
              multiline textAlignVertical="top" onChangeText={(tekst) => onChange({ ...draft, tekst })} />
            <Mono size={8.5} color={Colors.inkMuted}>{ord} ord · vejledende norm 40–90</Mono>
            <View style={storySheetStyles.datoGrid}>
              {([['dateMin', 'Dato min'], ['dateMax', 'Dato max'], ['dateQualifier', 'Kvalifikator'], ['dateRaw', 'Dato som skrevet']] as const).map(([key, label]) => (
                <TextInput key={key} style={[storySheetStyles.input, storySheetStyles.datoInput]}
                  value={draft[key]} placeholder={label} placeholderTextColor={Colors.inkMuted}
                  onChangeText={(value) => onChange({ ...draft, [key]: value })} />
              ))}
            </View>
            <View style={storySheetStyles.privatRow}>
              <Body size={12}>Privat</Body>
              <Switch value={draft.privat} onValueChange={(privat) => onChange({ ...draft, privat })}
                trackColor={{ false: Border.light, true: Colors.bordeaux }} />
            </View>
            <Mono size={9} color={Colors.goldInk} style={{ marginTop: 10 }}>KILDER</Mono>
            {draft.kilder.map((k, index) => (
              <View key={`${k.sourceId}-${index}`} style={storySheetStyles.kildeCard}>
                <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={{ gap: 5 }}>
                  {sources.map((source) => {
                    const aktiv = Number(source.id) === k.sourceId;
                    return <Pressable key={source.id} onPress={() => setKilde(index, { sourceId: Number(source.id) })}
                      style={[storySheetStyles.sourcePill, aktiv && storySheetStyles.sourcePillActive]}>
                      <BtnLabel size={9} color={aktiv ? '#fff' : Colors.inkMuted}>{source.titel || source.udgave || `#${source.id}`}</BtnLabel>
                    </Pressable>;
                  })}
                </ScrollView>
                <TextInput style={storySheetStyles.input} value={k.side} placeholder="Side"
                  placeholderTextColor={Colors.inkMuted} onChangeText={(side) => setKilde(index, { side })} />
                <Pressable onPress={() => onChange({ ...draft, kilder: draft.kilder.filter((_, i) => i !== index) })}>
                  <BtnLabel size={10} color={Colors.bordeaux}>Fjern kilde</BtnLabel>
                </Pressable>
              </View>
            ))}
            <Pressable disabled={!sources.length} style={storySheetStyles.secondaryButton}
              onPress={() => onChange({ ...draft, kilder: [...draft.kilder, { sourceId: Number(sources[0].id), side: '' }] })}>
              <BtnLabel color={Colors.bordeaux}>+ Kilde</BtnLabel>
            </Pressable>
            <Pressable disabled={!draft.tekst.trim() || draft.gemtUdenId} style={[storySheetStyles.saveButton, (!draft.tekst.trim() || draft.gemtUdenId) && { opacity: 0.45 }]} onPress={onGem}>
              <BtnLabel color="#fff">Gem historie</BtnLabel>
            </Pressable>
          </ScrollView>
        </View>
      </View>
    </Modal>
  );
}

const storySheetStyles = StyleSheet.create({
  backdrop: { flex: 1, justifyContent: 'flex-end', backgroundColor: 'rgba(34,31,26,0.4)' },
  sheet: { maxHeight: '88%', backgroundColor: Colors.surfaceGround, borderTopLeftRadius: Radius.sheet,
    borderTopRightRadius: Radius.sheet, borderWidth: 1, borderColor: Border.light, padding: 18, paddingBottom: 34 },
  header: { flexDirection: 'row', justifyContent: 'space-between', alignItems: 'center', marginBottom: 10 },
  input: { borderWidth: 1, borderColor: Border.light, borderRadius: Radius.field,
    backgroundColor: Colors.surfaceRaised, color: Colors.ink, paddingHorizontal: 10, paddingVertical: 9, marginBottom: 7 },
  textarea: { minHeight: 116 },
  datoGrid: { flexDirection: 'row', flexWrap: 'wrap', gap: 6, marginTop: 9 },
  datoInput: { width: '48%', marginBottom: 0 },
  privatRow: { flexDirection: 'row', justifyContent: 'space-between', alignItems: 'center', marginTop: 8 },
  kildeCard: { borderWidth: 1, borderColor: Border.light, borderRadius: Radius.field, padding: 8, marginTop: 7 },
  sourcePill: { borderWidth: 1, borderColor: Border.light, borderRadius: Radius.field,
    paddingHorizontal: 8, paddingVertical: 5, marginBottom: 7 },
  sourcePillActive: { backgroundColor: Colors.bordeaux, borderColor: Colors.bordeaux },
  secondaryButton: { borderWidth: 1, borderColor: Colors.bordeaux, borderRadius: Radius.field,
    padding: 10, alignItems: 'center', marginTop: 8 },
  saveButton: { backgroundColor: Colors.bordeaux, borderRadius: Radius.field,
    padding: 13, alignItems: 'center', marginTop: 10 },
});

const editorStyles = StyleSheet.create({
  handlingsraekke: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-between',
    marginBottom: 16,
    paddingHorizontal: 4,
  },
  privatRow: {
    flexDirection: 'row',
    alignItems: 'center',
    flexShrink: 1,
    marginRight: 12,
  },
  sletKnap: {
    borderWidth: 1,
    borderColor: Colors.danger,
    borderRadius: Radius.field,
    paddingHorizontal: 12,
    paddingVertical: 8,
  },
  narrativSektion: {
    marginTop: 20,
    paddingTop: 16,
    borderTopWidth: 1,
    borderTopColor: Border.light,
  },
  storyStatusRow: { flexDirection: 'row', flexWrap: 'wrap', gap: 6, marginTop: 8, alignItems: 'center' },
  storyCard: { backgroundColor: Colors.surfaceRaised, borderWidth: 1, borderColor: Border.light,
    borderRadius: Radius.card, padding: 11, marginBottom: 8 },
  storyEditButton: { borderWidth: 1, borderColor: Colors.bordeaux, borderRadius: Radius.field,
    paddingHorizontal: 9, paddingVertical: 5 },
  addForm: {
    backgroundColor: Colors.surfaceRaised,
    borderWidth: 1,
    borderColor: Border.light,
    borderRadius: Radius.field,
    padding: 10,
    marginBottom: 8,
    gap: 8,
  },
  skrivemode: {
    flexDirection: 'row',
    alignItems: 'center',
    borderRadius: Radius.field,
    borderWidth: 1,
    paddingHorizontal: 14,
    paddingVertical: 10,
    marginBottom: 14,
  },
  skrivemodeDry: {
    backgroundColor: Colors.surfaceRaised,
    borderColor: Border.light,
  },
  skrivemodeLive: {
    backgroundColor: Colors.dangerTint,
    borderColor: Colors.live,
  },
  relSektion: {
    marginTop: 16,
    paddingTop: 14,
    borderTopWidth: 1,
    borderTopColor: Border.light,
  },
  relLabel: {
    marginTop: 10,
    marginBottom: 4,
  },
  sekRad: {
    paddingVertical: 4,
  },
});
