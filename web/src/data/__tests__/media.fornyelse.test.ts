// Review 37 W7: signerede medie-URL'er (600 s) blev aldrig fornyet. Et billede, der først indlæses efter udløb
// (fx Lightbox efter 10 min), gav et brudt billede. fornyUrl signerer stien bag en udløbet URL forfra, og cachen
// udleverer kun URL'er med mindst halvdelen af levetiden tilbage.
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

let n = 0;
const createSignedUrls = vi.fn(async (paths: string[]) => ({
  data: paths.map((path) => ({ path, signedUrl: `https://x/sign/${path}?token=${++n}` })),
  error: null,
}));
type AuthLytter = (event: string, session: { user: { id: string } } | null) => void;
let authLytter: AuthLytter | null = null;

vi.mock('../../supabase', () => ({
  supabase: {
    storage: { from: () => ({ createSignedUrls }) },
    auth: { onAuthStateChange: (cb: AuthLytter) => { authLytter = cb; } },
    from: vi.fn(),
  },
}));

const { signPaths, fornyUrl } = await import('../media');

beforeEach(() => { vi.useFakeTimers(); createSignedUrls.mockClear(); authLytter?.('SIGNED_OUT', null); });
afterEach(() => { vi.useRealTimers(); });

describe('signerede URL\'er fornyes (review 37 W7)', () => {
  it('fornyUrl signerer stien bag en kendt URL forfra og omgår cachen', async () => {
    const gammel = (await signPaths(['a/1.jpg'])).get('a/1.jpg')!;
    const ny = await fornyUrl(gammel);
    expect(ny).not.toBeNull();
    expect(ny).not.toBe(gammel);
    expect(createSignedUrls).toHaveBeenCalledTimes(2);
    expect(createSignedUrls).toHaveBeenLastCalledWith(['a/1.jpg'], 600);
  });

  it('er stien allerede fornyet, genbruges den nye URL uden ny signering', async () => {
    const gammel = (await signPaths(['d.jpg'])).get('d.jpg')!;
    const ny = await fornyUrl(gammel);
    createSignedUrls.mockClear();
    expect(await fornyUrl(gammel)).toBe(ny);
    expect(createSignedUrls).not.toHaveBeenCalled();
  });

  it('fornyUrl på en ukendt URL giver null uden kald', async () => {
    expect(await fornyUrl('https://andet/billede.jpg')).toBeNull();
    expect(createSignedUrls).not.toHaveBeenCalled();
  });

  it('cachen genbruger kun en URL med mindst halvdelen af levetiden tilbage', async () => {
    const foerste = (await signPaths(['b.jpg'])).get('b.jpg');
    vi.advanceTimersByTime(299_000);
    expect((await signPaths(['b.jpg'])).get('b.jpg')).toBe(foerste);
    vi.advanceTimersByTime(2_000); // 301 s: under halvdelen af de 600 s tilbage
    expect((await signPaths(['b.jpg'])).get('b.jpg')).not.toBe(foerste);
  });

  it('tokenfornyelse for samme bruger bevarer URL-koblingen til en våbenvisning fra tidligere i sessionen', async () => {
    const session = { user: { id: 'proevebruger' } };
    authLytter?.('SIGNED_IN', session);
    const url = (await signPaths(['vaaben/skjold.jpg'])).get('vaaben/skjold.jpg')!;
    authLytter?.('TOKEN_REFRESHED', session);
    vi.advanceTimersByTime(601_000);
    const ny = await fornyUrl(url);
    expect(ny).toBeTruthy();
    expect(ny).not.toBe(url);
  });

  it('en signering fra den forrige session kan ikke udfylde den nye sessions cache', async () => {
    const path = 'vaaben/skjold.jpg';
    let afslut!: (svar: Awaited<ReturnType<typeof createSignedUrls>>) => void;
    createSignedUrls.mockImplementationOnce(() => new Promise((resolve) => { afslut = resolve; }));
    authLytter?.('SIGNED_IN', { user: { id: 'proevebruger' } });
    const signering = signPaths([path]);
    authLytter?.('SIGNED_OUT', null);
    afslut({ data: [{ path, signedUrl: 'https://img.invalid/udgaaet-session' }], error: null });

    expect((await signering).size).toBe(0);
    expect(await fornyUrl('https://img.invalid/udgaaet-session')).toBeNull();
    expect((await signPaths([path])).get(path)).not.toBe('https://img.invalid/udgaaet-session');
  });

  it('et login-/logout-skift glemmer også URL→sti-koblingen', async () => {
    const url = (await signPaths(['c.jpg'])).get('c.jpg')!;
    authLytter?.('SIGNED_OUT', null);
    expect(await fornyUrl(url)).toBeNull();
  });
});
