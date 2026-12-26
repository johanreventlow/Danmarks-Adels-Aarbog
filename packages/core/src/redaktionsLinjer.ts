// Redaktionens linjer (#552): de samme linjer, som læserne ser, med det, en rettelse kan ramme. Står for sig, så læsernes app ikke henter dem;
// begge visninger bygges af `byggOp` i editionFacts, som derfor eksporterer sine indre dele hertil (de er ikke med i index.ts).
import { faktaLinjeVaerdi } from './faktaVisning';
import { erTomFaktaVaerdi, faktaVaerdierEns } from './factEquality';
import { byggOp, distinkte, ensFakta, gruppeEns, linjerFor, redaktionensPaaSiden, uopløstRelativ } from './editionFacts';
import { typeRank } from './personFacts';
import type {
  AndenUdgave, BogensUdsagn, FaktumVisning, Gruppe, KunIPost, Linje, Opbygning, Pulje, StedForFakta, Udgave, UdgaveFaktaInput,
} from './editionFacts';

// Hvad en rettelse af linjen kan ramme. `linje` = et faktum, linjen er bygget af; `enig`/`skriver` = en anden udgaves;
// `kun-i` = linjen står kun i en anden udgave. `vistAssertionId` er null, når faktummet ikke viser ét bestemt udsagn.
export type RettemaalRolle = 'linje' | 'enig' | 'skriver' | 'kun-i';
type Spaerret = 'omstridt' | 'uden-valg' | null;
export type Rettemaal = {
  rolle: RettemaalRolle; udgave: Udgave | null; personId: string; factId: string;
  vistAssertionId: string | null; valgtAssertionId: string | null;
  egen: boolean; // den valgte påstand er redaktørens
  valgtVaerdi: string | null; // den valgte påstands værdi, som den ville blive vist (null = intet eller tomt valg)
  spaerret: Spaerret; // målets eget faktum; linjens `spaerret` gælder kun linjens egne fakta
};
export type StedMaal = { udgave: Udgave | null; personId: string; factId: string; stedId: number; stedNavn: string; harDetalje: boolean };
export type RedaktionsLinje = {
  noegle: string;
  faktatype: string;
  vaerdi: string; // det, læseren ser; ved redaktionens valg den valgte værdi; '' ved spærret uden valg
  redaktionens: { vaerdi: string; assertionId: string; factId: string; personId: string } | null;
  bogensOrd: { udgave: Udgave; vaerdi: string }[]; // de bøger, der siger noget andet end `vaerdi`
  enige: Udgave[]; // andre udgaver, der siger det samme som `vaerdi` (aldrig ved et modsigende sted)
  kunI: Udgave | null;
  spaerret: Spaerret;
  // Står linjen hos læserne i denne udgave? Falsk = redaktørens oplysning på en anden udgaves række, som læserens side ikke
  // viser her (et navn, en bogs egne ord, eller en kilde, der ikke kendes). Sand siger ikke, at `vaerdi` er det, de ser, og
  // fødenavnet for en person født i slægten skjules først af `visningForFoedtISlaegten`.
  visesForLaesere: boolean;
  daempet: boolean; // linjen er alene en markeret posts dæmpede note
  maal: Rettemaal[];
  stedMaal: StedMaal[]; // også fra fakta uden for `maal`; det sted, linjen viser, står først
};

const harValg = (f: FaktumVisning) => f.valgtForm != null && !erTomFaktaVaerdi(f.valgtForm.vaerdi);
const erEgetValg = (f: FaktumVisning, egne: ReadonlySet<string>) => f.valgtAssertionId != null && egne.has(f.valgtAssertionId);
const spaerretFor = (f: FaktumVisning): Spaerret =>
  (f.omstridt ? 'omstridt' : f.valgtAssertionId == null || f.vaerdi === '' ? 'uden-valg' : null);

type Bag = { faktum: FaktumVisning; vistId: string | null };
const bagPulje = (p: Pulje): Bag[] => p.map((x) => ({ faktum: x.faktum, vistId: x.assertionId }));

// Ét mål pr. faktum. Viser faktummet flere udsagn (omstridt uden valg), peger målet ikke på ét af dem.
function rettemaal(rolle: RettemaalRolle, bag: Bag[], egne: ReadonlySet<string>): Rettemaal[] {
  const ud = new Map<string, Rettemaal>();
  for (const { faktum: f, vistId } of bag) {
    const kendt = ud.get(f.factId);
    if (kendt) {
      if (kendt.vistAssertionId !== vistId) kendt.vistAssertionId = null;
      continue;
    }
    ud.set(f.factId, { rolle, udgave: f.hjemUdgave, personId: f.personId, factId: f.factId, vistAssertionId: vistId,
      valgtAssertionId: f.valgtAssertionId, egen: erEgetValg(f, egne),
      valgtVaerdi: harValg(f) ? f.valgtForm!.vaerdi : null, spaerret: spaerretFor(f) });
  }
  return [...ud.values()];
}

function stedMaalFor(kort: StedForFakta | undefined, fakta: FaktumVisning[], vistStedId?: number): StedMaal[] {
  const ud = new Map<string, StedMaal>();
  for (const f of fakta) {
    const s = kort?.[f.factId];
    if (s) ud.set(f.factId, { udgave: f.hjemUdgave, personId: f.personId, factId: f.factId, stedId: s.stedId, stedNavn: s.navn, harDetalje: s.detalje != null });
  }
  return [...ud.values()].sort((a, b) => Number(b.stedId === vistStedId) - Number(a.stedId === vistStedId));
}

// Redaktørens valgte, ikke-tomme oplysning på et af linjens egne fakta (den første), ellers null.
function redaktionensValg(fakta: FaktumVisning[], egne: ReadonlySet<string>) {
  const f = fakta.find((x) => harValg(x) && erEgetValg(x, egne));
  if (!f) return null;
  return { form: f.valgtForm!, ud: { vaerdi: f.valgtForm!.vaerdi, assertionId: f.valgtAssertionId!, factId: f.factId, personId: f.personId } };
}

// De bøger, der siger noget andet end linjens værdi (`vist`); samme ord fra samme bog står én gang.
// `kendte` = ord, der allerede står på linjen (en anden udgaves »skriver«).
function andreOrd(faktatype: string, vist: Gruppe, udsagn: BogensUdsagn[], kendte: RedaktionsLinje['bogensOrd'] = []): RedaktionsLinje['bogensOrd'] {
  const ud: BogensUdsagn[] = [];
  for (const u of udsagn) {
    if (gruppeEns(faktatype, vist, u)) continue;
    if (kendte.some((x) => x.udgave.sourceId === u.udgave.sourceId && faktaVaerdierEns(faktatype, x.vaerdi, u.vaerdi))) continue;
    if (!ud.some((x) => x.udgave.sourceId === u.udgave.sourceId && ensFakta(faktatype, x, u))) ud.push(u);
  }
  return ud.map(({ udgave, vaerdi }) => ({ udgave, vaerdi }));
}

const bogensEgne = (fakta: FaktumVisning[], egne: ReadonlySet<string>) =>
  fakta.flatMap((f) => f.bogensUdsagn).filter((u) => !egne.has(u.assertionId)); // redaktørens ord er aldrig bogens

// De samme linjer, som læseren ser (`byggUdgaveFakta`, »Kun i …« til sidst), med det, en rettelse kan ramme. Har redaktøren
// valgt en oplysning, er den linjens værdi, og bøgerne holdes op mod den. En markeret posts dæmpede note (`ogsaaSom`) er
// hverken linje eller mål. Redaktørens oplysning på en anden udgaves række, hvor bogen ingen værdi har, er sin egen linje på
// typens plads; læserens side afgør, om den også ses dér (`visesForLaesere`). `egne` = påstande, redaktøren selv har skrevet (`uforanderlig` falsk).
export function byggRedaktionsLinjer(input: UdgaveFaktaInput, valgt: string | null, egne: ReadonlySet<string>): RedaktionsLinje[] {
  const op = byggOp(input, valgt);
  const linjer = op.linjer.map((l) => linjeMedMaal(l, op, input, egne));
  const andres = linjerFor(op.skjulte.filter((f) => harValg(f) && erEgetValg(f, egne)));
  const paaSiden = andres.length ? redaktionensPaaSiden(input, valgt) : null;
  for (const l of andres) {
    const efter = linjer.findIndex((m) => typeRank(m.faktatype) > typeRank(l.faktatype));
    linjer.splice(efter === -1 ? linjer.length : efter, 0, { ...linjeMedMaal(l, op, input, egne), visesForLaesere: l.fakta.some((f) => paaSiden!.has(f.factId)) });
  }
  return [
    ...linjer,
    ...op.kunI.flatMap((k) => k.poster.map((p) => kunIMedMaal(k.udgave, k.faktatype, p, input, egne))),
  ];
}

function linjeMedMaal(l: Linje, op: Opbygning, input: UdgaveFaktaInput, egne: ReadonlySet<string>): RedaktionsLinje {
  const t = l.faktatype;
  const valg = redaktionensValg(l.fakta, egne);
  // det, læseren ser: for født i slægten deles navnet ikke (som `visningForFoedtISlaegten`)
  const laeserens = faktaLinjeVaerdi(input.foedtISlaegten ? { ...l, fornavne: undefined } : l);
  // værdien, bøgerne holdes op mod: redaktionens valg; et renset navn, hvor bogens afvigende tekst vises ved siden af; ellers linjen
  const renset = input.foedtISlaegten ? l.valgtNavn : l.bogensNavn;
  const vist: Gruppe = valg ? { vaerdi: valg.form.vaerdi, kildeVaerdier: [valg.form.kildeVaerdi] }
    : renset ? { vaerdi: laeserens, kildeVaerdier: [laeserens] } : l;

  // Uden redaktionens valg gælder læserens noter. Med et valg afgøres enigheden mod valget efter samme regel som noterne:
  // alle udgavens værdier skal være sikre, uden uopløst relativ dato og ens med den.
  const andre = (op.andre.get(l) ?? []).map((a): AndenUdgave => {
    if (!valg) return a;
    const enig = !input.slukketEnighed?.has(t) && !uopløstRelativ(t, vist.vaerdi)
      && a.medlemmer.every((x) => x.sikker && !uopløstRelativ(t, x.vaerdi) && gruppeEns(t, vist, x));
    return { ...a, rolle: enig ? 'enig' : 'skriver' };
  });
  const modsigendeSted = (u: Udgave) => l.noter.some((n) => n.art === 'sted' && n.udgave.sourceId === u.sourceId);
  // læserens »skriver« gengives ordret (også en værdi, der ligner linjens, når udgaven har flere)
  const skriver = andre.filter((a) => a.rolle === 'skriver')
    .flatMap((a) => distinkte(t, a.medlemmer).map((v) => ({ udgave: a.udgave, vaerdi: v.vaerdi })));

  // fakta, der kun har et sted: de, hvis sted linjen viser, eller som en stednote på linjen nævner
  const vistSted = op.linjeSted.get(l)?.sted.stedId;
  const kort = input.stedForFakta;
  const kunSted = op.kunSted.filter((f) => f.faktatype === t && !l.fakta.includes(f) && kort?.[f.factId]
    && (kort[f.factId].stedId === vistSted || l.noter.some((n) => n.art === 'sted' && n.udgave.sourceId === f.udgave
      && n.steder.some((s) => s === kort[f.factId].navn || s.startsWith(`${kort[f.factId].navn} (`)))));

  return {
    noegle: l.noegle, faktatype: t, vaerdi: valg ? valg.form.vaerdi : laeserens, redaktionens: valg?.ud ?? null,
    bogensOrd: [...andreOrd(t, vist, bogensEgne(l.fakta, egne), skriver), ...skriver],
    enige: andre.filter((a) => a.rolle === 'enig' && !modsigendeSted(a.udgave)).map((a) => a.udgave),
    kunI: null,
    spaerret: l.omstridt ? 'omstridt' : l.vaerdi === '' ? 'uden-valg' : null,
    visesForLaesere: true, daempet: l.daempet != null,
    maal: [...rettemaal('linje', l.fakta.map((f) => ({ faktum: f, vistId: f.vistAssertionId })), egne),
      ...andre.flatMap((a) => rettemaal(a.rolle, bagPulje(a.medlemmer), egne))],
    stedMaal: stedMaalFor(kort, [...l.fakta, ...andre.flatMap((a) => a.medlemmer.map((x) => x.faktum)), ...kunSted], vistSted),
  };
}

function kunIMedMaal(udgave: Udgave, t: string, p: KunIPost, input: UdgaveFaktaInput, egne: ReadonlySet<string>): RedaktionsLinje {
  const fakta = [...new Set(p.medlemmer.map((x) => x.faktum))];
  const valg = redaktionensValg(fakta, egne);
  // et omstridt faktum uden valg giver én linje pr. udsagn, så nøglen skal også bære udsagnet
  const noegle = [...new Set(p.medlemmer.map((x) => (x.sikker ? x.factId : `${x.factId}/${x.assertionId}`)))].join('+');
  return {
    noegle: `kun-i:${udgave.sourceId}:${t}:${noegle}`, faktatype: t,
    vaerdi: valg ? valg.form.vaerdi : p.vaerdi, redaktionens: valg?.ud ?? null,
    // uden redaktionens valg viser læserens »Kun i …« ingen andre udsagn
    bogensOrd: valg ? andreOrd(t, { vaerdi: valg.form.vaerdi, kildeVaerdier: [valg.form.kildeVaerdi] }, bogensEgne(fakta, egne)) : [],
    enige: [], kunI: udgave,
    spaerret: fakta.some((f) => f.omstridt) ? 'omstridt' : p.medlemmer.some((x) => !x.sikker) ? 'uden-valg' : null,
    visesForLaesere: true, daempet: false,
    maal: rettemaal('kun-i', bagPulje(p.medlemmer), egne),
    stedMaal: stedMaalFor(input.stedForFakta, fakta),
  };
}
