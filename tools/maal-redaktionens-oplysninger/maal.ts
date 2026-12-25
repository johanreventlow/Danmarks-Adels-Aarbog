// Hvad ændrer grenen på personsiderne (#552, etape 2c; spec 2026-12-23-redaktion-samlet-interface-design.md, afsnit 6.1)?
// Grenens kerne (»efter«) og packages/core fra merge-base (»før«) køres over samme datafil. Kun læsning, intet netværk:
// datafilen hentes af tools/maal-ensartede-datoer/maal.ts (--hent). Kør det hele med koer.zsh; se README.md.
//
//   node start.mjs maal.ts --sammenlign <datafil> --foer <mappe med gammel packages/core> --ud <mappe uden for repo'et>
//
// Skriver liste.html (bærer navne og værdier) og antal.txt (kun antal, det eneste skærmen må vise). Exit 1, hvis et
// navn er ændret, en linje er forsvundet, et kildeopslag mangler svar, eller intet er målt.
import { mkdirSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import * as ny from '../../packages/core/src/index';
import { faktaVaerdierEns } from '../../packages/core/src/factEquality';
import type { RedaktionensKilde } from '../../packages/core/src/redaktionensOplysning';
import type { KunIUdgave, UdgaveFaktaInput, UdgaveFaktaLinje, UdgaveFaktaVisning } from '../../packages/core/src/index';
import { laesData, udenForRepo, type Hoved, type Post } from '../maal-ensartede-datoer/maal';
import { factIds } from '../maal-ensartede-datoer/sammenlign';

// I listens rækkefølge: fejlene øverst, derefter det, der kræver mest opmærksomhed.
export const SLAGS = {
  navn_aendret: 'Navn, fødenavn eller tilnavn er ændret (må ikke ske)',
  forsvundet: 'En linje er forsvundet (må ikke ske)',
  byttet: 'Linjen viser noget andet end før',
  ny_linje: 'Ny linje',
  under_linje: 'Redaktionens oplysning under bogens ord',
  nyt_maerke: 'Samme linje, nu med mærket',
  andet: 'Noter, sted eller andre udsagn er ændret',
} as const;
export type Slags = keyof typeof SLAGS;
export type Fund = { slags: Slags; faktatype: string; foer: string[]; efter: string[]; kilde: string };
export type Raekke = Fund & { person: string; navn: string; udgaver: string[] };

type Linje = UdgaveFaktaLinje;
const NAVNE = ny.REDAKTION_UNDTAGET;
const kildeTekst = (k: readonly RedaktionensKilde[]) => k.map((x) => x.tekst + (x.vurdering ? ' (vurdering)' : '')).join('; ');

// ---- linjerne, som læseren ser dem ----

const typeNavn = (l: Linje, foedtISlaegten: boolean) => ny.faktaTypeNavn(l.faktatype,
  { foedtISlaegten, fornavne: l.fornavne != null, medSlaegtsnavn: l.valgtNavn?.medSlaegtsnavn });

// Alt undtagen redaktionens del, så »andet er ændret« ikke er mærket selv.
function grundtekst(l: Linje, foedtISlaegten: boolean): string[] {
  const bogens = ny.bogensNavnTekst(l);
  return [
    `${typeNavn(l, foedtISlaegten)}: ${l.daempet ? ny.ogsaaSomTekst(l.daempet, null) : ny.vaerdierMedSted([ny.faktaLinjeVaerdi(l)], [l.sted ?? null])[0]}${l.omstridt ? ' (omstridt)' : ''}`,
    ...(bogens ? [bogens] : []),
    ...(l.ogsaaSom ?? []).map((o) => ny.ogsaaSomTekst(o, null)),
    // »✓ også i …« vises ikke for læserne
    ...l.noter.filter((n) => n.art !== 'enig').map((n) => ny.udgaveNoteTekst(n, l)),
    ...l.andre.map((a) => `Andet udsagn: ${a.value} (${a.source.label})`),
  ];
}
const maerket = (l: Linje) => ny.redaktionensMaerke(l.erRedaktionens ?? []);
const underTekst = (o: ny.RedaktionensOplysning) => [ny.redaktionensTekst(o), ...(o.kilder.length ? [kildeTekst(o.kilder)] : [])].join('. ');
const heleLinjen = (l: Linje, foedt: boolean): string[] => [
  ...grundtekst(l, foedt), ...(l.erRedaktionens ? [kildeTekst(maerket(l))] : []), ...(l.redaktionens ?? []).map(underTekst)];

const kunIVaerdier = (k: KunIUdgave | undefined) => (k ? ny.vaerdierMedSted(k.vaerdier, k.steder) : []);
const kunITekst = (k: KunIUdgave | undefined, foedt: boolean): string[] => (k
  ? [`Kun i ${k.udgave.label}: ${ny.faktaTypeNavn(k.faktatype, { foedtISlaegten: foedt })}: ${kunIVaerdier(k).join('; ')}`] : []);

const heleKunI = (k: KunIUdgave | undefined, foedt: boolean) => [...kunITekst(k, foedt), ...(k?.redaktionens ?? []).map(underTekst)];

// Hver linje før parres med højst én linje efter: samme nøgle, ellers fælles fakta (helst med samme værdi).
function par(foer: Linje[], efter: Linje[]): Map<Linje, Linje> {
  const ud = new Map<Linje, Linje>(), brugt = new Set<Linje>();
  const faelles = (a: Linje, b: Linje) => a.faktatype === b.faktatype && factIds(a.noegle).some((id) => factIds(b.noegle).includes(id));
  const regler = [(a: Linje, b: Linje) => a.noegle === b.noegle, (a: Linje, b: Linje) => a.vaerdi === b.vaerdi && faelles(a, b), faelles];
  for (const regel of regler) for (const a of foer) {
    if (ud.has(a)) continue;
    const b = efter.find((x) => !brugt.has(x) && regel(a, x));
    if (b) { ud.set(a, b); brugt.add(b); }
  }
  return ud;
}

// De steder på siden, hvor en værdi af typen står: linjens egen, redaktionens under den, andre udsagn, noter og »Kun i …«.
function staarStadig(v: UdgaveFaktaVisning, type: string, vaerdi: string): { tekst: (foedt: boolean) => string[]; kilder: RedaktionensKilde[] } | null {
  const er = (x: string) => x === vaerdi || faktaVaerdierEns(type, x, vaerdi);
  const l = v.linjer.find((x) => x.faktatype === type && (er(x.vaerdi) || [...(x.redaktionens ?? []).map((o) => o.vaerdi), ...x.andre.map((a) => a.value),
    ...x.noter.flatMap((n) => (n.art === 'skriver' ? n.vaerdier : []))].some(er)));
  if (l) return { tekst: (foedt) => heleLinjen(l, foedt), kilder: [...(l.erRedaktionens ?? []), ...(l.redaktionens ?? []).flatMap((o) => o.kilder)] };
  const k = v.kunI.find((x) => x.faktatype === type && (x.vaerdier.some(er) || (x.redaktionens ?? []).some((o) => er(o.vaerdi))));
  return k ? { tekst: (foedt) => heleKunI(k, foedt), kilder: (k.redaktionens ?? []).flatMap((o) => o.kilder) } : null;
}

export function sammenlign(foer: UdgaveFaktaVisning, efter: UdgaveFaktaVisning, foedtISlaegten = false): Fund[] {
  const fund: Fund[] = [];
  const meld = (slags: Slags, faktatype: string, f: string[], e: string[], kilde = '') => void fund.push({ slags, faktatype, foer: f, efter: e, kilde });
  const ens = (a: string[], b: string[]) => JSON.stringify(a) === JSON.stringify(b);

  for (const t of NAVNE) {
    const vis = (v: UdgaveFaktaVisning) => [...v.linjer.filter((l) => l.faktatype === t).flatMap((l) => heleLinjen(l, foedtISlaegten)),
      ...v.kunI.filter((k) => k.faktatype === t).flatMap((k) => heleKunI(k, foedtISlaegten))];
    if (!ens(vis(foer), vis(efter))) meld('navn_aendret', t, vis(foer), vis(efter));
  }

  const a = foer.linjer.filter((l) => !NAVNE.has(l.faktatype)), b = efter.linjer.filter((l) => !NAVNE.has(l.faktatype));
  const parret = par(a, b);
  const modsat = new Map([...parret].map(([x, y]) => [y, x]));
  for (const l of a) if (!parret.has(l)) {
    const nu = staarStadig(efter, l.faktatype, l.vaerdi);
    meld(nu ? 'byttet' : 'forsvundet', l.faktatype, heleLinjen(l, foedtISlaegten), nu?.tekst(foedtISlaegten) ?? [], kildeTekst(nu?.kilder ?? []));
  }
  for (const l of b) {
    const g = modsat.get(l);
    const tekst = heleLinjen(l, foedtISlaegten), gammel = g ? heleLinjen(g, foedtISlaegten) : [];
    if (!g) meld('ny_linje', l.faktatype, [], tekst, kildeTekst(l.erRedaktionens ?? []));
    else if (g.vaerdi !== l.vaerdi) meld('byttet', l.faktatype, gammel, tekst, kildeTekst([...(l.erRedaktionens ?? []), ...(l.redaktionens ?? []).flatMap((o) => o.kilder)]));
    else {
      if (l.erRedaktionens) meld('nyt_maerke', l.faktatype, gammel, tekst, kildeTekst(l.erRedaktionens));
      if (!ens(grundtekst(g, foedtISlaegten), grundtekst(l, foedtISlaegten))) {
        const kendte = new Set(g.andre.map((x) => `${x.value} ${x.source.label}`));
        const nye = l.andre.filter((x) => !kendte.has(`${x.value} ${x.source.label}`)).map((x) => x.source.label);
        meld('andet', l.faktatype, gammel, tekst, [...new Set(nye)].join('; '));
      }
    }
    // en byttet linje står kun ét sted: hos dem, der skal ses igennem
    if (!g || g.vaerdi === l.vaerdi) for (const o of l.redaktionens ?? []) meld('under_linje', l.faktatype, gammel, tekst, kildeTekst(o.kilder));
  }

  const noegle = (k: KunIUdgave) => `${k.udgave.sourceId}|${k.faktatype}`;
  const [ka, kb] = [foer, efter].map((v) => new Map(v.kunI.filter((k) => !NAVNE.has(k.faktatype)).map((k) => [noegle(k), k])));
  for (const n of new Set([...ka.keys(), ...kb.keys()])) {
    const x = ka.get(n), y = kb.get(n);
    const type = (x ?? y)!.faktatype;
    const gammel = kunITekst(x, foedtISlaegten), nyt = heleKunI(y, foedtISlaegten);
    const flyttet = (x?.vaerdier ?? []).filter((v) => !y?.vaerdier.includes(v));
    const nu = flyttet.map((v) => ((y?.redaktionens ?? []).some((o) => o.vaerdi === v)
      ? { tekst: () => [] as string[], kilder: [] as RedaktionensKilde[] } : staarStadig(efter, type, v)));
    if (nu.some((n) => !n)) meld('forsvundet', type, gammel, nyt);
    else if (flyttet.length) {
      const kilder = [...(y?.redaktionens ?? []).flatMap((o) => o.kilder), ...nu.flatMap((n) => n!.kilder)];
      meld('byttet', type, gammel, [...new Set([...nyt, ...nu.flatMap((n) => n!.tekst(foedtISlaegten))])], [...new Set(kilder.map((k) => kildeTekst([k])))].join('; '));
      continue; // som en byttet linje: står kun ét sted
    } else if (!ens(kunIVaerdier(x), kunIVaerdier(y))) meld('andet', type, gammel, nyt);
    for (const o of y?.redaktionens ?? []) meld('under_linje', type, gammel, nyt, kildeTekst(o.kilder));
  }
  return fund;
}

// ---- én person ----

// Siden før grenen: redaktørens note blev kun hentet til valgte påstande, og ingen vidste, hvem der havde skrevet dem.
export function somFoer(input: UdgaveFaktaInput): UdgaveFaktaInput {
  const { egneUdenKilde: _e, kildeopslagFejlet: _k, ...rest } = input;
  const valgte = new Set(input.rows.filter((r) => r.chosen === true).map((r) => String(r.assertion_id)));
  return { ...rest, fritekstKilde: Object.fromEntries(Object.entries(input.fritekstKilde).filter(([id]) => valgte.has(id))) };
}

type Byg = typeof ny.byggUdgaveFakta;
/** Personens rækker i listen og de af redaktionens fakta, der har fået et mærke et sted på siden (faktum → type). */
export function maalPerson(p: Post, hoved: Hoved, gammel: Byg): { raekker: Raekke[]; maerkede: Map<string, string> } {
  const input = {
    ...p.input, udgaver: hoved.udgaver, udgaveForPersonRaekke: hoved.udgaveForPersonRaekke, slaegtsnavn: hoved.slaegtsnavn,
    postMarkeringer: hoved.postMarkeringer, koordinatForPersonRaekke: hoved.koordinatForPersonRaekke, koen: p.koen, foedtISlaegten: p.foedtISlaegten,
  } as UdgaveFaktaInput;
  // de udgaver, siden kan vise: dem med fakta eller en post for personen; ellers alt samlet
  const kendt = new Set([...ny.udgaverMedFakta(input), ...p.members.flatMap((m) => hoved.udgaveForPersonRaekke[m] ?? [])]);
  const udgaver = hoved.udgaver.filter((u) => kendt.has(u.sourceId));
  const raekker = new Map<string, Raekke>();
  const maerkede = new Map<string, string>();
  const typer = new Map(input.rows.map((r) => [String(r.fact_id), r.faktatype]));
  for (const u of udgaver.length ? udgaver : [null]) {
    const valgt = u?.sourceId ?? null;
    const efter = ny.byggUdgaveFakta(input, valgt);
    for (const f of sammenlign(gammel(somFoer(input), valgt), efter, p.foedtISlaegten)) {
      const n = JSON.stringify(f);
      const r = raekker.get(n) ?? raekker.set(n, { ...f, person: p.id, navn: p.navn || `Person ${p.id}`, udgaver: [] }).get(n)!;
      if (u) r.udgaver.push(u.label);
    }
    const vist = new Set([...efter.linjer.flatMap((l) => [...(l.erRedaktionens ? [`${l.faktatype}|${l.vaerdi}`] : []), ...(l.redaktionens ?? []).map((o) => `${l.faktatype}|${o.vaerdi}`)]),
      ...efter.kunI.flatMap((k) => (k.redaktionens ?? []).map((o) => `${k.faktatype}|${o.vaerdi}`))]);
    for (const [factId, vaerdi] of ny.redaktionensPaaSiden(input, valgt)) {
      const type = typer.get(factId) ?? '';
      if (vist.has(`${type}|${vaerdi}`)) maerkede.set(factId, type);
    }
  }
  return { raekker: [...raekker.values()], maerkede };
}

// ---- skærmen: kun antal ----

// En type uden for listen kunne være hvad som helst, så dens navn vises ikke.
const KENDTE = new Set(['navn', 'fødenavn', 'tilnavn', 'fødsel', 'dåb', 'titel', 'dekoration', 'adling', 'floruit', 'klosterindgang', 'overhoved',
  'død', 'dødsårsag', 'begravelse', 'bisættelse']);
const prType = (typer: string[]): string[] => {
  const m = new Map<string, number>();
  for (const t of typer) { const n = KENDTE.has(t) ? t : 'anden type'; m.set(n, (m.get(n) ?? 0) + 1); }
  return [...m].sort((a, b) => b[1] - a[1]).map(([t, n]) => `  ${t}: ${n}`);
};

export type Resultat = { personer: number; raekker: Raekke[]; maerkede: string[]; ufuldstaendige: number };
export function antalTekst(r: Resultat): string {
  return [
    `Personer sammenlignet: ${r.personer}`,
    `Redaktionens oplysninger med nyt mærke: ${r.maerkede.length}`, ...prType(r.maerkede),
    'Rækker i listen (samme oplysning kan stå på flere, når udgaverne viser den forskelligt):',
    ...(Object.keys(SLAGS) as Slags[]).flatMap((s) => {
      const af = r.raekker.filter((x) => x.slags === s);
      return [`${SLAGS[s]}: ${af.length}`, ...prType(af.map((x) => x.faktatype))];
    }),
    `Personer, hvor kilderne ikke kunne slås op: ${r.ufuldstaendige}`,
    ...fejl(r).map((f) => `FEJL: ${f}`),
  ].join('\n') + '\n';
}

export function fejl(r: Resultat): string[] {
  const har = (s: Slags) => r.raekker.some((x) => x.slags === s);
  return [
    ...(har('navn_aendret') ? ['et navn er ændret. Det må ikke ske.'] : []),
    ...(har('forsvundet') ? ['en linje er forsvundet. Det må ikke ske.'] : []),
    ...(r.ufuldstaendige ? ['listen er ikke komplet, fordi nogle kilder ikke kunne slås op.'] : []),
    ...(r.raekker.length ? [] : ['intet er målt: de to versioner viser det samme.']),
  ];
}

// ---- listen ----

const TEGN: Record<string, string> = { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' };
const esc = (s: string) => s.replace(/[&<>"']/g, (c) => TEGN[c]);
const HJAELP: Record<Slags, string> = {
  navn_aendret: 'Navnene skulle være uændrede. Send ikke rækkerne videre; sig kun antallet.',
  forsvundet: 'Alt, der stod før, skulle stadig stå der. Send ikke rækkerne videre; sig kun antallet.',
  byttet: 'Se dem alle igennem. Står bogens ord stadig øverst, og passer den nye tekst?',
  ny_linje: 'Oplysningen kunne ikke ses før, eller kun i en anden udgave.',
  under_linje: 'Bogens ord er uændrede. Redaktionens oplysning er kommet til under dem.',
  nyt_maerke: 'Teksten er den samme som før. Det nye er mærket og en registreret kilde, hvis der er en.',
  andet: 'Her er noget andet på linjen ændret. En kilde, der står her, er ny for læserne.',
};
const GRUPPE_FRA = 5; // så mange ens kilder i samme type samles, og rækkerne kan foldes ud

const INGEN = '<i>ingen registreret</i>';
function tabel(raekker: Raekke[], medKilde: boolean): string {
  const celle = (l: string[]) => `<td>${l.map(esc).join('<br>') || '<i>intet</i>'}</td>`;
  return `<table><tr><th>Person</th><th>Før</th><th>Efter</th>${medKilde ? '<th>Kilde</th>' : ''}<th>Ses i</th></tr>\n${raekker.map((r) =>
    `<tr><td><a href="https://danmarks-adels-aarbog.vercel.app/person/${encodeURIComponent(r.person)}" target="_blank" rel="noreferrer">${esc(r.navn)}</a></td>`
    + `${celle(r.foer)}${celle(r.efter)}${medKilde ? `<td>${esc(r.kilde) || INGEN}</td>` : ''}<td>${esc(r.udgaver.join(', '))}</td></tr>`).join('\n')}</table>`;
}

export function html(r: Resultat): string {
  const afsnit = (Object.keys(SLAGS) as Slags[]).flatMap((s) => {
    const af = r.raekker.filter((x) => x.slags === s)
      .sort((a, b) => a.faktatype.localeCompare(b.faktatype, 'da') || a.navn.localeCompare(b.navn, 'da'));
    if (!af.length) return [];
    const grupper = new Map<string, Raekke[]>();
    // en byttet linje og en fejl skal ses hver for sig
    const saml = s === 'ny_linje' || s === 'under_linje' || s === 'nyt_maerke';
    for (const x of af) { const n = saml ? JSON.stringify([x.faktatype, x.kilde]) : ''; (grupper.get(n) ?? grupper.set(n, []).get(n)!).push(x); }
    const store = saml ? [...grupper.values()].filter((g) => g.length >= GRUPPE_FRA).sort((a, b) => b.length - a.length) : [];
    const enkelte = af.filter((x) => !store.some((g) => g.includes(x)));
    return [`<h2>${esc(SLAGS[s])}: ${af.length}</h2><p>${HJAELP[s]}</p>`,
      ...store.map((g) => `<details><summary><b>${esc(ny.faktaTypeNavn(g[0].faktatype))}, ${g.length} rækker ${g[0].kilde ? `med samme kilde:</b> ${esc(g[0].kilde)}` : 'uden registreret kilde</b>'}</summary>${tabel(g, false)}</details>`),
      ...(enkelte.length ? [tabel(enkelte, true)] : [])];
  });
  return `<!doctype html><html lang="da"><meta charset="utf-8"><title>Redaktionens oplysninger på personsiderne</title>
<style>body{font:16px/1.45 system-ui;margin:2em;max-width:1300px}table{border-collapse:collapse;margin:.6em 0 1.4em}td,th{padding:.5em .9em;text-align:left;vertical-align:top;border-bottom:1px solid #ddd}summary{cursor:pointer;padding:.5em 0}.fejl{color:#a00;font-weight:600}</style>
<h1>Redaktionens oplysninger på personsiderne</h1>
<p><b>Må ikke deles.</b> Listen har navne og oplysninger om personerne.</p>
<p>Den viser, hvad læserne vil se anderledes, når ændringen er lagt på hjemmesiden. »Før« er siden i dag, og »Efter« er den nye.
Et klik på navnet åbner personens side, som den er i dag.</p>
<p>${r.personer} personer er sammenlignet. ${r.maerkede.length} af redaktionens oplysninger får et mærke. En oplysning kan stå på flere rækker, når
udgaverne viser den forskelligt.</p>
${fejl(r).map((f) => `<p class="fejl">Fejl: ${esc(f)}</p>`).join('\n')}
${afsnit.join('\n')}
</html>
`;
}

// ---- kørslen ----

async function koer(data: string, foer: string, ud: string): Promise<void> {
  const gl = (await import(/* @vite-ignore */ path.join(foer, 'packages/core/src/index.ts'))) as { byggUdgaveFakta: Byg };
  const { hoved, poster } = laesData(data);
  if (poster.length !== hoved.antalPersoner || new Set(poster.map((p) => p.id)).size !== poster.length) {
    throw new Error(`datafilen er ikke komplet: ${poster.length}/${hoved.antalPersoner}`);
  }
  const r: Resultat = { personer: poster.length, raekker: [], maerkede: [], ufuldstaendige: poster.filter((p) => p.input.kildeopslagFejlet).length };
  for (const p of poster) {
    const x = maalPerson(p, hoved, gl.byggUdgaveFakta);
    r.raekker.push(...x.raekker);
    r.maerkede.push(...x.maerkede.values());
  }
  mkdirSync(ud, { recursive: true, mode: 0o700 });
  writeFileSync(path.join(ud, 'liste.html'), html(r), { mode: 0o600 });
  writeFileSync(path.join(ud, 'antal.txt'), antalTekst(r), { mode: 0o600 });
  if (fejl(r).length) process.exitCode = 1;
}

const argv = process.argv.slice(2);
if (argv.includes('--sammenlign')) {
  const sti = (n: string) => udenForRepo(argv[argv.indexOf(n) + 1], n);
  // kun fejlteksten, og koer.zsh sender den til en fil
  Promise.resolve().then(() => koer(sti('--sammenlign'), sti('--foer'), sti('--ud')))
    .then(() => process.exit(process.exitCode ?? 0), (e: unknown) => { console.error(`FEJL: ${(e as Error).message}`); process.exit(1); });
}
