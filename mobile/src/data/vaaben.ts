import { personensVaaben, vaabenOversigt } from '@daa/core';
import { useObjektMedia } from '../lib/media';
import { STANDARD_SLAEGT } from './slaegter';
import type { Aux, RawMedia } from './types';

type VaabenAux = Pick<Aux, 'vaaben' | 'vaabenKoblinger' | 'vaabenLinjer' | 'slaegtIdBySlug' | 'mediaByObjekt' | 'mediaById'>;
type SigneretMedie = ReturnType<typeof useObjektMedia>['items'][number];

const PREFIX = 'coat_of_arms:';
const INGEN_MEDIER: RawMedia[] = [];

function vaabenAfbildninger(aux: VaabenAux | null) {
  return Object.entries(aux?.mediaByObjekt ?? {}).filter(([noegle]) => noegle.startsWith(PREFIX));
}

// Bogen bruger sideorden (medie-id) og viser kun billeder uden en våbenafbildningskobling.
function bogVaaben(aux: VaabenAux | null, tilknyttede: ReadonlySet<string>) {
  return Object.values(aux?.mediaById ?? {})
    .filter((m) => m.slags === 'våben' && !tilknyttede.has(String(m.id)))
    .sort((a, b) => Number(a.id) - Number(b.id));
}

// Kandidater til én batchsignering. Mærkeflaget læses stadig fra den enkelte afbildning.
export function vaabenSideMedier(aux: VaabenAux | null): RawMedia[] {
  const prId = new Map(vaabenAfbildninger(aux).flatMap(([, medier]) => medier.map((m) => [String(m.id), m])));
  return [...prId.values(), ...bogVaaben(aux, new Set(prId.keys()))];
}

function vaabenForSlug(
  aux: VaabenAux | null, slug: string, signerede: ReadonlyMap<string, SigneretMedie>,
  brugbar: (m: { uri: string }) => boolean = (m) => !!m.uri,
) {
  const medierPrVaaben = Object.fromEntries(vaabenAfbildninger(aux).map(([noegle, medier]) => [
    noegle.slice(PREFIX.length),
    medier.map((media) => {
      const id = String(media.id);
      const signeret = signerede.get(id);
      return { id, media, maerke: media.maerke, uri: signeret?.uri ?? '', thumbUri: signeret?.thumbUri ?? '' };
    }),
  ]));
  const slaegtId = aux?.slaegtIdBySlug[slug] ?? null;
  const linjer = aux?.vaabenLinjer ?? [];
  const oversigt = vaabenOversigt({
    vaaben: aux?.vaaben ?? [],
    koblinger: aux?.vaabenKoblinger ?? [],
    medierPrVaaben,
    // Uden slægtslisten kan flere slægters linjer ikke skelnes: vis ingen frem for en anden slægts.
    linjer: slaegtId === null && new Set(linjer.map((l) => l.slaegtId)).size > 1 ? [] : linjer,
    slaegtId,
    brugbar,
    medOevrige: slug === STANDARD_SLAEGT, // våben uden kobling hører ikke til en bestemt slægt
  });
  return { oversigt, medierPrVaaben };
}

export function vaabenSide(aux: VaabenAux | null, slug: string, signeredeMedier: readonly SigneretMedie[]) {
  const signerede = new Map(signeredeMedier.map((m) => [String(m.media.id), m]));
  const { oversigt, medierPrVaaben } = vaabenForSlug(aux, slug, signerede);
  const tilknyttede = new Set(Object.values(medierPrVaaben).flat().map((m) => m.id));
  const galleri = (slug === STANDARD_SLAEGT ? bogVaaben(aux, tilknyttede) : [])
    .map((m) => signerede.get(String(m.id)))
    .filter((m): m is SigneretMedie => !!m?.uri);
  return { ...oversigt, galleri };
}

export function useSlaegtsVaaben(aux: VaabenAux | null, slug: string) {
  const slaegtId = aux?.slaegtIdBySlug[slug];
  const kobling = aux?.vaabenKoblinger.find((k) => k.ejerType === 'slaegt' && k.ejerId === slaegtId);
  const { items } = useObjektMedia(kobling ? aux?.mediaByObjekt[PREFIX + kobling.vaabenId] ?? INGEN_MEDIER : INGEN_MEDIER);
  const signerede = new Map(items.map((m) => [String(m.media.id), m]));
  return vaabenForSlug(aux, slug, signerede).oversigt.slaegt;
}

// Personskærmens linjemærker (samme regel som web's slægtskort, personensVaaben i @daa/core): hvert linjenavn får
// personens eget eller arvede våben, ellers linjens eget, og en linje uden eget våben (eller uden entydig lineage, null) får slægtens. Første trin finder,
// hvilke våbens billeder der skal signeres; andet trin vælger mærket blandt de signerede.
export function linjeMaerkeMedier(aux: VaabenAux | null, slug: string, linjeIder: readonly (string | null)[], personIder?: readonly string[]): RawMedia[] {
  const { oversigt } = vaabenForSlug(aux, slug, new Map(), () => true);
  const vaabenIder = new Set(linjeIder.flatMap((id) => personensVaaben(oversigt, id ? [id] : [], personIder)?.vaaben.id ?? []));
  return [...vaabenIder].flatMap((id) => aux?.mediaByObjekt[PREFIX + id] ?? []);
}

export function linjeMaerker(
  aux: VaabenAux | null, slug: string, linjeIder: readonly (string | null)[], signeredeMedier: readonly SigneretMedie[],
  personIder?: readonly string[],
) {
  const signerede = new Map(signeredeMedier.map((m) => [String(m.media.id), m]));
  const { oversigt } = vaabenForSlug(aux, slug, signerede);
  return linjeIder.map((id) => personensVaaben(oversigt, id ? [id] : [], personIder)?.maerke ?? null);
}

export function useLinjeMaerker(aux: VaabenAux | null, slug: string, linjeIder: readonly (string | null)[], personIder?: readonly string[]) {
  const { items } = useObjektMedia(linjeMaerkeMedier(aux, slug, linjeIder, personIder));
  return linjeMaerker(aux, slug, linjeIder, items, personIder);
}

// Forsidens personkort: ét våben for personen (personens eget eller arvede, linjens, ellers slægtens), valgt som på web (personensVaaben).
// henter = der er et våben at vise, men billedet er ikke signeret endnu.
export function personVaabenMedier(aux: VaabenAux | null, slug: string, linjeIder: readonly string[], personIder?: readonly string[]): RawMedia[] {
  const { oversigt } = vaabenForSlug(aux, slug, new Map(), () => true);
  const valgt = personensVaaben(oversigt, linjeIder, personIder);
  return valgt ? aux?.mediaByObjekt[PREFIX + valgt.vaaben.id] ?? INGEN_MEDIER : INGEN_MEDIER;
}

export function usePersonVaaben(aux: VaabenAux | null, slug: string, linjeIder: readonly string[], personIder?: readonly string[]) {
  const medier = personVaabenMedier(aux, slug, linjeIder, personIder);
  const { items, klar } = useObjektMedia(medier);
  const { oversigt } = vaabenForSlug(aux, slug, new Map(items.map((m) => [String(m.media.id), m])));
  const maerke = personensVaaben(oversigt, linjeIder, personIder)?.maerke ?? null;
  return { maerke, henter: !maerke && medier.length > 0 && !klar };
}

export function variantTitel(v: { note: string; blasonering: string }): string {
  return v.note || v.blasonering.slice(0, 40) || 'variant';
}
