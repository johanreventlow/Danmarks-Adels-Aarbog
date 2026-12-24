// @vitest-environment jsdom
// »Log ud« med et udløbet login, der ikke kan fornys (nettet eller login-tjenesten er nede). Supabase-klienten er den rigtige, for det er dens
// opførsel, der prøves: den giver op, før den sletter loginet. Kun nettet er en attrap. Opdigtede data.
import { afterEach, beforeEach, expect, test, vi } from 'vitest';

const net = vi.hoisted(() => ({ svar: (() => Promise.reject(new TypeError('Failed to fetch'))) as () => Promise<Response> }));
vi.mock('../supabase', async () => {
  const { createClient } = await vi.importActual<typeof import('@supabase/supabase-js')>('@supabase/supabase-js');
  return { supabase: createClient(import.meta.env.VITE_SUPABASE_URL, 'test-attrap', { auth: { autoRefreshToken: true }, global: { fetch: () => net.svar() } }) };
});

import { LOGIN_UDFALD, currentSession, onAuthChange, signOut } from '../data/auth';
import { loginNoegle } from '../data/tidligKreds';
import { supabase } from '../supabase';

const NOEGLE = loginNoegle(import.meta.env.VITE_SUPABASE_URL);
const sek = () => Math.floor(Date.now() / 1000);
const bruger = { id: '00000000-0000-4000-8000-000000000001', aud: 'authenticated', app_metadata: {}, user_metadata: {}, created_at: '2026-01-01T00:00:00Z' };
const login = (udloeb: number) => ({ access_token: 'a.b.c', refresh_token: 'opdigtet-r', token_type: 'bearer', expires_in: 3600, expires_at: udloeb, user: bruger });
// Klienten prøver igen i op til et halvt minut, før den giver op.
const efter = async <T>(p: Promise<T>): Promise<T> => { p.catch(() => undefined); await vi.advanceTimersByTimeAsync(40_000); return p; };

beforeEach(() => {
  vi.useFakeTimers();
  vi.spyOn(console, 'warn').mockImplementation(() => undefined);
  vi.spyOn(console, 'error').mockImplementation(() => undefined);
  net.svar = () => Promise.reject(new TypeError('Failed to fetch'));
  window.localStorage.setItem(NOEGLE, JSON.stringify(login(sek() - 600)));
});
afterEach(() => { void supabase.auth.stopAutoRefresh(); vi.useRealTimers(); window.localStorage.clear(); });

test('loginet er væk bagefter, og brugeren er ikke logget ind igen, når nettet er tilbage', async () => {
  await expect(efter(currentSession())).rejects.toThrow(LOGIN_UDFALD);
  expect(window.localStorage.getItem(NOEGLE)).not.toBeNull();
  const haendelser: string[] = [], andenFane: string[] = [];
  const afmeld = onAuthChange((event) => { haendelser.push(event); });
  const kanal = new BroadcastChannel(NOEGLE); // den, klienten selv bruger mellem faner
  kanal.onmessage = (e: MessageEvent<{ event: string }>) => { andenFane.push(e.data.event); };
  await efter(signOut());
  expect(window.localStorage.getItem(NOEGLE)).toBeNull();
  expect(haendelser).toContain('SIGNED_OUT');
  vi.useRealTimers();
  await vi.waitFor(() => expect(andenFane).toEqual(['SIGNED_OUT']));
  vi.useFakeTimers();
  kanal.close();
  afmeld();
  net.svar = async () => new Response(JSON.stringify(login(sek() + 3600)), { status: 200, headers: { 'Content-Type': 'application/json' } });
  await vi.advanceTimersByTimeAsync(120_000);
  expect(await efter(currentSession())).toBeNull();
  expect(window.localStorage.getItem(NOEGLE)).toBeNull();
});

test('lageret er spærret: logout kaster ikke, så siden stadig vises som gæst', async () => {
  const fjern = vi.spyOn(Storage.prototype, 'removeItem').mockImplementation(() => { throw new DOMException('spærret', 'SecurityError'); });
  try { await expect(efter(signOut())).resolves.toBeUndefined(); } finally { fjern.mockRestore(); }
});
