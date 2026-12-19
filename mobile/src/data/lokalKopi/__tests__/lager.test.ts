import AsyncStorage from '@react-native-async-storage/async-storage';
import * as fs from 'expo-file-system';
import {
  KOPI_FILNAVN,
  laesKopi,
  skrivKopi,
  sletKopi,
  laesRedaktoerForsoeg,
  noterRedaktoerForsoeg,
} from '../lager';
import { KOPI_FORMAT_VERSION, KOPI_MAKS_ALDER_MS, type LokalKopi } from '../format';

// Mock-hjælpere (se mobile/__mocks__/expo-file-system.js).
const mock = fs as unknown as {
  __filer: Map<string, string>;
  __reset: () => void;
  __failNextMove: () => void;
};

const NU = 1_800_000_000_000;
const STI = `file:///cache/${KOPI_FILNAVN}`;

function kopi(skrevet: number, antalPersoner = 1): LokalKopi {
  return {
    version: KOPI_FORMAT_VERSION,
    skrevet,
    antalPersoner,
    fuldstaendig: true,
    data: {
      db: { persons: [], unions: [], parentChild: [] },
      aux: {},
      feedPins: [],
    },
  } as unknown as LokalKopi;
}

beforeEach(async () => {
  mock.__reset();
  await AsyncStorage.clear();
});

describe('lager', () => {
  test('skriv, derefter læs giver samme kopi', async () => {
    const k = kopi(NU - 1000, 7);
    await skrivKopi(k);
    expect(await laesKopi(NU)).toEqual(k);
  });

  test('anden skrivning erstatter den første', async () => {
    await skrivKopi(kopi(NU - 2000, 1));
    await skrivKopi(kopi(NU - 1000, 2));
    expect((await laesKopi(NU))?.antalPersoner).toBe(2);
    // ingen tmp-fil efterladt
    expect([...mock.__filer.keys()]).toEqual([STI]);
  });

  test('ødelagt JSON giver null og filen slettes', async () => {
    mock.__filer.set(STI, '{ikke json');
    expect(await laesKopi(NU)).toBeNull();
    expect(mock.__filer.has(STI)).toBe(false);
  });

  test('for gammel kopi giver null og filen slettes', async () => {
    await skrivKopi(kopi(NU - KOPI_MAKS_ALDER_MS - 1));
    expect(await laesKopi(NU)).toBeNull();
    expect(mock.__filer.has(STI)).toBe(false);
  });

  test('ingen fil giver null', async () => {
    expect(await laesKopi(NU)).toBeNull();
  });

  test('afbrudt move lader den gamle fil være intakt', async () => {
    const gammel = kopi(NU - 2000, 1);
    await skrivKopi(gammel);
    mock.__failNextMove();
    await expect(skrivKopi(kopi(NU - 1000, 2))).resolves.toBeUndefined();
    expect(await laesKopi(NU)).toEqual(gammel);
  });

  test('skriv og slet kaldt samtidig: slet sidst giver ingen fil', async () => {
    const a = skrivKopi(kopi(NU - 1000));
    const b = sletKopi();
    await Promise.all([a, b]);
    expect(mock.__filer.has(STI)).toBe(false);
    expect(await laesKopi(NU)).toBeNull();
  });

  test('en fejlet skrivning bryder ikke kæden for senere kald', async () => {
    mock.__failNextMove();
    await skrivKopi(kopi(NU - 1000, 1));
    await skrivKopi(kopi(NU - 500, 3));
    expect((await laesKopi(NU))?.antalPersoner).toBe(3);
  });

  test('sletKopi uden fil kaster ikke', async () => {
    await expect(sletKopi()).resolves.toBeUndefined();
  });
});

describe('redaktør-forsøg', () => {
  test('null når intet er noteret, ellers tidsstemplet', async () => {
    expect(await laesRedaktoerForsoeg()).toBeNull();
    await noterRedaktoerForsoeg(NU);
    expect(await laesRedaktoerForsoeg()).toBe(NU);
  });

  test('ugyldig værdi læses som null', async () => {
    await AsyncStorage.setItem('daa_kopi_redaktoer_forsoeg', 'abc');
    expect(await laesRedaktoerForsoeg()).toBeNull();
  });
});
