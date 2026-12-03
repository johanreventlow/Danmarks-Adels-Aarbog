// Hover-teksten på et kortpunkt (kort spor 2, spec F »klikboksen«): »<navn> (<type>)« og evt. hvor sikkert punktet
// står. Ren funktion, så den kan testes uden kort; mobilen har ingen hover, men kan genbruge den.
import type { GeoPoint } from '../data/types';

// Typer, hvor parentesen fortæller læseren noget: punktet står for hele byen/sognet/bydelen, eller for én bygning.
// Gods, kirke, gade o.l. siger navnet selv; land/region giver aldrig et punkt.
const VIST_TYPE = new Set(['by', 'sogn', 'bydel', 'bygning', 'herred', 'amt']);

export function kortPopupTekst(p: GeoPoint): string {
  // Et godspunkts navn er godsets, mens stedType er stedet, punktet stammer fra (fx sognet) — ingen parentes dér.
  const type = p.kind !== 'estate' && p.stedType && VIST_TYPE.has(p.stedType) ? ` (${p.stedType})` : '';
  const laantFra = p.laantFra && p.laantFra !== p.navn ? p.laantFra : null;
  const sikkerhed = laantFra ? ` · placeret ved ${laantFra}` : p.laantFra || p.omtrentlig ? ' · omtrentlig placering' : '';
  return `${p.navn}${type}${sikkerhed}`;
}
