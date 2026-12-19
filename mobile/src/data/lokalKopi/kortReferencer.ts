// Hvad et feedkort eller en feed_pin-nøgle peger på. Ren funktion, fail-closed:
// null = formatet kendes ikke med sikkerhed, og kalderen dropper kortet/pinnen.
// Kort-id'er og feed_pin.kortNoegle er samme id-rum (packages/feed/src/order.ts); formaterne
// stammer fra byggerne i packages/feed/src (pool.ts, story.ts, temporal.ts, order.ts).
import type { FeedCard } from '@daa/feed';

export type Ref = {
  slags: 'person' | 'union' | 'gods' | 'vaaben' | 'haendelse' | 'historie';
  id: string;
};
export type Grundlag = { har: (ref: Ref) => boolean };

const ref = (slags: Ref['slags'], id: string): Ref => ({ slags, id });

// Alle ikke-tomme, ellers null (et tomt id kan ikke slås op).
function alle(refs: Ref[]): Ref[] | null {
  return refs.every((r) => r.id !== '') ? refs : null;
}

// Resten af id'et efter et fast præfiks, eller null hvis præfikset mangler / resten er tom.
function efter(id: string, praefiks: string): string | null {
  if (!id.startsWith(praefiks)) return null;
  const rest = id.slice(praefiks.length);
  return rest === '' ? null : rest;
}

export function kortReferencer(card: FeedCard): Ref[] | null {
  switch (card.kind) {
    case 'portrait':
    case 'citat':
    case 'embede':
    case 'jubilaeum':
    case 'dagensperson':
    case 'naevnt':
      return alle([ref('person', card.personId)]);
    case 'arkiv': {
      const h = efter(card.id, 'arkiv:');
      return h == null ? null : alle([ref('person', card.personId), ref('haendelse', h)]);
    }
    case 'historie': {
      const s = efter(card.id, 'story:');
      return s == null ? null : alle([ref('person', card.personId), ref('historie', s)]);
    }
    case 'paadennedag': {
      const h = efter(card.id, 'paadennedag:h:');
      return h == null
        ? alle([ref('person', card.personId)])
        : alle([ref('person', card.personId), ref('haendelse', h)]);
    }
    case 'gods':
      return alle([ref('gods', card.estateId)]);
    case 'vaaben':
      return alle([ref('vaaben', card.armsId)]);
    case 'slaegt':
      return alle([ref('person', card.aId), ref('person', card.bId)]);
    case 'forbundet': {
      // Kortet bærer kun union-id'et i sit eget id (personerne ligger i unionen).
      const u = efter(card.id, 'forbundet:');
      return u == null ? null : [ref('union', u)];
    }
    case 'samle':
      return [];
    default:
      return null;
  }
}

// Segment n af en kolon-delt nøgle (id'er for personer indeholder ikke kolon).
function segment(noegle: string, n: number): string | null {
  const s = noegle.split(':')[n];
  return s ? s : null;
}

export function noegleReferencer(kortNoegle: string): Ref[] | null {
  const praefiks = kortNoegle.split(':')[0];
  switch (praefiks) {
    case 'portrait':
    case 'citat':
    case 'dagensperson':
    case 'naevnt': {
      const id = efter(kortNoegle, `${praefiks}:`);
      return id == null ? null : [ref('person', id)];
    }
    case 'embede':
    case 'jubilaeum': {
      const pid = segment(kortNoegle, 1);
      return pid == null ? null : [ref('person', pid)];
    }
    case 'paadennedag': {
      if (kortNoegle.startsWith('paadennedag:h:')) {
        const h = efter(kortNoegle, 'paadennedag:h:');
        return h == null ? null : [ref('haendelse', h)];
      }
      const pid = segment(kortNoegle, 1);
      return pid == null ? null : [ref('person', pid)];
    }
    case 'arkiv': {
      const h = efter(kortNoegle, 'arkiv:');
      return h == null ? null : [ref('haendelse', h)];
    }
    case 'story': {
      const s = efter(kortNoegle, 'story:');
      return s == null ? null : [ref('historie', s)];
    }
    case 'gods': {
      const g = efter(kortNoegle, 'gods:');
      return g == null ? null : [ref('gods', g)];
    }
    case 'forbundet': {
      const u = efter(kortNoegle, 'forbundet:');
      return u == null ? null : [ref('union', u)];
    }
    case 'vaaben': {
      const v = efter(kortNoegle, 'vaaben:');
      return v == null ? null : [ref('vaaben', v)];
    }
    case 'slaegt': {
      const a = segment(kortNoegle, 1);
      const b = segment(kortNoegle, 2);
      return a == null || b == null ? null : [ref('person', a), ref('person', b)];
    }
    case 'samle':
      return kortNoegle === 'samle:personer' ? [] : null;
    default:
      return null;
  }
}
