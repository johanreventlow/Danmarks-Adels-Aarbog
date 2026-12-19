// #541 restmåling (2/12): kører personsidens egen kode (loadModel + fetchPersonDetail + byggUdgaveFakta) som anon og
// finder sammenlagte personer, hvor en udgavevisning viser en enkeltværdi-type på flere linjer (eller en flerværdi-type
// med næsten ens linjer). Med --main <sti> sammenlignes desuden hver visning (linjer + »Kun i …«) med en anden udgave af
// editionFacts.ts (fx origin/main's, eksporteret med absolutte imports), så en regelændring kan ses person for person.
//
//   cd web && VITE_SUPABASE_URL=… VITE_SUPABASE_ANON_KEY=<offentlig anon-nøgle> \
//     npx vite-node ../tools/maal-541-rest/maal.ts -- --ud <absolut mappe uden for repo'et> [--main <sti til editionFacts.ts>]
//
// Kun anon og kun læsning. Værdier skrives KUN til <ud>/maal.json (uden for repo'et; repo'et er offentligt); stdout bærer
// kun antal og person-id'er.
import { mkdirSync, writeFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import path from 'node:path';
import { loadModel } from '../../web/src/data/model';
import { fetchPersonDetail } from '../../web/src/data/public';
import { personMemberIds } from '../../web/src/data/personMembers';
import {
  ENKELTVAERDI_TYPER, byggUdgaveFakta, byggUdgaveVaelger, foedtISlaegten, udgaveForRaekker, udgaverMedFakta,
  type UdgaveFaktaInput, type UdgaveFaktaLinje, type UdgaveFaktaVisning,
} from '@daa/core';

const REPO = path.resolve(__dirname, '..', '..');
const argv = process.argv.slice(2);
const arg = (n: string) => { const i = argv.indexOf(n); return i >= 0 ? argv[i + 1] : undefined; };
const ud = arg('--ud');
if (!ud || !path.isAbsolute(ud)) throw new Error('--ud <absolut mappe> mangler');
if (ud === REPO || ud.startsWith(REPO + path.sep)) throw new Error('--ud må ikke ligge i repo\'et (filen bærer værdier)');
const mainSti = arg('--main');
mkdirSync(ud, { recursive: true });

const ENKELT = new Set([...ENKELTVAERDI_TYPER, 'fødenavn', 'floruit']);
const norm = (s: string) => s.toLowerCase().replace(/[.,;:()]/gu, ' ').replace(/\s+/gu, ' ').trim();
const naesten = (a: string, b: string) => { const x = norm(a), y = norm(b); return x === y || x.includes(y) || y.includes(x); };
const aktive = (v: UdgaveFaktaVisning) => v.linjer.filter((l) => !l.daempet && !l.omstridt);
const hash = (v: UdgaveFaktaVisning) => createHash('sha256').update(JSON.stringify([v.linjer, v.kunI])).digest('hex').slice(0, 16);
const linjeUd = (l: UdgaveFaktaLinje) => ({
  type: l.faktatype, vaerdi: l.vaerdi, fornavne: l.fornavne ?? null, noter: l.noter.filter((n) => n.art !== 'sted' /* #731: værdien er ens */).map((n) => (n.art === 'enig' ? `✓ ${n.udgave.label}` : `${n.udgave.label} skriver: ${n.vaerdier.join('; ')}`)),
  ogsaaSom: (l.ogsaaSom ?? []).map((o) => `${o.frase}: ${o.vaerdi}`), kilder: l.kilder.map((k) => k.label),
});

async function main() {
  const byggMain: ((i: UdgaveFaktaInput, v: string | null) => UdgaveFaktaVisning) | null = mainSti
    ? (await import(path.resolve(mainSti))).byggUdgaveFakta : null;
  const model = await loadModel();
  const udgaver = model.udgaver ?? [];
  const ufr = model.udgaveForPersonRaekke ?? {};

  const grupper = model.persons
    .filter((p) => !p.levende)
    .map((p) => ({ id: p.id, members: personMemberIds(p.id, p as { mergedFrom?: [] }) }))
    .filter((g) => g.members.length >= 2);

  const resultat: unknown[] = [];
  const dobbeltIds = new Set<string>(), naestenIds = new Set<string>(), aendretIds = new Set<string>();
  let visninger = 0, fejl = 0;
  for (const g of grupper) {
    let detail;
    try { detail = await fetchPersonDetail(g.id, g.members, false, { udgaver, udgaveForPersonRaekke: ufr }); }
    catch (e) { fejl++; resultat.push({ id: g.id, fejl: String(e) }); continue; }
    if (!detail.faktaInput) { fejl++; resultat.push({ id: g.id, fejl: 'ingen faktaInput' }); continue; }
    const p = model.byId[g.id];
    const input: UdgaveFaktaInput = {
      ...detail.faktaInput, slaegtsnavn: model.slaegtsnavn ?? null,
      postMarkeringer: model.postMarkeringer, koordinatForPersonRaekke: model.koordinatForPersonRaekke,
      koen: p?.koen ?? null, foedtISlaegten: foedtISlaegten(model, g.id),
    };
    const rUdg = udgaveForRaekker(detail.faktaInput);
    const vaelger = byggUdgaveVaelger(detail.bioVersions ?? [], udgaver, udgaverMedFakta(detail.faktaInput));
    const standard = vaelger.chips[vaelger.standard]?.sourceId ?? null;
    const vis: unknown[] = [];
    for (const sourceId of [...udgaverMedFakta(detail.faktaInput), null] as (string | null)[]) {
      visninger++;
      const v = byggUdgaveFakta(input, sourceId);
      const a = aktive(v);
      const typer = [...new Set(a.map((l) => l.faktatype))];
      const dobbelt = typer.filter((t) => ENKELT.has(t) && a.filter((l) => l.faktatype === t).length > 1);
      const naestenEns = typer.filter((t) => !ENKELT.has(t) && a.filter((l) => l.faktatype === t)
        .some((l, i, xs) => xs.some((m, j) => j > i && naesten(l.vaerdi, m.vaerdi))));
      const vm = byggMain ? byggMain(input, sourceId) : null;
      const aendret = vm != null && hash(vm) !== hash(v);
      if (sourceId != null && dobbelt.length) dobbeltIds.add(g.id);
      if (sourceId != null && naestenEns.length) naestenIds.add(g.id);
      if (aendret) aendretIds.add(g.id);
      if (!dobbelt.length && !naestenEns.length && !aendret) continue;
      const vist = new Set([...dobbelt, ...naestenEns]);
      vis.push({
        sourceId, udgave: udgaver.find((u) => u.sourceId === sourceId)?.label ?? '(ingen udgave valgt)', standard: sourceId === standard,
        raekker: Object.entries(rUdg).filter(([, u]) => u === sourceId || u == null).map(([pid, u]) => ({ pid, udgave: u, koord: model.koordinatForPersonRaekke?.[pid] ?? null })),
        dobbelt, naestenEns,
        linjer: v.linjer.filter((l) => vist.has(l.faktatype)).map(linjeUd),
        ...(aendret && vm ? { main: { linjer: vm.linjer.map(linjeUd), kunI: vm.kunI }, gren: { linjer: v.linjer.map(linjeUd), kunI: v.kunI } } : {}),
      });
    }
    if (vis.length) resultat.push({ id: g.id, navn: p?.name ?? null, members: g.members, foedtISlaegten: input.foedtISlaegten, visninger: vis });
  }
  writeFileSync(path.join(ud, 'maal.json'), JSON.stringify({ maalt: new Date().toISOString(), grupper: resultat }, null, 1));
  console.log(`personer=${model.persons.length} sammenlagte=${grupper.length} visninger=${visninger} fejl=${fejl} markeringer=${(model.postMarkeringer ?? []).length}`);
  console.log(`dobbelt_enkeltvaerdi=${dobbeltIds.size} ids=${[...dobbeltIds].join(',')}`);
  console.log(`naesten_ens_flervaerdi=${naestenIds.size} ids=${[...naestenIds].join(',')}`);
  if (byggMain) console.log(`aendret_mod_main=${aendretIds.size} ids=${[...aendretIds].join(',')}`);
}
main().then(() => process.exit(0), (e) => { console.error(e); process.exit(1); });
