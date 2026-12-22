import { distanceKm } from '@daa/core';
import type { HistPost } from '../../data/historik';
import type { KortListe, Navneform, RegisterSted } from '../../data/kortredaktoer';
import type { StrukturFejl } from '../../data/redaktionWrite';
import { stedformNorm } from './stedNavneTjek';

function tidIMikrosekunder(tidspunkt?: string): number {
  // Date.parse håndterer tidszonen, men afkorter brøkdelen efter millisekunder.
  const rest = tidspunkt?.match(/\.\d{3}(\d{1,3})/)?.[1] ?? '';
  return Date.parse(tidspunkt ?? '') * 1000 + Number(rest.padEnd(3, '0'));
}

export function vaelgFortrydPost(foer: HistPost[], efter: HistPost[]): HistPost | null {
  const foerIds = new Set(foer.map((post) => post.id));
  const nyesteFoer = Math.max(-Infinity, ...foer.map((post) => tidIMikrosekunder(post.createdAt)));
  const kandidater = efter.filter((post) => (
    !foerIds.has(post.id) && (post.operation === 'steder' || post.operation === 'red_slet_sted') // #746: sletningen har egen operation
      && tidIMikrosekunder(post.createdAt) > nyesteFoer
  ));
  return kandidater.length === 1 && kandidater[0].canReverse === true ? kandidater[0] : null;
}

export function foreslaaDetalje(kildeNavn: string | null, maalNavn: string | null): string {
  const kilde = kildeNavn?.trim();
  const maal = maalNavn?.trim();
  if (!kilde || !maal) return '';

  const start = kilde.indexOf(maal);
  if (start < 0 || start !== kilde.lastIndexOf(maal)) return '';

  const foer = kilde.slice(0, start);
  const efter = kilde.slice(start + maal.length);
  if (foer && !efter && /[\s,]$/.test(foer)) {
    return foer.replace(/[\s,]+$/, '').replace(/(?:^|[\s,])(?:i|på|paa|ved)$/i, '').replace(/[\s,]+$/, '');
  }
  if (efter && !foer && /^[\s,]/.test(efter)) {
    return efter.replace(/^[\s,]+/, '').replace(/^(?:i|på|paa|ved)(?=[\s,]|$)/i, '').replace(/^[\s,]+/, '');
  }
  return '';
}

export function forventetDetaljeVedFlyt(
  navneform: string | null, feltDetalje: string | null, maalFormer: Navneform[],
): string | null {
  if (!navneform) return null;
  const norm = stedformNorm(navneform);
  return maalFormer.find((form) => form.detalje !== null && stedformNorm(form.navneform) === norm)?.detalje ?? feltDetalje;
}

export function forventetDetaljeVedSammenlaeg(
  kildeNavn: string | null, feltDetalje: string | null, kildeFormer: Navneform[], maalFormer: Navneform[],
): string | null {
  return forventetDetaljeVedFlyt(kildeNavn, feltDetalje, [...maalFormer, ...kildeFormer]);
}

export function laastFaktumId(fejl: StrukturFejl): string | null {
  if (fejl.kode !== 'PLACE_7B_LAAST') return null;
  const faktum = /^fact \{\s*"id"\s*:\s*(\d+)\s*\}(?=\s|$)/.exec(fejl.besked);
  if (faktum) return faktum[1];

  const stedform = /^fact_stedform (?:\{\s*"fact_id"\s*:\s*(\d+)\s*\}|(\d+))(?=\s|$)/.exec(fejl.besked);
  return stedform?.[1] ?? stedform?.[2] ?? null;
}

export function faellesDetalje(factIds: string[], detaljer: Map<string, string>): { ens: boolean; detalje: string | null } {
  const detalje = detaljer.get(factIds[0]) ?? null;
  const ens = factIds.every((id) => (detaljer.get(id) ?? null) === detalje);
  return { ens, detalje: ens ? detalje : null };
}

function harPunkt(sted: RegisterSted): sted is RegisterSted & { lat: number; lon: number } {
  return sted.lat !== null && sted.lon !== null;
}

export function sammenlaegSpaerring(fra: RegisterSted, til: RegisterSted): string | null {
  if (harPunkt(fra) && !harPunkt(til)) {
    return `Placér ›${til.navn ?? 'Uden navn'}‹ først; ellers går punktet tabt.`;
  }
  if (fra.wikidata_qid && !til.wikidata_qid) {
    const kilde = fra.navn ?? 'Uden navn';
    const maal = til.navn ?? 'Uden navn';
    return `›${kilde}‹ har Wikidata-ID ${fra.wikidata_qid}, som ›${maal}‹ mangler. Byt om, hvis ›${kilde}‹ er det rigtige sted, eller fjern dets ID, hvis det er forkert.`;
  }
  if (fra.wikidata_qid && til.wikidata_qid && fra.wikidata_qid !== til.wikidata_qid) {
    return "De to steder har forskellige Wikidata-ID'er. Afklar, hvilket der er rigtigt.";
  }
  return null;
}

export type RetningsForslag = { vend: boolean; uafgjort: boolean; linje: string | null };

// Foreslår retningen i Læg sammen: det bedst udfyldte sted bliver mål. Rækkefølge: (1) den retning, der passerer
// sammenlaegSpaerring (punkt/Wikidata-ID; afgør kun, når netop én retning er tilladt), (2) forælder, (3) flest henvisninger i »Brugt af« (antal er
// først kendt efter en læsning). Navnet afgør aldrig; uafgjort beholder redaktørens valg. »uafgjort« betyder, at
// punkt/forælder ikke adskilte, og at antallene endnu ikke er givet.
export function foreslaaRetning(
  fra: RegisterSted,
  til: RegisterSted,
  antal: { fra: number; til: number } | null = null,
): RetningsForslag {
  // Trin 1 er retningen, som serverens spærring (sammenlaegSpaerring) lader passere: kun den ene retning må gælde.
  const spaerretVidere = sammenlaegSpaerring(fra, til) !== null;
  const spaerretVendt = sammenlaegSpaerring(til, fra) !== null;
  const trin1 = spaerretVidere === spaerretVendt ? 0 : spaerretVidere ? 1 : -1; // 1: kun vendt retning passerer
  const trin: { navn: string; fra: number; til: number }[] = [
    { navn: 'forælder', fra: fra.parent_id !== null ? 1 : 0, til: til.parent_id !== null ? 1 : 0 },
    { navn: 'flest henvisninger i ›Brugt af‹', fra: antal?.fra ?? 0, til: antal?.til ?? 0 },
  ];
  const grunde: string[] = [];
  let vend: boolean;
  if (trin1 !== 0) {
    vend = trin1 === 1;
    if (vend) {
      if (harPunkt(fra) && !harPunkt(til)) grunde.push('punkt');
      if (fra.wikidata_qid && !til.wikidata_qid) grunde.push('Wikidata-ID');
    }
  } else {
    const afgoerende = trin.find((t) => t.fra !== t.til);
    if (!afgoerende) return { vend: false, uafgjort: antal === null, linje: null };
    vend = afgoerende.fra > afgoerende.til;
  }
  if (!vend) return { vend: false, uafgjort: false, linje: null };
  for (const t of trin) if (t.fra > t.til) grunde.push(t.navn);
  const opremsning = grunde.length > 1 ? `${grunde.slice(0, -1).join(', ')} og ${grunde[grunde.length - 1]}` : grunde[0];
  return { vend: true, uafgjort: false, linje: `#${fra.id} er valgt som mål: har ${opremsning}` };
}

export function afstandKm(a: RegisterSted, b: RegisterSted): number | null {
  return harPunkt(a) && harPunkt(b) ? distanceKm(a, b) : null;
}

export function stedEtiket(s: RegisterSted, register: Map<string, RegisterSted>): string {
  if (!s.navn) return `Uden navn · #${s.id}`;
  const foraelder = s.parent_id === null ? null : register.get(s.parent_id)?.navn;
  return [s.navn, s.type, foraelder, `#${s.id}`].filter(Boolean).join(' · ');
}

// »Slet sted« vises kun for et sted, som kortlisten ikke kender brug af: ingen fakta, godser, godssted-brug eller
// understeder. Andre henvisninger (noter, mærker …) kender kun serveren; den afviser med PLACE_HAR_HENVISNINGER.
export function stedErUbrugt(id: string, liste: KortListe): boolean {
  const sted = liste.steder.find((s) => s.id === id);
  return sted !== undefined && sted.fakta === 0 && sted.godser === 0 && sted.godssted_for.length === 0
    && !liste.steder.some((s) => s.parent_id === id);
}

// Serverens kilder (private.place_henvisninger) i læsbar form; en ukendt kilde vises rå.
const HENVISNING: Record<string, [string, string]> = {
  'fact.sted_id': ['begivenhed', 'begivenheder'],
  'fact_stedform.navneform_id': ['begivenhed koblet til en navneform', 'begivenheder koblet til en navneform'],
  'estate.sted_id': ['gods', 'godser'],
  'estate.godssted_id': ['gods med stedet som godssted', 'godser med stedet som godssted'],
  'place.parent_id': ['understed', 'understeder'],
  'note.target': ['note', 'noter'],
  'fact.subjekt': ['faktum om stedet', 'fakta om stedet'],
  'relation.subjekt': ['relation', 'relationer'],
  'relation.objekt': ['relation', 'relationer'],
  'assertion.objekt': ['påstand', 'påstande'],
  'assertion.target': ['påstand', 'påstande'],
  'conclusion.target': ['konklusion', 'konklusioner'],
  'narrative.subjekt': ['narrativ', 'narrativer'],
  'story.subjekt': ['fortælling', 'fortællinger'],
  'haendelse.subjekt': ['hændelse', 'hændelser'],
  'suggestion.subjekt': ['forslag', 'forslag'],
  'text_mention.maal': ['omtale i en tekst', 'omtaler i tekster'],
  'story.tekst-maerke': ['mærke i en fortælling', 'mærker i fortællinger'],
  'story.titel-maerke': ['mærke i en fortællings titel', 'mærker i fortællingers titler'],
  'entity_description.tekst-maerke': ['mærke i en beskrivelse', 'mærker i beskrivelser'],
};

const FLYTTES_VED_SAMMENLAEGNING = new Set(['fact.sted_id', 'fact_stedform.navneform_id', 'estate.sted_id', 'estate.godssted_id', 'place.parent_id']);

export function sletHenvisningerTekst(fejl: StrukturFejl): string | null {
  if (fejl.kode !== 'PLACE_HAR_HENVISNINGER') return null;
  const dele = (fejl.details ?? '').split(', ').filter(Boolean).map((del) => {
    const [kilde, antal] = del.split('=');
    const navn = HENVISNING[kilde];
    return navn && /^\d+$/.test(antal ?? '') ? `${antal} ${navn[antal === '1' ? 0 : 1]}` : del;
  });
  // Sammenlægning flytter kun disse henvisninger med; andre afviser den også (red_sammenlaeg_sted).
  const kanLaeggesSammen = dele.length > 0 && (fejl.details ?? '').split(', ').every((del) => FLYTTES_VED_SAMMENLAEGNING.has(del.split('=')[0]));
  return `Stedet bruges stadig og kan ikke slettes${dele.length ? `: ${dele.join(', ')}` : ''}. `
    + (kanLaeggesSammen ? 'Flyt det, der bruger stedet, eller læg stedet sammen med et andet.' : 'Flyt eller fjern det, der bruger stedet, først.');
}
