import { beforeEach, describe, expect, it, vi } from 'vitest';

const storage = vi.hoisted(() => ({
  calls: [] as { path: string; file: Blob; options: { contentType: string; upsert: boolean } }[],
  error: null as unknown,
}));

vi.mock('../../supabase', () => ({
  supabase: {
    storage: {
      from: (bucket: string) => {
        if (bucket !== 'media') throw new Error(`Uventet bucket: ${bucket}`);
        return {
          upload: async (
            path: string,
            file: Blob,
            options: { contentType: string; upsert: boolean },
          ) => {
            storage.calls.push({ path, file, options });
            return { error: storage.error };
          },
        };
      },
    },
  },
}));

import { buildShaStoragePaths, filendelse, hexEncode, maalMime } from '../mediaPaths';
import { performUpload, sha256Hex } from '../mediaUpload';

beforeEach(() => {
  storage.calls = [];
  storage.error = null;
});

describe('hexEncode', () => {
  it('koder faste bytevektorer som lowercase hex med foranstillede nuller', () => {
    expect(hexEncode(new Uint8Array())).toBe('');
    expect(hexEncode(new Uint8Array([0x00, 0x01, 0x0f, 0x10, 0x80, 0xff])))
      .toBe('00010f1080ff');
  });
});

describe('buildShaStoragePaths', () => {
  it('bruger shaens første to tegn som shard og bygger alle tre jpg-stier', () => {
    const sha = 'ab0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcd';

    expect(buildShaStoragePaths(sha)).toEqual({
      thumb: `redaktor/ab/${sha}-thumb.jpg`,
      medium: `redaktor/ab/${sha}-medium.jpg`,
      large: `redaktor/ab/${sha}-large.jpg`,
    });
  });

  it('bruger den angivne filendelse til alle tre stier', () => {
    const sha = 'cd0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcd';

    expect(buildShaStoragePaths(sha, 'webp')).toEqual({
      thumb: `redaktor/cd/${sha}-thumb.webp`,
      medium: `redaktor/cd/${sha}-medium.webp`,
      large: `redaktor/cd/${sha}-large.webp`,
    });
  });
});

describe('maalMime', () => {
  it.each(['image/png', 'image/webp', 'image/gif', 'IMAGE/PNG'])(
    'genkoder en kilde, der kan bære gennemsigtighed (%s), til WebP', (mime) => {
      expect(maalMime(mime)).toBe('image/webp');
    });

  it.each(['image/jpeg', 'image/heic', 'image/tiff'])('genkoder %s til JPEG', (mime) => {
    expect(maalMime(mime)).toBe('image/jpeg');
  });

  it('falder tilbage på filnavnets endelse, når mime-typen mangler', () => {
    expect(maalMime('', 'Våben.PNG')).toBe('image/webp');
    expect(maalMime(null, 'foto.jpg')).toBe('image/jpeg');
    expect(maalMime(undefined, null)).toBe('image/jpeg');
  });

  it('lader en kendt mime-type gå forud for filnavnet', () => {
    expect(maalMime('image/jpeg', 'forkert-navn.png')).toBe('image/jpeg');
  });
});

describe('filendelse', () => {
  it('følger den faktisk kodede mime-type', () => {
    expect(filendelse('image/webp')).toBe('webp');
    expect(filendelse('image/png')).toBe('png');
    expect(filendelse('image/jpeg')).toBe('jpg');
  });
});

describe('sha256Hex', () => {
  it('matcher NIST-vektoren for tom input', async () => {
    await expect(sha256Hex(new Blob([])))
      .resolves.toBe('e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855');
  });

  it('matcher NIST-vektoren for "abc"', async () => {
    await expect(sha256Hex(new Blob(['abc'])))
      .resolves.toBe('ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
  });
});

describe('performUpload', () => {
  it.each([
    { statusCode: 'Duplicate', message: 'Conflict' },
    { error: 'Duplicate', message: 'Conflict' },
    { statusCode: '409', message: 'The resource already exists' },
  ])('behandler en genkendt Storage-dublet som succes: %o', async (error) => {
    storage.error = error;

    await expect(performUpload(new Blob(['x'], { type: 'image/jpeg' }), 'redaktor/aa/x.jpg'))
      .resolves.toBeUndefined();
  });

  it('bevarer write-once med upsert false', async () => {
    const file = new Blob(['x'], { type: 'image/jpeg' });

    await performUpload(file, 'redaktor/aa/x.jpg');

    expect(storage.calls).toEqual([{
      path: 'redaktor/aa/x.jpg',
      file,
      options: { contentType: 'image/jpeg', upsert: false },
    }]);
  });

  it.each([
    { statusCode: '409', message: 'En anden konflikt' },
    { error: 'Unauthorized', message: 'Adgang nægtet' },
  ])('genkaster en ikke-genkendt Storage-fejl: %o', async (error) => {
    storage.error = error;

    await expect(performUpload(new Blob(['x']), 'redaktor/aa/x.jpg'))
      .rejects.toThrow(error.message);
  });
});
