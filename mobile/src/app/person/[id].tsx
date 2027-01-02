// Persondetalje (README §5.3) — tro port af v2-designet (linje 395-543): stribet portræt-
// pladsholder, inline "barn af"/"gift med" i Cormorant, badges (Dig/Linje/titel), bio-klamp
// 7 linjer, børn pr. ægteskab (50px avatarer), embeder, godser-tags, materiale-tomtilstand,
// kilder m. §-tegn + "trykt værk", handlinger. 6e (paritetsplanens batch 5): udgavevælger, linjemærker for den
// valgte udgave og B6-noter (data/personUdgave.ts, som web's usePersonVisning). Batch 6: familieblokken bygges af
// @daa/core's byggFokusRaekker som web's personside — børn pr. ægteskab i bogens rækkefølge, et barn fra kun en ældre
// udgave gråt uden for sin udgave med »Kun i …« (aldrig for en levende), ⚭-dato efter ægtefællens år og en udtrykkelig
// sætning for børn uden kendt ægteskab. Batch 7: fakta med kilde pr. udgave (data/personFakta.ts, rendret som web's
// PersonFakta), udgavevælgeren over udgaver med fakta, »Besiddelser«, ingen tom »Materiale«-sektion og slægtskabet til
// »mig« over navnet (core's slaegtskabsKontekst, som web's SlaegtskabsLinje).
import { BogmaerkeKnap } from '../../components/BogmaerkeKnap';
import { SignedImage } from '../../components/SignedImage';
import { useLocalSearchParams, useRouter } from 'expo-router';
import { useEffect, useMemo, useState } from 'react';
import { Alert, Pressable, ScrollView, StyleSheet, View } from 'react-native';
import { FaktaListe } from '../../components/FaktaListe';
import { LivsrejseKort } from '../../components/LivsrejseKort';
import { begivenhedsTekst } from '../../components/kort/StedIndholdVisning';
import { Lightbox } from '../../components/Lightbox';
import { LoadGate } from '../../components/LoadGate';
import { NarrativRenderer } from '../../components/NarrativRenderer';
import { StripedPlaceholder } from '../../components/StripedPlaceholder';
import { TopBar } from '../../components/TopBar';
import { UfuldstaendigBesked } from '../../components/UfuldstaendigBesked';
import { Body, BtnLabel, Kicker, Mono, Serif } from '../../components/Typography';
import {
  boerneGruppeTitel, byggFokusRaekker, byggStatuslinje, familieIderForPerson, fmtSkilt, foedtISlaegten, ingenPostI, parSkilsmisse, skilsmisseNoterPrAegtefaelle, fejlpostSpejl, konfTekst, kunIAeldreTekst, lifeJourney, slaegtskabsKontekst, vielseVisningPrAegtefaelle, udgaveUenighed, uenigOmForaelder,
  ikkeUdgivne, personSlaegter,
  vaabenPersonIder,
} from '@daa/core';
import type { BioSourceVersion, ParKilder, VielsesSted } from '@daa/core';
import { barnErAktivt } from '../../data/familieBlok';
import { livsrejseBegivenheder } from '../../data/kort';
import { godserTilVisning } from '../../data/personGodser';
import { hentPersonFakta, type PersonFaktaResultat } from '../../data/personFakta';
import { byggPersonUdgave } from '../../data/personUdgave';
import { linjeTekst, slaegtskabsLinje } from '../../data/slaegtskabsLinje';
import { fetchPublicBioVersionsForPerson } from '../../data/publicBioVersions';
import { parentsOf, spousesOf } from '../../data/selectors';
import { hentParKilder, hentVielsesDatoer, hentVielsesSteder, vielsesFamilier } from '../../data/vielser';
import { erPortraetSlags, usePersonMedia } from '../../lib/media';
import { supabase } from '../../lib/supabase';
import { selectMeId, useStore } from '../../store/useStore';
import { useLinjeMaerker } from '../../data/vaaben';
import { linjensSlug, STANDARD_SLAEGT, vaabenSlug } from '../../data/slaegter';
import { IkkeUdgivet } from '../../components/IkkeUdgivet';
import { Border, Colors, Fonts, NavigationSize, Radius } from '../../theme/tokens';

const BIO_CLAMP_CHARS = 320;
const BIO_CLAMP_LINES = 7;

export default function PersonScreen() {
  const { id } = useLocalSearchParams<{ id: string }>();
  const router = useRouter();
  const model = useStore((s) => s.model);
  const aux = useStore((s) => s.aux);
  const geo = useStore((s) => s.geo);
  const slaegter = useStore((s) => s.slaegter);
  const meId = useStore(selectMeId);
  const meRolle = useStore((s) => s.meRolle);
  const setMe = useStore((s) => s.setMe);
  const canonicalId = useStore((s) => s.canonicalId);
  const status = useStore((s) => s.status);
  const hentFejlet = status === 'error'; // »Prøv igen« skal også hente biografiens udgaver igen
  const [bioExpanded, setBioExpanded] = useState(false);
  const [lightbox, setLightbox] = useState<number | null>(null); // Slice A
  const [bioVersionResult, setBioVersionResult] = useState<{ personId: string; versions: BioSourceVersion[] | null } | null>(null);
  // Læserens udgavevalg, bundet til personen og chippens identitet (som web): en anden person giver standarden.
  const [valg, setValg] = useState<{ personId: string; sourceId: string } | null>(null);

  // Lazy geo-kæde (review 27 P3): persondetaljen viser et livsrejse-minikort hvis personen har
  // geo-punkter — udløs hentningen ved mount (mirror af web's Folgesvend.tsx detailOpen-trigger).
  // Gates + re-kører på status (ikke tomme deps): _layout.tsx monterer person/[id] uafhængigt
  // af load()-status (fx direkte deep-link), så et for-tidligt kald ellers aldrig ville
  // genforsøges når data ankommer (dual-review-fund, se kort.tsx). Ingen loading-placeholder
  // her (bevidst, spejler web): de FLESTE personer ender uden geo-punkter, så en midlertidig
  // boks ville flimre op og forsvinde for langt de fleste besøg.
  // fornyetEpoch: den stille overgang fra lokal kopi nulstiller geo; en åben profil henter minikortet igen.
  const fornyetEpoch = useStore((s) => s.fornyetEpoch);
  useEffect(() => {
    if (status === 'ready') useStore.getState().loadGeo();
  }, [status, fornyetEpoch]);

  // Resolv rute-id til kanonisk: et link til enten et alias (fx III-58) eller den kanoniske (V-1)
  // lander på den samme, samlede person (samme_som-collapse).
  const personId = id ? canonicalId(String(id)) : null;
  // Bundet til personen, så den næste person igen begynder med de ti første hverv (#820, lav 5).
  const [alleHvervFor, setAlleHvervFor] = useState<string | null>(null);
  const person = personId && model ? model.byId[personId] : null;
  // »Senest set« (spec 2026-11-29-stamtrae-fokus): en vist profil tæller med; noterSet ignorerer ukendte personer.
  const noterSet = useStore((s) => s.noterSet);
  const vistId = person?.id ?? null;
  useEffect(() => { if (vistId) noterSet(vistId, 'dit'); }, [vistId, noterSet]);

  useEffect(() => {
    let current = true;
    if (!personId || !supabase || hentFejlet) return () => { current = false; };
    fetchPublicBioVersionsForPerson(supabase as never, personId, person?.mergedFrom).then((versions) => {
      if (current) setBioVersionResult({ personId, versions });
    }).catch(() => { if (current) setBioVersionResult({ personId, versions: null }); });
    return () => { current = false; };
  }, [personId, person?.mergedFrom, hentFejlet]);

  // Fakta med kilde (batch 7), hentet for sig og bundet til personen; et sent svar lander aldrig hos den næste.
  const [fakta, setFakta] = useState<({ personId: string } & PersonFaktaResultat) | null>(null);
  const faktaKontekst = model ? { udgaver: model.udgaver, udgaveForPersonRaekke: model.udgaveForPersonRaekke } : null;
  useEffect(() => {
    let current = true;
    if (!personId || !faktaKontekst) return () => { current = false; };
    void hentPersonFakta(supabase, personId, person?.mergedFrom, faktaKontekst).then((r) => {
      if (current) setFakta({ personId, ...r });
    });
    return () => { current = false; };
    // faktaKontekst følger modellen; et nyt objekt pr. render må ikke hente igen.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [personId, person?.mergedFrom, model?.udgaver, model?.udgaveForPersonRaekke]);

  // Vielsesdato pr. ægteskab (»⚭ 21. juli 1667«), hentet for sig, så skærmen ikke venter på den; mangler den (ingen
  // vielse, fejl, offline), står der bare ingen ⚭. Svaret er bundet til personen, så et sent svar aldrig lander
  // hos den næste.
  const familieNoegle = personId && model ? vielsesFamilier(model.indexes, personId).join(',') : '';
  const [vielser, setVielser] = useState<{ personId: string; byFam: Record<string, string> } | null>(null);
  // #737: vielsesstedet hentes for sig (tolerant: fejl giver ingen sted, datoen står alene), bundet til personen.
  const [vielseSteder, setVielseSteder] = useState<{ personId: string; steder: Record<string, VielsesSted> } | null>(null);
  // Datoernes udgaver (tolerant: fejl giver ingen noter), så en anden udgaves uenige dato nævnes.
  const [parKilder, setParKilder] = useState<{ personId: string; kilder: Record<string, ParKilder> } | null>(null);
  useEffect(() => {
    let current = true;
    if (!personId || !familieNoegle) return () => { current = false; };
    const ider = familieNoegle.split(',');
    void hentVielsesDatoer(supabase, ider).then((byFam) => {
      if (current) setVielser({ personId, byFam });
    });
    void hentVielsesSteder(supabase, ider).then((steder) => {
      if (current) setVielseSteder({ personId, steder });
    });
    void hentParKilder(supabase, ider).then((kilder) => {
      if (current) setParKilder({ personId, kilder });
    });
    return () => { current = false; };
  }, [personId, familieNoegle]);
  const fam = useMemo(() => (personId && model ? byggFokusRaekker(model, personId) : null), [model, personId]);
  // Linjen bruger »dig« og »din« og kræver derfor, at den valgte person er læseren selv.
  const slaegtskab = useMemo(
    () => (personId && model && meRolle === 'mig' ? slaegtskabsLinje(slaegtskabsKontekst(model, meId, personId), meId, personId) : null),
    [model, meId, meRolle, personId],
  );

  // Medier (mediehåndtering Slice 0): model-hook FØR early-return så hook-kaldet er ubetinget.
  // lightboxItems (portræt+galleri, ÉT navigerbart sæt) bygges af hooken selv (Slice A).
  const media = personId ? aux?.mediaBy[personId] ?? [] : [];
  const { portraitItem, gallery, lightboxItems } = usePersonMedia(media);

  if (!person || !model) {
    return (
      // Et direkte link kan åbne skærmen, før personerne er hentet; så ventes der, i stedet for at melde fejl (#820, lav 7).
      <View style={{ flex: 1 }}>
        <LoadGate header={<TopBar title="Person" />}>
          <View style={{ padding: 24 }}>
            <Body color={Colors.inkMuted}>Personen blev ikke fundet.</Body>
          </View>
        </LoadGate>
      </View>
    );
  }

  // meId er allerede kanoniseret ved læsning (selectMeId, review 27 M-K3) — robust uanset
  // hydrate/load-rækkefølge, så sammenligningen kan ske direkte.
  const erValgtPerson = meId === person.id;
  const parents = parentsOf(model, person.id);
  const foraeldreUenighed = udgaveUenighed(model, person.id);
  const spouses = spousesOf(model, person.id);
  // Dato og sted pr. ægtefælle; core vælger nyeste udgaves sted og skriver noter om andre udgavers uenige sted (#737) og dato.
  const aegteskaber = familieIderForPerson(model.indexes, person.id).aegteskaber;
  const kilderNu = parKilder?.personId === person.id ? parKilder.kilder : {};
  const vielseVisning = vielseVisningPrAegtefaelle(
    aegteskaber,
    vielser?.personId === person.id ? vielser.byFam : {},
    vielseSteder?.personId === person.id ? vielseSteder.steder : {},
    model.udgaver ?? [],
    kilderNu);
  const skiltNoter = skilsmisseNoterPrAegtefaelle(model, person.id, aegteskaber, model.udgaver ?? [], kilderNu);
  const kunI = kunIAeldreTekst(model, person.id);
  // Statuslinjen under årene (spec 2026-11-27): ét sted for titel, adelsnavn og ægteskabstitel. Hof-/rangtitler kommer
  // fra afklarede titel-fakta og embedsroller, så de er først med, når personens fakta er hentet (null før).
  const personFakta = fakta?.personId === person.id ? fakta.input : null;
  const hofKilder = personFakta
    ? [
        ...personFakta.rows.filter((r) => r.faktatype === 'titel' && r.chosen && r.conclusion_status === 'afklaret').map((r) => r.vaerdi_tekst),
        ...(aux?.officesBy[person.id] ?? []).map((o) => o.rolle),
      ].filter((x): x is string => !!x)
    : null;
  const statuslinje = byggStatuslinje(model, person.id, hofKilder);
  const foedt = foedtISlaegten(model, person.id); // »Fornavne« kun for født i slægten, ellers »Navn«
  const skiltTekst = (spId: string) => { const sk = parSkilsmisse(model, person.id, spId); return sk ? fmtSkilt(sk, 'dag') : undefined; };
  const journey = lifeJourney(geo, person.id);
  const offices = aux?.officesBy[person.id] ?? [];
  // Udgavevælger (én chip pr. udgave, standard = nyeste udgave med en post), linjerne i den valgte udgave, B6-noter
  // og »Kilde i Aarbogen« — samme regler som web. »Optræder i Aarbogen som« er fjernet som på web (e0618472):
  // kilderne står nederst på siden.
  const bioVersions = bioVersionResult?.personId === personId ? bioVersionResult.versions : null;
  const v = byggPersonUdgave(model, person.id, {
    bioVersions,
    valgtUdgaveId: valg?.personId === person.id ? valg.sourceId : null,
    fallbackBio: person.bio,
    fallbackKilder: aux?.sourcesBy[person.id] ?? [],
    faktaInput: fakta?.personId === person.id ? fakta.input : null,
  });
  const faktaFejl = fakta?.personId === person.id && fakta.fejl;
  // Besiddelser i den valgte udgave (samme regel som web's personside), samme gods samlet til én tag med alle perioder.
  const estates = godserTilVisning(aux?.estatesBy[person.id] ?? [], fakta?.personId === person.id ? fakta.input : null, model.udgaver ?? [], v.valgtUdgave);
  const vaelgChip = (idx: number) => {
    const c = v.vaelger.chips[idx];
    if (c) setValg({ personId: person.id, sourceId: c.sourceId });
  };
  const sources = v.sources;
  const activeBio = v.bioText;
  // Vis udfold-toggle hvis bio enten er lang (tegn) ELLER har mange linjeskift — ellers
  // ville en kort men afsnits-opdelt prosa blive klampet til 7 linjer uden mulighed for udfold.
  const bioNewlines = (activeBio.match(/\n/g)?.length ?? 0);
  const bioLong = activeBio.length > BIO_CLAMP_CHARS || bioNewlines >= BIO_CLAMP_LINES;

  return (
    <View style={{ flex: 1 }}>
      <TopBar title={person.name} right={<BogmaerkeKnap id={person.id} navn={person.name} />} />
      <UfuldstaendigBesked />
      <ScrollView style={{ flex: 1 }} contentContainerStyle={{ paddingBottom: 28 }}>
        {/* Header: portræt + navn + badges */}
        <View style={styles.header}>
          {portraitItem ? (
            <Pressable accessibilityRole="button" accessibilityLabel={`Vis portræt af ${person.name} i fuld størrelse`} onPress={() => setLightbox(0)}>
              <SignedImage uri={portraitItem.thumbUri} style={{ width: 96, height: 120, borderRadius: 12, backgroundColor: Colors.surfaceSunken }} contentFit={erPortraetSlags(portraitItem.media.slags) ? 'cover' : 'contain'} transition={150} />
            </Pressable>
          ) : (
            <StripedPlaceholder width={96} height={120} radius={12} label="portræt" />
          )}
          <View style={{ flex: 1, minWidth: 0, paddingTop: 4 }}>
            {slaegtskab ? (
              <Serif size={15} italic color={slaegtskab.daempet ? Colors.inkMuted : Colors.bordeaux} accessibilityLabel={linjeTekst(slaegtskab)}
                style={{ fontFamily: slaegtskab.daempet ? Fonts.serif : Fonts.serifItalic, lineHeight: 15 * 1.35, marginBottom: 6 }}>
                {slaegtskab.dele.map((d, i) => d.art === 'tvivl' ? <Serif key={i} size={15} italic color={Colors.danger} style={{ fontFamily: Fonts.serifItalic }}>{d.tekst}</Serif>
                  : d.art === 'person' ? <Serif key={i} size={15} italic color={Colors.bordeaux} style={styles.linjeLink} onPress={() => router.push(`/person/${d.personId}`)}>{d.tekst}</Serif>
                  : d.art === 'vej' ? <Serif key={i} size={15} italic color={Colors.bordeaux} style={styles.linjeLink} onPress={() => router.push({ pathname: '/slaegtskab', params: { a: d.fra, b: d.til } })}>{d.tekst}</Serif>
                  : d.tekst)}
              </Serif>
            ) : null}
            <Serif size={30} style={{ lineHeight: 30 }}>{person.name}</Serif>
            {person.years ? <Mono size={11} color={Colors.inkMuted} style={{ marginTop: 7 }}>{person.years}</Mono> : null}
            <View style={styles.badgeRow}>
              {erValgtPerson ? (
                <View style={[styles.badge, { backgroundColor: Colors.bordeaux }]}>
                  <BtnLabel size={11} color={Colors.inkOnInverse} style={{ fontFamily: Fonts.sansBold }}>
                    {meRolle === 'forfar' ? '★ Din forfar' : '★ Dig'}
                  </BtnLabel>
                </View>
              ) : null}
              {/* Med flere slægter siger siden personens egen; en ægtefælle uden linje får ingen (som web). */}
              {slaegter.length > 1 ? personSlaegter(model, person.id, slaegter).map(({ navn, slaegt }) => (
                <Pressable key={slaegt.slug} accessibilityRole="link" accessibilityLabel={`Slægten ${navn}`} hitSlop={8}
                  onPress={() => router.push(`/slaegt/${slaegt.slug}`)} style={[styles.badge, styles.badgeBordered, styles.linjeBadge]}>
                  {/* Uden linje i slægten er der intet linjemærke at bære våbnet: så står det her. */}
                  {model.lineage?.udenLinje?.[person.id]?.includes(slaegt.id ?? '') ? <LinjeMaerke personId={person.id} linjeId={null} slaegtSlug={slaegt.slug} /> : null}
                  <BtnLabel size={11} color={Colors.bordeaux}>{navn}</BtnLabel>
                </Pressable>
              )) : null}
              {ikkeUdgivne(model, person.id, slaegter).length > 0 ? <IkkeUdgivet /> : null}
              {v.hovedLinjer.map((navn, i) => (
                <View key={navn} style={[styles.badge, styles.badgeBordered, styles.linjeBadge, { backgroundColor: Colors.surfaceSunken }]}>
                  <LinjeMaerke personId={person.id} linjeId={v.hovedLinjeIder[i] ?? null} />
                  <Mono size={10} color={Colors.inkMuted} style={{ letterSpacing: 0, flexShrink: 1 }}>{navn}</Mono>
                </View>
              ))}
            </View>
            {statuslinje ? <BtnLabel size={13} color={Colors.bordeaux} style={{ marginTop: 9, fontFamily: Fonts.sansMedium }}>{statuslinje}</BtnLabel> : null}
            {v.vaelger.form !== 'ingen' ? (
              <View style={styles.udgaveRow} accessibilityRole="radiogroup" accessibilityLabel="Udgave">
                {v.vaelger.chips.map((c, i) => (
                  <Pressable key={c.sourceId} onPress={() => vaelgChip(i)} accessibilityRole="radio"
                    accessibilityState={{ selected: i === v.valgtIdx }}
                    style={[styles.udgaveChip, i === v.valgtIdx ? styles.udgaveChipActive : null]}>
                    <BtnLabel size={11.5} color={i === v.valgtIdx ? Colors.bordeaux : Colors.inkSecondary}>{c.label}</BtnLabel>
                  </Pressable>
                ))}
              </View>
            ) : null}
            {kunI ? (
              // #541: en fejlpost står i danger-farve med link til den rigtige post
              <Body size={11} color={kunI.fejl ? Colors.danger : Colors.inkMuted} style={styles.udgaveNote}>
                {kunI.linje}
                {kunI.fejl && kunI.rigtigId ? (
                  <Body size={11} color={Colors.danger} accessibilityRole="link" onPress={() => router.push(`/person/${kunI.rigtigId}`)} style={{ textDecorationLine: 'underline' }}>
                    {` ${model.byId[kunI.rigtigId]?.name ?? 'Se den rigtige post'}`}
                  </Body>
                ) : null}
              </Body>
            ) : null}
            {fejlpostSpejl(model, person.id).map((sp) => (
              <Body key={sp.fejlId} size={11} color={Colors.inkMuted} style={styles.udgaveNote}>
                {sp.tekst}
                <Body size={11} color={Colors.inkMuted} accessibilityRole="link" onPress={() => router.push(`/person/${sp.fejlId}`)} style={{ textDecorationLine: 'underline' }}>
                  {` ${model.byId[sp.fejlId]?.name ?? 'Se fejlposten'}`}
                </Body>
              </Body>
            ))}
            {v.tidligereUdgave ? (
              <Body size={11} color={Colors.inkMuted} style={styles.udgaveNote}>Du ser en tidligere udgave.</Body>
            ) : null}
            {v.linjeNoter.map((n) => (
              <Body key={n} size={11} color={Colors.inkMuted} style={styles.udgaveNote}>{n}</Body>
            ))}
          </View>
        </View>

        {/* Barn af — inline Cormorant */}
        {parents.length ? (
          <View style={styles.barnAf}>
            <Kicker size={9} color={Colors.goldInk} style={{ letterSpacing: 9 * 0.1 }}>Barn af</Kicker>
            {parents.map((p, i) => {
              // Samme regel som web (R38-13): en udgave-uenig forælder får udgaven i stedet for »omstridt«.
              const uenig = foraeldreUenighed?.foraeldre.find((f) => f.id === p.id);
              const forbehold = uenig ? `ifølge ${uenig.udgaver || 'én udgave'}` : konfTekst(model.indexes.konfByEdge?.[`${person.id}|${p.id}`]);
              return (
              <View key={p.id} style={styles.inlineItem}>
                {i > 0 ? <Serif size={16} italic color={Colors.goldInk} style={{ fontFamily: Fonts.serifItalic }}>&</Serif> : null}
                <Serif size={17} color={Colors.bordeaux} onPress={() => router.push(`/person/${p.id}`)}>{p.name} ›</Serif>
                {forbehold ? <Body size={11} color={Colors.inkMuted}>{forbehold}</Body> : null}
              </View>
              );
            })}
            {foraeldreUenighed ? (
              <Body size={11} color={Colors.inkMuted} style={{ flexBasis: '100%' }} accessibilityLabel={`${foraeldreUenighed.maerke}. ${foraeldreUenighed.linje}`}>{foraeldreUenighed.maerke}</Body>
            ) : null}
          </View>
        ) : null}

        {/* Fakta med kilde for den valgte udgave (6e-1/B11, som web's PersonFakta); en fejl siges med ord. */}
        {faktaFejl || (v.faktaVisning && (v.faktaVisning.linjer.length > 0 || v.faktaVisning.kunI.length > 0)) ? (
          <Section title="Fakta">
            {faktaFejl ? <Body size={13} color={Colors.inkMuted}>Fakta kunne ikke hentes</Body> : <FaktaListe visning={v.faktaVisning!} foedt={foedt} koen={person.koen ?? null} />}
          </Section>
        ) : null}

        {/* Biografi — klamp 7 linjer */}
        {v.bioManglerIUdgave ? (
          <View style={styles.block}>
            <Body size={13} color={Colors.inkMuted}>Ingen biografi fra denne udgave.</Body>
          </View>
        ) : null}
        {activeBio ? (
          <View style={styles.block}>
            <NarrativRenderer tekst={activeBio} size={14} color={Colors.inkSecondary}
              style={{ lineHeight: 14 * 1.55 }}
              numberOfLines={bioExpanded ? undefined : BIO_CLAMP_LINES} />
            {bioLong ? (
              <Pressable accessibilityRole="button" accessibilityState={{ expanded: bioExpanded }} onPress={() => setBioExpanded((v) => !v)}>
                <BtnLabel size={12.5} color={Colors.bordeaux} style={{ marginTop: 8 }}>
                  {bioExpanded ? 'Vis mindre' : 'Læs hele biografien'}
                </BtnLabel>
              </Pressable>
            ) : null}
          </View>
        ) : null}

        {/* Livsrejse: kun hvis personen har mindst ét geo-punkt (ingen tom-boks-støj). */}
        {journey.length > 0 ? (
          <View style={styles.block}>
            <Kicker size={9.5} style={{ marginBottom: 8, letterSpacing: 9.5 * 0.14 }}>Livsrejse</Kicker>
            {/* Tryk åbner kortet i fuld skærm (spec 2026-12-20); punkt-tryk sker dér, ikke i minikortet. */}
            <LivsrejseKort
              points={journey}
              personId={person.id}
              onAabnPerson={(id) => router.push(`/person/${id}`)}
              onVisSted={(punkt) => {
                if (!aux) return;
                const begivenheder = livsrejseBegivenheder(punkt, journey, person.id, model, aux);
                if (begivenheder) Alert.alert(punkt.navn, begivenheder.map(begivenhedsTekst).join('\n'));
              }}
            />
          </View>
        ) : null}

        {/* Gift med (med år og ⚭-dato) og børn pr. ægteskab — kun med indhold (som web): et barn, der døde ungt, får
            hverken »Intet ægteskab« eller »Ingen børn«; en gift person uden børn får »Ingen børn registreret endnu.«. */}
        {spouses.length ? (
          <Section title="Gift med">
            {spouses.map((sp, i) => (
              <PersonRaekke key={(sp.id ?? sp.name) + i} navn={sp.name}
                aar={sp.id ? model.byId[sp.id]?.years : undefined} vielse={sp.id ? vielseVisning[sp.id]?.tekst : undefined} noter={sp.id ? [...(vielseVisning[sp.id]?.noter ?? []), ...(skiltNoter[sp.id] ?? [])] : undefined} skilt={sp.id ? skiltTekst(sp.id) : undefined}
                onPress={sp.id ? () => router.push(`/person/${sp.id}`) : undefined} />
            ))}
          </Section>
        ) : null}
        {spouses.length || fam?.antalBoern ? (
          <Section title="Børn">
            {fam?.antalBoern ? fam.boerneGrupper.map((g, gi) => {
              const ingenPost = ingenPostI(model, person.id, g.boern.map((b) => b.person), v.valgtUdgave);
              return (
              <View key={g.aegteskab?.unionId ?? g.aegteskab?.navn ?? `uden-${gi}`} style={{ marginTop: gi > 0 ? 12 : 0 }}>
                {boerneGruppeTitel(fam, g) ? (
                  <Serif size={16} italic color={Colors.inkSecondary} style={{ fontFamily: Fonts.serifItalic, marginBottom: 2 }}
                    {...(g.aegteskab?.ugift ? { accessibilityRole: 'link' as const, onPress: () => router.push(`/person/${g.aegteskab!.aegtefaelleId}`) } : {})}>
                    {boerneGruppeTitel(fam, g)}
                  </Serif>
                ) : null}
                {!g.aegteskab && fam.boerneNote ? (
                  <Body size={12.5} color={Colors.inkMuted} style={{ marginBottom: 4 }}>{fam.boerneNote}</Body>
                ) : null}
                {ingenPost?.alle ? <Body size={12.5} color={Colors.inkMuted} style={{ marginBottom: 4 }}>{ingenPost.tekst}</Body> : null}
                {g.boern.map(({ person: c, udgaveUenig }) => {
                  const barnKunI = kunIAeldreTekst(model, c.id);
                  const aktiv = barnErAktivt(barnKunI, v.aktivChip, v.vaelger.chips);
                  return (
                    <PersonRaekke key={c.id} navn={c.name} aar={c.years} konf={uenigOmForaelder(udgaveUenig, person.id) ? undefined : konfTekst(model.indexes.konfByEdge?.[`${c.id}|${person.id}`])}
                      uenig={udgaveUenig} kunI={barnKunI?.maerke} kunIFejl={barnKunI?.fejl} ingenPost={ingenPost && !ingenPost.alle && ingenPost.ider.has(c.id) ? ingenPost.tekst : undefined} onPress={aktiv ? () => router.push(`/person/${c.id}`) : undefined} />
                  );
                })}
              </View>
              );
            }) : (
              <Body size={12.5} color={Colors.inkMuted}>Ingen børn registreret endnu.</Body>
            )}
          </Section>
        ) : null}

        {/* Embeder */}
        {offices.length ? (
          <Section title="Embeder, rang & hverv">
            {(alleHvervFor === person.id ? offices : offices.slice(0, 10)).map((o, i) => (
              <View key={i} style={styles.officeRow}>
                <Body size={13.5} color={Colors.inkSecondary} style={{ flex: 1, lineHeight: 13.5 * 1.3 }}>{o.label}</Body>
                {o.period ? <Mono size={10} color={Colors.inkMuted}>{o.period}</Mono> : null}
              </View>
            ))}
            {offices.length > 10 ? (
              <Pressable accessibilityRole="button" accessibilityState={{ expanded: alleHvervFor === person.id }}
                onPress={() => setAlleHvervFor(alleHvervFor === person.id ? null : person.id)} style={{ minHeight: NavigationSize.pressTarget, justifyContent: 'center' }}>
                <Body size={13} color={Colors.bordeaux} style={{ fontFamily: Fonts.sansSemi }}>{alleHvervFor === person.id ? 'Vis færre hverv' : `Vis alle ${offices.length} hverv`}</Body>
              </Pressable>
            ) : null}
          </Section>
        ) : null}

        {/* Godser */}
        {estates.length ? (
          <Section title="Besiddelser">
            <View style={styles.tagWrap}>
              {estates.map((e) => (
                // Godset åbner sin side, som på web (telefontest 29/11: etiketten kunne ikke trykkes).
                <Pressable key={e.id} style={styles.tag} onPress={() => router.push(`/besiddelse/${e.id}`)}
                  accessibilityRole="link" accessibilityLabel={`Åbn ${e.navn}`}>
                  <Serif size={16} color={Colors.bordeaux}>{e.navn}</Serif>
                  {e.perioder ? <Mono size={9.5} color={Colors.inkMuted} style={{ marginLeft: 6 }}>{e.perioder}</Mono> : null}
                </Pressable>
              ))}
            </View>
          </Section>
        ) : null}

        {/* Billeder og dokumenter — kun med indhold (som web, #392 »kun det der er«). */}
        {gallery.length ? (
          <Section title="Billeder og dokumenter">
            <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={{ gap: 9 }}>
              {gallery.map(({ media: m, thumbUri }) => (
                <Pressable key={String(m.id)} accessibilityRole="button" accessibilityLabel={`Vis ${m.titel || 'billede'} i fuld størrelse`} onPress={() => setLightbox(lightboxItems.findIndex((x) => x.id === String(m.id)))}>
                  <SignedImage
                    uri={thumbUri}
                    style={{ width: 108, height: 108, borderRadius: 10, backgroundColor: Colors.surfaceSunken }}
                    contentFit="cover"
                    transition={150}
                  />
                </Pressable>
              ))}
            </ScrollView>
          </Section>
        ) : null}

        {/* Kilder: alle udgavers poster (som web — vælgeren filtrerer ikke kilderne), nyeste udgave først. */}
        {sources.length ? (
          <Section title="Kilde i Aarbogen">
            {sources.map((s, i) => (
              <View key={i} style={styles.sourceRow}>
                <Serif size={18} color={Colors.bordeaux}>§</Serif>
                <View style={{ flex: 1, minWidth: 0 }}>
                  <Body size={13.5} color={Colors.ink} style={{ fontFamily: Fonts.sansSemi, lineHeight: 13.5 * 1.25 }}>{s.work}</Body>
                  {s.ref ? <Mono size={10.5} color={Colors.inkMuted} style={{ marginTop: 2 }}>{s.ref}</Mono> : null}
                </View>
                <BtnLabel size={11} color={Colors.goldInk}>trykt værk</BtnLabel>
              </View>
            ))}
          </Section>
        ) : null}

        {/* Handlinger */}
        <View style={{ marginTop: 24, paddingHorizontal: 22, flexDirection: 'row', gap: 10 }}>
          <Pressable accessibilityRole="button" style={[styles.action, styles.actionSecondary]} onPress={() => {
            const state = useStore.getState();
            state.rydDitSammenlignPause();
            state.setVisning('familie', 'dit');
            state.setFocus(person.id, 'dit', { nulstilValg: true });
            state.setDitSammenlignAaben(false);
            state.markerDitVistUdefra();
            router.dismissTo('/dit-stamtrae');
          }}>
            <BtnLabel size={13} color={Colors.ink}>Vis i stamtræ</BtnLabel>
          </Pressable>
          <Pressable accessibilityRole="button" style={[styles.action, styles.actionPrimary]} onPress={() => {
            useStore.getState().rydDitSammenlignPause();
            if (meId) {
              router.dismissTo({ pathname: '/dit-stamtrae', params: { til: person.id } });
            } else router.push({ pathname: '/slaegtskab', params: { a: person.id } });
          }}>
            <BtnLabel size={13} color={Colors.inkOnInverse}>Er vi i familie?</BtnLabel>
          </Pressable>
        </View>
        {meId == null || erValgtPerson ? (
          <View style={{ marginTop: 10, paddingHorizontal: 22 }}>
            <Pressable accessibilityRole="button" style={[styles.meToggle, erValgtPerson && styles.meToggleActive]} onPress={() => setMe(erValgtPerson ? null : person.id)}>
              <BtnLabel size={13} color={erValgtPerson ? Colors.bordeaux : Colors.inkSecondary}>
                {erValgtPerson
                  ? (meRolle === 'forfar' ? '★ Din forfar — fjern markering' : '★ Dette er dig — fjern markering')
                  : 'Det er mig i slægten'}
              </BtnLabel>
            </Pressable>
          </View>
        ) : null}
      </ScrollView>
      {lightbox != null ? (
        <Lightbox items={lightboxItems} index={lightbox} onClose={() => setLightbox(null)} onNavigate={setLightbox} />
      ) : null}
    </View>
  );
}

function Section({ title, children }: { title: string; children: React.ReactNode }) {
  return (
    <View style={{ marginTop: 22, paddingHorizontal: 22 }}>
      <Kicker accessibilityRole="header" size={9.5} style={{ marginBottom: 8, letterSpacing: 9.5 * 0.14 }}>{title}</Kicker>
      {children}
    </View>
  );
}

// Én person i familieblokken (som web's PersonLink): navnet som link (grå tekst uden link, når barnet kun står i en
// anden udgave end den valgte), så år og ⚭-dato adskilt med komma — så vielsen ikke læses som ægtefællens livsdato —
// og usikkert slægtskab med ordet (invariant 7) og »Kun i …«-mærket.
function PersonRaekke({ navn, aar, vielse, noter, skilt, konf, uenig, kunI, kunIFejl, ingenPost, onPress }: {
  navn: string; aar?: string; vielse?: string; noter?: string[]; skilt?: string; konf?: string; uenig?: { kortMaerke: string; linje: string }; kunI?: string; kunIFejl?: boolean; ingenPost?: string; onPress?: () => void;
}) {
  const detaljer = [aar, vielse, skilt].filter(Boolean).join(', ');
  return (
    <Pressable onPress={onPress} disabled={!onPress} accessibilityRole={onPress ? 'link' : 'text'} style={styles.personRaekke}>
      <Serif size={17} color={onPress ? Colors.bordeaux : Colors.inkMuted}>{navn}{onPress ? ' ›' : ''}</Serif>
      {detaljer ? <Mono size={10.5} color={Colors.inkMuted}>{detaljer}</Mono> : null}
      {konf ? <Mono size={9.5} color={Colors.danger} style={styles.maerke}>{konf}</Mono> : null}
      {kunI ? <Mono size={9.5} color={kunIFejl ? Colors.danger : Colors.goldInk} style={styles.maerke}>{kunI}</Mono> : null}
      {ingenPost ? <Body size={12} color={Colors.inkMuted}>{ingenPost}</Body> : null}
      {/* Udgaverne knytter barnet til hvert sit ægteskab: det står under begge, med hvad hver udgave siger (som web). */}
      {uenig ? <Mono size={9.5} color={Colors.goldInk} style={styles.maerke}>{uenig.kortMaerke}</Mono> : null}
      {uenig ? <View style={{ width: '100%' }}><Body size={12} color={Colors.inkMuted}>{uenig.linje}</Body></View> : null}
      {/* #737: en anden udgaves uenige vielsessted, med samme ordlyd som noterne under personens fakta. */}
      {noter?.map((n) => <View key={n} style={{ width: '100%' }}><Body size={12} color={Colors.bordeaux}>{n}</Body></View>)}
    </Pressable>
  );
}

// Linjemærkets lille våben (personens eget eller arvede, linjens eget, ellers slægtens; data/vaaben.ts), i egne farver som web's mærker.
// Dekorativt: linjenavnet står ved siden af. Egen komponent, fordi skærmen beregner linjerne efter sin tidlige return.
function LinjeMaerke({ personId, linjeId, slaegtSlug }: { personId: string; linjeId: string | null; slaegtSlug?: string }) {
  const aux = useStore((s) => s.aux);
  // Den angivne slægt; ellers linjens egen; kendes den ikke, personens, når der er præcis én.
  const slug = useStore((s) => slaegtSlug ?? (s.model && s.slaegter.length > 1 ? linjensSlug(s.model, linjeId, s.slaegter) ?? vaabenSlug(s.model, personId, s.slaegter) : STANDARD_SLAEGT));
  const model = useStore((s) => s.model);
  const [maerke] = useLinjeMaerker(slug ? aux : null, slug ?? STANDARD_SLAEGT, [linjeId], model ? vaabenPersonIder(model, personId) : undefined);
  return maerke ? (
    <SignedImage uri={maerke.thumbUri || maerke.uri} style={styles.linjeMaerke} contentFit="contain" accessible={false} />
  ) : null;
}

const styles = StyleSheet.create({
  header: { paddingHorizontal: 22, paddingTop: 20, flexDirection: 'row', gap: 16, alignItems: 'flex-start' },
  badgeRow: { flexDirection: 'row', flexWrap: 'wrap', gap: 6, marginTop: 10, alignItems: 'center' },
  badge: { borderRadius: 7, paddingHorizontal: 10, paddingVertical: 5 },
  badgeBordered: { borderWidth: StyleSheet.hairlineWidth, borderColor: Border.light },
  linjeBadge: { flexDirection: 'row', alignItems: 'center', gap: 5, maxWidth: '100%' },
  linjeMaerke: { width: 16, height: 16, flexShrink: 0 },
  udgaveRow: { flexDirection: 'row', flexWrap: 'wrap', gap: 2, marginTop: 10, alignSelf: 'flex-start', backgroundColor: Colors.surfaceSunken, borderRadius: Radius.field, padding: 3 },
  udgaveChip: { borderRadius: 8, paddingHorizontal: 11, paddingVertical: 6 },
  udgaveChipActive: { backgroundColor: Colors.surfaceRaised },
  udgaveNote: { marginTop: 7, lineHeight: 11 * 1.45 },
  barnAf: {
    marginHorizontal: 22,
    marginTop: 18,
    flexDirection: 'row',
    flexWrap: 'wrap',
    alignItems: 'center',
    gap: 7,
  },
  inlineItem: { flexDirection: 'row', flexWrap: 'wrap', alignItems: 'center', gap: 4 },
  block: { marginHorizontal: 22, marginTop: 16 },
  linjeLink: { fontFamily: Fonts.serifItalic, textDecorationLine: 'underline' },
  personRaekke: {
    flexDirection: 'row',
    flexWrap: 'wrap',
    alignItems: 'baseline',
    columnGap: 10,
    rowGap: 2,
    paddingVertical: 6,
    borderBottomWidth: StyleSheet.hairlineWidth,
    borderBottomColor: Border.faint,
  },
  maerke: { textTransform: 'uppercase', letterSpacing: 0.6 },
  officeRow: {
    flexDirection: 'row',
    alignItems: 'baseline',
    gap: 12,
    paddingVertical: 8,
    borderBottomWidth: StyleSheet.hairlineWidth,
    borderBottomColor: Border.faint,
  },
  tagWrap: { flexDirection: 'row', flexWrap: 'wrap', gap: 7 },
  tag: {
    flexDirection: 'row',
    alignItems: 'center',
    backgroundColor: Colors.surfaceRaised,
    borderWidth: StyleSheet.hairlineWidth,
    borderColor: Border.light,
    borderRadius: 9,
    paddingHorizontal: 11,
    paddingVertical: 7,
  },
  sourceRow: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: 11,
    paddingVertical: 11,
    borderBottomWidth: StyleSheet.hairlineWidth,
    borderBottomColor: Border.faint,
  },
  action: { flex: 1, minHeight: NavigationSize.pressTarget, borderRadius: Radius.field, paddingVertical: 13, alignItems: 'center', justifyContent: 'center' },
  actionPrimary: { backgroundColor: Colors.bordeaux },
  actionSecondary: { backgroundColor: Colors.surfaceSunken, borderWidth: StyleSheet.hairlineWidth, borderColor: Border.light },
  meToggle: {
    minHeight: NavigationSize.pressTarget, borderWidth: 1.5, borderColor: Border.medium,
    borderRadius: Radius.field, paddingVertical: 12, alignItems: 'center', justifyContent: 'center',
  },
  meToggleActive: { borderColor: Colors.bordeaux, backgroundColor: Colors.bordeauxTint },
});
