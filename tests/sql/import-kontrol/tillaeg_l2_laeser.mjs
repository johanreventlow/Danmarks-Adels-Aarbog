// Det, siden selv regner ud af det, en gæst har hentet (test-tillaeg-l2-ende-til-ende.sh): @daa/core's egne funktioner på rå rækker.
//   node tillaeg_l2_laeser.mjs <repo-rod> <fil med gæstens rækker> → JSON på stdout
// Kernen læses direkte som TypeScript (node 22.15+); der installeres og bygges intet.
import { readFileSync } from 'node:fs';
import { registerHooks } from 'node:module';

registerHooks({
  resolve(specifier, context, nextResolve) {
    if (specifier.startsWith('.') && !/\.([cm]?[jt]s|json)$/.test(specifier)) return nextResolve(`${specifier}.ts`, context);
    return nextResolve(specifier, context);
  },
});

const [rod, fil] = process.argv.slice(2);
const core = (modul) => import(`${rod}/packages/core/src/${modul}.ts`);
const { byggUdgaveFakta, relativeDatoer, stedForFaktaFraRaekker } = await core('editionFacts');
const { vielsesDatoerPrFamilie, vielsesStederPrFamilie } = await core('vielse');
const { fmtVisningsAar } = await core('fields');

const g = JSON.parse(readFileSync(fil, 'utf8'));
const ud = { relative: [], linjer: {}, aar: {} };
for (const p of g.personer) {
  const input = { rows: g.rows.filter((r) => r.person_id === p.id), udgaver: [g.udgave], udgaveForPersonRaekke: {}, fritekstKilde: {} };
  ud.relative.push(...relativeDatoer(input).map((r) => ({ personId: p.id, factId: r.factId, faktatype: r.faktatype, bogensTekst: r.bogensTekst, vist: r.vist, oploest: r.oploest })));
  ud.linjer[p.id] = byggUdgaveFakta(input, g.udgave.sourceId).linjer.map((l) => ({ faktatype: l.faktatype, vaerdi: l.vaerdi }));
  ud.aar[p.id] = fmtVisningsAar(p.visning_foedt, p.visning_doed, p.visning_floruit);
}
const v = g.vielse;
const steder = stedForFaktaFraRaekker(v.stedfakta);
ud.vielse = { dato: vielsesDatoerPrFamilie(v.facts, v.konkl, v.assertions), sted: vielsesStederPrFamilie(v.facts, steder, v.kilder) };
console.log(JSON.stringify(ud));
