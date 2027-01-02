// Søg / bladr (README §5.5 + §9.1 alfabet-hop). Uden søgeord og afgrænsning: bladring med alfabet-chips (kun
// forekommende bogstaver, dansk orden, Æ/Ø/Å sidst), sticky bogstav-headers og sortér-toggle alfabetisk/fødeår.
// Med søgeord eller afgrænsning: web's søgning fra @daa/core (soeg — personer OG besiddelser, andre stavemåder som
// Detlef/Detlev og Reventlov/Reventlow, linje- og levetidsfilter, »Andre stavemåder«/»Mente du …?«).
import {
  byggStaveordbog, hoererTil, linjerPrSlaegt, MAKS_SLAEGTSVALG, slaegtsvalg, soeg, stavemaader, synligeLinjer, STANDARD_FILTRE,
  type GodsRaekke, type Maerke, type PersonRaekke, type SlaegtTraef, type SoegFiltre, type SoegType,
  slaegtOgLinje,
} from '@daa/core';
import { useLocalSearchParams, useNavigation, useRouter } from 'expo-router';
import { useDeferredValue, useEffect, useMemo, useState } from 'react';
import {
  FlatList,
  Pressable,
  SectionList,
  StyleSheet,
  Text,
  TextInput,
  View,
} from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import { InitialBadge } from '../../components/InitialBadge';
import { IkkeUdgivet } from '../../components/IkkeUdgivet';
import { LoadGate } from '../../components/LoadGate';
import { SlaegtsMaerke } from '../../components/SlaegtsMaerke';
import { slaegtEtiket, SlaegtsNavn } from '../../components/SlaegtsNavn';
import { TabTopBar } from '../../components/TabTopBar';
import { listeBundMargen, useTastaturHoejde } from '../../hooks/useTastaturHoejde';
import { Body, BtnLabel, Mono, Serif } from '../../components/Typography';
import { besiddelserVist, ejerTekst } from '../../data/besiddelser';
import type { Slaegt } from '../../data/slaegter';
import { buildSearch, type SearchItem } from '../../data/selectors';
import {
  aarFraTekst, antalAfgraensninger, fremhaevDele, ingenTitel, LEVENDE_SKJULT_TEKST, soegerAktivt, statusTekst, visGodser, visPersoner,
} from '../../data/soegning';
import { useStore } from '../../store/useStore';
import { Border, Colors, Fonts, NavigationSize, Radius, Space, Type } from '../../theme/tokens';

type Raekke =
  | { kind: 'overskrift'; id: string; tekst: string }
  | { kind: 'slaegt'; id: string; s: SlaegtTraef }
  | { kind: 'person'; id: string; p: PersonRaekke }
  | { kind: 'gods'; id: string; g: GodsRaekke };

export default function SearchScreen() {
  const insets = useSafeAreaInsets();
  const bundMargen = listeBundMargen(insets.bottom + 80, useTastaturHoejde());
  const router = useRouter();
  const navigation = useNavigation();
  const { q, slaegt } = useLocalSearchParams<{ q?: string; slaegt?: string }>();
  const model = useStore((s) => s.model);
  const rolle = useStore((s) => s.rolle); // kun redaktion ser levende; andre får at vide, at de er skjult (#444)
  const query = useStore((s) => s.query);
  const setQuery = useStore((s) => s.setQuery);
  useEffect(() => {
    if (typeof q === 'string') setQuery(q);
  }, [q, setQuery]);
  const sort = useStore((s) => s.browseSort);
  const setSort = useStore((s) => s.setBrowseSort);
  const activeLetter = useStore((s) => s.activeLetter);
  const setActiveLetter = useStore((s) => s.setActiveLetter);

  const aux = useStore((s) => s.aux);
  // Søgningens egne valg (web har dem i adressen; mobilen holder dem på skærmen). Søgeordet ligger i storen som før.
  const [bedst, setBedst] = useState(true);
  const [type, setType] = useState<SoegType>('alt');
  const [valgte, setValgte] = useState<readonly string[]>([]); // slægternes slug; tom = alle
  const [linje, setLinje] = useState<string | null>(null);
  const [fra, setFra] = useState<number | null>(null);
  const [til, setTil] = useState<number | null>(null);
  const [visAfgraens, setVisAfgraens] = useState(false);
  const nulstil = () => { setType('alt'); setValgte([]); setLinje(null); setFra(null); setTil(null); };
  // »Søg i [slægt]« på slægtens side: en ny søgning i den. Valget tages ud af adressen, så linket virker igen, efter at man har nulstillet.
  useEffect(() => {
    if (!slaegt) return;
    // eslint-disable-next-line react-hooks/set-state-in-effect -- adressen sætter valget én gang
    nulstil();
    setQuery('');
    setValgte([slaegt]);
    navigation.setParams({ slaegt: undefined } as never);
  }, [slaegt, setQuery, navigation]);
  // En linje hører til én slægt, så den falder, når slægtsvalget ændres.
  const skiftSlaegt = (slug: string | null) => {
    setValgte(slug == null ? [] : valgte.includes(slug) ? valgte.filter((x) => x !== slug) : [...valgte, slug]);
    setLinje(null);
  };

  const f: SoegFiltre = {
    ...STANDARD_FILTRE, q: query, type, slaegter: valgte, linje, fra, til,
    sort: query.trim() && bedst ? 'match' : sort === 'born' ? 'foedt' : 'navn',
  };
  const aktiv = soegerAktivt(f);
  const slaegter = useStore((s) => s.slaegter);
  const linjer = useMemo(() => {
    const alle = synligeLinjer(model?.lineage?.list ?? []);
    if (slaegter.length <= 1) return alle;
    return valgte.length === 1 ? linjerPrSlaegt(slaegter.filter((s) => s.slug === valgte[0]), alle)[0]?.linjer ?? [] : [];
  }, [model, slaegter, valgte]);
  const estates = useMemo(() => besiddelserVist(aux?.estateList ?? [], model), [aux, model]);

  const { matches, letters, showLetters, groups } = useMemo(
    () => buildSearch(model, { query: aktiv ? '' : query, sort, activeLetter }),
    [model, query, sort, activeLetter, aktiv],
  );
  const res = useMemo(
    () => (model && aktiv ? soeg(model, estates, f, undefined, slaegter) : null),
    // f er afledt af de enkelte felter herunder.
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [model, estates, aktiv, query, type, valgte, linje, fra, til, f.sort, slaegter],
  );
  // Andre stavemåder (Reventlow ↔ Reventlou) med antal træffere under samme afgrænsning; kun dem, der finder noget.
  // Ordbogen bygges én gang pr. model, forslagene regnes på et udskudt søgeord (som web, review 37 Y7).
  const ordbog = useMemo(
    () => (model ? byggStaveordbog([...model.persons.map((p) => p.name), ...estates.map((e) => e.navn)]) : null),
    [model, estates],
  );
  const qUdskudt = useDeferredValue(query);
  const andre = useMemo(() => {
    if (!model || !ordbog || !aktiv || !qUdskudt.trim()) return [];
    return stavemaader(ordbog, qUdskudt)
      .map((q) => { const r = soeg(model, estates, { ...f, q }, undefined, slaegter); return { q, n: r.slaegter.length + r.personer.length + r.godser.length }; })
      .filter((x) => x.n > 0);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [model, ordbog, estates, aktiv, qUdskudt, type, valgte, linje, fra, til, slaegter]);

  // SectionList-data: grupperet (alfabetisk, ingen query) ELLER én flad sektion.
  const sections = useMemo(() => {
    if (groups.length) return groups.map((g) => ({ title: g.letter, data: g.people }));
    return [{ title: '', data: matches }];
  }, [groups, matches]);

  const raekker = useMemo((): Raekke[] => {
    if (!res) return [];
    const ud: Raekke[] = [];
    const medGodser = visGodser(f, res);
    if (res.slaegter.length) {
      ud.push({ kind: 'overskrift', id: 'h-slaegter', tekst: 'Slægter' });
      res.slaegter.forEach((s) => ud.push({ kind: 'slaegt', id: `s-${s.slaegt.slug}`, s }));
    }
    if (visPersoner(f) && res.personer.length) {
      if (medGodser || res.slaegter.length) ud.push({ kind: 'overskrift', id: 'h-personer', tekst: 'Personer' });
      res.personer.forEach((p) => ud.push({ kind: 'person', id: `p-${p.id}`, p }));
    }
    if (medGodser) {
      if (f.type === 'alt' && res.slaegter.length + res.personer.length) ud.push({ kind: 'overskrift', id: 'h-godser', tekst: 'Besiddelser' });
      res.godser.forEach((g) => ud.push({ kind: 'gods', id: `g-${g.id}`, g }));
    }
    return ud;
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [res, type]);

  const antal = antalAfgraensninger(f);

  return (
    <LoadGate header={
      <TabTopBar title="Søg">
        <View style={styles.soegning}>
          <TextInput
            style={styles.input}
            accessibilityLabel="Søg efter navn, besiddelse eller årstal"
            placeholder="Søg efter navn, besiddelse eller årstal"
            placeholderTextColor={Colors.inkMuted}
            value={query}
            onChangeText={setQuery}
            autoCorrect={false}
          />
        </View>
      </TabTopBar>
    }>
      <View style={{ flex: 1 }}>
        <View style={styles.header}>
          {/* Sortér-toggle (segmenteret, jf. design); »Bedst« kun med et søgeord, som web's »bedste match«. */}
          <View style={styles.sortRow}>
            {query.trim() ? <SortPill label="Bedst" active={bedst} onPress={() => setBedst(true)} /> : null}
            <SortPill label="A–Å" active={!(query.trim() && bedst) && sort === 'alpha'} onPress={() => { setBedst(false); setSort('alpha'); }} />
            <SortPill label="Født" active={!(query.trim() && bedst) && sort === 'born'} onPress={() => { setBedst(false); setSort('born'); }} />
            <View style={{ flex: 1 }} />
            <Pressable onPress={() => setVisAfgraens((v) => !v)} accessibilityRole="button" accessibilityState={{ expanded: visAfgraens }} hitSlop={6}>
              <BtnLabel size={12} color={Colors.bordeaux}>Afgræns{antal ? ` (${antal} valgt)` : ''} {visAfgraens ? '▴' : '▾'}</BtnLabel>
            </Pressable>
          </View>

          {visAfgraens ? (
            <Afgraens f={f} res={res} linjer={linjer} slaegter={slaegter} onType={setType} onSlaegt={skiftSlaegt} onLinje={setLinje} onFra={setFra} onTil={setTil}
              onNulstil={antal ? nulstil : null} />
          ) : slaegter.length > 1 && valgte.length ? (
            // De valgte slægter kan altid ses, også når »Afgræns« er foldet sammen.
            <View style={[styles.chipRow, { marginTop: 10 }]}>
              {slaegter.filter((s) => valgte.includes(s.slug)).map((s) => (
                <Chip key={s.slug} label={`${s.navn} ×`} etiket={`Fjern ${s.navn}`} active onPress={() => skiftSlaegt(s.slug)} />
              ))}
            </View>
          ) : null}

          {/* Alfabet-chips (§9.1) */}
          {!aktiv && showLetters ? (
            <View style={styles.letterRow}>
              {letters.map((l) => {
                const active = (l.key ?? null) === (activeLetter ?? null);
                return (
                  <Pressable
                    key={l.label}
                    accessibilityRole="button"
                    accessibilityState={{ selected: active }}
                    onPress={() => setActiveLetter(l.key)}
                    style={[styles.letterChip, active && styles.letterChipActive]}>
                    <Mono
                      size={13}
                      color={active ? Colors.inkOnInverse : Colors.inkMuted}
                      style={{ letterSpacing: 0 }}>
                      {l.label}
                    </Mono>
                  </Pressable>
                );
              })}
            </View>
          ) : null}
        </View>

        {aktiv && res ? (
          <FlatList
            style={{ flex: 1 }}
            data={raekker}
            keyExtractor={(r) => r.id}
            keyboardShouldPersistTaps="handled"
            // Tastaturet dækker listens bund; margenen gør, at de nederste rækker kan rulles fri.
            contentContainerStyle={{ paddingBottom: bundMargen }}
            ListHeaderComponent={
              <View style={{ paddingHorizontal: 18, paddingBottom: 6 }}>
                <Body size={12.5} color={Colors.inkMuted} accessibilityLiveRegion="polite">{statusTekst(f, res)}</Body>
                {andre.length > 0 && raekker.length > 0 ? (
                  <Body size={13} color={Colors.inkSecondary} style={{ marginTop: 4 }}>
                    Andre stavemåder:{' '}
                    {andre.map((x, i) => (
                      <Text key={x.q}>
                        {i > 0 ? ' · ' : ''}
                        <Text style={styles.stavLink} onPress={() => setQuery(x.q)} accessibilityRole="link">{x.q} ({x.n})</Text>
                      </Text>
                    ))}
                  </Body>
                ) : null}
              </View>
            }
            renderItem={({ item }) =>
              item.kind === 'overskrift' ? (
                <View style={styles.sectionHeader}>
                  <Mono size={10} color={Colors.inkMuted} style={{ letterSpacing: 10 * 0.16, textTransform: 'uppercase' }}>{item.tekst}</Mono>
                </View>
              ) : item.kind === 'slaegt' ? (
                <Pressable style={styles.row} onPress={() => router.push(`/slaegt/${item.s.slaegt.slug}`)} accessibilityRole="link" accessibilityLabel={slaegtEtiket(item.s.slaegt)}>
                  <SlaegtsMaerke slaegt={item.s.slaegt} />
                  <View style={{ flex: 1, minWidth: 0 }}>
                    <SlaegtsNavn slaegt={item.s.slaegt} size={18} />
                    {item.s.slaegt.ikkeUdgivet && <IkkeUdgivet />}
                  </View>
                  <Serif size={18} color="#bcae93">›</Serif>
                </Pressable>
              ) : item.kind === 'person' ? (
                <Pressable style={styles.row} onPress={() => router.push(`/person/${item.p.id}`)} accessibilityRole="link">
                  <InitialBadge name={item.p.name} size={40} bg={Colors.surfaceSunken} />
                  <View style={{ flex: 1, minWidth: 0 }}>
                    <Serif size={18} style={{ lineHeight: 19 }}><Fremhaev tekst={item.p.name} maerker={item.p.maerker} /></Serif>
                    <Underlinje dele={[item.p.years, item.p.title, model && hoererTil(model, item.p.id)]} />
                    {slaegtOgLinje(model, item.p.id, item.p.linje, slaegter) ? <Mono size={9.5} color={Colors.inkSecondary} style={{ marginTop: 1 }}>{slaegtOgLinje(model, item.p.id, item.p.linje, slaegter)}</Mono> : null}
                  </View>
                  <Serif size={18} color="#bcae93">›</Serif>
                </Pressable>
              ) : (
                <Pressable style={styles.row} onPress={() => router.push(`/besiddelse/${item.g.id}`)} accessibilityRole="link">
                  <View style={styles.crest}><Serif size={16} color={Colors.bordeaux}>⌂</Serif></View>
                  <View style={{ flex: 1, minWidth: 0 }}>
                    <Serif size={18} style={{ lineHeight: 19 }}><Fremhaev tekst={item.g.navn} maerker={item.g.maerker} /></Serif>
                    <Mono size={10} color={Colors.inkMuted}>{ejerTekst(item.g.ejere)}</Mono>
                  </View>
                  <Serif size={18} color="#bcae93">›</Serif>
                </Pressable>
              )
            }
            ListEmptyComponent={
              <View style={{ padding: 24 }}>
                <Serif size={20}>{ingenTitel(f)}</Serif>
                {andre.length > 0 ? (
                  <Body size={13.5} color={Colors.inkSecondary} style={{ marginTop: 6 }}>
                    Mente du{' '}
                    {andre.map((x, i) => (
                      <Text key={x.q}>
                        {i > 0 ? (i === andre.length - 1 ? ' eller ' : ', ') : ''}
                        <Text style={styles.stavLink} onPress={() => setQuery(x.q)} accessibilityRole="link">{x.q}</Text>
                      </Text>
                    ))}
                    ? Stavemåder skifter gennem udgaverne.
                  </Body>
                ) : (
                  <Body size={13.5} color={Colors.inkSecondary} style={{ marginTop: 6 }}>
                    {f.q.trim() ? 'Prøv en anden stavemåde. Stavemåder skifter gennem udgaverne.' : 'Prøv at fjerne en afgrænsning.'}
                  </Body>
                )}
                {f.q.trim() && rolle !== 'redaktion' ? (
                  <Body size={13.5} color={Colors.inkSecondary} style={{ marginTop: 6 }}>{LEVENDE_SKJULT_TEKST}</Body>
                ) : null}
              </View>
            }
          />
        ) : (
          <SectionList
            style={{ flex: 1 }}
            sections={sections}
            keyExtractor={(item) => item.id}
            stickySectionHeadersEnabled
            keyboardShouldPersistTaps="handled"
            // Tastaturet dækker listens bund; margenen gør, at de nederste rækker kan rulles fri.
            contentContainerStyle={{ paddingBottom: bundMargen }}
            renderSectionHeader={({ section }) =>
              section.title ? (
                <View style={styles.sectionHeader}>
                  <Serif size={15} color={Colors.goldInk}>{section.title}</Serif>
                </View>
              ) : null
            }
            renderItem={({ item }) => (
              <PersonRow item={item} hoererTil={model && hoererTil(model, item.id)} onPress={() => router.push(`/person/${item.id}`)} />
            )}
            ListEmptyComponent={
              <View style={{ padding: 24, alignItems: 'center' }}>
                <Body color={Colors.inkMuted}>Ingen personer fundet.</Body>
              </View>
            }
          />
        )}
      </View>
    </LoadGate>
  );
}

// Navnet med de bogstavret genfundne søgeord fremhævet (web's Fremhaev); et foldet match vises uden fremhævning.
function Fremhaev({ tekst, maerker }: { tekst: string; maerker: Maerke[] }) {
  return (
    <>
      {fremhaevDele(tekst, maerker).map((d, i) => (
        <Text key={i} style={d.mark ? styles.mark : undefined}>{d.tekst}</Text>
      ))}
    </>
  );
}

function Afgraens({ f, res, linjer, slaegter, onType, onSlaegt, onLinje, onFra, onTil, onNulstil }: {
  f: SoegFiltre;
  res: ReturnType<typeof soeg> | null;
  linjer: { linje: string; navn?: string | null }[];
  slaegter: readonly Slaegt[];
  onType: (t: SoegType) => void;
  onSlaegt: (slug: string | null) => void;
  onLinje: (l: string | null) => void;
  onFra: (n: number | null) => void;
  onTil: (n: number | null) => void;
  onNulstil: (() => void) | null;
}) {
  const flere = slaegter.length > 1;
  const [tekst, setTekst] = useState('');
  const valg = slaegtsvalg(slaegter, f.slaegter, tekst);
  const p = res?.personer.length ?? 0;
  const g = res?.godser.length ?? 0;
  const typer: [SoegType, string, number | null][] = [['alt', 'Alt', res ? res.slaegter.length + p + g : null], ['personer', 'Personer', res ? p : null], ['besiddelser', 'Besiddelser', res ? g : null]];
  return (
    <View style={styles.afgraens}>
      <Mono size={9.5} color={Colors.inkMuted} style={styles.afgraensEtiket}>Type</Mono>
      <View style={styles.chipRow}>
        {typer.map(([v, navn, n]) => (
          <Chip key={v} label={n == null ? navn : `${navn} (${n})`} active={f.type === v} onPress={() => onType(v)} />
        ))}
      </View>
      {flere ? (
        <>
          <Mono size={9.5} color={Colors.inkMuted} style={styles.afgraensEtiket}>Slægt</Mono>
          {slaegter.length > MAKS_SLAEGTSVALG ? (
            <TextInput style={[styles.input, { marginBottom: 6 }]} accessibilityLabel="Find slægt" placeholder="Find slægt" placeholderTextColor={Colors.inkMuted}
              value={tekst} onChangeText={setTekst} autoCorrect={false} />
          ) : null}
          <View style={styles.chipRow}>
            <Chip label="Alle slægter" active={f.slaegter.length === 0} onPress={() => onSlaegt(null)} />
            {valg.vist.map((s) => (
              <Chip key={s.slug} label={s.ikkeUdgivet ? `${s.navn} (ikke udgivet)` : s.navn} active={f.slaegter.includes(s.slug)} onPress={() => onSlaegt(s.slug)} />
            ))}
          </View>
          {valg.flere > 0 ? <Body size={11.5} color={Colors.inkMuted}>{valg.flere} flere. Skriv for at finde dem.</Body> : null}
        </>
      ) : null}
      {linjer.length > 0 ? (
        <>
          <Mono size={9.5} color={Colors.inkMuted} style={styles.afgraensEtiket}>{flere ? 'Linje' : 'Slægt og linje'}</Mono>
          <View style={styles.chipRow}>
            <Chip label={flere ? 'Alle linjer' : 'Hele slægten'} active={f.linje == null} onPress={() => onLinje(null)} />
            {linjer.map((l) => (
              <Chip key={l.linje} label={l.navn ?? 'Linje uden navn'} active={f.linje === l.linje} onPress={() => onLinje(l.linje)} />
            ))}
          </View>
        </>
      ) : null}
      <Mono size={9.5} color={Colors.inkMuted} style={styles.afgraensEtiket}>Levetid</Mono>
      <View style={{ flexDirection: 'row', alignItems: 'center', gap: 8 }}>
        <AarFelt vaerdi={f.fra} onAar={onFra} pladsholder="fra" label="Fra år" />
        <Body size={13} color={Colors.inkMuted}>–</Body>
        <AarFelt vaerdi={f.til} onAar={onTil} pladsholder="til" label="Til år" />
      </View>
      <Body size={11.5} color={Colors.inkMuted} style={{ marginTop: 5, lineHeight: 11.5 * 1.45 }}>
        En person tæller med, hvis levetiden rører perioden. Mangler fødsels- eller dødsår, regnes 100 år fra det kendte.
      </Body>
      {onNulstil ? (
        <Pressable onPress={onNulstil} accessibilityRole="button" style={{ marginTop: 8 }} hitSlop={6}>
          <BtnLabel size={12} color={Colors.bordeaux}>Nulstil afgrænsning</BtnLabel>
        </Pressable>
      ) : null}
    </View>
  );
}

// Årstal: skrives frit og sendes først videre, når feltet er tomt eller rummer et helt år (som web's AarFelt).
function AarFelt({ vaerdi, onAar, pladsholder, label }: { vaerdi: number | null; onAar: (n: number | null) => void; pladsholder: string; label: string }) {
  const [tekst, setTekst] = useState<string | null>(null);
  return (
    <TextInput
      style={styles.aarFelt}
      value={tekst ?? (vaerdi == null ? '' : String(vaerdi))}
      placeholder={pladsholder}
      placeholderTextColor={Colors.inkMuted}
      keyboardType="number-pad"
      accessibilityLabel={label}
      onChangeText={(v) => {
        const { tekst: t, aar } = aarFraTekst(v);
        setTekst(t);
        if (aar !== undefined) onAar(aar);
      }}
      onBlur={() => setTekst(null)}
    />
  );
}

function Chip({ label, etiket, active, onPress }: { label: string; etiket?: string; active: boolean; onPress: () => void }) {
  return (
    <Pressable onPress={onPress} style={[styles.chip, active ? styles.chipActive : styles.chipIdle]} accessibilityRole="button" accessibilityLabel={etiket} accessibilityState={{ selected: active }}>
      <BtnLabel size={11.5} color={active ? Colors.inkOnInverse : Colors.inkMuted}>{label}</BtnLabel>
    </Pressable>
  );
}

function SortPill({
  label,
  active,
  onPress,
}: {
  label: string;
  active: boolean;
  onPress: () => void;
}) {
  return (
    <Pressable accessibilityRole="button" accessibilityState={{ selected: active }} onPress={onPress} style={[styles.sortPill, active && styles.sortPillActive]}>
      <BtnLabel size={11} color={active ? Colors.inkOnInverse : Colors.inkMuted}>{label}</BtnLabel>
    </Pressable>
  );
}

function Underlinje({ dele }: { dele: (string | null)[] }) {
  const tekst = dele.filter(Boolean).join(' · ');
  return tekst ? <Mono size={10} color={Colors.inkMuted}>{tekst}</Mono> : null;
}

function PersonRow({ item, hoererTil: familie, onPress }: { item: SearchItem; hoererTil: string | null; onPress: () => void }) {
  return (
    <Pressable accessibilityRole="link" style={styles.row} onPress={onPress}>
      <InitialBadge name={item.name} size={40} bg={Colors.surfaceSunken} />
      <View style={{ flex: 1, minWidth: 0 }}>
        <Serif size={18} style={{ lineHeight: 19 }}>{item.name}</Serif>
        <Underlinje dele={[item.years, familie]} />
      </View>
      <Serif size={18} color="#bcae93">›</Serif>
    </Pressable>
  );
}

const styles = StyleSheet.create({
  soegning: { paddingHorizontal: Space[4], paddingBottom: Space[2] },
  header: { paddingHorizontal: Space[4], paddingBottom: Space[2] },
  input: {
    minHeight: NavigationSize.pressTarget,
    backgroundColor: Colors.surfaceRaised,
    borderWidth: StyleSheet.hairlineWidth,
    borderColor: Border.medium,
    borderRadius: Radius.field,
    paddingHorizontal: Space[3],
    paddingVertical: Space[2],
    fontFamily: Fonts.sans,
    fontSize: Type.body.fontSize,
    color: Colors.ink,
  },
  sortRow: { flexDirection: 'row', gap: 8, marginTop: 10, alignItems: 'center' },
  afgraens: {
    marginTop: 10, padding: 12, borderRadius: Radius.field, backgroundColor: Colors.surfaceRaised,
    borderWidth: StyleSheet.hairlineWidth, borderColor: Border.medium,
  },
  afgraensEtiket: { letterSpacing: 9.5 * 0.16, textTransform: 'uppercase', marginBottom: 6, marginTop: 4 },
  chipRow: { flexDirection: 'row', flexWrap: 'wrap', gap: 6, marginBottom: 6 },
  chip: { paddingHorizontal: 11, paddingVertical: 5, borderRadius: Radius.chip, borderWidth: StyleSheet.hairlineWidth },
  chipActive: { backgroundColor: Colors.bordeaux, borderColor: Colors.bordeaux },
  chipIdle: { backgroundColor: Colors.surfaceRaised, borderColor: Border.medium },
  aarFelt: {
    width: 76, fontFamily: Fonts.mono, fontSize: 14, color: Colors.ink, paddingHorizontal: 8, paddingVertical: 6,
    borderRadius: 9, borderWidth: StyleSheet.hairlineWidth, borderColor: Border.medium, backgroundColor: Colors.surfaceGround,
  },
  mark: { backgroundColor: Colors.bordeauxTint },
  stavLink: { color: Colors.bordeaux, fontFamily: Fonts.sansSemi },
  crest: {
    width: 40, height: 40, borderRadius: 8, backgroundColor: Colors.surfaceSunken,
    borderWidth: StyleSheet.hairlineWidth, borderColor: Border.faint, alignItems: 'center', justifyContent: 'center',
  },
  sortPill: {
    paddingHorizontal: 12,
    paddingVertical: 6,
    borderRadius: Radius.chip,
    backgroundColor: Colors.surfaceSunken,
  },
  sortPillActive: { backgroundColor: Colors.bordeaux },
  letterRow: { flexDirection: 'row', flexWrap: 'wrap', gap: 3, marginTop: 12 },
  letterChip: {
    // Mindst 32 × 36, så et bogstav kan rammes med en finger (#820, lav 11).
    minWidth: 32,
    minHeight: 36,
    justifyContent: 'center',
    paddingHorizontal: 5,
    borderRadius: Radius.badge,
    alignItems: 'center',
    backgroundColor: 'transparent',
  },
  letterChipActive: { backgroundColor: Colors.bordeaux },
  sectionHeader: {
    backgroundColor: Colors.surfaceGround,
    paddingHorizontal: 18,
    paddingTop: 7,
    paddingBottom: 3,
    borderBottomWidth: StyleSheet.hairlineWidth,
    borderBottomColor: 'rgba(34,31,26,0.07)',
  },
  row: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: 13,
    paddingVertical: 11,
    paddingHorizontal: 18,
    borderBottomWidth: StyleSheet.hairlineWidth,
    borderBottomColor: Border.faint,
  },
});
