import {
  buildFeedOrder, TEMP_DISABLED_KINDS,
  type FeedAux, type FeedCard, type FeedInputs, type FeedStream, type Model,
} from '@daa/feed';
import { vaabenLinjeIder, vaabenPersonIder } from '@daa/core';
import { useCallback, useMemo } from 'react';
import { useStore } from '../store/useStore';
import { personerMedBillede } from './personerMedBillede';
import { feedVaaben, vaabenSlug } from './slaegter';
import type { RawMedia } from './types';

const INGEN_MEDIER: RawMedia[] = [];

// Hjems læsegrundlag på tværs af slægter. I dag leveres det fra helmodellen.
export function useAarbogFeedgrundlag() {
  const model = useStore((s) => s.model);
  const hentetAux = useStore((s) => s.aux);
  const slaegter = useStore((s) => s.slaegter);
  const vaaben = useMemo(() => (hentetAux && model ? feedVaaben(hentetAux, model, slaegter) : []), [hentetAux, model, slaegter]);
  const aux = useMemo(() => hentetAux && { ...hentetAux, vaabenListe: hentetAux.vaabenListe.filter((v) => vaaben.some((x) => x.id === v.id)) }, [hentetAux, vaaben]);
  const livsdatoBy = useStore((s) => s.livsdatoBy);
  const haendelserBy = useStore((s) => s.haendelserBy);
  const storieBy = useStore((s) => s.storieBy);
  const feedPins = useStore((s) => s.feedPins);
  const biosStatus = useStore((s) => s.biosStatus);
  const loadEpoch = useStore((s) => s.loadEpoch);
  const fornyetEpoch = useStore((s) => s.fornyetEpoch);
  const billedPersoner = useMemo(() => (aux ? personerMedBillede(aux) : undefined), [aux]);

  const bygFeed = useCallback((inputs: FeedInputs) => {
    if (!model || !aux) return null;
    return bygAarbogFeed(model, aux, {
      ...inputs, livsdatoBy, haendelserBy, storieBy, pins: feedPins,
      forsideKrav: true, personerMedBillede: billedPersoner,
    });
  }, [model, aux, livsdatoBy, haendelserBy, storieBy, feedPins, billedPersoner]);

  const personTilKort = useCallback((id: string | null) => ({
    person: id ? model?.byId[id] : undefined,
    rawMedia: (id ? aux?.mediaBy[id] : undefined) ?? INGEN_MEDIER,
    linjeIder: id && model ? vaabenLinjeIder(model, id) : null,
    personIder: id && model ? vaabenPersonIder(model, id) : undefined,
    slaegtSlug: id && model ? vaabenSlug(model, id, slaegter) : null,
  }), [model, aux, slaegter]);
  const vaabenTilSlug = useCallback((id: string) => vaaben.find((v) => v.id === id)?.slug ?? null, [vaaben]);

  return { harModel: model !== null, biosStatus, loadEpoch, fornyetEpoch, bygFeed, personTilKort, vaabenTilSlug };
}

// Projektejeren 6/12: forsiden har ikke længere Dagens blad. Mobilen bruger derfor samme drosling som web,
// hvor »dagens person« også er slået fra.
function bygAarbogFeed(model: Model, aux: FeedAux, inputs: FeedInputs): { stream: FeedStream } {
  const cards: FeedCard[] = buildFeedOrder(model, aux, { ...inputs, disabledKinds: TEMP_DISABLED_KINDS });
  let cursor = 0;
  return {
    stream: {
      next(n) {
        const side = cards.slice(cursor, cursor + n);
        cursor += side.length;
        return side;
      },
      done: () => cursor >= cards.length,
      total: () => cards.length,
    },
  };
}
