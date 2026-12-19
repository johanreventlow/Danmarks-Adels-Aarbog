import {
  buildFeedOrder, TEMP_DISABLED_KINDS,
  type FeedAux, type FeedCard, type FeedInputs, type FeedStream, type Model,
} from '@daa/feed';
import { useCallback, useMemo } from 'react';
import { useStore } from '../store/useStore';
import { personerMedBillede } from './personerMedBillede';
import type { RawMedia } from './types';

const INGEN_MEDIER: RawMedia[] = [];

// Hjems læsegrundlag på tværs af slægter. I dag leveres det fra helmodellen.
export function useAarbogFeedgrundlag() {
  const model = useStore((s) => s.model);
  const aux = useStore((s) => s.aux);
  const livsdatoBy = useStore((s) => s.livsdatoBy);
  const haendelserBy = useStore((s) => s.haendelserBy);
  const storieBy = useStore((s) => s.storieBy);
  const feedPins = useStore((s) => s.feedPins);
  // Efter en stille overgang kan en delvis bio-hentning ændre modellen fra komplet til delvis.
  // Begge er afgjorte for feedet. Komplet udskiftning efter kopien får sin egen fornyetEpoch.
  const feedBiosStatus = useStore((s) => s.biosStatus === 'delvis' ? 'komplet' : s.biosStatus);
  const loadEpoch = useStore((s) => s.loadEpoch);
  const fornyetEpoch = useStore((s) => s.fornyetEpoch);
  const billedPersoner = useMemo(() => (aux ? personerMedBillede(aux) : undefined), [aux]);

  const bygFeed = useCallback((inputs: FeedInputs) => {
    // Læs de nyeste bios, når der bestilles et feed. Bio-modellens identitet udløser ikke selv en uddeling.
    const { model } = useStore.getState();
    if (!model || !aux) return null;
    return bygAarbogFeed(model, aux, {
      ...inputs, livsdatoBy, haendelserBy, storieBy, pins: feedPins,
      forsideKrav: true, personerMedBillede: billedPersoner,
    });
  }, [aux, livsdatoBy, haendelserBy, storieBy, feedPins, billedPersoner]);

  const personTilKort = useCallback((id: string | null) => ({
    person: id ? model?.byId[id] : undefined,
    rawMedia: (id ? aux?.mediaBy[id] : undefined) ?? INGEN_MEDIER,
  }), [model, aux]);

  return { harModel: model !== null, feedBiosStatus, loadEpoch, fornyetEpoch, bygFeed, personTilKort };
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
