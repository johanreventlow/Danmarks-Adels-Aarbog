// Træder i stedet for @supabase/realtime-js i bygget (vite.config.ts). Hjemmesiden bruger ikke live-opdateringer, men supabase-js tager altid
// biblioteket med, og det fylder ca. 17 kB komprimeret, som hver læser skulle hente før den første side (#622). Klienten kalder selv kun
// konstruktøren og setAuth(). Skal live-opdateringer bruges, så fjern aliaset.
export class RealtimeClient {
  setAuth(): Promise<void> { return Promise.resolve(); }
  getChannels(): never[] { return []; }
  removeChannel(): Promise<'ok'> { return Promise.resolve('ok'); }
  removeAllChannels(): Promise<never[]> { return Promise.resolve([]); }
  channel(): never { throw new Error('Live-opdateringer er ikke med i bygget (vite.config.ts, udenRealtime.ts)'); }
}
