import { parseNarrativ, groupBlocks, uddragsIndeks } from '../mentions';

const blocks = (tekst: string) => groupBlocks(parseNarrativ(tekst));

describe('groupBlocks', () => {
  it('bare prosa uden linjeskift bliver ét paragraph-blok', () => {
    expect(blocks('Bare prosa.')).toEqual([
      { kind: 'paragraph', segs: [{ kind: 'text', text: 'Bare prosa.' }] },
    ]);
  });

  it('tom tekst giver tomt array', () => {
    expect(blocks('')).toEqual([]);
  });

  it('## Overskrift alene bliver et heading-blok (level 2)', () => {
    expect(blocks('## Slægtens oprindelse')).toEqual([
      { kind: 'heading', level: 2, text: 'Slægtens oprindelse' },
    ]);
  });

  it('### bliver level 3', () => {
    expect(blocks('### Under-overskrift')).toEqual([
      { kind: 'heading', level: 3, text: 'Under-overskrift' },
    ]);
  });

  it('# bliver level 1 — slægtsindledningens navneblok viste ellers rå »#« (#444 §6)', () => {
    expect(blocks('# von REVENTLOW\n# von WALSTORP (†)\n\nHolstensk uradel.')).toEqual([
      { kind: 'heading', level: 1, text: 'von REVENTLOW' },
      { kind: 'heading', level: 1, text: 'von WALSTORP (†)' },
      { kind: 'paragraph', segs: [{ kind: 'text', text: 'Holstensk uradel.' }] },
    ]);
  });

  it('#### er IKKE en overskrift', () => {
    expect(blocks('#### fire')).toEqual([
      { kind: 'paragraph', segs: [{ kind: 'text', text: '#### fire' }] },
    ]);
  });

  it('overskrift + blank linje + afsnit bliver to blokke', () => {
    expect(blocks('## Titel\n\nNæste afsnit.')).toEqual([
      { kind: 'heading', level: 2, text: 'Titel' },
      { kind: 'paragraph', segs: [{ kind: 'text', text: 'Næste afsnit.' }] },
    ]);
  });

  it('to linjer UDEN blank linje imellem forbliver ét afsnit med indlejret linjeskift', () => {
    expect(blocks('Linje1\nLinje2')).toEqual([
      { kind: 'paragraph', segs: [{ kind: 'text', text: 'Linje1\nLinje2' }] },
    ]);
  });

  it('blank linje adskiller to afsnit', () => {
    expect(blocks('Første.\n\nAnden.')).toEqual([
      { kind: 'paragraph', segs: [{ kind: 'text', text: 'Første.' }] },
      { kind: 'paragraph', segs: [{ kind: 'text', text: 'Anden.' }] },
    ]);
  });

  it('flere blanke linjer i træk giver ikke tomme afsnit', () => {
    expect(blocks('Første.\n\n\n\nAnden.')).toEqual([
      { kind: 'paragraph', segs: [{ kind: 'text', text: 'Første.' }] },
      { kind: 'paragraph', segs: [{ kind: 'text', text: 'Anden.' }] },
    ]);
  });

  it('# uden mellemrum efter er IKKE en overskrift', () => {
    expect(blocks('#nospace er bare tekst')).toEqual([
      { kind: 'paragraph', segs: [{ kind: 'text', text: '#nospace er bare tekst' }] },
    ]);
  });

  it('media-token bliver sin egen blok og splitter omgivende tekst i to afsnit', () => {
    expect(blocks('Foto: [[media:5|Skjold]] Mere tekst.')).toEqual([
      { kind: 'paragraph', segs: [{ kind: 'text', text: 'Foto: ' }] },
      { kind: 'media', maalId: 5, label: 'Skjold' },
      { kind: 'paragraph', segs: [{ kind: 'text', text: ' Mere tekst.' }] },
    ]);
  });

  it('media-token som det ALLERFØRSTE giver ingen tom leder-paragraph', () => {
    expect(blocks('[[media:5|Skjold]] Tekst efter.')).toEqual([
      { kind: 'media', maalId: 5, label: 'Skjold' },
      { kind: 'paragraph', segs: [{ kind: 'text', text: ' Tekst efter.' }] },
    ]);
  });

  it('overskrift umiddelbart efterfulgt af media-token (ingen mellemliggende paragraph)', () => {
    expect(blocks('## Våben\n[[media:5|Skjold]]')).toEqual([
      { kind: 'heading', level: 2, text: 'Våben' },
      { kind: 'media', maalId: 5, label: 'Skjold' },
    ]);
  });

  it('person-mention (ikke-media) forbliver INLINE i det løbende afsnit', () => {
    expect(blocks('Se [[person:482|Chr. D. R.]] her.')).toEqual([
      { kind: 'paragraph', segs: [
        { kind: 'text', text: 'Se ' },
        { kind: 'link', maalType: 'person', maalId: 482, label: 'Chr. D. R.' },
        { kind: 'text', text: ' her.' },
      ] },
    ]);
  });
});

describe('uddragsIndeks — uddragets afsnit (slægtssidens »Læs hele indledningen«)', () => {
  it('springer navneblok, forfatterlinje og løs titel over til første afsnit med en hel sætning', () => {
    const b = blocks('# von REVENTLOW\n\naf Ny Forfatter\n\nvon Reventlow\n\n## Oprindelse\nSlægten kom fra syd. Mere.\n\nNæste.');
    expect(b[uddragsIndeks(b)]).toEqual({ kind: 'paragraph', segs: [{ kind: 'text', text: 'Slægten kom fra syd. Mere.' }] });
  });

  it('uden noget afsnit med en sætning: første afsnit', () => {
    expect(uddragsIndeks(blocks('## Titel\nkort linje\n\nanden linje'))).toBe(1);
  });

  it('uden afsnit: første blok; tom tekst: -1', () => {
    expect(uddragsIndeks(blocks('## Kun overskrift'))).toBe(0);
    expect(uddragsIndeks(blocks(''))).toBe(-1);
  });

  it('en sætning, der slutter efter en personhenvisning, tæller', () => {
    expect(uddragsIndeks(blocks('af X\n\nGift med [[person:7|Anna]].'))).toBe(1);
  });
});
