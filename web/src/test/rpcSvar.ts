import { vi } from 'vitest';

/**
 * Svaret fra et mocket skrivekald: et løfte med supabase-builderens `setHeader`.
 * Brug `mockReturnValue(rpcSvar(…))` — `mockResolvedValue` pakker løftet ud og mister `setHeader`.
 */
export function rpcSvar<T>(svar: T | Promise<T>) {
  const headere: Record<string, string> = {};
  const loefte = Promise.resolve(svar) as Promise<T> & {
    setHeader: (navn: string, vaerdi: string) => typeof loefte; headere: Record<string, string>;
  };
  loefte.headere = headere;
  loefte.setHeader = vi.fn((navn: string, vaerdi: string) => { headere[navn] = vaerdi; return loefte; });
  return loefte;
}
