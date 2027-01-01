// Besked til redaktionen, når siden fejler hos en læser (#820 R38-34). Slået fra, til en adresse er sat (decisions 2027-01-01).
// Hvem læseren ser på, må aldrig forlade siden: fejlens tekst og adressen kan rumme navne, søgeord og id'er. Derfor sendes
// kun felter med faste værdier og steder i koden. Serveren (web/api/fejl.ts) kontrollerer det samme igen med rensFejlmelding.

const APPS = ['web', 'mobil'] as const;
const DELE = ['side', 'panel', 'kort'] as const;
const SIDER = ['person', 'besiddelse', 'slaegt', 'slaegtskab', 'soeg', 'min-side', 'redaktion', 'anden'] as const;
const TYPER = ['Error', 'TypeError', 'RangeError', 'ReferenceError', 'SyntaxError', 'URIError', 'EvalError'] as const;
const STED = /^[\w.-]{1,80}\.(?:js|jsbundle|bundle):\d{1,7}:\d{1,7}$/;
const MAKS_STEDER = 8;

export type FejlDel = (typeof DELE)[number];
export type Fejlmelding = {
  app: (typeof APPS)[number];
  del: FejlDel;
  side: (typeof SIDER)[number];
  type: (typeof TYPER)[number];
  spor: string[]; // fil:linje:kolonne, det inderste først
};

const fast = <T extends string>(liste: readonly T[], v: unknown): v is T => (liste as readonly unknown[]).includes(v);

/** `sti` er adressen på web og rutens navn i appen; kun sidetypen bruges. */
export function lavFejlmelding(app: Fejlmelding['app'], del: FejlDel, sti: string, fejl: unknown): Fejlmelding {
  const side = sti.split(/[/?#]/).find(Boolean);
  const e = fejl instanceof Error ? fejl : undefined;
  return {
    app, del,
    side: fast(SIDER, side) ? side : 'anden',
    type: fast(TYPER, e?.name) ? e.name : 'Error',
    spor: stederIKoden(e),
  };
}

function stederIKoden(e: Error | undefined): string[] {
  // Stakken begynder med fejlens tekst; den fjernes først, og kun linjer, der er et kald, læses.
  const stak = e?.stack ? (e.message ? e.stack.split(e.message).join('') : e.stack) : '';
  return stak.split('\n')
    .filter((l) => /^\s*at /.test(l) || l.includes('@'))
    .map((l) => /([^/\\\s(@]+:\d+:\d+)\)?\s*$/.exec(l)?.[1].replace(/\?[^:]*/, '') ?? '')
    .filter((s) => STED.test(s))
    .slice(0, MAKS_STEDER);
}

/** Serverens kontrol: kun de kendte felter med tilladte værdier; ellers null. */
export function rensFejlmelding(x: unknown): Fejlmelding | null {
  if (typeof x !== 'object' || x === null) return null;
  const { app, del, side, type, spor } = x as Record<string, unknown>;
  if (!fast(APPS, app) || !fast(DELE, del) || !fast(SIDER, side) || !fast(TYPER, type)) return null;
  if (!Array.isArray(spor) || spor.length > MAKS_STEDER || !spor.every((s) => typeof s === 'string' && STED.test(s))) return null;
  return { app, del, side, type, spor };
}

type Send = (url: string, init: { method: 'POST'; headers: Record<string, string>; body: string }) => Promise<unknown>;

/**
 * Højst én melding af samme slags og fem i alt, til siden eller appen startes igen. Uden adresse sker intet. En fejl i
 * meldingen selv må aldrig ramme fejlskærmen, der kalder den.
 */
export function lavFejlmelder(app: Fejlmelding['app'], url: string | undefined, send: Send) {
  const sendt = new Set<string>();
  return (del: FejlDel, sti: string, fejl: unknown): void => {
    if (!url || sendt.size >= 5) return;
    try {
      const body = JSON.stringify(lavFejlmelding(app, del, sti, fejl));
      if (sendt.has(body)) return;
      sendt.add(body);
      send(url, { method: 'POST', headers: { 'content-type': 'application/json' }, body }).catch(() => {});
    } catch { /* se ovenfor */ }
  };
}
