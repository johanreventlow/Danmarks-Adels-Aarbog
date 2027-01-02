// Mange opslag i bidder, nogle få ad gangen. Ligger for sig, så appens fil kan bruge dem uden forsidens hentninger (kilder.ts). Uden importer: Edge-bundtet tager den med.
export function chunks<T>(values: readonly T[], size: number): T[][] {
  const out: T[][] = [];
  for (let i = 0; i < values.length; i += size) out.push(values.slice(i, i + size));
  return out;
}

// Kører opgaverne med højst `limit` i gang ad gangen; resultaterne i opgavernes rækkefølge. Første fejl afviser.
export async function mapLimited<T, R>(items: readonly T[], limit: number, fn: (item: T) => PromiseLike<R>): Promise<R[]> {
  const out = new Array<R>(items.length);
  let next = 0;
  const worker = async () => {
    while (next < items.length) {
      const i = next++;
      out[i] = await fn(items[i]);
    }
  };
  await Promise.all(Array.from({ length: Math.min(limit, items.length) }, worker));
  return out;
}
