import { readFileSync, writeFileSync, chmodSync } from 'node:fs';
import { personaFrames, personFrames, udenAarstal, type MatchPayload, type PersonaExportRow } from './frames';
import { rankCandidates, runConfig, parseControlMargin, GENERATOR_VERSION } from './rank';
import { clusterMap } from './family';
import { calibrate } from './calibrate';
import { koerGate, type GateInput } from './klynge';

function arg(name: string, required = true): string | undefined {
  const i = process.argv.indexOf(`--${name}`);
  const v = i >= 0 ? process.argv[i + 1] : undefined;
  if (required && !v) { console.error(`mangler --${name}`); process.exit(2); }
  return v;
}

const cmd = process.argv[2];
if (cmd !== 'generate' && cmd !== 'calibrate' && cmd !== 'import-gate') {
  console.error('brug: cli.ts generate|calibrate|import-gate …'); process.exit(2);
}

// 7b L1b Task 5: klyngning + kandidatgate for en import (kandidatgate_eksport.sql → denne kommando → kandidatgate.py).
// Tærsklerne er parametre (standard 0,5 / 0,7; endelige værdier måles og låses i profilen).
if (cmd === 'import-gate') {
  // input_spec/input_sha256 er serverens RENE kandidatinput (red_identity_candidate_input), som registreringen binder
  // (red_record_identity_candidates genberegner det: ellers INPUT_DRIFT). gate_input_sha256 hasher det udvidede input.
  const exp = JSON.parse(readFileSync(arg('input')!, 'utf8')) as {
    source_id?: number; input_spec?: unknown; input_sha256?: string; gate_input_sha256?: string; input: GateInput };
  const led = arg('led')!;
  if (led !== 'A' && led !== 'B') { console.error('--led skal være A eller B'); process.exit(2); }
  const cfg = { kandidat: Number(arg('kandidat', false) ?? 0.5), sikker: Number(arg('sikker', false) ?? 0.7) };
  let res;
  try { res = koerGate(exp.input, led, cfg); } catch (e) { console.error((e as Error).message); process.exit(2); }
  const ud = JSON.stringify({ ...res, gate_input_sha256: exp.gate_input_sha256 ?? null,
    registrering_run: { source_id: exp.source_id ?? null, input_spec: exp.input_spec ?? null, input_sha256: exp.input_sha256 ?? null } });
  const out = arg('out', false);
  if (out) { writeFileSync(out, ud, 'utf8'); chmodSync(out, 0o600); } else console.log(ud);
  const tael = res.klynger.reduce<Record<string, number>>((m, k) => ({ ...m, [k.udfald]: (m[k.udfald] ?? 0) + 1 }), {});
  console.error(`GATE_OK led=${led} personas=${exp.input.personas.length} klynger=${res.klynger.length} `
    + `flermedlems=${res.klynger.filter((k) => k.medlemmer.length > 1).length} udfald=${JSON.stringify(tael)} `
    + `med_prod_kandidat=${res.klynger.filter((k) => k.prod_kandidater.length > 0).length} registrering=${res.registrering.length}`);
}

if (cmd === 'generate') {
  // export-input.sql: serverens input og dens hash; CLI'en hasher intet selv.
  const exp = JSON.parse(readFileSync(arg('input')!, 'utf8')) as {
    input_spec: unknown; input_sha256: string; input: { personas: PersonaExportRow[]; persons: MatchPayload };
  };
  const personaRows = exp.input.personas;
  const payload = exp.input.persons;
  const sourceId = Number(arg('source-id'));
  const topK = Number(arg('top-k', false) ?? 3);
  if (!Number.isInteger(topK) || topK < 1) { console.error('--top-k skal være et positivt heltal'); process.exit(2); }
  const evidensNormaliseret = process.argv.includes('--evidens-normaliseret');
  const { frames, origins } = personaFrames(personaRows);
  const persons = personFrames(payload);
  // Trin 5b: familiesignal og samme_som-klynger fra serverens input.
  const families = new Map(personaRows.filter((r) => r.family_context).map((r) => [r.source_persona_id, r.family_context!] as const));
  const clusters = clusterMap(((exp.input as { same_as?: Array<[number, number]> }).same_as ?? []));
  const familyNameMin = Number(arg('family-name-min', false) ?? 0.9);
  if (!(familyNameMin > 0 && familyNameMin <= 1)) { console.error('--family-name-min skal ligge i (0,1]'); process.exit(2); }
  let controlMargin: number | undefined;
  try { controlMargin = parseControlMargin(process.argv); } catch (e) { console.error((e as Error).message); process.exit(2); }
  const candidates = rankCandidates(frames, persons, { topK, origins, evidensNormaliseret, families, clusters, familyNameMin });
  const run = {
    source_id: sourceId, generator_version: GENERATOR_VERSION, input_spec: exp.input_spec,
    input_sha256: exp.input_sha256, config: runConfig({ evidensNormaliseret, topK, familyNameMin, controlMargin }),
  };
  const uden = frames.filter((f) => !f.nameKey).length;
  const out = arg('out')!;
  // Personas uden parsebart fødsels- og dødsår (kun id'er) — kalibreringen rapporterer dem for sig (spec §8.1).
  const udenAar = udenAarstal(frames);
  writeFileSync(out, JSON.stringify({ run, candidates, stats: { personas: frames.length, uden_navn: uden, uden_aar: udenAar } }), 'utf8');
  chmodSync(out, 0o600);
  const tiers = candidates.filter((c) => c.rank === 1).reduce<Record<string, number>>((m, c) => ({ ...m, [c.tier]: (m[c.tier] ?? 0) + 1 }), {});
  console.log(`CANDIDATES_OK personas=${frames.length} uden_navn=${uden} kandidater=${candidates.length} rang1_tier=${JSON.stringify(tiers)} egnede=${candidates.filter((c) => c.basis.corroboration_eligible).length}`);
}

if (cmd === 'calibrate') {
  const data = JSON.parse(readFileSync(arg('candidates')!, 'utf8'));
  const truth = JSON.parse(readFileSync(arg('truth')!, 'utf8'));
  console.log('CALIBRATION ' + JSON.stringify(calibrate(data.candidates, truth, data.stats.personas, data.stats.uden_navn,
    new Set<string>(data.stats.uden_aar ?? []))));
}
