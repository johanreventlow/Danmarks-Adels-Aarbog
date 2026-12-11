// Hover-teksten på et kortpunkt (kort spor 2, spec F »klikboksen«): »<navn> (<type>)« og evt. hvor sikkert punktet
// står. Ren funktion, så den kan testes uden kort; mobilen har ingen hover, men kan genbruge den.
import { periodeStatus, stedEtiket, type KortStedSamlet, type Periode } from '@daa/core';
import type { GeoPoint } from '../data/types';

// Typer, hvor parentesen fortæller læseren noget: punktet står for hele byen/sognet/bydelen, eller for én bygning.
// Gods, kirke, gade o.l. siger navnet selv; land/region giver aldrig et punkt.
const VIST_TYPE = new Set(['by', 'sogn', 'bydel', 'bygning', 'herred', 'amt']);

export function kortPopupTekst(p: GeoPoint, periode?: Periode | null): string {
  // Et godspunkts navn er godsets, mens stedType er stedet, punktet stammer fra (fx sognet) — ingen parentes dér.
  const type = p.kind !== 'estate' && p.stedType && VIST_TYPE.has(p.stedType) ? ` (${p.stedType})` : '';
  const laantFra = p.laantFra && p.laantFra !== p.navn ? p.laantFra : null;
  const sikkerhed = laantFra ? ` · placeret ved ${laantFra}` : p.laantFra || p.omtrentlig ? ' · omtrentlig placering' : '';
  let periodeTekst = '';
  if (periode) {
    const status = periodeStatus(p, periode);
    if (status === 'uden-aar') periodeTekst = ' · uden årstal';
    if (status === 'inde' && periodeStatus({
      aar: p.aar.filter((s) => !s.omtrentlig), aarUfuldstaendig: false,
    }, periode) !== 'inde') periodeTekst = ' · periode omtrentlig';
  }
  const navn = p.kind === 'estate' ? p.navn : stedEtiket(p);
  return `${navn}${type}${sikkerhed}${periodeTekst}`;
}

/** Hover-tekst for et samlet sted: ét punkt som før; ellers navn, antal og om placeringen er omtrentlig. */
export function kortStedPopupTekst(sted: KortStedSamlet, periode?: Periode | null, medAntal = true): string {
  if (sted.punkter.length === 1 && (sted.begivenheder?.length ?? 0) <= 1) {
    const punkt = sted.punkter[0];
    const begivenhed = sted.begivenheder?.[0];
    if (begivenhed) return kortPopupTekst(begivenhed, periode);
    return kortPopupTekst(sted.begivenheder ? { ...punkt, detalje: null } : punkt, periode);
  }
  const enhed = sted.antal === 1 ? 'person/gods' : 'personer/godser';
  const antal = medAntal ? ` · ${sted.antal} ${enhed}` : '';
  // Bogens detaljer samles i én parentes efter stedets navn: »Testrup Kirke (koret, kapellet)«.
  const detaljer = [...new Set((sted.begivenheder ?? []).flatMap((p) => (p.detalje?.trim() ? [p.detalje.trim()] : [])))];
  const navn = detaljer.length ? `${sted.navn} (${detaljer.join(', ')})` : sted.navn;
  return `${navn}${antal}${sted.omtrentlig !== 'ingen' ? ' · omtrentlig placering' : ''}`;
}
