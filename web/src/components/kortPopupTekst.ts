// Hover-teksten på et kortpunkt (kort spor 2, spec F »klikboksen«): »<navn> (<type>)« og evt. hvor sikkert punktet
// står. Ren funktion, så den kan testes uden kort; mobilen har ingen hover, men kan genbruge den.
import { kortStedTalTekst, periodeStatus, stedEtiket, type KortStedSamlet, type Periode } from '@daa/core';
import type { GeoPoint } from '../data/types';

// Typer, hvor parentesen fortæller læseren noget: punktet står for hele byen/sognet/bydelen, eller for én bygning.
// Gods, kirke, gade o.l. siger navnet selv; land/region giver aldrig et punkt.
const VIST_TYPE = new Set(['by', 'sogn', 'bydel', 'bygning', 'herred', 'amt']);

// »uden årstal« (alle punkter mangler år) og »periode omtrentlig« (mindst ét punkt er kun i perioden via omtrentlige år).
function periodeNote(punkter: GeoPoint[], periode?: Periode | null): string {
  if (!periode) return '';
  const status = punkter.map((p) => periodeStatus(p, periode));
  if (status.length > 0 && status.every((s) => s === 'uden-aar')) return ' · uden årstal';
  const omtrentligt = punkter.some((p, i) => status[i] === 'inde' && periodeStatus({
    aar: p.aar.filter((s) => !s.omtrentlig), aarUfuldstaendig: false,
  }, periode) !== 'inde');
  return omtrentligt ? ' · periode omtrentlig' : '';
}

export function kortPopupTekst(p: GeoPoint, periode?: Periode | null, navn = p.kind === 'estate' ? p.navn : stedEtiket(p)): string {
  // Et godspunkts navn er godsets, mens stedType er stedet, punktet stammer fra (fx sognet) — ingen parentes dér.
  const type = p.kind !== 'estate' && p.stedType && VIST_TYPE.has(p.stedType) ? ` (${p.stedType})` : '';
  const laantFra = p.laantFra && p.laantFra !== p.navn ? p.laantFra : null;
  const sikkerhed = laantFra ? ` · placeret ved ${laantFra}` : p.laantFra || p.omtrentlig ? ' · omtrentlig placering' : '';
  const periodeTekst = periodeNote([p], periode);
  return `${navn}${type}${sikkerhed}${periodeTekst}`;
}

function stednavneMedDetaljer(navn: string, begivenheder: GeoPoint[]): [string, ...string[]] {
  const medDetalje = begivenheder.flatMap((p) => {
    const detalje = p.detalje?.trim();
    return detalje ? [{ ...p, detalje }] : [];
  });
  if (medDetalje.length === 0) return [navn];
  if (begivenheder.every((p) => p.navn === navn)) {
    const detaljer = [...new Set(medDetalje.map((p) => p.detalje))];
    return [stedEtiket({ navn, detalje: detaljer.join(', ') })];
  }
  const hovedsted = medDetalje.filter((p) => p.navn === navn).map(stedEtiket);
  const andreSteder = medDetalje.filter((p) => p.navn !== navn).map(stedEtiket);
  const [foerste = navn, ...resten] = new Set([...hovedsted, ...andreSteder]);
  return hovedsted.length ? [foerste, ...resten] : [navn, foerste, ...resten];
}

/** Hover-tekst for et samlet sted: ét punkt som før plus tal; ellers navn, antal og om placeringen er omtrentlig. */
export function kortStedPopupTekst(sted: KortStedSamlet, periode?: Periode | null, medAntal = true): string {
  const tal = kortStedTalTekst(sted.antalPr);
  if (sted.punkter.length === 1) {
    const punkt = sted.punkter[0];
    const taltekst = medAntal && tal ? ` · ${tal}` : '';
    if (!sted.begivenheder) return `${kortPopupTekst(punkt, periode)}${taltekst}`;
    const [navn, ...andreNavne] = stednavneMedDetaljer(punkt.navn, sted.begivenheder);
    return `${[kortPopupTekst(punkt, periode, navn), ...andreNavne].join(' · ')}${taltekst}`;
  }
  const antal = medAntal && tal ? ` · ${tal}` : '';
  const navn = stednavneMedDetaljer(sted.navn, sted.begivenheder ?? []).join(' · ');
  return `${navn}${antal}${sted.omtrentlig !== 'ingen' ? ' · omtrentlig placering' : ''}${periodeNote(sted.punkter, periode)}`;
}
