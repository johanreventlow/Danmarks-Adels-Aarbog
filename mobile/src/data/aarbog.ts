import {
  buildFeedOrder, TEMP_DISABLED_KINDS,
  type FeedAux, type FeedCard, type FeedInputs, type FeedStream, type Model,
} from '@daa/feed';
import { useCallback, useMemo } from 'react';
import { useStore } from '../store/useStore';
import { personerMedBillede } from './personerMedBillede';
import type { RawMedia } from './types';
import { vaabenSide } from './vaaben';

const INGEN_MEDIER: RawMedia[] = [];

// Hjems læsegrundlag på tværs af slægter. I dag leveres det fra helmodellen.
export function useAarbogFeedgrundlag() {
  const model = useStore((s) => s.model);
  const aux = useStore((s) => s.aux);
  const livsdatoBy = useStore((s) => s.livsdatoBy);
  const haendelserBy = useStore((s) => s.haendelserBy);
  const storieBy = useStore((s) => s.storieBy);
  const feedPins = useStore((s) => s.feedPins);
  const biosStatus = useStore((s) => s.biosStatus);
  const loadEpoch = useStore((s) => s.loadEpoch);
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
  }), [model, aux]);

  // Helmodellens våben tilhører Reventlow.
  const reventlowMedier = useMemo(() => (aux ? vaabenSide(aux).hoved?.media : null) ?? INGEN_MEDIER, [aux]);
  return { harModel: model !== null, biosStatus, loadEpoch, bygFeed, personTilKort, reventlowMedier };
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
