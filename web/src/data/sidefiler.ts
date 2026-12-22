// Hvilke filer adressens side består af (#622 trin 4). `data` skrives i index.html af vite.config.ts ved byg.
import { parseFolgesvendPath } from './nav';

export function sidensFiler(sti: string, search: string, data: string | undefined): string[] {
  if (!data) return [];
  return (JSON.parse(data) as Record<string, string[] | undefined>)[parseFolgesvendPath(sti, search).mode] ?? [];
}
