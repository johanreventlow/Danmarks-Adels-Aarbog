// "Sammenlign udgaver" — redaktør-flade til tværudgave-identitet (Problem 3 §5). Mobil-spejl
// af web/src/components/SammenlignUdgaver.tsx. Kildevalg → matcher-kørsel (memoiseret, @daa/core)
// → arbejdsliste → Bekræft/Afvis. Retning: personens egen post står forrest, ellers den nyeste udgaves
// (`sammeSomRetning` i @daa/core, samme regel som web).
//
// Divergens fra web (bevidst): writes rutes gennem SkrivePreviewSheet (dry-run/LIVE-flow), ikke
// direkte submitChange — mobil-konvention (direkte kald = tavst no-op i dry-run). Derfor ingen
// batch "Markér som ny" (kan ikke kø'e flere changes i én sheet); per-kandidat Afvis når samme
// slut-tilstand (alle kandidater afvist → status flipper til 'ny').
import { useCallback, useEffect, useMemo, useState } from 'react';
import { ActivityIndicator, Pressable, ScrollView, StyleSheet, View } from 'react-native';
import {
  afstemUdeholdte, beregnKandidatPar, buildArbejdsliste, buildMatchFrame, byggLinketTil, byggMatchetMed, defaultCfg, markerFoedtEfterAndreUdgaver,
  matchLivsdato, pairKey, egenPostOpslag, sammeSomRetning, udeholdtOversigt, udgaveAarOpslag, udledKilderForAegtefaeller,
  type MatchFrame, type RedMatchPerson, type ParentChild, type Union,
} from '@daa/core';
import { CenterMsg } from '../../components/CenterMsg';
import { TopBar } from '../../components/TopBar';
import { SkrivePreviewSheet } from '../../components/redaktion/SkrivePreviewSheet';
import { Body, BtnLabel, Mono, Serif } from '../../components/Typography';
import {
  fetchFamilyGraph, fetchSources, fetchMatchPersoner, fetchIkkeSammeSomPar, fetchSammeSomPar, type SourceRow,
} from '../../data/redaktionRead';
import { type Change } from '../../data/redaktionWrite';
import { useStore } from '../../store/useStore';
import { Border, Colors, Radius } from '../../theme/tokens';

const MATCH_CFG = { ...defaultCfg(), evidensNormaliseret: true }; // som web

function visning(p?: RedMatchPerson): string {
  if (!p) return '(ukendt)';
  const livsdato = matchLivsdato(p);
  const span = livsdato ? ` (${livsdato})` : '';
  return `${p.navn}${span}`;
}

function kildeLabel(src: SourceRow): string {
  return `${src.udgave ?? src.titel ?? `Kilde ${src.id}`}${src.aar ? ` (${src.aar})` : ''}`;
}

export default function SammenlignUdgaver() {
  // Nøglen: en ventende ændring hører til brugeren og må ikke overleve et brugerskift (#552).
  const brugerId = useStore((s) => s.session?.user?.id);
  return <SammenlignVisning key={brugerId ?? ''} />;
}

function SammenlignVisning() {
  const rolle = useStore((s) => s.rolle);
  const [sources, setSources] = useState<SourceRow[]>([]);
  const [personer, setPersoner] = useState<RedMatchPerson[]>([]);
  const [unions, setUnions] = useState<Union[]>([]);
  const [parentChild, setParentChild] = useState<ParentChild[]>([]);
  const [afviste, setAfviste] = useState<{ aId: string; bId: string }[]>([]);
  const [linkede, setLinkede] = useState<{ aId: string; bId: string }[]>([]);
  const [nyKildeId, setNyKildeId] = useState<number | null>(null);
  const [status, setStatus] = useState<'loading' | 'ready' | 'error'>('loading');
  const [fejl, setFejl] = useState<string | null>(null);
  const [pending, setPending] = useState<Change | null>(null);
  const [refresh, setRefresh] = useState(0);

  // Tungt basis-load (kilder + 922-person-matchsæt + familier) kun ved mount — ændres ikke af en
  // Bekræft/Afvis-write, så det skal ikke gen-hentes ved refresh.
  useEffect(() => {
    let alive = true;
    Promise.all([fetchSources(), fetchMatchPersoner(), fetchFamilyGraph()])
      .then(([s, p, fam]) => {
        if (!alive) return;
        setSources(s); setPersoner(p); setUnions(fam.unions); setParentChild(fam.parentChild);
        setNyKildeId((prev) => prev ?? (
          s.filter((x) => x.aar != null).sort((a, b) => (b.aar as number) - (a.aar as number))[0]?.id ?? s[0]?.id ?? null));
        setStatus('ready');
      })
      .catch((e) => { if (alive) { setFejl(String(e?.message ?? e)); setStatus('error'); } });
    return () => { alive = false; };
  }, []);

  // Relations-parrene (samme_som/ikke_samme_som) er det eneste en write mutérer — genhent
  // KUN dem ved refresh (to lette queries, ikke det tunge personsæt).
  useEffect(() => {
    let alive = true;
    Promise.all([fetchIkkeSammeSomPar(), fetchSammeSomPar()])
      .then(([afv, lnk]) => { if (alive) { setAfviste(afv); setLinkede(lnk); setFejl(null); } })
      .catch((e) => { if (alive) setFejl(String(e?.message ?? e)); });
    return () => { alive = false; };
  }, [refresh]);

  const byId = useMemo(() => new Map(personer.map((p) => [String(p.id), p])), [personer]);

  // Udgaver og regler som på web, så de to arbejdslister viser det samme (R39-19).
  const personerMedKilde = useMemo(() => {
    const aarByKilde = new Map(sources.map((x) => [x.id, x.aar ?? null]));
    const arvet = udledKilderForAegtefaeller(
      markerFoedtEfterAndreUdgaver(afstemUdeholdte(personer, { unions, parentChild }), aarByKilde), unions);
    return markerFoedtEfterAndreUdgaver(arvet, aarByKilde);
  }, [personer, sources, unions, parentChild]);
  const udeholdt = useMemo(() => udeholdtOversigt(personerMedKilde), [personerMedKilde]);

  // Udvalget afhænger kun af personsæt + valgt ny kilde — hold det adskilt fra afviste/linkede.
  const framed = useMemo(() => {
    if (nyKildeId == null) return null;
    const framesA: MatchFrame[] = [], framesB: MatchFrame[] = [], aIds: string[] = [];
    for (const p of personerMedKilde) {
      if (p.udenforMatchning) continue; // hverken arbejdsemne eller kandidat (som web)
      const f = buildMatchFrame(p);
      if (p.sourceIds.includes(nyKildeId)) { framesA.push(f); aIds.push(String(p.id)); }
      else framesB.push(f);
    }
    return { framesA, framesB, aIds };
  }, [personerMedKilde, nyKildeId]);

  const pairs = useMemo(() => framed && beregnKandidatPar(
    framed.framesA, framed.framesB, MATCH_CFG, new Set(afviste.map((x) => pairKey(x.aId, x.bId))),
  ), [framed, afviste]);

  const arbejdsliste = useMemo(() => {
    if (!framed || !pairs) return null;
    const aSide = new Set(personerMedKilde.filter((p) => nyKildeId != null && p.sourceIds.includes(nyKildeId)).map((p) => String(p.id)));
    return buildArbejdsliste(
      pairs, framed.aIds,
      new Set(afviste.map((x) => pairKey(x.aId, x.bId))),
      new Set(linkede.map((x) => pairKey(x.aId, x.bId))),
      { reviewCutoff: MATCH_CFG.reviewCutoff, matchetMed: byggMatchetMed(linkede, aSide), linketTil: byggLinketTil(linkede, aSide) },
    );
  }, [framed, pairs, personerMedKilde, nyKildeId, afviste, linkede]);

  const { aabne, formodetNye } = useMemo(() => ({
    aabne: arbejdsliste?.personer.filter((p) => p.status === 'aaben') ?? [],
    formodetNye: arbejdsliste?.personer.filter((p) => p.status === 'formodet_ny') ?? [],
  }), [arbejdsliste]);

  // Personer i "uden kandidat over tærsklen" der har mindst ét ikke-afvist svagt forslag.
  const medSvage = useMemo(
    () => formodetNye.filter((p) => p.svageKandidater.some((k) => !k.afvist)).length,
    [formodetNye],
  );

  const udgaveAar = useMemo(
    () => udgaveAarOpslag(personerMedKilde, sources), [personerMedKilde, sources]);
  const harEgenPost = useMemo(() => egenPostOpslag(personer), [personer]);
  const bekraeft = useCallback((aId: string, bId: string) => {
    const { aliasId, objektId } = sammeSomRetning(aId, bId, udgaveAar, harEgenPost);
    setPending({ art: 'sammeSom', subjektType: 'person', subjektId: aliasId, payload: { aliasId, objektId } });
  }, [udgaveAar, harEgenPost]);
  const afvis = useCallback((aId: string, bId: string) =>
    setPending({ art: 'ikkeSammeSom', subjektType: 'person', subjektId: aId, payload: { aId, bId } }), []);

  if (rolle !== 'redaktion')
    return <CenterMsg title="Sammenlign udgaver">Kræver redaktør-rolle.</CenterMsg>;

  const f = arbejdsliste?.fremdrift;

  return (
    <View style={s.wrap}>
      <TopBar title="Sammenlign udgaver" />
      {status === 'loading' ? <ActivityIndicator style={{ marginTop: 40 }} /> : null}
      {status === 'error' ? <Body color={Colors.danger} style={{ padding: 24 }}>{fejl}</Body> : null}
      {status === 'ready' ? (
        <ScrollView contentContainerStyle={{ padding: 16, paddingBottom: 32 }}>
          <Body size={13} color={Colors.inkMuted} style={{ marginBottom: 8 }}>Ny udgave (matches mod resten af basen):</Body>
          <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={{ gap: 8, paddingBottom: 4 }}>
            {[...sources].sort((a, b) => (b.aar ?? 0) - (a.aar ?? 0)).map((src) => {
              const aktiv = src.id === nyKildeId;
              return (
                <Pressable key={src.id} style={[s.chip, aktiv && s.chipAktiv]} onPress={() => setNyKildeId(src.id)}>
                  <Mono size={12} color={aktiv ? '#fff' : Colors.inkSecondary}>{kildeLabel(src)}</Mono>
                </Pressable>
              );
            })}
          </ScrollView>

          {fejl ? <Mono size={11} color={Colors.bordeaux} style={{ marginTop: 8 }}>{fejl}</Mono> : null}

          {f ? (
            <Body size={13} color={Colors.inkMuted} style={{ marginTop: 12 }}>
              {f.afklaret + f.nye} af {f.total} afklaret ({f.afklaret} matchet · {f.nye} nye) · {f.staerke} stærke · {f.gennemse} til gennemsyn · {f.formodetNye} formodet nye
            </Body>
          ) : null}

          {udeholdt ? <Body size={13} color={Colors.inkMuted} style={{ marginTop: 4 }}>{udeholdt}</Body> : null}

          {aabne.map((person) => {
            const a = byId.get(person.aId);
            const aktive = person.kandidater.filter((k) => !k.afvist);
            return (
              <View key={person.aId} style={s.kort}>
                <Serif size={16}>{visning(a)}</Serif>
                {aktive.map((k) => {
                  const b = byId.get(String(k.bId));
                  return (
                    <View key={String(k.bId)} style={s.kand}>
                      <Body size={13}>
                        <Body size={13} color={Colors.bordeaux}>{k.tier === 'auto' ? '★ stærk' : 'gennemse'}</Body>
                        {'  '}{(k.score ?? 0).toFixed(3)} — {visning(b)}
                      </Body>
                      <Mono size={11} color={Colors.inkMuted} style={{ marginTop: 3 }}>
                        navn {k.nameSim.toFixed(2)} · fødsel {k.birthOverlap ? '✓' : '—'} · død {k.deathOverlap ? '✓' : '—'} · køn {k.sexEq ? '✓' : '✗'}
                      </Mono>
                      {k.matchetMed ? <Body size={12} color={Colors.bordeaux}>Allerede matchet med {visning(byId.get(k.matchetMed))}</Body> : null}
                      <View style={s.knapper}>
                        <Pressable style={[s.knap, s.knapPrimaer, k.linket && s.knapDisabled]}
                          disabled={k.linket} onPress={() => bekraeft(person.aId, String(k.bId))}>
                          <BtnLabel color="#fff">{k.linket ? '✓ bekræftet' : 'Bekræft samme'}</BtnLabel>
                        </Pressable>
                        <Pressable style={[s.knap, s.knapSekundaer]} onPress={() => afvis(person.aId, String(k.bId))}>
                          <BtnLabel color={Colors.bordeaux}>Afvis</BtnLabel>
                        </Pressable>
                      </View>
                    </View>
                  );
                })}
              </View>
            );
          })}

          {aabne.length === 0 ? (
            <Body color={Colors.inkMuted} style={{ marginTop: 16 }}>Ingen åbne kandidater at gennemgå.</Body>
          ) : null}

          {formodetNye.length > 0 ? (
            <View style={s.nyeSektion}>
              <Serif size={15} style={{ marginBottom: 6 }}>
                {formodetNye.length} uden kandidat over tærsklen
                {medSvage > 0 ? ` — ${medSvage} har et forslag under tærsklen` : ''}
              </Serif>
              {medSvage > 0 ? (
                <Body size={12} color={Colors.inkMuted} style={{ marginBottom: 8 }}>
                  Scoren vægter kun det, der kunne vurderes, så et manglende årstal tæller hverken for eller imod. Disse
                  forslag nåede alligevel ikke tærsklen, typisk fordi navnene afviger, eller fordi et kendt årstal ikke
                  passer. Bedøm dem selv.
                </Body>
              ) : null}
              {formodetNye.map((p) => {
                // Som web: op til fem ikke-afviste svage kandidater pr. person.
                const svage = p.svageKandidater.filter((k) => !k.afvist).slice(0, 5);
                return (
                  <View key={p.aId} style={{ marginBottom: svage.length ? 8 : 3 }}>
                    <Mono size={11} color={Colors.inkMuted}>{visning(byId.get(p.aId))}</Mono>
                    {svage.map((k) => {
                      const bId = String(k.bId);
                      return (
                        <View key={bId} style={s.svag}>
                          <Body size={12}>{(k.score ?? 0).toFixed(3)} — {visning(byId.get(bId))}</Body>
                          <Mono size={10} color={Colors.inkMuted} style={{ marginTop: 2 }}>
                            navn {k.nameSim.toFixed(2)} · fødsel {k.birthOverlap ? '✓' : '—'} · død {k.deathOverlap ? '✓' : '—'} · køn {k.sexEq ? '✓' : '✗'}
                          </Mono>
                          {k.matchetMed ? <Body size={12} color={Colors.bordeaux}>Allerede matchet med {visning(byId.get(k.matchetMed))}</Body> : null}
                          <View style={s.knapper}>
                            <Pressable style={[s.knap, s.knapPrimaer, k.linket && s.knapDisabled]}
                              disabled={k.linket} onPress={() => bekraeft(p.aId, bId)}>
                              <BtnLabel color="#fff">{k.linket ? '✓ bekræftet' : 'Bekræft samme'}</BtnLabel>
                            </Pressable>
                            <Pressable style={[s.knap, s.knapSekundaer]} onPress={() => afvis(p.aId, bId)}>
                              <BtnLabel color={Colors.bordeaux}>Afvis</BtnLabel>
                            </Pressable>
                          </View>
                        </View>
                      );
                    })}
                  </View>
                );
              })}
            </View>
          ) : null}
        </ScrollView>
      ) : null}

      <SkrivePreviewSheet
        change={pending}
        onClose={() => setPending(null)}
        onApplied={() => { setPending(null); setRefresh((r) => r + 1); }}
        onUafklaret={() => setRefresh((r) => r + 1)}
      />
    </View>
  );
}

const s = StyleSheet.create({
  wrap: { flex: 1, backgroundColor: Colors.surfaceGround },
  chip: { backgroundColor: Colors.surfaceRaised, borderWidth: 1, borderColor: Border.light,
    borderRadius: Radius.chip, paddingVertical: 7, paddingHorizontal: 12 },
  chipAktiv: { backgroundColor: Colors.bordeaux, borderColor: Colors.bordeaux },
  kort: { backgroundColor: Colors.surfaceRaised, borderWidth: 1, borderColor: Border.light,
    borderRadius: Radius.card, padding: 14, marginTop: 12 },
  kand: { marginTop: 10, paddingTop: 10, borderTopWidth: 1, borderTopColor: Border.light },
  knapper: { flexDirection: 'row', gap: 8, marginTop: 8 },
  knap: { borderRadius: Radius.field, paddingVertical: 9, paddingHorizontal: 14, alignItems: 'center' },
  knapPrimaer: { backgroundColor: Colors.bordeaux },
  knapSekundaer: { borderWidth: 1, borderColor: Colors.bordeaux },
  knapDisabled: { opacity: 0.5 },
  svag: { marginTop: 6, marginLeft: 12, paddingLeft: 8, borderLeftWidth: 1, borderLeftColor: Border.light },
  nyeSektion: { marginTop: 20, paddingTop: 12, borderTopWidth: 1, borderTopColor: Border.light },
});
