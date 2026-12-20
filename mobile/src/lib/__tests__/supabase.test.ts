import { createClient } from '@supabase/supabase-js';

jest.mock('@supabase/supabase-js', () => ({ createClient: jest.fn() }));

test('den sessionsløse klient slår sessionslagring og fornyelse fra og har sin egen lagringsnøgle', () => {
  const url = 'https://kopitest.example.invalid';
  const key = 'opdigtet-gaestenoegle';
  const env = jest.replaceProperty(process, 'env', {
    ...process.env,
    EXPO_PUBLIC_SUPABASE_URL: url,
    EXPO_PUBLIC_SUPABASE_ANON_KEY: key,
  });
  const mockCreateClient = jest.mocked(createClient);
  mockCreateClient.mockImplementation((_url, _key, options) => ({
    auth: { storageKey: options?.auth?.storageKey ?? 'sb-kopitest-auth-token' },
  }) as unknown as ReturnType<typeof createClient>);

  try {
    jest.isolateModules(() => {
      const { supabase, sessionsloesKlient } = require('../supabase') as typeof import('../supabase');
      expect(sessionsloesKlient()).toBe(mockCreateClient.mock.results[1]?.value);
      expect(mockCreateClient).toHaveBeenNthCalledWith(2, url, key, {
        auth: {
          persistSession: false,
          autoRefreshToken: false,
          detectSessionInUrl: false,
          storageKey: expect.any(String),
        },
      });
      const deltNoegle = (supabase?.auth as unknown as { storageKey: string }).storageKey;
      const gaesteNoegle = mockCreateClient.mock.calls[1][2]?.auth?.storageKey;
      expect(gaesteNoegle).toBeTruthy();
      expect(gaesteNoegle).not.toBe(deltNoegle);
    });
  } finally {
    mockCreateClient.mockReset();
    env.restore();
  }
});
