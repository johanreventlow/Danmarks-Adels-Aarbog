// Navigations-model + URL-grammatik for publikums-følgesvenden (ren, uden DOM/fetch, så den
// kan unit-testes uafhængigt af Folgesvend-komponenten).
//
// 'home' = hovedsiden. 'person' = personsiden /person/<id>. 'bookmarks' = min side/bogmærker. 'soeg' = søgesiden (/soeg?q=);
// 'ukendtSlaegt' = /slaegt/<slug> med et slug eller en side, der ikke findes; 'ukendtSide' = alle andre ukendte stier.
// 'slaegtVenter' = et slug, appen ikke kender, mens slægtslisten hentes.
export type Mode = 'home' | 'slaegter' | 'person' | 'tree' | 'relate' | 'estates' | 'arms' | 'about' | 'bookmarks' | 'minSide' | 'kort' | 'faelleskort' | 'praesens' | 'soeg' | 'slaegtVenter' | 'ukendtSlaegt' | 'ukendtSide';

// En adresse, der ikke findes, eller hvor vi ikke ved det endnu. Der hentes ingen data på den ud over slægtslisten: en robot,
// der opdigter adresser, får ikke slægten (#462).
export function erUkendt(mode: Mode): boolean {
  return mode === 'slaegtVenter' || mode === 'ukendtSlaegt' || mode === 'ukendtSide';
}

// Sidens navn (overskrifter, slægtsbjælken og pladsholderen for ubyggede sider).
const MODE_LABEL: Partial<Record<Mode, string>> = {
  slaegter: 'Slægter', tree: 'Stamtræ', relate: 'Er vi i familie?', estates: 'Besiddelser', kort: 'Kort over godser', faelleskort: 'Kort', arms: 'Våben',
  about: 'Oversigt', bookmarks: 'Bogmærker', minSide: 'Min side', praesens: 'Præsensliste', soeg: 'Søgning',
};
export function labelOfMode(mode: Mode): string {
  return MODE_LABEL[mode] ?? '';
}

// URL-grammatik (webredesign fase 2, overdragelsens tabel »URL'er«). Ren path-routing; vercel.json
// bærer SPA-fallback. Sider, der hører til en slægt, ligger under /slaegt/<slug>; personer,
// slægtskab, søgning og min side ligger over slægterne.
//
//   /                                   hovedsiden
//   /slaegter                           alle slægter
//   /slaegt/<slug>                      slægtens forside (i dag AboutView)
//   /slaegt/<slug>/stamtrae[?fokus=id]  stamtræet; med fokus er personpanelet åbent
//   /stamtrae[?fokus=id]                menuens stamtræ, på tværs af slægterne; uden fokus begynder det med den seneste eller »mig«, ellers spørger det
//   /slaegt/<slug>/praesens             præsenslisten
//   /slaegt/<slug>/besiddelser[?visning=kort] besiddelser, liste eller oversigtskort
//   /slaegt/<slug>/vaaben               våben
//   /person/<id>                        personsiden (over slægterne)
//   /besiddelse/<id>                    besiddelsen (gods, gård, len, stamhus …)
//   /slaegtskab[?a=&b=]                 Er vi i familie?
//   /kort                               det fælles kort over alle slægter
//   /soeg[?q=]                          søgning (uden q: gennemse alle)
//   /min-side                           Min side (»Det er mig«, link til bogmærker)
//   /min-side/bogmaerker                bogmærker
//
// Gamle stier (/about, /estates, /estate/<id>, /arms, /relate, /bookmarks,
// /praesens, og fra før fase 7a /slaegt/<slug>/godser og /gods/<id>) forstås stadig, så første render er rigtig, og parseren giver den nye sti som
// `omdiriger`; Folgesvend erstatter dem med replace, så eksisterende links virker.
//
// Antallet af led skal passe præcist: ekstra led (/person/1/x) findes ikke (#462).
// <id> i stien er et positivt heltal (bigint); andet (/person/abc) findes heller ikke (#462).

// Slægterne læses fra databasen (useSlaegter.ts); id'et kendes først da. ikkeUdgivet: kun redaktører ser den.
export type Slaegt = { slug: string; navn: string; id?: string; ikkeUdgivet?: boolean };
// Det, siden kan tegnes med, før listen er hentet, og hvis den ikke kan hentes.
export const SLAEGTER: readonly Slaegt[] = [{ slug: 'reventlow', navn: 'Reventlow' }];
export const STANDARD_SLAEGT = 'reventlow';
export function findSlaegt(slug: string | null | undefined, slaegter: readonly Slaegt[] = SLAEGTER): Slaegt | null {
  return slaegter.find((s) => s.slug === slug) ?? null;
}

// Siderne under en slægt: mode ↔ understi (tom = forsiden).
const SLAEGT_SIDE: Partial<Record<Mode, string>> = {
  about: '', tree: 'stamtrae', praesens: 'praesens', estates: 'besiddelser', kort: 'besiddelser', arms: 'vaaben',
};
// »Besiddelser« (fase 7a, decisions.md 2026-11-13) hed før »godser«; den gamle understi omdirigeres.
const SIDE_MODE: Record<string, Mode> = { '': 'about', stamtrae: 'tree', praesens: 'praesens', besiddelser: 'estates', godser: 'estates', vaaben: 'arms' };
// Sider over slægterne.
const TOP_PATH: Partial<Record<Mode, string>> = { slaegter: '/slaegter', relate: '/slaegtskab', faelleskort: '/kort', soeg: '/soeg', bookmarks: '/min-side/bogmaerker', minSide: '/min-side' };
// Gamle stier → mode (kun til omdirigering).
const GAMMEL_MODE: Record<string, Mode> = {
  about: 'about', estates: 'estates', arms: 'arms', relate: 'relate', bookmarks: 'bookmarks', praesens: 'praesens',
};

export type ParsedPath = {
  mode: Mode;
  personId: string | null; // fra /person/<id>
  fokusId: string | null; // fra …/stamtrae?fokus=<id>
  estateId: string | null;
  slaegt: string | null; // slug, når stien ligger under /slaegt/<slug>
  q: string | null; // søgeord på /soeg
  relA: string | null; // /slaegtskab?a=<id>
  relB: string | null; // /slaegtskab?b=<id>
  omdiriger: string | null; // ny sti for en gammel (replace)
};

export function pathForMode(m: Mode, slug: string = STANDARD_SLAEGT): string {
  if (m === 'home' || erUkendt(m) || m === 'person') return '/';
  if (m in SLAEGT_SIDE) {
    const side = SLAEGT_SIDE[m] ?? '';
    const base = `/slaegt/${slug}${side ? `/${side}` : ''}`;
    return m === 'kort' ? `${base}?visning=kort` : base;
  }
  return TOP_PATH[m] ?? '/';
}

// Kun egne nøgler: /constructor og /toString må ikke slå op i objektets arvede egenskaber.
function slaaOp(tabel: Record<string, Mode>, noegle: string): Mode | undefined {
  return Object.prototype.hasOwnProperty.call(tabel, noegle) ? tabel[noegle] : undefined;
}

// Et database-id som tekst: cifrene 0-9, højst 19 tegn, ikke kun nuller. Aldrig Number(): bigint går over 2^53.
export const GYLDIGT_ID = /^(?!0+$)[0-9]{1,19}$/;

// Kan det være en slægts adresse? Andet spørges databasen ikke om.
const MULIGT_SLUG = /^[\p{L}\p{N}][\p{L}\p{N}-]{0,79}$/u;

/** `foreloebig`: slægtslisten (eller brugerens rolle) kendes ikke endnu, så et ukendt slug er »ved ikke« og ikke »findes ikke«. */
export function parseFolgesvendPath(path: string, search = '', slaegter: readonly Slaegt[] = SLAEGTER, foreloebig = false): ParsedPath {
  const qs = new URLSearchParams(search);
  const ud = (mode: Mode, x: Partial<ParsedPath> = {}): ParsedPath =>
    ({ mode, personId: null, fokusId: null, estateId: null, slaegt: null, q: null, relA: null, relB: null, omdiriger: null, ...x });
  let seg: string[];
  try {
    seg = path.split('/').filter(Boolean).map((x) => decodeURIComponent(x));
  } catch {
    return ud(path.startsWith('/slaegt/') ? 'ukendtSlaegt' : 'ukendtSide'); // ødelagt link (fx »%« uden kode) → »findes ikke«, ikke fejlskærmen
  }

  // /index.html er rewrite-målet (vercel.json) og viser forsiden.
  if (seg.length === 0 || (seg.length === 1 && seg[0] === 'index.html')) return ud('home');
  const [s0, s1, s2] = seg;
  const led = seg.length;
  if (s0 === 'person' && led === 2) return GYLDIGT_ID.test(s1) ? ud('person', { personId: s1 }) : ud('ukendtSide');
  if (s0 === 'besiddelse' && led === 2) return GYLDIGT_ID.test(s1) ? ud('estates', { estateId: s1 }) : ud('ukendtSide');
  if (s0 === 'slaegtskab' && led === 1) return ud('relate', { relA: qs.get('a') || null, relB: qs.get('b') || null });
  if (s0 === 'slaegter' && led === 1) return ud('slaegter');
  if (s0 === 'stamtrae' && led === 1) return ud('tree', { fokusId: qs.get('fokus') || null });
  if (s0 === 'kort' && led === 1) return ud('faelleskort');
  if (s0 === 'soeg' && led === 1) return ud('soeg', { q: qs.get('q') ?? '' });
  if (s0 === 'min-side' && s1 === 'bogmaerker' && led === 2) return ud('bookmarks');
  if (s0 === 'min-side' && led === 1) return ud('minSide');
  if (s0 === 'slaegt' && s1) {
    let mode = slaaOp(SIDE_MODE, s2 ?? '');
    if (!mode || seg.length > 3) return ud('ukendtSlaegt', { slaegt: s1 });
    if (!findSlaegt(s1, slaegter)) return ud(foreloebig && MULIGT_SLUG.test(s1) ? 'slaegtVenter' : 'ukendtSlaegt', { slaegt: s1 });
    if (mode === 'estates' && qs.get('visning') === 'kort') mode = 'kort';
    const omdiriger = s2 === 'godser' ? pathForMode(mode, s1) : null; // gammel understi → én omdirigering
    return ud(mode, { slaegt: s1, fokusId: mode === 'tree' ? qs.get('fokus') || null : null, omdiriger });
  }
  // Gamle stier.
  if ((s0 === 'estate' || s0 === 'gods') && led === 2) {
    return GYLDIGT_ID.test(s1) ? ud('estates', { estateId: s1, omdiriger: estatePath(s1) }) : ud('ukendtSide');
  }
  const gammel = slaaOp(GAMMEL_MODE, s0);
  if (gammel && led === 1) {
    const ny = pathForMode(gammel);
    return ud(gammel, { slaegt: gammel in SLAEGT_SIDE ? STANDARD_SLAEGT : null, omdiriger: ny });
  }
  return ud('ukendtSide');
}

// Id-bærende stier. Et href håndbygges aldrig ved kaldestedet. Ingen kanonisering her:
// Folgesvends sti-effekt kanoniserer et alias-id ved indlæsning (replace).
export function personPath(id: string): string {
  return `/person/${encodeURIComponent(id)}`;
}
// Redaktionens personside (delt mellem Redaktion og GodsRedigering).
export function redaktionPersonPath(id: string): string {
  return `/redaktion/person/${encodeURIComponent(id)}`;
}
// Personen samlet på én side for redaktionen (#552).
export function redaktionSamletPath(id: string): string {
  return `${redaktionPersonPath(id)}/samlet`;
}
export function estatePath(id: string): string {
  return `/besiddelse/${encodeURIComponent(id)}`;
}
export function slaegtPath(slug: string = STANDARD_SLAEGT): string {
  return `/slaegt/${slug}`;
}
// Stamtræet med (valgfri) person i fokus — fokus åbner personpanelet. Uden slægt (null) er det menuens.
export function stamtraePath(slug: string | null = STANDARD_SLAEGT, fokus?: string | null): string {
  const q = fokus ? `?fokus=${encodeURIComponent(fokus)}` : '';
  return `${slug == null ? '' : `/slaegt/${slug}`}/stamtrae${q}`;
}
// Er vi i familie? De valgte personer ligger i adressen, så resultatet kan deles og åbnes direkte.
export function slaegtskabPath(a?: string | null, b?: string | null): string {
  const qs = new URLSearchParams();
  if (a) qs.set('a', a);
  if (b) qs.set('b', b);
  const s = qs.toString();
  return s ? `/slaegtskab?${s}` : '/slaegtskab';
}
export function soegPath(q?: string | null): string {
  return q ? `/soeg?q=${encodeURIComponent(q)}` : '/soeg';
}

// Split-skærm (§5): er detalje-panelet åbent? Drevet af URL'en (review 26 anbef. 6: URL ER
// split-tilstanden) — i tree betyder en eksplicit person (/person/<id> eller ?fokus=<id>)
// "detalje åben", mens stamtræet uden fokus (urlPersonId=null) er fuldt træ uden detalje.
// Slægtskab har intet panel længere (fase 6a): vejens trin er links til personsiden.
export function detailOpenFor(mode: Mode, urlPersonId: string | null): boolean {
  return mode === 'tree' && urlPersonId !== null;
}
