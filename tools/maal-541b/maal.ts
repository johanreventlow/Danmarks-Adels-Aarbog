// #541 rest (plan 2026-12-01-henvisningsposter.md, Task 3 Step 5): før/efter-tabel for reglen »henvisnings- og fejlposter
// foldes under hovedopslaget« med den rigtige core-kode — ingen genimplementering af visningsreglen.
//
//   npx tsx tools/maal-541b/maal.ts --input <sti>.json --out <sti uden for repo'et>.md
//
// Ingen database- eller netværksadgang: rækkerne hentes af kalderen (som anon: public_person_facts og koordinaterne) og
// gives som JSON i formen `Indgang` nedenfor; markeringerne lægges ind i hukommelsen. For hver gruppe × udgave køres
// byggUdgaveFakta uden og med `postMarkeringer`/`koordinatForPersonRaekke`. Tabellen bærer værdier og skrives kun til
// --out, som skal ligge uden for repo'et (repo'et er offentligt). Stdout bærer kun tal.
//
// Eksempel med opdigtede rækker: npx tsx tools/maal-541b/maal.ts --input tools/maal-541b/eksempel.json --out <scratchpad>/541b.md
import { readFileSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import {
  FAKTA_UDELADT,
  byggUdgaveFakta,
  ogsaaSomTekst,
  type Koordinat,
  type PostMarkering,
  type PublicPersonFactRow,
  type Udgave,
  type UdgaveFaktaInput,
  type UdgaveFaktaLinje,
  type UdgaveFaktaVisning,
} from '../../packages/core/src/index';

type Gruppe = {
  navn: string;
  koen: string | null;
  rows: PublicPersonFactRow[];
  udgaveForPersonRaekke: Record<string, string>;
  koordinatForPersonRaekke: Record<string, Koordinat>;
  fritekstKilde: Record<string, string[]>;
  slaegtsnavn: string | null;
};
type Indgang = { udgaver: Udgave[]; postMarkeringer: PostMarkering[]; grupper: Gruppe[] };

const REPO = path.resolve(__dirname, '..', '..');
const argv = process.argv.slice(2);
const arg = (navn: string) => {
  const i = argv.indexOf(navn);
  return i >= 0 ? argv[i + 1] : undefined;
};
const inputSti = arg('--input');
const outSti = arg('--out');
if (!inputSti) throw new Error('--input <sti til JSON> mangler');
if (!outSti) throw new Error('--out <sti uden for repo> mangler');
const outAbs = path.resolve(outSti);
if (outAbs === REPO || outAbs.startsWith(REPO + path.sep)) throw new Error('--out må ikke ligge i repo\'et (tabellen bærer værdier)');

const ind = JSON.parse(readFileSync(path.resolve(inputSti), 'utf8')) as Indgang;

// Markdown-celle: | og linjeskift ødelægger tabellen
const celle = (s: string) => s.replace(/\|/g, '\\|').replace(/\r?\n/g, ' ');
const linjeTekst = (l: UdgaveFaktaLinje) => {
  if (l.daempet) return `(dæmpet linje) ${l.vaerdi}`;
  const v = l.vaerdi === '' ? `— [${l.andre.map((a) => a.value).join(' / ')}]` : l.vaerdi;
  const noter = l.noter.filter((n) => n.art !== 'sted' /* #731: værdien er ens */).map((n) => (n.art === 'enig' ? `✓ ${n.udgave.label}` : `${n.udgave.label} skriver: ${n.vaerdier.join('; ')}`));
  return [v, ...(l.omstridt ? ['omstridt'] : []), ...noter].join(' · ');
};
const typer = (a: UdgaveFaktaVisning, b: UdgaveFaktaVisning) => {
  const ud: string[] = [];
  for (const l of [...a.linjer, ...b.linjer]) if (!ud.includes(l.faktatype)) ud.push(l.faktatype);
  return ud;
};
const kunITekst = (v: UdgaveFaktaVisning, t: string) =>
  v.kunI.filter((k) => k.faktatype === t).map((k) => `Kun i ${k.udgave.label}: ${k.vaerdier.join('; ')}`);

// Klassifikationen gentages her kun som oversigt til læseren (acceptkriteriet: præcis de 12 oversigtsrækker); selve
// visningen kommer fra core. Regel: koordinat `legacy_external_id`, og præcis én af gruppens rækker i udgaven har en
// `placement`. Markeret: begge ender blandt gruppens rækker i samme udgave.
function klassifikation(g: Gruppe, u: Udgave) {
  const pids = [...new Set(g.rows.map((r) => String(r.person_id)))].filter((p) => g.udgaveForPersonRaekke[p] === u.sourceId);
  const herkomst = (p: string) => (g.koordinatForPersonRaekke[p]?.sourceId === u.sourceId ? g.koordinatForPersonRaekke[p].provenance : null);
  const placements = pids.filter((p) => herkomst(p) === 'placement');
  const oversigt = placements.length === 1 ? pids.filter((p) => herkomst(p) === 'legacy_external_id') : [];
  const markeret = ind.postMarkeringer.filter((m) => pids.includes(m.fra) && pids.includes(m.til));
  return { pids, placements, oversigt, markeret };
}

const md: string[] = [
  '# #541 rest: før/efter for henvisnings- og fejlposter',
  '',
  'Før = uden `postMarkeringer`/`koordinatForPersonRaekke`; efter = med. Kun typer, hvor visningen ændres, står i',
  'tabellen. Dæmpede noter er gengivet med `ogsaaSomTekst` og gruppens køn.',
  '',
];
let grupperAendret = 0, raekkerAendret = 0, noter = 0, daempede = 0, udeladtGenoplivet = 0, oversigtsRaekker = 0, markeringer = 0;

for (const g of ind.grupper) {
  const basis: UdgaveFaktaInput = {
    rows: g.rows, udgaver: ind.udgaver, udgaveForPersonRaekke: g.udgaveForPersonRaekke, fritekstKilde: g.fritekstKilde,
    slaegtsnavn: g.slaegtsnavn, koen: g.koen,
  };
  const efterInput: UdgaveFaktaInput = { ...basis, postMarkeringer: ind.postMarkeringer, koordinatForPersonRaekke: g.koordinatForPersonRaekke };
  md.push(`## ${celle(g.navn)}`, '');
  let gruppeAendret = false;
  for (const u of ind.udgaver) {
    const k = klassifikation(g, u);
    if (!k.pids.length) continue;
    oversigtsRaekker += k.oversigt.length;
    markeringer += k.markeret.length;
    md.push(`### ${celle(u.label)}`, '',
      `Rækker i udgaven: ${k.pids.join(', ')} · placement: ${k.placements.join(', ') || '–'} · oversigt: ${k.oversigt.join(', ') || '–'}`
        + ` · markeret: ${k.markeret.map((m) => `${m.fra} → ${m.til} (${m.rolle})`).join(', ') || '–'}`, '');
    const foer = byggUdgaveFakta(basis, u.sourceId);
    const efter = byggUdgaveFakta(efterInput, u.sourceId);
    const tabel: string[] = ['| faktatype | før | efter | dæmpede noter |', '|---|---|---|---|'];
    for (const t of typer(foer, efter)) {
      const lf = foer.linjer.filter((l) => l.faktatype === t);
      const le = efter.linjer.filter((l) => l.faktatype === t);
      const f = [...lf.map(linjeTekst), ...kunITekst(foer, t)];
      const e = [...le.map(linjeTekst), ...kunITekst(efter, t)];
      const d = le.flatMap((l) => [...(l.ogsaaSom ?? []), ...(l.daempet ? [l.daempet] : [])]).map((o) => ogsaaSomTekst(o, g.koen));
      noter += le.reduce((n, l) => n + (l.ogsaaSom?.length ?? 0), 0);
      daempede += le.filter((l) => l.daempet).length;
      if (FAKTA_UDELADT.includes(t) && le.some((l) => l.daempet)) udeladtGenoplivet++;
      if (JSON.stringify(f) === JSON.stringify(e) && !d.length) continue;
      tabel.push(`| ${celle(t)} | ${celle(f.join('<br>') || '–')} | ${celle(e.join('<br>') || '–')} | ${celle(d.join('<br>') || '–')} |`);
      raekkerAendret++;
      gruppeAendret = true;
    }
    // »Kun i …« for typer uden linjer i nogen af visningerne
    for (const t of new Set([...foer.kunI, ...efter.kunI].map((x) => x.faktatype))) {
      if (typer(foer, efter).includes(t)) continue;
      const f = kunITekst(foer, t), e = kunITekst(efter, t);
      if (JSON.stringify(f) === JSON.stringify(e)) continue;
      tabel.push(`| ${celle(t)} | ${celle(f.join('<br>') || '–')} | ${celle(e.join('<br>') || '–')} | – |`);
      raekkerAendret++;
      gruppeAendret = true;
    }
    md.push(...(tabel.length > 2 ? tabel : ['Ingen ændring.']), '');
  }
  if (gruppeAendret) grupperAendret++;
}

writeFileSync(outAbs, md.join('\n') + '\n');
// stdout: kun tal
console.log(`grupper=${ind.grupper.length} udgaver=${ind.udgaver.length} grupper_aendret=${grupperAendret} tabelraekker=${raekkerAendret}`
  + ` ogsaaSom=${noter} daempede_linjer=${daempede} oversigtsraekker=${oversigtsRaekker} markeringer_i_grupper=${markeringer}`
  + ` udeladt_genoplivet=${udeladtGenoplivet}`);
