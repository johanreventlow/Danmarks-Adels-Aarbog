import { describe, expect, it } from 'vitest';
import { buildShaStoragePaths, filendelse, hexEncode, maalMime } from '../mediaPaths';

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
