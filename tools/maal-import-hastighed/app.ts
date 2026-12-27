// Regnetiden i appens egen kode på de svar, maal.py har hentet. Skriver kun antal og millisekunder. Køres af maal.py.
import { readFileSync } from 'node:fs';
import {
  buildBidirectionalColumns, childrenOf, computeRelationship, coordinateRowToExtId, evidensRaekker, parentsOf, soeg, STANDARD_FILTRE,
} from '@daa/core';
import { bygModel, type ModelRaekker } from '../../web/src/data/bygModel';

const GENTAG = 5;
const PAR = 2000;
const median = (t: number[]): number => [...t].sort((a, b) => a - b)[Math.floor(t.length / 2)];
const rund = (n: number): number => Math.round(n * 10) / 10;
const tid = <T>(f: () => T): [number, T] => { const t = performance.now(); const v = f(); return [performance.now() - t, v]; };
// Den hurtigste af tre: én langsom måling siger mest om, hvad maskinen ellers lavede.
const bedste = <T>(f: () => T): [number, T] => { const alle = [tid(f), tid(f), tid(f)]; return [Math.min(...alle.map((x) => x[0])), alle[0][1]]; };
const flere = <T>(f: () => T): [number, T] => { const alle = Array.from({ length: GENTAG }, () => tid(f)); return [median(alle.map((x) => x[0])), alle[0][1]]; };

const tekst = readFileSync(process.argv[2], 'utf8');
const [laesMs, svar] = flere(() => JSON.parse(tekst));
const u = svar.familier.foraeldre_ukendt;
const raekker = (): ModelRaekker => ({
  persons: svar.personer.personer, udenLinje: svar.personer.slaegter_uden_linje, members: svar.familier.familiemedlemmer, ...evidensRaekker(svar.familier),
  foraeldreUkendt: { facts: u.fakta, conclusions: u.konklusioner, assertions: u.paastande, citations: u.henvisninger },
  extIds: svar.koordinater.map(coordinateRowToExtId), lineageRows: svar.lineage, schemes: svar.lineage_scheme, schemeEntries: svar.lineage_scheme_entry,
  schemeMappings: svar.lineage_scheme_entry_lineage, sources: svar.source,
});
const [modelMs, { model }] = flere(() => bygModel(raekker(), { collapse: true }));
const personer = model.persons;
if (personer.length < 2) throw new Error('MAAL_TOM: læseren ser ingen personer');

// Et bogstav rammer flest og sorterer mest; resten er almindelige søgninger.
const godser = svar.estate.map((e: { id: number; navn: string; slags: string }) => ({ id: String(e.id), navn: e.navn, slags: e.slags, ownerCount: 0 }));
const soegninger = ['a', 'anna', 'christian von', 'hans 1650', 'xyzxyz'].map((q) => flere(() => soeg(model, godser, { ...STANDARD_FILTRE, q })));
if (!soegninger[0][1].personer.length) throw new Error('MAAL_TOM: søgningen fandt ingen');

// Stamtræet åbnes på hver 5. person, med et valgt led op og ned.
const traeer = personer.filter((_, i) => i % 5 === 0).map((p) => {
  const op = parentsOf(model, p.id)[0]; const ned = childrenOf(model, p.id)[0];
  return bedste(() => buildBidirectionalColumns(model, p.id, op ? [op.id] : [], ned ? [ned.id] : [], childrenOf, parentsOf, model.genCoordsByPerson, model.parentsUnknownByPerson));
});
if (!traeer.some(([, k]) => k.length > 2)) throw new Error('MAAL_TOM: intet stamtræ har både forældre og børn');

// Faste, spredte par, så før og efter kan gentages. Et primtalsskridt rammer på tværs af slægter.
const par = Array.from({ length: PAR }, (_, i) => [personer[(i * 7) % personer.length].id, personer[(i * 7919 + 13) % personer.length].id]);
const slaegtskaber = par.map(([a, b]) => bedste(() => computeRelationship(model, a, b)));
const fundet = slaegtskaber.filter(([, r]) => r.found).length;
if (!fundet) throw new Error('MAAL_TOM: ingen af parrene er i familie');

const max = (t: number[]): number => t.reduce((a, b) => Math.max(a, b), 0);
process.stdout.write(JSON.stringify({
  antal: { personer: personer.length, traeer: traeer.length, par: PAR, i_familie: fundet },
  ms: {
    'læs svaret': rund(laesMs), 'byg modellen': rund(modelMs), 'søgning (langsomste)': rund(max(soegninger.map((x) => x[0]))),
    'stamtræ (langsomste)': rund(max(traeer.map((x) => x[0]))), 'slægtskab (median)': rund(median(slaegtskaber.map((x) => x[0]))),
    'slægtskab (langsomste)': rund(max(slaegtskaber.map((x) => x[0]))),
  },
}));
