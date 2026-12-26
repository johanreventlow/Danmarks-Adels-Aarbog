// »Er vi i familie?« (webredesign fase 6a) som rene funktioner: vejen trin for trin.
// Selve beregningen bor i @daa/core (computeRelationship); her formes den til visning. Personvælgerens forslag står i soeg.ts.
//
// Flyttet fra web/src/data/slaegtskab.ts (mobil-paritet, batch 7), så mobilen viser samme slægtskabslinje over navnet;
// web re-eksporterer fra den gamle sti.
import { aneKoen, computeRelationship, definitelyDifferent, naermereLinje, slaegtskabTilMig, type RelationLine } from './relationship';
import { erTekniskLinje } from './lineage';
import { personensSlaegter } from './slaegtsregister';
import { UDGAVERNE_ER_UENIGE, udgaveUenighed, uenigOmForaelder } from './udgaveUenig';
import type { Koen, Konfidens, Model } from './types';

// Linjens navn til at skelne personer med samme navn. Tekniske nøgler vises aldrig. Er personen stamfader til en
// linje, vises dén (Conrad Reventlow: grevelige linje af 1673, ikke den mecklenborgske, han er født i; telefontest
// 29/11) — samme stifterskab som personensAdelsnavn. Ellers personens første linje.
export function linjeNavnFor(model: Model, id: string): string | null {
  const lin = model.lineage;
  if (!lin) return null;
  const stifter = lin.list.filter((l) => l.headId === id && !erTekniskLinje(l.linje)).map((l) => l.navn ?? lin.navn[l.linje]).find(Boolean);
  return stifter ?? (lin.byPerson[id] ?? []).filter((k) => !erTekniskLinje(k)).map((k) => lin.navn[k]).find(Boolean) ?? null;
}

export type VejTrin = {
  id: string; name: string; years: string;
  foerste: boolean; anden: boolean; faellesAne: boolean;
  // Leddet op til dette trin, når bogen kalder det sandsynligt, formodet eller omstridt.
  usikkertLed: 'sandsynlig' | 'formodet' | 'omstridt' | null;
  // Forbindelsen til forrige trin i ord, fx »far til Otto« eller »datter af Conrad« (null på første trin).
  led: string | null;
};

const usikker = (k: Konfidens | undefined): VejTrin['usikkertLed'] => (k === 'sandsynlig' || k === 'formodet' || k === 'omstridt' ? k : null);

type LedTrin = { name: string; isLca: boolean; koen?: Koen };

// Uden ord mellem trinene kunne kæden læses, som om første person var stamfar til resten (#444 §2). Stien går fra
// første person op til den fælles ane og ned til den anden, så retningen følger af pladsen: til og med den fælles
// ane er hvert trin forælder til det forrige, efter den er det barn af det forrige.
export function trinLed(steps: readonly LedTrin[], i: number): string | null {
  if (i <= 0 || i >= steps.length) return null;
  const lca = steps.findIndex((s) => s.isLca);
  const forrige = steps[i - 1].name;
  const k = steps[i].koen;
  return i <= lca
    ? `${k === 'mand' ? 'far' : k === 'kvinde' ? 'mor' : 'forælder'} til ${forrige}`
    : `${k === 'mand' ? 'søn' : k === 'kvinde' ? 'datter' : 'barn'} af ${forrige}`;
}

export function vejTrin(line: RelationLine): VejTrin[] {
  const sidste = line.steps.length - 1;
  return line.steps.map((s, i) => ({
    id: s.id, name: s.name, years: s.years,
    foerste: i === 0, anden: i === sidste, faellesAne: s.isLca,
    usikkertLed: i > 0 ? usikker(s.edgeKonfidens) : null,
    led: trinLed(line.steps, i),
  }));
}

const TAL = ['nul', 'ét', 'to', 'tre', 'fire', 'fem', 'seks', 'syv', 'otte', 'ni', 'ti', 'elleve', 'tolv'];

// Antal slægtled mellem de to = trin op til den fælles ane plus trin ned. Tallet alene forklarede intet for en gæst
// (#444), så teksten siger hvordan: »Fem slægtled: to op fra A til den fælles ane og tre ned til B«. Er den ene selv
// den fælles ane, er der kun én retning (»Tre slægtled ned fra A til B«). Navnene er valgfri.
export function slaegtledTekst(line: RelationLine, aNavn?: string, bNavn?: string): string {
  const ord = (n: number) => TAL[n] ?? String(n);
  const n = line.d1 + line.d2;
  const total = `${ord(n).charAt(0).toUpperCase()}${ord(n).slice(1)} slægtled`;
  const fra = aNavn ? ` fra ${aNavn}` : '';
  const til = bNavn ? ` til ${bNavn}` : '';
  if (line.d1 === 0) return `${total} ned${fra}${til}`;
  if (line.d2 === 0) return `${total} op${fra}${til}`;
  return `${total}: ${ord(line.d1)} op${fra} til den fælles ane og ${ord(line.d2)} ned${til}`;
}

// Fælles ane eller anepar; ved dobbelt slægtskab alle anerne.
export function faellesAneTekst(line: RelationLine): string {
  const flere = line.aner.length > 1;
  return `${flere ? 'Fælles aner' : 'Fælles ane'}: ${line.aner.join(' · ')}`;
}

// Forklaringen under svaret, når udgaverne er uenige om en forælder til et barn på vejen (R38-11): hvem hver udgave
// nævner, og for to søskende om de er hel- eller halvsøskende. Det sidste bindes til forælderen, ikke til udgaven: den
// udgave, der nævner Birte, siger måske intet om den anden søskende.
export function uenighedsTekst(model: Model, line: RelationLine): string | null {
  const grupper = new Map<string, { om: string; hvem: string; boern: string[] }>();
  for (const barn of line.uenigeBoern ?? []) {
    const u = udgaveUenighed(model, barn);
    if (!u) continue;
    const hvem = u.foraeldre.map((f) => `${f.udgaver || 'Én udgave'}: ${f.navn || 'en anden forælder'}`).join(' · ');
    const g = grupper.get(`${u.om}|${hvem}`) ?? { om: u.om, hvem, boern: [] };
    g.boern.push(model.byId[barn]?.name || 'et barn på vejen');
    grupper.set(`${u.om}|${hvem}`, g);
  }
  if (!grupper.size) return null;
  const saetninger = [...grupper.values()].map((g) => `${UDGAVERNE_ER_UENIGE} om ${g.om} til ${[g.boern.slice(0, -1).join(', '), g.boern[g.boern.length - 1]].filter(Boolean).join(' og ')}. ${g.hvem}.`);
  const helHalv = helEllerHalv(model, line);
  return [...saetninger, ...(helHalv ? [helHalv] : [])].join(' ');
}

// Kun når de to er søskende, og netop den enes forælder er uafklaret. Er en af de mulige forældre måske den samme person
// som den andens, siges intet.
function helEllerHalv(model: Model, line: RelationLine): string | null {
  if (line.d1 !== 1 || line.d2 !== 1 || line.multiplicitet !== 1 || line.uenigeBoern?.length !== 1) return null;
  const [barn] = line.uenigeBoern;
  const anden = [line.steps[0].id, line.steps[line.steps.length - 1].id].find((id) => id !== barn);
  const u = udgaveUenighed(model, barn);
  // Den fælles forælder skal selv være sikker: ellers er to med samme mor måske kun halvsøskende.
  if (!anden || !u || u.om === 'forældrene' || uenigOmForaelder(u, line.lcaId)) return null;
  const andens = model.indexes.parentsByChild[anden] ?? [];
  const hel = u.foraeldre.filter((f) => andens.includes(f.id));
  const halv = u.foraeldre.filter((f) => !andens.includes(f.id));
  if (!hel.length || !halv.length || [...hel, ...halv].some((f) => !f.navn)) return null;
  if (!halv.every((f) => andens.every((p) => p === line.lcaId || definitelyDifferent(model, f.id, p)))) return null;
  const navne = (fs: typeof hel) => fs.map((f) => f.navn).join(' eller ');
  return `De er helsøskende, hvis ${u.om} er ${navne(hel)}, og halvsøskende, hvis ${u.om === 'moderen' ? 'hun' : 'han'} er ${navne(halv)}.`;
}

// ── Slægtskab som kontekst over navnet (webredesign fase 8) ─────────────────

export type Sikkerhed = 'sikker' | 'sandsynligvis' | 'omstridt';
// Fælles for blod og gift: beskriver forbindelsen mig ↔ blodslægtningen (fokus selv eller fokus' ægtefælle).
export type Forbindelse = { ord: string; sikkerhed: Sikkerhed; bekraeftetAndenVej: boolean; veje: number };
export type SlaegtskabsKontekst =
  | { art: 'skjult' } // »Det er mig« ikke sat, eller mig findes ikke i modellen
  | { art: 'dig' }
  | { art: 'min-aegtefaelle' }
  | ({ art: 'blod' } & Forbindelse)
  | ({ art: 'gift'; aegtefaelleId: string; aegtefaelleNavn: string } & Forbindelse)
  | { art: 'ingen' };

// Ordet og sikkerheden kommer altid fra den nærmeste linjes egne d1/d2 og konfidens — aldrig fra den
// sammenlagte etiket eller multipliciteten, som kan blande retninger og skjule et omstridt led.
function forbindelse(lines: RelationLine[], koen: Koen | undefined): Forbindelse {
  const l = lines[0];
  const sikkerhed: Sikkerhed = l.weakestKonfidens === 'omstridt' ? 'omstridt' : l.usikker ? 'sandsynligvis' : 'sikker';
  // computeRelationship(model, mig, fokus): A-siden er min, B-siden fokuspersonens.
  const { koenAneA, koenAneB } = aneKoen(l.steps);
  return {
    ord: slaegtskabTilMig(l.d1, l.d2, { koen, half: l.half, koenMinAne: koenAneA, koenFokusAne: koenAneB }),
    sikkerhed,
    // Samme regel som »Er vi i familie?«: en usikker vej bekræftes af en anden, sikker vej.
    bekraeftetAndenVej: l.usikker && lines.some((x) => x.uafhaengige > 0),
    veje: lines.length,
  };
}

// Hvad der står over navnet på fokuspersonens side. meId og focusId er kanoniske (samme_som-foldede).
// Prioritet: skjult → dig → min ægtefælle → blodslægtning → gift med en blodslægtning → ingen fælles ane.
// Svigerfamilie gennem min ægtefælle og slægt gennem to giftermål undersøges bevidst ikke.
export function slaegtskabsKontekst(model: Model, meId: string | null, focusId: string): SlaegtskabsKontekst {
  if (!meId || !model.byId[meId] || !model.byId[focusId]) return { art: 'skjult' };
  if (meId === focusId) return { art: 'dig' };
  if ((model.indexes.spousesBy[meId] ?? []).some((s) => s.id === focusId)) return { art: 'min-aegtefaelle' };

  const blod = computeRelationship(model, meId, focusId);
  if (blod.found && blod.lines.length) return { art: 'blod', ...forbindelse(blod.lines, model.byId[focusId].koen) };

  // Gift med en af mine blodslægtninge: den nærmeste vinder efter finderens regel (afstand, balance, stærkeste led;
  // #356); ved helt lige vinder det første ægteskab. Ordet bruger ægtefællens køn, navnet ægtefællens egen side
  // (model.byId), ikke ægteskabspostens navn.
  let bedst: { id: string; navn: string; lines: RelationLine[] } | null = null;
  for (const s of model.indexes.spousesBy[focusId] ?? []) {
    const person = s.id && s.id !== focusId ? model.byId[s.id] : undefined;
    if (!person) continue;
    const r = computeRelationship(model, meId, person.id);
    if (!r.found || !r.lines.length) continue;
    if (!bedst || naermereLinje(r.lines[0], bedst.lines[0]) < 0) bedst = { id: person.id, navn: person.name, lines: r.lines };
  }
  if (bedst) {
    return { art: 'gift', aegtefaelleId: bedst.id, aegtefaelleNavn: bedst.navn, ...forbindelse(bedst.lines, model.byId[bedst.id].koen) };
  }
  return { art: 'ingen' };
}

// ── Når to personer ingen fælles ane har (#444 §2) ─────────────────────────

export type IngenForbindelse = { art: 'aegtefaeller' | 'linjer' | 'ingen'; overskrift: string; tekst: string };

// Linjenavne står i bogen med stort begyndelsesbogstav (»Den holstenske linje«, »Linjen Gallentin«); midt i en
// sætning skal de med småt. Andre former bevares ordret.
const linjeILoebendeTekst = (navn: string): string => (/^(Den|Linjen) /.test(navn) ? `${navn.charAt(0).toLowerCase()}${navn.slice(1)}` : navn);

// Alle synlige linjenøgler, personen hører til: medlemskab plus de linjer, han er stamfader til (også når byPerson
// ikke nævner dem), så en stamfader og et medlem af hans linje aldrig regnes for to forskellige linjer. Nøglerne er
// kanoniske: byPerson bruger udgavens nøgle, og samme linje i to udgaver må ikke tælle som to.
function linjeNoegler(model: Model, id: string): Set<string> {
  const lin = model.lineage;
  const out = new Set<string>();
  if (!lin) return out;
  for (const k of lin.byPerson[id] ?? []) if (!erTekniskLinje(k)) out.add(lin.kanonisk?.[k] ?? k);
  for (const l of lin.list) if (l.headId === id && !erTekniskLinje(l.linje)) out.add(l.linje);
  return out;
}

// Teksten, når computeRelationship ikke finder nogen fælles ane. Kaldes kun med found = false; ændrer intet ved
// resultatet, når der ER en fælles ane. Prioritet: ægtefæller → to forskellige slægter → to forskellige linjer → den gamle tekst.
export function ingenForbindelseTekst(model: Model, aId: string, bId: string): IngenForbindelse {
  const a = model.byId[aId]?.name ?? aId;
  const b = model.byId[bId]?.name ?? bId;
  const erGift = (model.indexes.spousesBy[aId] ?? []).some((s) => s.id === bId) || (model.indexes.spousesBy[bId] ?? []).some((s) => s.id === aId);
  if (erGift) return { art: 'aegtefaeller', overskrift: 'Ægtefæller', tekst: `Der er ikke registreret en fælles ane for ${a} og ${b}.` };

  const overskrift = 'Ingen forbindelse registreret';
  const sa = personensSlaegter(model, aId), sb = personensSlaegter(model, bId);
  const na = sa.length === 1 ? model.slaegtsnavne?.[sa[0]] : undefined;
  const nb = sb.length === 1 ? model.slaegtsnavne?.[sb[0]] : undefined;
  if (na && nb && sa[0] !== sb[0]) {
    return {
      art: 'linjer', overskrift,
      tekst: `${a} hører til slægten ${na} og ${b} til slægten ${nb}. Det er ikke registreret, hvordan slægterne hænger sammen.`,
    };
  }
  const la = linjeNavnFor(model, aId);
  const lb = linjeNavnFor(model, bId);
  if (la && lb && la !== lb) {
    const noeglerB = linjeNoegler(model, bId);
    const delt = [...linjeNoegler(model, aId)].some((k) => noeglerB.has(k));
    if (!delt) {
      return {
        art: 'linjer', overskrift,
        tekst: `${a} hører til ${linjeILoebendeTekst(la)} og ${b} til ${linjeILoebendeTekst(lb)}. Det er ikke registreret, hvordan linjerne hænger sammen.`,
      };
    }
  }
  return {
    art: 'ingen', overskrift,
    tekst: `Der er ikke registreret en fælles ane for ${a} og ${b}. Forbindelsen regnes kun gennem forældre og børn, som de er registreret; ægteskab tæller ikke.`,
  };
}
