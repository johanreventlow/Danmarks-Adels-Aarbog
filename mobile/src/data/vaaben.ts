import { vaabenOversigt } from '@daa/core';
import { useObjektMedia } from '../lib/media';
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

function vaabenForSlug(aux: VaabenAux | null, slug: string, signerede: ReadonlyMap<string, SigneretMedie>) {
  const medierPrVaaben = Object.fromEntries(vaabenAfbildninger(aux).map(([noegle, medier]) => [
    noegle.slice(PREFIX.length),
    medier.map((media) => {
      const id = String(media.id);
      const signeret = signerede.get(id);
      return { id, media, maerke: media.maerke, uri: signeret?.uri ?? '', thumbUri: signeret?.thumbUri ?? '' };
    }),
  ]));
  const oversigt = vaabenOversigt({
    vaaben: aux?.vaaben ?? [],
    koblinger: aux?.vaabenKoblinger ?? [],
    medierPrVaaben,
    linjer: aux?.vaabenLinjer ?? [],
    slaegtId: aux?.slaegtIdBySlug[slug] ?? null,
    brugbar: (m) => !!m.uri,
  });
  return { oversigt, medierPrVaaben };
}

export function vaabenSide(aux: VaabenAux | null, slug: string, signeredeMedier: readonly SigneretMedie[]) {
  const signerede = new Map(signeredeMedier.map((m) => [String(m.media.id), m]));
  const { oversigt, medierPrVaaben } = vaabenForSlug(aux, slug, signerede);
  const tilknyttede = new Set(Object.values(medierPrVaaben).flat().map((m) => m.id));
  const galleri = bogVaaben(aux, tilknyttede)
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

export function variantTitel(v: { note: string; blasonering: string }): string {
  return v.note || v.blasonering.slice(0, 40) || 'variant';
}
