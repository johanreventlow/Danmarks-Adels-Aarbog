// En lille efterligning af databasen til loadModel og hentKreds: rækker i hukommelsen med de filtre, de bruger. Et ukendt kald eller en ukendt
// kolonne er en fejl, så et glemt opslag ikke ligner »ingen data«. Rækkerne skal stå i den orden, kaldet beder om (id stigende).
export type Raekke = Record<string, unknown>;
type Svar = { data: unknown; error: unknown };

class AttrapFejl extends Error {}
const kolonne = (t: string, r: Raekke, k: string): unknown => {
  if (!(k in r)) throw new AttrapFejl(`attrapBase: ${t} har ingen kolonne ${k}`);
  return r[k];
};

function opslag(t: string, alle: Raekke[], fejl: unknown) {
  let raekker = alle;
  let kolonner: string[] = [];
  const svar = (fra = 0, til = Infinity): Promise<Svar> => Promise.resolve(fejl
    ? { data: null, error: fejl }
    : { data: raekker.slice(fra, til + 1).map((r) => Object.fromEntries(kolonner.map((k) => [k, kolonne(t, r, k)]))), error: null });
  const q = {
    // »source:source_id(udgave,titel)« er kolonnen source i svaret.
    select: (s: string) => { kolonner = (s.match(/[^,(]+(\([^)]*\))?/g) ?? []).map((k) => k.split(':')[0]); return q; },
    eq: (k: string, v: unknown) => { raekker = raekker.filter((r) => String(kolonne(t, r, k)) === String(v)); return q; },
    in: (k: string, v: readonly unknown[]) => { const m = new Set(v.map(String)); raekker = raekker.filter((r) => m.has(String(kolonne(t, r, k)))); return q; },
    not: (k: string, _operator: string, v: null) => { raekker = raekker.filter((r) => kolonne(t, r, k) !== v); return q; },
    order: () => q,
    range: svar,
    then: (ja: (s: Svar) => unknown, nej?: (e: unknown) => unknown) => svar().then(ja, nej),
  };
  return q;
}

export function attrapBase(
  tabeller: Record<string, Raekke[]>,
  rpcer: Record<string, (args: Raekke) => Svar> = {},
  fejl: Record<string, unknown> = {}, // tabel → fejlen, hvert opslag i den svarer med
) {
  return {
    from: (t: string) => {
      if (!(t in tabeller)) throw new AttrapFejl(`attrapBase: ukendt tabel ${t}`);
      return opslag(t, tabeller[t], fejl[t]);
    },
    rpc: (fn: string, args: Raekke = {}): Promise<Svar> => {
      if (!(fn in rpcer)) throw new AttrapFejl(`attrapBase: ukendt funktion ${fn}`);
      return Promise.resolve(rpcer[fn](args));
    },
  };
}
