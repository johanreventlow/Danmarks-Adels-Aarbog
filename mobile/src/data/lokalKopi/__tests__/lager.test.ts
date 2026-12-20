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
      canonicalIdById: {}, mergedFrom: {}, parentsUnknownByPerson: {}, haendelserBy: {}, storieBy: {},
      livsdatoBy: {}, bioBy: {}, genCoordsByPerson: {}, udgaveLag: {}, geo: null,
    },
  } as unknown as LokalKopi;
}

let warn: jest.SpyInstance;
let log: jest.SpyInstance;

beforeEach(async () => {
  warn = jest.spyOn(console, 'warn').mockImplementation(() => undefined);
  log = jest.spyOn(console, 'log').mockImplementation(() => undefined);
  mock.__reset();
  await AsyncStorage.clear();
});

afterEach(() => {
  warn.mockRestore();
  log.mockRestore();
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
    // den halvt skrevne tmp-fil er ryddet væk
    expect([...mock.__filer.keys()]).toEqual([STI]);
  });

  test('læsning under en ventende skrivning returnerer den nyskrevne kopi', async () => {
    await skrivKopi(kopi(NU - 2000, 1));
    const skriv = skrivKopi(kopi(NU - 1000, 5));
    const laes = laesKopi(NU);
    await skriv;
    expect((await laes)?.antalPersoner).toBe(5);
  });

  test('fejl logges kun som fejlbesked, aldrig kopiens indhold', async () => {
    mock.__failNextMove();
    await skrivKopi(kopi(NU - 1000, 424242));
    expect(warn).toHaveBeenCalledWith('lokal kopi: skrivning fejlede', 'Error');
    expect(JSON.stringify(warn.mock.calls)).not.toContain('424242');
  });

  test('parserfejl logges uden fejltekst, så JSON-fragmenter ikke lækker', async () => {
    mock.__filer.set(STI, '{"navn": Ærtebjerg-markør}');
    expect(await laesKopi(NU)).toBeNull();
    expect(warn).toHaveBeenCalled();
    const alt = JSON.stringify([...warn.mock.calls, ...log.mock.calls]);
    expect(alt).not.toContain('Ærtebjerg');
    expect(warn).toHaveBeenCalledWith('lokal kopi: læsning fejlede', 'SyntaxError');
  });

  test('læsning logger bytes og millisekunder i udvikling (kun tal)', async () => {
    await skrivKopi(kopi(NU - 1000, 424242));
    await laesKopi(NU);
    expect(log).toHaveBeenCalledTimes(1);
    expect(log.mock.calls[0][0]).toMatch(/^lokal kopi: læst \d+ tegn, læsning\+parse \d+ ms$/);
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
    await expect(noterRedaktoerForsoeg(NU)).resolves.toBe(true);
    expect(await laesRedaktoerForsoeg()).toBe(NU);
  });

  test('fejlende notering returnerer false', async () => {
    const setItem = jest.spyOn(AsyncStorage, 'setItem').mockRejectedValueOnce(new Error('lager'));
    try {
      await expect(noterRedaktoerForsoeg(NU)).resolves.toBe(false);
      expect(await laesRedaktoerForsoeg()).toBeNull();
    } finally {
      setItem.mockRestore();
    }
  });

  test('ugyldig værdi læses som null', async () => {
    await AsyncStorage.setItem('daa_kopi_redaktoer_forsoeg', 'abc');
    expect(await laesRedaktoerForsoeg()).toBeNull();
  });

  test('tom eller blank værdi læses som null', async () => {
    await AsyncStorage.setItem('daa_kopi_redaktoer_forsoeg', '');
    expect(await laesRedaktoerForsoeg()).toBeNull();
    await AsyncStorage.setItem('daa_kopi_redaktoer_forsoeg', '   ');
    expect(await laesRedaktoerForsoeg()).toBeNull();
  });
});
