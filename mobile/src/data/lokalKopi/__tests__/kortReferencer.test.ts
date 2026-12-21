import type { FeedCard } from '@daa/feed';
import { kortReferencer, noegleReferencer } from '../kortReferencer';

const kicker = 'k';

describe('kortReferencer', () => {
  const kort: Record<FeedCard['kind'], FeedCard> = {
    portrait: { kind: 'portrait', id: 'portrait:p1', personId: 'p1', name: 'A', years: '', initials: 'A', title: null, bio: '', kicker },
    citat: { kind: 'citat', id: 'citat:p1', personId: 'p1', quote: 'q', source: 's', kicker },
    arkiv: { kind: 'arkiv', id: 'arkiv:h9', personId: 'p1', name: 'A', klausul: 'k', aarLabel: null, kategori: null, kilde: null, kicker },
    historie: { kind: 'historie', id: 'story:s7', personId: 'p1', titel: null, tekst: 't', aarLabel: null, kategori: null, kilde: null, kicker },
    gods: { kind: 'gods', id: 'gods:g3', estateId: 'g3', navn: 'G', meta: '', ownerDots: 0, kicker },
    forbundet: { kind: 'forbundet', id: 'forbundet:u5', aName: 'A', bName: 'B', aInit: 'A', bInit: 'B', marBottom: '', kicker },
    slaegt: { kind: 'slaegt', id: 'slaegt:p1:p2', aId: 'p1', bId: 'p2', aName: 'A', bName: 'B', rel: '', foot: '', kicker },
    embede: { kind: 'embede', id: 'embede:p1:Amtmand:1700', personId: 'p1', label: 'Amtmand', name: 'A', period: '', init: 'A', kicker },
    jubilaeum: { kind: 'jubilaeum', id: 'jubilaeum:p1:født:300', personId: 'p1', num: 300, name: 'A', sub: '', kicker },
    vaaben: { kind: 'vaaben', id: 'vaaben:v4', armsId: 'v4', blazon: '', foot: '', kicker },
    samle: { kind: 'samle', id: 'samle:personer', count: 3, tail: '', kicker },
    paadennedag: { kind: 'paadennedag', id: 'paadennedag:p1:født:1700', personId: 'p1', name: 'A', years: '', aarstal: 1700, dato: '1700-01-01', hvad: 'født', praecision: 'dag', kicker },
    dagensperson: { kind: 'dagensperson', id: 'dagensperson:p1', personId: 'p1', name: 'A', years: '', initials: 'A', title: null, bio: '', kicker },
    naevnt: { kind: 'naevnt', id: 'naevnt:p1', personId: 'p1', name: 'A', years: '', relation: null, kilde: 'k', kicker },
  };

  const p1 = { slags: 'person', id: 'p1' };

  it.each([
    ['portrait', [p1]],
    ['citat', [p1]],
    ['arkiv', [p1, { slags: 'haendelse', id: 'h9' }]],
    ['historie', [p1, { slags: 'historie', id: 's7' }]],
    ['gods', [{ slags: 'gods', id: 'g3' }]],
    ['forbundet', [{ slags: 'union', id: 'u5' }]],
    ['slaegt', [p1, { slags: 'person', id: 'p2' }]],
    ['embede', [p1]],
    ['jubilaeum', [p1]],
    ['vaaben', [{ slags: 'vaaben', id: 'v4' }]],
    ['samle', []],
    ['paadennedag', [p1]],
    ['dagensperson', [p1]],
    ['naevnt', [p1]],
  ] as const)('%s', (kind, forventet) => {
    expect(kortReferencer(kort[kind])).toEqual(forventet);
  });

  it('paadennedag fra hændelse refererer også hændelsen', () => {
    const k = { ...kort.paadennedag, id: 'paadennedag:h:h42' } as FeedCard;
    expect(kortReferencer(k)).toEqual([p1, { slags: 'haendelse', id: 'h42' }]);
  });

  it('forbundet uden union-id i kortets id er ugyldigt', () => {
    expect(kortReferencer({ ...kort.forbundet, id: 'forbundet:' } as FeedCard)).toBeNull();
  });

  it('ukendt kind er ugyldigt', () => {
    expect(kortReferencer({ ...kort.samle, kind: 'ny' } as unknown as FeedCard)).toBeNull();
  });
});

describe('noegleReferencer', () => {
  it.each([
    ['portrait:p1', [{ slags: 'person', id: 'p1' }]],
    ['citat:p1', [{ slags: 'person', id: 'p1' }]],
    ['dagensperson:p1', [{ slags: 'person', id: 'p1' }]],
    ['naevnt:p1', [{ slags: 'person', id: 'p1' }]],
    ['arkiv:h9', [{ slags: 'haendelse', id: 'h9' }]],
    ['story:s7', [{ slags: 'historie', id: 's7' }]],
    ['gods:g3', [{ slags: 'gods', id: 'g3' }]],
    ['forbundet:u5', [{ slags: 'union', id: 'u5' }]],
    ['vaaben:v4', [{ slags: 'vaaben', id: 'v4' }]],
    ['slaegt:p1:p2', [{ slags: 'person', id: 'p1' }, { slags: 'person', id: 'p2' }]],
    ['embede:p1:Amtmand:1700', [{ slags: 'person', id: 'p1' }]],
    ['jubilaeum:p1:født:300', [{ slags: 'person', id: 'p1' }]],
    ['paadennedag:p1:født:1700', [{ slags: 'person', id: 'p1' }]],
    ['paadennedag:h:h42', [{ slags: 'haendelse', id: 'h42' }]],
    ['samle:personer', []],
  ])('%s', (noegle, forventet) => {
    expect(noegleReferencer(noegle)).toEqual(forventet);
  });

  it.each(['ukendt:x', 'portrait:', 'slaegt:p1', 'slaegt:p1:', 'embede:', 'paadennedag:h:', 'noprefix', ''])(
    'ugyldig nøgle %p giver null',
    (noegle) => {
      expect(noegleReferencer(noegle)).toBeNull();
    },
  );
});
