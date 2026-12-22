// Måling af ensartede datoer (spec 2026-12-21-ensartede-datoer-design.md, færdigbevis 2-3): har grenen ændret andet end
// skrivemåden? Alle afdøde i prod hentes ÉN gang som anon med appens egne læsefunktioner; derefter køres grenens kode
// (»efter«) og packages/core fra merge-base (»før«) over samme datafil. Kun læsning.
//
//   cd web && source <fil med VITE_SUPABASE_URL og VITE_SUPABASE_ANON_KEY> &&
//     npx vite-node ../tools/maal-ensartede-datoer/maal.ts -- --hent <fil uden for repo'et> [--genoptag]
//   git archive $(git merge-base origin/main HEAD) packages/core | tar -x -C <tom mappe>
//     npx vite-node ../tools/maal-ensartede-datoer/maal.ts -- --data <fil> --foer <mappen> --ud <mappe uden for repo'et>
//
// Datafilen og filerne i --ud bærer værdier og skal ligge uden for repo'et (repo'et er offentligt). Stdout viser kun
// antal og person-/fact-id'er.
import { appendFileSync, existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import * as ny from '../../packages/core/src/index';
import { factValue, FAKTA_UDELADT } from '../../packages/core/src/personFacts';
// måle-hook, bevidst ikke i core's offentlige index
import { relativeDatoer } from '../../packages/core/src/editionFacts';
import { gyldigDag } from '../../packages/core/src/relativeDates';
import type { PublicPersonFactRow, Udgave, UdgaveFaktaInput, UdgaveFaktaVisning } from '../../packages/core/src/index';
import { andreOrdOgTegn, tjekVist } from './tjek';

const REPO = path.resolve(__dirname, '..', '..');
// en worktree ligger under hovedmappen; ingen af dem må få værdier
const HOVEDMAPPE = REPO.split(`${path.sep}.claude${path.sep}worktrees${path.sep}`)[0];

export function udenForRepo(sti: string | undefined, navn: string): string {
  if (!sti || !path.isAbsolute(sti)) throw new Error(`${navn} <absolut sti> mangler`);
  const s = path.resolve(sti);
  for (const rod of [REPO, HOVEDMAPPE]) {
    if (s === rod || s.startsWith(rod + path.sep)) throw new Error(`${navn} må ikke ligge i repo'et (filen bærer værdier)`);
  }
  return s;
}

// ---- datafilen: én linje JSON pr. post (hoved, derefter én pr. person) ----

export type Hoved = {
  slags: 'hoved'; antalPersoner: number; udgaver: Udgave[]; udgaveForPersonRaekke: Record<string, string>;
  slaegtsnavn: string | null; postMarkeringer: unknown; koordinatForPersonRaekke: unknown;
};
export type Post = {
  id: string; members: string[]; sammenlagt: boolean; koen: string | null; foedtISlaegten: boolean;
  born: number | null; died: number | null; years: string; foedtTekst: string | null; doedTekst: string | null;
  floruit: string | null;
  // faktaInput uden udgaver og udgaveForPersonRaekke (de står i hovedet)
  input: Pick<UdgaveFaktaInput, 'rows' | 'fritekstKilde' | 'stedForFakta' | 'slukketEnighed'>;
};

// Et Set (slukketEnighed) bliver ellers til {} i JSON.
const skrivJson = (v: unknown) => JSON.stringify(v, (_k, x) => (x instanceof Set ? { __set: [...x] } : x));
const laesJson = <T>(s: string): T => JSON.parse(s, (_k, x) => (x && typeof x === 'object' && Array.isArray(x.__set) ? new Set(x.__set) : x)) as T;

export const skrivLinje = (fil: string, post: Hoved | Post) => appendFileSync(fil, skrivJson(post) + '\n', { mode: 0o600 });

export function laesData(fil: string): { hoved: Hoved; poster: Post[] } {
  const [h, ...p] = readFileSync(fil, 'utf8').split('\n').filter(Boolean);
  return { hoved: laesJson<Hoved>(h), poster: p.map((l) => laesJson<Post>(l)) };
}

// ---- --hent ----

const MAKS_KALD = 6;

// Alle netværkskald går gennem vagten: kun læsekald til den ene adresse, højst 6 ad gangen, og enhver fejl huskes —
// appens læsere sluger mange fejl (tomme lister), som ellers ville ligne data.
function vagtFetch(basis: string, fejl: string[]) {
  const rigtig = globalThis.fetch.bind(globalThis);
  const koe: (() => void)[] = [];
  let aktive = 0;
  const tal = { kald: 0, signeringer: 0 };
  globalThis.fetch = (async (input: RequestInfo | URL, init?: RequestInit) => {
    const adr = new URL(typeof input === 'string' ? input : input instanceof URL ? input.href : input.url);
    const metode = (init?.method ?? (input instanceof Request ? input.method : 'GET')).toUpperCase();
    // signerede billed-adresser indgår ikke i målingen og hentes ikke
    if (adr.origin === basis && adr.pathname.startsWith('/storage/v1/object/sign/')) {
      tal.signeringer++;
      return new Response('[]', { status: 200, headers: { 'content-type': 'application/json' } });
    }
    const rpc = /^\/rest\/v1\/rpc\/(\w+)$/.exec(adr.pathname)?.[1];
    const laesning = adr.origin === basis && adr.pathname.startsWith('/rest/v1/') && (rpc
      ? /^(public_|narrative_record_contract_version$)/.test(rpc)
      : metode === 'GET' || metode === 'HEAD');
    if (!laesning) {
      fejl.push(`afvist ${metode} ${adr.pathname}`);
      throw new Error('ikke et læsekald');
    }
    if (aktive >= MAKS_KALD) await new Promise<void>((r) => koe.push(r));
    else aktive++;
    try {
      tal.kald++;
      const res = await rigtig(input, init);
      if (!res.ok) fejl.push(`${res.status} ${adr.pathname}`);
      return res;
    } catch (e) {
      fejl.push(`netværk ${adr.pathname}`);
      throw e;
    } finally {
      const naeste = koe.shift();
      if (naeste) naeste();
      else aktive--;
    }
  }) as typeof fetch;
  return tal;
}

async function hent(fil: string, genoptag: boolean) {
  if (existsSync(fil) && !genoptag) throw new Error('datafilen findes allerede: data hentes kun én gang (--genoptag henter kun de manglende)');
  const adresse = process.env.VITE_SUPABASE_URL ?? '';
  const noegle = process.env.VITE_SUPABASE_ANON_KEY ?? '';
  if (!adresse || !noegle) throw new Error('VITE_SUPABASE_URL / VITE_SUPABASE_ANON_KEY mangler');
  if (/localhost|127\.0\.0\.1|\.invalid/.test(adresse)) throw new Error('adressen er ikke prod');
  const rolle = noegle.startsWith('sb_publishable_') ? 'anon'
    : (JSON.parse(Buffer.from(noegle.split('.')[1] ?? '', 'base64url').toString() || '{}') as { role?: string }).role;
  if (rolle !== 'anon') throw new Error('nøglen er ikke anon-nøglen');

  const fejl: string[] = [];
  const advarsler: string[] = [];
  const tal = vagtFetch(new URL(adresse).origin, fejl);
  console.warn = (...a: unknown[]) => {
    const maerke = /^\[[^\]]*\]/.exec(String(a[0]))?.[0] ?? '(uden mærke)';
    // karantæne (samme_som) og uafklarede linjekoordinater (lineage) er datameddelelser fra appen, ikke fejlede opslag
    if (maerke !== '[samme_som]' && maerke !== '[lineage]') advarsler.push(maerke);
  };
  const tjekFejl = () => {
    if (fejl.length || advarsler.length) {
      throw new Error(`opslag fejlede: ${[...new Set(fejl)].slice(0, 5).join(' | ')} ${[...new Set(advarsler)].join(' ')}`);
    }
  };

  // først efter vagten: klienten fanger fetch, når den oprettes
  const { supabase } = await import('../../web/src/supabase');
  const klient = supabase as unknown as { supabaseUrl: string; supabaseKey: string };
  if (klient.supabaseUrl.replace(/\/$/, '') !== adresse.replace(/\/$/, '') || klient.supabaseKey !== noegle) {
    throw new Error('klienten bruger ikke den sourcede adresse og nøgle');
  }
  const { loadModel } = await import('../../web/src/data/model');
  const { fetchPersonDetail } = await import('../../web/src/data/public');
  const { personMemberIds } = await import('../../web/src/data/personMembers');

  // Stop (filtrér ikke), hvis anon ser en person, der ikke udtrykkeligt er afdød — før noget andet om personer hentes.
  const status = await ny.getAll<{ id: number; levende: boolean | null }>(
    () => supabase.from('person').select('id,levende').order('id'));
  const ikkeFalse = status.filter((p) => p.levende !== false).length;
  if (ikkeFalse) throw new Error(`STOP: ${ikkeFalse} af ${status.length} personer har levende forskellig fra false`);
  const afdoede = new Set(status.map((p) => String(p.id)));
  if (!tal.kald) throw new Error('STOP: klienten går uden om vagten, så fejl kan ikke ses');
  tjekFejl();

  const model = await loadModel();
  tjekFejl();
  if (model.persons.some((p) => p.levende || !afdoede.has(p.id))) throw new Error('STOP: modellen har personer uden for levende=false');
  const udgaver = model.udgaver ?? [];
  const udgaveForPersonRaekke = model.udgaveForPersonRaekke ?? {};
  const hoved: Hoved = {
    slags: 'hoved', antalPersoner: model.persons.length, udgaver, udgaveForPersonRaekke, slaegtsnavn: model.slaegtsnavn ?? null,
    postMarkeringer: model.postMarkeringer, koordinatForPersonRaekke: model.koordinatForPersonRaekke,
  };
  const hentet = new Set<string>();
  if (existsSync(fil)) {
    const gl = laesData(fil);
    if (skrivJson(gl.hoved) !== skrivJson(hoved)) throw new Error('STOP: modellen har ændret sig siden første hentning');
    gl.poster.forEach((p) => hentet.add(p.id));
  } else skrivLinje(fil, hoved);

  const koe = model.persons.filter((p) => !hentet.has(p.id));
  console.log(`personer=${model.persons.length} levende_ikke_false=0 allerede_hentet=${hentet.size}`);
  let i = 0, faerdige = 0, stop: Error | null = null;
  const arbejder = async () => {
    while (!stop && i < koe.length) {
      const p = koe[i++];
      try {
        const members = personMemberIds(p.id, p as { mergedFrom?: [] });
        if (members.some((m) => !afdoede.has(m))) throw new Error(`STOP: medlem uden for levende=false (person ${p.id})`);
        const detail = await fetchPersonDetail(p.id, members, false, { udgaver, udgaveForPersonRaekke });
        tjekFejl();
        if (detail.factsError || !detail.faktaInput) throw new Error(`fakta mangler for person ${p.id}`);
        const { udgaver: _u, udgaveForPersonRaekke: _r, ...input } = detail.faktaInput;
        const uventet = Object.keys(input).filter((k) => !['rows', 'fritekstKilde', 'slukketEnighed', 'stedForFakta'].includes(k));
        if (uventet.length) throw new Error(`ukendte felter i faktaInput: ${uventet.join(',')}`);
        skrivLinje(fil, {
          id: p.id, members, sammenlagt: members.length > 1, koen: p.koen ?? null, foedtISlaegten: ny.foedtISlaegten(model, p.id),
          born: p.born ?? null, died: p.died ?? null, years: p.years ?? '', foedtTekst: p.foedtTekst ?? null,
          doedTekst: p.doedTekst ?? null, floruit: p.floruit ?? null, input,
        });
        if (++faerdige % 250 === 0) console.log(`hentet=${faerdige}/${koe.length}`);
      } catch (e) {
        stop ??= e as Error;
      }
    }
  };
  await Promise.all(Array.from({ length: MAKS_KALD }, arbejder));
  if (stop) throw stop;
  console.log(`hentet=${faerdige}/${koe.length} kald=${tal.kald} billedsigneringer_sprunget_over=${tal.signeringer} fejl=0`);
}

// ---- --data ----

type Core = Pick<typeof ny, 'byggUdgaveFakta' | 'fmtVisningsAar' | 'kortLivsdatoEllerAar' | 'livsdatoFelter' | 'erRelativDato'>;
type Linje = UdgaveFaktaVisning['linjer'][number];

const factIds = (l: Linje) => l.noegle.slice(l.noegle.indexOf(':') + 1).split('+');
const plus = (m: Record<string, number>, k: string, n = 1) => { m[k] = (m[k] ?? 0) + n; };

// En visning flad: hvad står der pr. faktum, og hvilke noter har det?
function flad(v: UdgaveFaktaVisning) {
  const linje = new Map<string, Linje>();
  const enig = new Set<string>(), stednote = new Set<string>(), skriver = new Map<string, string[]>(), kunI = new Map<string, string[]>();
  const andre = new Map<string, string>();
  const antal = { linjer: v.linjer.length, enig: 0, skriver: 0, sted: 0, kunI: v.kunI.length, kunIVaerdier: 0, ogsaaSom: 0, daempet: 0 };
  for (const l of v.linjer) {
    for (const id of factIds(l)) linje.set(id, l);
    antal.ogsaaSom += l.ogsaaSom?.length ?? 0;
    if (l.daempet) antal.daempet++;
    for (const a of l.andre) andre.set(a.assertionId, a.value);
    for (const n of l.noter) {
      antal[n.art === 'sted' ? 'sted' : n.art]++;
      for (const id of factIds(l)) {
        const k = `${id}|${n.udgave.sourceId}`;
        if (n.art === 'enig') enig.add(k);
        else if (n.art === 'sted') stednote.add(k);
        else skriver.set(k, n.vaerdier);
      }
    }
  }
  for (const k of v.kunI) {
    kunI.set(`${k.udgave.sourceId}|${k.faktatype}`, k.vaerdier);
    antal.kunIVaerdier += k.vaerdier.length;
  }
  return { linje, enig, stednote, skriver, kunI, andre, antal };
}

const MAANEDSORD = String.raw`(?:januar|februar|marts|april|maj|maji|mai|juni|juli|august|september|oktober|november|december|january|february|march|may|june|july|october|(?:janr|jan|febr|feb|mar|apr|jun|jul|aug|sept|sep|okt|oct|nov|dec|septbr|oktbr|octbr|novbr|decbr)\.?)(?![\p{L}])`;
const DAG_MAANED = new RegExp(String.raw`(?<![\d\p{L}])(\d{1,2})\.? ?(?:die |de )?${MAANEDSORD}`, 'giu');
const MAANED_AAR = new RegExp(String.raw`(?<![\p{L}])${MAANEDSORD},? ?\d{4}`, 'giu');
const KANONISK = /^(?:\d{1,2}\. )?(?:jan\.|feb\.|marts|april|maj|juni|juli|aug\.|sept\.|okt\.|nov\.|dec\.)(?![\p{L}])/u;
const AARSTAL_EFTER = /^,? ?\d{4}/u;

// Datoer med en genkendelig måned, der ikke står i Aarbogens korte form, med en formodet årsag (til optælling).
function ordrette(vist: string, faktatype: string): string[] {
  const fund: { start: number; slut: number; dag: boolean }[] = [];
  for (const m of vist.matchAll(DAG_MAANED)) fund.push({ start: m.index, slut: m.index + m[0].length, dag: true });
  for (const m of vist.matchAll(MAANED_AAR)) {
    if (!fund.some((f) => m.index >= f.start && m.index < f.slut)) fund.push({ start: m.index, slut: m.index + m[0].replace(/,? ?\d{4}$/u, '').length, dag: false });
  }
  return fund.flatMap((f) => {
    const tekst = vist.slice(f.start);
    const foer = vist.slice(0, f.start), efter = vist.slice(f.slut);
    const harAar = AARSTAL_EFTER.test(efter);
    if (KANONISK.test(tekst) && (f.dag || !/\d{1,2}\.? ?$/u.test(foer))) return [];
    const rest = efter.replace(AARSTAL_EFTER, '');
    if (['navn', 'tilnavn', 'fødenavn', 'overhoved'].includes(faktatype)) return ['navn/overhoved omskrives aldrig'];
    if (/^\s*[*†⚭]\s*[*†⚭]/u.test(vist)) return ['to livstegn'];
    if (/^\.? ?s\. ?[åamd]/iu.test(efter)) return ['relativ dato (s.å. m.fl.)'];
    if (/\d{1,2}\.? ?\([^)]*\) ?$/u.test(foer) || /^\.? ?\(/u.test(efter)) return ['to mulige dage eller måneder (parentes)'];
    if (/\d{4} ?\( ?$/u.test(foer)) return ['år først med parentes, inde i spænd eller længere tekst'];
    if (/^\s*(?:\?|\(\s*\?)/u.test(rest) || /\?\s*$/u.test(foer)) return ['»?« op ad datoen'];
    if (/[-–—]\s*$/u.test(foer) || /^\s*[-–—]/u.test(rest) || /\d\s*$/u.test(foer)) return ['spænd/tankestreg/tal op ad datoen'];
    if (/\/\s*$/u.test(foer) || /^\s*\//u.test(rest)) return ['skråstreg'];
    if (!harAar) return ['dag og måned uden årstal'];
    const ord = /\p{L}+\.?/u.exec(vist.slice(f.start, f.slut).replace(/^\d{1,2}\.? ?(?:die |de )?/iu, ''))?.[0] ?? '';
    if (ny.maanedNummer(ord) == null) return ['ukendt månedsform'];
    if (!f.dag) return ['måned + år i løbende tekst (efter reglen)'];
    if (/^,/u.test(efter)) return ['komma mellem måned og år'];
    if (/^\d{1,2}\.? ?(?:die |de )/iu.test(tekst)) return ['ordenstal med ord'];
    const d = /^(\d{1,2})\.? ?\p{L}+\.?,? ?(\d{4})/u.exec(tekst);
    if (d && !gyldigDag(Number(d[2]), ny.maanedNummer(ord)!, Number(d[1]))) return ['dag findes ikke i kalenderen'];
    return ['andet'];
  });
}

// Skrivemåden gemt bag et mønster: tal → D/ÅÅÅÅ, månedsord → klasse, øvrige ord → ORD (forbehold bevares).
function moenster(s: string): string {
  return s.replace(/\p{L}+\.?|\d+/gu, (t) => {
    if (/^\d+$/u.test(t)) return t.length === 4 ? 'ÅÅÅÅ' : t.length === 2 && t.startsWith('0') ? '0D' : t.length <= 2 ? 'D' : 'TAL';
    const ord = t.replace(/\.$/u, ''), punktum = t.endsWith('.') ? '.' : '';
    if (/^(o|ca|abt|circa|omkr|omkring|efter|eft|aft|før|bef|senest|tidligst)$/iu.test(ord)) return t;
    if (ny.maanedNummer(ord) == null) return 'ORD';
    const form = ord === ord.toUpperCase() ? 'MMM' : ord.length <= 4 && !/^(maj|juni|juli)$/iu.test(ord) ? 'mmm'
      : ord[0] === ord[0].toUpperCase() ? 'Måned' : 'måned';
    return form + punktum;
  });
}

// De ændrede stykker i en længere tekst (fælles ord springes over), med året efter.
function aendredeStykker(a: string, b: string): [string, string][] {
  const x = a.replace(/\s+/gu, ' ').trim().split(' '), y = b.split(' ');
  const l = Array.from({ length: x.length + 1 }, () => new Array<number>(y.length + 1).fill(0));
  for (let i = x.length - 1; i >= 0; i--) for (let j = y.length - 1; j >= 0; j--) {
    l[i][j] = x[i] === y[j] ? l[i + 1][j + 1] + 1 : Math.max(l[i + 1][j], l[i][j + 1]);
  }
  const spaend: [number, number, number, number][] = [];
  let i = 0, j = 0;
  while (i < x.length || j < y.length) {
    if (i < x.length && j < y.length && x[i] === y[j]) { i++; j++; continue; }
    const si = i, sj = j;
    while ((i < x.length || j < y.length) && !(i < x.length && j < y.length && x[i] === y[j])) {
      if (j >= y.length || (i < x.length && l[i + 1][j] >= l[i][j + 1])) i++;
      else j++;
    }
    const forrige = spaend[spaend.length - 1];
    // ét fælles ord imellem (det flyttede årstal) hører med til samme stykke
    if (forrige && si - forrige[1] <= 1) { forrige[1] = i; forrige[3] = j; }
    else spaend.push([si, i, sj, j]);
  }
  return spaend.map(([si, i, sj, j]) => {
    const hale = /^\d{4}/u.test(x[i] ?? '') ? ` ${x[i]}` : '';
    return [x.slice(si, i).join(' ') + hale, y.slice(sj, j).join(' ') + hale];
  });
}

async function maal(fil: string, foer: string, ud: string) {
  const gl = (await import(path.join(foer, 'packages/core/src/index.ts'))) as Core & { visDato?: unknown };
  const glFakta = (await import(path.join(foer, 'packages/core/src/personFacts.ts'))) as { factValue: (r: PublicPersonFactRow) => string };
  const glEd = (await import(path.join(foer, 'packages/core/src/editionFacts.ts'))) as { relativeDatoer: typeof relativeDatoer };
  if (gl.visDato) throw new Error('--foer er ikke koden før grenen (den har visDato)');
  mkdirSync(ud, { recursive: true });
  const { hoved, poster } = laesData(fil);
  if (poster.length !== hoved.antalPersoner || new Set(poster.map((p) => p.id)).size !== poster.length) {
    throw new Error(`datafilen er ikke komplet: ${poster.length}/${hoved.antalPersoner}`);
  }
  const skriv = (navn: string, v: unknown) => writeFileSync(path.join(ud, navn), typeof v === 'string' ? v : JSON.stringify(v, null, 1), { mode: 0o600 });

  const afvigelser: Record<string, unknown>[] = [];
  const forskelle: Record<string, unknown>[] = [];
  const foer_: Record<string, number> = {}, efter_: Record<string, number> = {};
  const taeller: Record<string, number> = {};
  const idSaet: Record<string, Set<string>> = {};
  // hver ting tælles én gang pr. (person, faktum …), ikke én gang pr. visning
  const set = (k: string, id: string) => (idSaet[k] ??= new Set()).add(id);

  const paastande = new Map<string, {
    person: string; factId: string; faktatype: string; kilde: string; vist: string; synlig?: 'ordret' | 'opløst' | 'ikke vist';
  }>();
  let basisAfvig = 0;

  for (const p of poster) {
    const input = {
      ...p.input, udgaver: hoved.udgaver, udgaveForPersonRaekke: hoved.udgaveForPersonRaekke, slaegtsnavn: hoved.slaegtsnavn,
      postMarkeringer: hoved.postMarkeringer, koordinatForPersonRaekke: hoved.koordinatForPersonRaekke,
      koen: p.koen, foedtISlaegten: p.foedtISlaegten,
    } as UdgaveFaktaInput;

    // ---- A. kilde → vist pr. påstand ----
    for (const r of input.rows) {
      if (FAKTA_UDELADT.includes(r.faktatype)) continue;
      const kilde = factValue(r, undefined, 'kilde'), vist = factValue(r);
      // »før«-koden skal give præcis kildeformen, ellers er sammenligningsgrundlaget forkert
      if (glFakta.factValue(r) !== kilde) basisAfvig++;
      paastande.set(String(r.assertion_id), {
        person: p.id, factId: String(r.fact_id), faktatype: r.faktatype, kilde, vist,
      });
    }

    // ---- B. leveårslinjen ----
    const aarDele = (c: Core) => (p.sammenlagt
      ? [c.kortLivsdatoEllerAar(p.foedtTekst, p.born), c.kortLivsdatoEllerAar(p.doedTekst, p.died), p.floruit]
      : [p.foedtTekst, p.doedTekst, p.floruit]) as (string | null)[];
    const linjeAf = (c: Core) => { const [f, d, fl] = aarDele(c); return c.fmtVisningsAar(f, d, fl); };
    const glLinje = linjeAf(gl), nyLinje = linjeAf(ny);
    if (nyLinje !== p.years) set('leveår: genskabt linje afviger fra appens', p.id);
    set('leveår: personer', p.id);
    if (glLinje !== nyLinje) {
      set('leveår: ændrede linjer', p.id);
      if (p.sammenlagt) set('leveår: ændrede, sammenlagte', p.id);
      let dele = 0;
      (['født', 'død', 'floruit'] as const).forEach((navn, i) => {
        const vis = (c: Core) => {
          const d = aarDele(c)[i];
          if (i === 2) { const [f, dd] = aarDele(c); return f || dd ? '' : c.fmtVisningsAar(null, null, d).replace(/^Nævnes /u, ''); }
          return c.fmtVisningsAar(i === 0 ? d : null, i === 1 ? d : null, null).replace(/^[*†] /u, '');
        };
        const a = vis(gl), b = vis(ny);
        if (a === b) return;
        dele++;
        const kilde = [p.foedtTekst ?? (p.born == null ? '' : String(p.born)), p.doedTekst ?? (p.died == null ? '' : String(p.died)), p.floruit ?? ''][i];
        const fejl = tjekVist(kilde, b, { kunAarOgForbehold: p.sammenlagt });
        if (fejl.length) afvigelser.push({ art: 'leveår', person: p.id, del: navn, sammenlagt: p.sammenlagt, fejl, kilde, foer: a, efter: b });
        forskelle.push({ art: 'leveår', person: p.id, del: navn, sammenlagt: p.sammenlagt, kilde, foer: a, efter: b });
        if (p.sammenlagt) {
          if (kilde.includes('?') && !b.includes('?')) set('leveår: »?« falder bort i kort form (info)', p.id);
          // b. to forbeholdsord foran årstallet, hvor det ene falder bort
          const foran = kilde.slice(0, /\d{3,4}/u.exec(kilde)?.index ?? 0);
          const ord = foran.match(/(?<![\p{L}])(o\.|ca\.?|omkr\.?|omkring|circa|abt\.?|aft\.?|bef\.?|eft\.?|efter|før|senest|tidligst|formentlig|vist ?nok|antagelig|kort|henved|var †|var død)(?![\p{L}])/giu) ?? [];
          if (ord.length >= 2) { set('b: to forbehold foran årstallet, ændret kort leveår', p.id); forskelle.push({ art: 'b', person: p.id, del: navn, kilde, foer: a, efter: b }); }
        }
      });
      if (!dele) afvigelser.push({ art: 'leveår', person: p.id, fejl: ['linjen ændret, men ingen del'], foer: glLinje, efter: nyLinje });
    }
    const liv = (c: Core) => { const f = c.livsdatoFelter(p.foedtTekst, p.doedTekst); return JSON.stringify([f.born, f.died, f.foedtSpaend, f.doedSpaend]); };
    if (liv(gl) !== liv(ny)) set('info: årstal/spænd i modellen ændret (relativ dødsdato)', p.id);

    // ---- C. visningerne ----
    const paaSiden = new Set<string>(); // alt, personens visninger viser efter ændringen
    const flereOmtaler = hoved.udgaver.some((u) => new Set(input.rows.map((r) => String(r.person_id))
      .filter((pid) => hoved.udgaveForPersonRaekke[pid] === u.sourceId)).size > 1);
    for (const valgt of [...hoved.udgaver.map((u) => u.sourceId), null]) {
      plus(taeller, 'visninger');
      const nyVisning = ny.byggUdgaveFakta(input, valgt);
      for (const l of nyVisning.linjer) {
        for (const v of [l.vaerdi, l.bogensNavn?.vaerdi, ...l.andre.map((x) => x.value), ...(l.ogsaaSom ?? []).map((o) => o.vaerdi),
          ...l.noter.flatMap((n) => (n.art === 'skriver' ? n.vaerdier : []))]) if (v) paaSiden.add(v);
      }
      for (const k of nyVisning.kunI) k.vaerdier.forEach((v) => paaSiden.add(v));
      const a = flad(gl.byggUdgaveFakta(input, valgt)), b = flad(nyVisning);
      for (const [k, v] of Object.entries(a.antal)) plus(foer_, k, v);
      for (const [k, v] of Object.entries(b.antal)) plus(efter_, k, v);
      const meld = (art: string, noegle: string, mere?: Record<string, unknown>) => {
        set(art, `${p.id}|${noegle}`);
        forskelle.push({ art, person: p.id, udgave: valgt, noegle, ...mere });
      };
      const vaerdier = (f: typeof a, id: string) => ({ vaerdi: f.linje.get(id)?.vaerdi, linje: f.linje.get(id)?.noegle });
      for (const id of a.linje.keys()) if (!b.linje.has(id)) meld('faktum forsvundet fra linjerne', id, vaerdier(a, id));
      for (const id of b.linje.keys()) if (!a.linje.has(id)) meld('faktum nyt på linjerne', id, vaerdier(b, id));
      const grupper = (f: typeof a) => new Set([...f.linje.values()].map((l) => l.noegle));
      for (const g of grupper(a)) {
        const nye = new Set(factIds({ noegle: g } as Linje).flatMap((id) => (b.linje.has(id) ? [b.linje.get(id)!.noegle] : [])));
        if (nye.size > 1) meld('linje delt i flere (ny linje)', g);
      }
      for (const g of grupper(b)) {
        const gamle = new Set(factIds({ noegle: g } as Linje).flatMap((id) => (a.linje.has(id) ? [a.linje.get(id)!.noegle] : [])));
        if (gamle.size > 1) meld('linjer lagt sammen', g, { foer: [...gamle], vaerdi: factIds({ noegle: g } as Linje).map((id) => a.linje.get(id)?.vaerdi) });
      }
      for (const k of a.enig) if (!b.enig.has(k)) {
        meld(b.stednote.has(k) ? '✓ blevet til stednote' : '✓ mistet', k, { ...vaerdier(a, k.split('|')[0]), efter: b.linje.get(k.split('|')[0])?.vaerdi });
        if (!b.stednote.has(k) && flereOmtaler) set('a: ✓ mistet hos person med flere omtaler i samme udgave', `${p.id}|${k}`);
      }
      for (const k of b.enig) if (!a.enig.has(k)) meld('✓ nyt', k, { ...vaerdier(b, k.split('|')[0]) });
      for (const [k, v] of b.skriver) {
        const g = a.skriver.get(k);
        if (!g) meld('»skriver« ny', k, { efter: v });
        else if (v.length > g.length) meld('»skriver« med flere værdier', k, { foer: g, efter: v });
      }
      for (const [k, v] of a.skriver) if (!b.skriver.has(k)) meld('»skriver« væk', k, { foer: v });
      for (const [k, v] of b.kunI) if (v.length > (a.kunI.get(k)?.length ?? 0)) meld('»Kun i« ny', k, { efter: v });
      for (const [k, v] of a.kunI) if (v.length > (b.kunI.get(k)?.length ?? 0)) meld('»Kun i« væk', k, { foer: v });
      // værdierne i »Kun i …«, »skriver« og andre udsagn: samme plads før og efter skal sige det samme (ingen ombytning)
      const par = (hvor: string, k: string, x: string[] | undefined, y: string[]) => {
        if (!x || x.length !== y.length) return;
        x.forEach((v, i) => {
          if (v === y[i] || gl.erRelativDato(v) !== ny.erRelativDato(y[i])) return;
          plus(taeller, 'viste værdipar tjekket');
          const fejl = tjekVist(v, y[i]);
          if (fejl.length) afvigelser.push({ art: 'linje', hvor, person: p.id, udgave: valgt, noegle: k, fejl, foer: v, efter: y[i] });
        });
      };
      for (const [k, v] of b.kunI) par('»Kun i«', k, a.kunI.get(k), v);
      for (const [k, v] of b.skriver) par('»skriver«', k, a.skriver.get(k), v);
      for (const [k, v] of b.andre) par('andet udsagn', k, a.andre.has(k) ? [a.andre.get(k)!] : undefined, [v]);
      for (const k of b.andre.keys()) if (!a.andre.has(k)) meld('andet udsagn nyt', k);
      for (const k of a.andre.keys()) if (!b.andre.has(k)) meld('andet udsagn væk', k);
      for (const k of b.stednote) if (!a.stednote.has(k)) meld('stednote ny', k);
      for (const k of a.stednote) if (!b.stednote.has(k)) meld('stednote væk', k);
      for (const [id, l] of a.linje) {
        const m = b.linje.get(id);
        if (!m) continue;
        if (l.sted && !m.sted) meld('d: linje viste et sted, men gør ikke efter', id, { foer: [l.vaerdi, l.sted], efter: m.vaerdi });
        else if (!l.sted && m.sted) meld('sted nyt på linje', id, { efter: [m.vaerdi, m.sted] });
        else if (l.sted !== m.sted) meld('sted ændret på linje', id, { foer: l.sted, efter: m.sted });
        const fast = (x: Linje) => JSON.stringify([x.omstridt, x.fornavne, x.bogensNavn?.vaerdi, x.valgtNavn?.vaerdi, !!x.daempet]);
        if (fast(l) !== fast(m)) meld('navn/omstridt/dæmpet ændret', id);
        // linjens viste værdi (også opløste relative datoer), når linjen samler de samme fakta før og efter
        if (l.noegle === m.noegle && l.vaerdi !== m.vaerdi && gl.erRelativDato(l.vaerdi) === ny.erRelativDato(m.vaerdi)) {
          plus(taeller, 'viste værdipar tjekket');
          const fejl = tjekVist(l.vaerdi, m.vaerdi);
          if (fejl.length) afvigelser.push({ art: 'linje', person: p.id, udgave: valgt, noegle: l.noegle, fejl, foer: l.vaerdi, efter: m.vaerdi });
        }
      }
      // ---- D. relative datoer i andre udsagn ----
      for (const [k, v] of a.andre) {
        const w = b.andre.get(k);
        if (w != null && gl.erRelativDato(v) !== ny.erRelativDato(w)) {
          set(gl.erRelativDato(v) ? 'relativ: ny opløst' : 'relativ: ikke længere opløst', `${p.id}|påstand ${k}`);
          forskelle.push({ art: 'relativ (andet udsagn)', person: p.id, assertionId: k, foer: v, efter: w });
        }
      }
    }

    // ---- D. relative datoer pr. faktum ----
    const glRel = new Map(glEd.relativeDatoer(input).map((r) => [r.factId, r]));
    const nyRel = new Map(relativeDatoer(input).map((r) => [r.factId, r]));
    for (const s of paastande.values()) {
      if (s.person !== p.id) continue;
      s.synlig = paaSiden.has(s.vist) ? 'ordret' : nyRel.get(s.factId)?.oploest ? 'opløst' : 'ikke vist';
    }
    // opløste relative datoer, som stadig bærer en dato uden for den korte form
    for (const r of nyRel.values()) if (r.oploest && paaSiden.has(r.vist)) {
      for (const aarsag of ordrette(r.vist, r.faktatype)) set(`e: opløst relativ dato, stadig ordret (${aarsag})`, `${p.id}|${r.factId}`);
    }
    for (const factId of new Set([...glRel.keys(), ...nyRel.keys()])) {
      const a = glRel.get(factId), b = nyRel.get(factId);
      if (a?.oploest) plus(taeller, 'relative opløste før');
      if (b?.oploest) plus(taeller, 'relative opløste efter');
      if (!a !== !b) set('relativ: faktum kun i den ene udgave af koden', `${p.id}|${factId}`);
      if (!!a?.oploest === !!b?.oploest) continue;
      const nyOpl = !!b?.oploest;
      // tilsigtet, når referencen er en parentesdato (ny opløst) eller bærer ABT/AFT/BEF (ikke længere opløst)
      const ref = (nyOpl ? b?.reference : a?.reference) ?? '';
      const raaRef = input.rows.filter((r) => String(r.person_id) === String(input.rows.find((x) => String(x.fact_id) === factId)?.person_id)
        && r.faktatype === (a?.faktatype === 'dåb' || b?.faktatype === 'dåb' ? 'fødsel' : 'død')).map((r) => `${r.vaerdi_tekst ?? ''} | ${r.date_raw ?? ''}`);
      const forklaret = nyOpl ? raaRef.some((s) => /\d{4} ?\(/u.test(s)) : raaRef.some((s) => /(?<![\p{L}])(ABT|AFT|BEF)(?![\p{L}])/iu.test(s));
      set(nyOpl ? 'relativ: ny opløst' : 'relativ: ikke længere opløst', `${p.id}|${factId}`);
      set(forklaret ? `relativ: forklaret (${nyOpl ? 'parentesdato' : 'ABT/AFT/BEF'})` : 'relativ: UFORKLARET', `${p.id}|${factId}`);
      forskelle.push({ art: 'relativ', person: p.id, factId, nyOpl, forklaret, referenceFoer: a?.reference, referenceEfter: b?.reference, raaRef, ref, foer: a?.vist, efter: b?.vist });
    }
  }

  // ---- A (opsummering), c og e over påstandene ----
  let aendret = 0, afvigende = 0, linjeskift = 0, kunMellemrum = 0;
  const former = new Map<string, { antal: number; eks: [string, string]; personer: Set<string> }>();
  const tvivl: string[] = [];
  const aarsager: Record<string, { antal: number; paastande: Set<string>; eks: string[] }> = {};
  const toDatoer: { person: string; assertionId: string; kilde: string; vist: string }[] = [];
  const ikkeVist: Record<string, number> = {};
  const andenTekst = { udeladt: 0, aendret: [] as string[] };
  for (const [assertionId, s] of paastande) {
    // c og e tæller kun det, der står sådan på siden: en relativ dato kan være opløst og dermed skrevet i kort form
    for (const aarsag of s.synlig === 'ordret' ? ordrette(s.vist, s.faktatype) : []) {
      const x = (aarsager[aarsag] ??= { antal: 0, paastande: new Set(), eks: [] });
      x.antal++;
      x.paastande.add(assertionId);
      if (x.eks.length < 15 && !x.eks.includes(s.vist)) x.eks.push(s.vist);
    }
    if (s.synlig !== 'ordret' && ordrette(s.vist, s.faktatype).length) plus(ikkeVist, s.synlig!, ordrette(s.vist, s.faktatype).length);
    if (s.kilde === s.vist) continue;
    aendret++;
    const ko = andreOrdOgTegn(s.kilde), vo = andreOrdOgTegn(s.vist);
    if (ko.join(' ') !== vo.join(' ')) {
      // en delfølge = ord fra et udeladt, gentaget datofelt; alt andet er en ændring af teksten
      let n = 0;
      for (const t of ko) if (t === vo[n]) n++;
      if (n === vo.length) andenTekst.udeladt++;
      else andenTekst.aendret.push(assertionId);
    }
    // linjeskift og dobbelte mellemrum samles; tælles for sig, så de ikke fylder i mønstrene
    const glat = s.kilde.replace(/\s+/gu, ' ').trim();
    if (glat !== s.kilde) linjeskift++;
    if (glat === s.vist) kunMellemrum++;
    const fejl = tjekVist(s.kilde, s.vist);
    if (fejl.length) {
      afvigende++;
      afvigelser.push({ art: 'påstand', person: s.person, factId: s.factId, assertionId, faktatype: s.faktatype, fejl, kilde: s.kilde, vist: s.vist });
    }
    // c. to datoer med dag, hvor kun den ene står i den korte form
    const medDag = [...s.vist.matchAll(DAG_MAANED)].map((m) => KANONISK.test(s.vist.slice(m.index)));
    // også »3 og 4. maj«: to dage, hvor kun den sidste står i den korte form
    const parvis = /(?<![\d.])\d{1,2} (?:og|eller|el\.) \d{1,2}\. (?:jan\.|feb\.|marts|april|maj|juni|juli|aug\.|sept\.|okt\.|nov\.|dec\.)/u;
    if (s.synlig === 'ordret' && ((medDag.includes(true) && medDag.includes(false)) || (s.kilde !== s.vist && parvis.test(s.vist)))) {
      toDatoer.push({ person: s.person, assertionId, kilde: s.kilde, vist: s.vist });
    }
    if (glat === s.vist) continue;
    const kort = glat.length <= 40;
    for (const [a, b] of kort ? [[glat, s.vist] as [string, string]] : aendredeStykker(glat, s.vist)) {
      const k = `${kort ? '' : 'i tekst: '}${moenster(a)} → ${moenster(b)}`;
      const x = former.get(k) ?? former.set(k, { antal: 0, eks: [a, b], personer: new Set() }).get(k)!;
      x.antal++;
      x.personer.add(s.person);
    }
    if (/[?/]|\d\s*[-–—]|[-–—]\s*\d/u.test(s.kilde) || (s.kilde.match(/\d{4}/gu)?.length ?? 0) > 1) {
      tvivl.push(`- person ${s.person}, fact ${s.factId}: \`${s.kilde}\` → \`${s.vist}\``);
    }
  }

  // ---- stdout og filer ----
  const ud_ = [...former.entries()].sort((a, b) => b[1].antal - a[1].antal);
  const celle = (t: string) => t.replace(/\|/gu, '\\|').replace(/\n/gu, ' ');
  skriv('oversigt.md', [
    '# Ensartede datoer: kilde → vist', '', 'Bærer prod-værdier. Må ikke lægges i repoet.', '',
    `Påstande tjekket: ${paastande.size} · ændret: ${aendret} · afvigende: ${afvigende}`, '',
    '## Hyppigste former', '', '| Antal | Mønster | Eksempel: kilde | vist |', '|---|---|---|---|',
    ...ud_.filter(([, x]) => x.antal > 3).map(([k, x]) => `| ${x.antal} | ${celle(k)} | ${celle(x.eks[0])} | ${celle(x.eks[1])} |`), '',
    '## Sjældne former (højst 3 forekomster)', '', '| Antal | Mønster | Eksempel: kilde | vist | personer |', '|---|---|---|---|---|',
    ...ud_.filter(([, x]) => x.antal <= 3).map(([k, x]) => `| ${x.antal} | ${celle(k)} | ${celle(x.eks[0])} | ${celle(x.eks[1])} | ${[...x.personer].join(', ')} |`), '',
    '## Ændrede værdier med spørgsmålstegn, skråstreg, tankestreg eller to årstal', '', ...tvivl, '',
    '## c. To datoer, hvor kun den ene blev omskrevet', '',
    ...toDatoer.map((t) => `- person ${t.person}: \`${t.kilde}\` → \`${t.vist}\``), '',
    '## e. Datoer med genkendelig måned, der stadig står ordret', '',
    ...Object.entries(aarsager).sort((a, b) => b[1].antal - a[1].antal)
      .flatMap(([k, x]) => [`### ${k}: ${x.antal} (${x.paastande.size} påstande)`, '', ...x.eks.map((e) => `- \`${e}\``), '']),
  ].join('\n'));
  skriv('afvigelser.json', afvigelser);
  skriv('forskelle.json', forskelle);
  skriv('to-datoer.json', toDatoer);

  console.log(`personer=${poster.length} sammenlagte=${poster.filter((p) => p.sammenlagt).length} visninger=${taeller.visninger}`);
  console.log(`paastande_tjekket=${paastande.size} aendret=${aendret} afvigende=${afvigende} foer_kode_afviger_fra_kildeform=${basisAfvig} moenstre=${former.size}`);
  console.log(`heraf kun mellemrum/linjeskift=${kunMellemrum}; ændrede med linjeskift eller dobbelt mellemrum i kilden=${linjeskift}`);
  console.log(`afvigelser_i_alt=${afvigelser.length} (påstand ${afvigelser.filter((a) => a.art === 'påstand').length}, leveår ${afvigelser.filter((a) => a.art === 'leveår').length}, linje ${afvigelser.filter((a) => a.art === 'linje').length})`);
  console.log(`viste værdipar (linjer, »Kun i«, »skriver«, andre udsagn) tjekket=${taeller['viste værdipar tjekket'] ?? 0}`);
  console.log(`tekst uden for datoen (ord, skråstreg, streger): ændret=${andenTekst.aendret.length} ${andenTekst.aendret.join(' ')}, kun udeladte ord=${andenTekst.udeladt}`);
  for (const k of Object.keys(foer_)) console.log(`${k}: før=${foer_[k]} efter=${efter_[k]}`);
  console.log(`relative opløste (fakta): før=${taeller['relative opløste før'] ?? 0} efter=${taeller['relative opløste efter'] ?? 0}`);
  const faste = [
    '✓ mistet', '✓ blevet til stednote', '✓ nyt', 'faktum forsvundet fra linjerne', 'faktum nyt på linjerne', 'linje delt i flere (ny linje)',
    'linjer lagt sammen', '»skriver« ny', '»skriver« med flere værdier', '»skriver« væk', '»Kun i« ny', '»Kun i« væk', 'andet udsagn nyt',
    'andet udsagn væk', 'navn/omstridt/dæmpet ændret', 'a: ✓ mistet hos person med flere omtaler i samme udgave',
    'b: to forbehold foran årstallet, ændret kort leveår', 'd: linje viste et sted, men gør ikke efter', 'relativ: ny opløst',
    'relativ: ikke længere opløst', 'relativ: UFORKLARET', 'leveår: genskabt linje afviger fra appens', 'leveår: ændrede linjer',
  ];
  for (const k of [...faste, ...Object.keys(idSaet).filter((x) => !faste.includes(x))]) {
    const ids = [...(idSaet[k] ?? [])];
    const vis = k.startsWith('leveår') || ids.length > 40 ? '' : ` ids=${ids.join(' ')}`;
    console.log(`${k}: ${ids.length}${ids.length ? vis : ''}`);
  }
  console.log(`c: to datoer, kun den ene omskrevet: ${toDatoer.length} (personer ${toDatoer.map((t) => t.person).join(' ')})`);
  console.log(`e: ordrette datoer med genkendelig måned, i alt ${Object.values(aarsager).reduce((n, x) => n + x.antal, 0)}`);
  console.log(`e: ordret form i en påstand, men ikke sådan på siden: ${JSON.stringify(ikkeVist)}`);
  for (const [k, x] of Object.entries(aarsager).sort((a, b) => b[1].antal - a[1].antal)) console.log(`  ${k}: ${x.antal} (${x.paastande.size} påstande)`);
  if (afvigelser.length) process.exitCode = 1;
}

const argv = process.argv.slice(2);
const arg = (n: string) => { const i = argv.indexOf(n); return i >= 0 ? argv[i + 1] : undefined; };
if (argv.includes('--hent') || argv.includes('--data')) {
  const koer = argv.includes('--hent')
    ? () => hent(udenForRepo(arg('--hent'), '--hent'), argv.includes('--genoptag'))
    : () => maal(udenForRepo(arg('--data'), '--data'), udenForRepo(arg('--foer'), '--foer'), udenForRepo(arg('--ud'), '--ud'));
  // kun fejlteksten: et råt fejlobjekt kan bære adressen eller værdier
  koer().then(() => process.exit(process.exitCode ?? 0), (e: unknown) => { console.error(`FEJL: ${(e as Error).message}`); process.exit(1); });
}
