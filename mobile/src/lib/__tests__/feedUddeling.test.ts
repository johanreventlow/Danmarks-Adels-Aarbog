import { buildModel } from '@daa/core';
import { createFeedStream, type FeedAux, type FeedCard, type FeedStream, type HaendelseItem, type Model } from '@daa/feed';
import { beholdGyldige, foersteUddeling, frisktKortgrundlag, genoptag, naesteSide } from '../feedUddeling';

// Kunstig strøm over en fast kortliste (samme kontrakt som createFeedStream).
function fake(cards: FeedCard[]): FeedStream {
  let cursor = 0;
  return {
    next(n) { const s = cards.slice(cursor, cursor + n); cursor += s.length; return s; },
    done: () => cursor >= cards.length,
    total: () => cards.length,
  };
}
const portrait = (pid: string): FeedCard => ({ kind: 'portrait', id: 'portrait:' + pid, personId: pid, name: 'P ' + pid } as FeedCard);
const dagens = (pid: string): FeedCard => ({ kind: 'dagensperson', id: 'dagensperson:' + pid, personId: pid, name: 'P ' + pid } as FeedCard);
const samle: FeedCard = { kind: 'samle', id: 'samle:personer', count: 3, tail: '', kicker: '' };
const ids = (cards: readonly FeedCard[]) => cards.map((c) => c.id);

describe('beholdGyldige ved skift til friske data', () => {
  const citattekst = 'Prøvepersonen byggede en model af et luftskib.';
  const person = (id: string, bio = '') => ({
    id, name: 'Prøveperson ' + id, born: null, died: null, years: '', title: '', bio, privat: false,
  });
  const union = (id: string, p1: string, p2: string | null) => ({
    id, p1, p2, p2_name: null, year: null,
  });
  const forbundet = (id: string): FeedCard => ({
    kind: 'forbundet', id: 'forbundet:' + id, aName: '', bName: '', aInit: '', bInit: '', marBottom: '', kicker: '',
  });
  const naevnt = (relation: string | null): Extract<FeedCard, { kind: 'naevnt' }> => ({
    kind: 'naevnt', id: 'naevnt:1', personId: '1', name: 'Prøveperson 1', years: '', relation, kilde: '', kicker: '',
  });
  const citat: FeedCard = {
    kind: 'citat', id: 'citat:1', personId: '1', quote: citattekst, source: '', kicker: '',
  };
  const slaegt: FeedCard = {
    kind: 'slaegt', id: 'slaegt:1:2', aId: '1', bId: '2', aName: '', bName: '', rel: '', foot: '', kicker: '',
  };
  const haendelse: HaendelseItem = {
    id: 'h1', klausul: citattekst, kategori: null, dato: { min: null, max: null, qualifier: null },
    dateRaw: null, interessant: false, rygrad: false, kilde: null,
  };
  const friskeData = {
    model: buildModel({ persons: [person('1', 'Ny biografi.'), person('2')], unions: [], parentChild: [] }),
    canonicalIdById: {},
    aux: { estateById: {}, vaabenListe: [] },
    haendelserBy: {},
    storieBy: {},
  };

  it('fjerner ukendt kind og kort med forsvundet person, union, historie eller hændelse', () => {
    const historie: FeedCard = {
      kind: 'historie', id: 'story:s1', personId: '1', titel: null, tekst: '', aarLabel: null,
      kategori: null, kilde: null, kicker: '',
    };
    const arkiv: FeedCard = {
      kind: 'arkiv', id: 'arkiv:h1', personId: '1', name: '', klausul: '', aarLabel: null,
      kategori: null, kilde: null, kicker: '',
    };
    const ukendt = { kind: 'ukendt', id: 'ukendt:1' } as unknown as FeedCard;
    const grundlag = frisktKortgrundlag(friskeData);
    expect(beholdGyldige([portrait('forsvundet'), forbundet('u1'), historie, arkiv, ukendt], grundlag, grundlag.bioTom))
      .toEqual([]);
  });

  it('beholder samme array, også for et slægtskort uden for det nye fokus og en nævnt person med alias', () => {
    const grundlag = frisktKortgrundlag({ ...friskeData, canonicalIdById: { gammel: '1' } });
    const vist = [slaegt, { ...naevnt(null), id: 'naevnt:gammel', personId: 'gammel' }];
    expect(beholdGyldige(vist, grundlag, grundlag.bioTom)).toBe(vist);
  });

  it('R3a: kræver unionens p1 og dens eventuelle p2 i den friske model', () => {
    const grundlag = frisktKortgrundlag({
      ...friskeData,
      model: buildModel({
        persons: friskeData.model.persons,
        unions: [union('u1', '1', '2'), union('u2', '1', '3'), union('u3', '3', '2'), union('u4', '1', null)],
        parentChild: [],
      }),
    });
    const vist = ['u1', 'u2', 'u3', 'u4'].map(forbundet);
    expect(ids(beholdGyldige(vist, grundlag))).toEqual(['forbundet:u1', 'forbundet:u4']);
  });

  it('R3b: fjerner nævnt med relation og beholder nævnt uden', () => {
    const udenRelation = naevnt(null);
    expect(beholdGyldige([naevnt('Søster til Prøveperson 2'), udenRelation], frisktKortgrundlag(friskeData)))
      .toEqual([udenRelation]);
  });

  it('R3c: fjerner et forældet citat, selv om personen stadig har en bio', () => {
    const grundlag = frisktKortgrundlag({ ...friskeData, haendelserBy: { 2: [haendelse] } });
    expect(beholdGyldige([citat], grundlag, grundlag.bioTom)).toEqual([]);
  });

  it('R3c: beholder et citat, som stadig står i personens friske hændelse', () => {
    const grundlag = frisktKortgrundlag({ ...friskeData, haendelserBy: { 1: [haendelse] } });
    expect(beholdGyldige([citat], grundlag, grundlag.bioTom)).toEqual([citat]);
  });

  it('R3c: beholder et citat, når den friske hændelse indeholder en blød orddeling', () => {
    const grundlag = frisktKortgrundlag({
      ...friskeData,
      haendelserBy: { 1: [{ ...haendelse, klausul: 'Prøvepersonen byggede en model af et luft\u00ad\nskib.' }] },
    });
    expect(beholdGyldige([citat], grundlag, grundlag.bioTom)).toEqual([citat]);
  });

  it('R3c: beholder et citat fra personens friske bio efter samme rensning som kortbyggeren', () => {
    const model = buildModel({
      persons: [person('1', 'Ny indledning. Prøvepersonen byggede en model af et luft\u00ad\nskib.')],
      unions: [], parentChild: [],
    });
    const grundlag = frisktKortgrundlag({ ...friskeData, model });
    expect(beholdGyldige([citat], grundlag, grundlag.bioTom)).toEqual([citat]);
  });

  it('fjerner portræt, dagens person og citat, når den friske bio er tom', () => {
    const model = buildModel({ persons: [person('1', '  ')], unions: [], parentChild: [] });
    const grundlag = frisktKortgrundlag({ ...friskeData, model, haendelserBy: { 1: [haendelse] } });
    expect(beholdGyldige([portrait('1'), dagens('1'), citat], grundlag, grundlag.bioTom)).toEqual([]);
  });

  it('genoptager efter bevarede kort, selv om deres kort-id ikke bygges til det nye fokus', () => {
    const fraKopi = [slaegt, naevnt(null), forbundet('forsvundet'), samle];
    const gammelStroem = fake(fraKopi);
    gammelStroem.next(fraKopi.length);
    expect(gammelStroem.done()).toBe(true);

    const grundlag = frisktKortgrundlag(friskeData);
    const nytSlaegtskort = { ...slaegt, id: 'slaegt:1:3', bId: '3' };
    const frisk = fake([nytSlaegtskort, portrait('3'), portrait('4'), portrait('5'), samle]);
    const { shown, stream } = genoptag(
      frisk, beholdGyldige(fraKopi, grundlag, grundlag.bioTom), 2, true, gammelStroem.done(),
    );
    expect(shown[0]).toBe(fraKopi[0]);
    expect(shown[1]).toBe(fraKopi[1]);
    expect(ids(shown)).toEqual(['slaegt:1:2', 'naevnt:1', 'portrait:3', 'portrait:4']);
    expect(stream.done()).toBe(false);
    expect(ids(naesteSide(stream, 2, true))).toEqual(['portrait:5', 'samle:personer']);
  });
});

describe('naesteSide', () => {
  it('holder samlekortet tilbage, før kilderne er afgjort', () => {
    expect(ids(naesteSide(fake([portrait('1'), samle]), 5, false))).toEqual(['portrait:1']);
  });
  it('deler samlekortet ud, når kilderne er afgjort', () => {
    expect(ids(naesteSide(fake([portrait('1'), samle]), 5, true))).toEqual(['portrait:1', 'samle:personer']);
  });
});

describe('foersteUddeling', () => {
  it('ved fristen med kun samlekortet: venter (null) i stedet for at låse en tom forside', () => {
    expect(foersteUddeling(fake([samle]), 12, false)).toBeNull();
    expect(foersteUddeling(fake([]), 12, false)).toBeNull();
  });
  it('når alt er afgjort, deles der ud — også en tom eller ren samle-strøm', () => {
    expect(foersteUddeling(fake([samle]), 12, true)).toEqual([samle]);
    expect(foersteUddeling(fake([]), 12, true)).toEqual([]);
  });
  it('ved fristen med egentlige blade: deler dem ud uden samlekortet', () => {
    expect(ids(foersteUddeling(fake([portrait('1'), portrait('2'), samle]), 12, false)!)).toEqual(['portrait:1', 'portrait:2']);
  });
});

describe('genoptag', () => {
  it('beholder de viste kort og fylder op til en side uden gentagelser af kort eller personer', () => {
    const vist = [portrait('1'), portrait('2')];
    const built = fake([portrait('2'), { kind: 'citat', id: 'citat:1', personId: '1' } as FeedCard, portrait('3'), portrait('4'), samle]);
    const r = genoptag(built, vist, 3, true, false);
    expect(ids(r.shown)).toEqual(['portrait:1', 'portrait:2', 'portrait:3']);
    expect(ids(r.stream.next(5))).toEqual(['portrait:4', 'samle:personer']);
  });

  it('fjerner et vist samlekort; den nye strøm leverer sit eget til sidst', () => {
    const r = genoptag(fake([portrait('1'), portrait('2'), samle]), [portrait('1'), samle], 2, true, true);
    expect(ids(r.shown)).toEqual(['portrait:1', 'portrait:2']);
    expect(ids(r.stream.next(5))).toEqual(['samle:personer']);
  });

  it('en hel side vist og gammel strøm ikke udtømt: intet ændres (samme reference)', () => {
    const vist = [portrait('1'), portrait('2')];
    const r = genoptag(fake([portrait('1'), portrait('3')]), vist, 2, true, false);
    expect(r.shown).toBe(vist);
    expect(ids(r.stream.next(5))).toEqual(['portrait:3']);
  });

  it('var den gamle strøm udtømt, fyldes en ny side på straks (FlatList kalder ikke onEndReached igen)', () => {
    const vist = [portrait('1'), portrait('2')];
    const r = genoptag(fake([portrait('3'), portrait('4'), portrait('5')]), vist, 2, true, true);
    expect(ids(r.shown)).toEqual(['portrait:1', 'portrait:2', 'portrait:3', 'portrait:4']);
  });

  it('viser ikke en ny »dagens person«, når en anden allerede er vist', () => {
    const r = genoptag(fake([dagens('9'), portrait('2'), portrait('3')]), [dagens('1')], 3, true, false);
    expect(ids(r.shown)).toEqual(['dagensperson:1', 'portrait:2', 'portrait:3']);
  });

  it('før kilderne er afgjort, fyldes der ikke med samlekortet', () => {
    const r = genoptag(fake([portrait('1'), samle]), [], 3, false, false);
    expect(ids(r.shown)).toEqual(['portrait:1']);
  });
});

// Hele forløbet med den rigtige motor: før biografierne giver kun personer med titel og embede kort på forsiden; når
// biografierne kommer, beholdes de viste kort, og de nye personer kommer bagefter.
describe('forløb med createFeedStream og forsidens minimumskrav', () => {
  const BIO = 'Dette er en tilstrækkelig lang og velformet biografisk tekst om personens liv, virke og eftermæle, '
    + 'skrevet med tilstrækkeligt mange detaljer og sammenhæng, så den klart når forsidens minimum for en biografi.';
  const T_IDS = ['t1', 't2', 't3', 't4'];
  const AUX: FeedAux = {
    godsListe: [], vaabenListe: [],
    officesBy: Object.fromEntries(T_IDS.map((id, i) => [id, [{ label: 'Amtmand', period: '1650-1660', _y: 1650 + i }]])),
  };
  const person = (id: string, over: Partial<{ title: string; bio: string }> = {}) => ({
    id, name: 'Christian Reventlow ' + id, born: 1600, died: 1680, years: '1600-1680', title: '', bio: '', privat: false, ...over,
  });
  const mk = (bio: boolean): Model => buildModel({
    persons: [
      ...T_IDS.map((id) => person(id, { title: 'Greve' })),
      ...Array.from({ length: 20 }, (_, i) => person('b' + i, bio ? { bio: BIO } : {})),
    ],
    unions: [], parentChild: [],
  }) as unknown as Model;
  const inputs = { seed: 7, todayISO: '2026-11-25', meId: null, focusId: null, forsideKrav: true };

  it('kort fra fristen bliver stående; senere kort kommer fra den biografi-berigede strøm', () => {
    const foer = foersteUddeling(createFeedStream(mk(false), AUX, inputs), 12, false)!;
    expect(foer.length).toBeGreaterThan(0);
    expect(foer.length).toBeLessThan(12);
    const efter = genoptag(createFeedStream(mk(true), AUX, inputs), foer, 12, true, true);
    expect(efter.shown.slice(0, foer.length)).toEqual(foer);
    expect(efter.shown.length).toBe(12);
    const alle = [...efter.shown, ...efter.stream.next(100)];
    expect(new Set(ids(alle)).size).toBe(alle.length);
    expect(alle.filter((c) => c.kind === 'dagensperson').length).toBeLessThanOrEqual(1);
  });
});
