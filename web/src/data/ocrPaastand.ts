// OCR-rettelse af kildepåstand (decisions 2026-11-20): retter en importeret kildepåstand på stedet via
// red_ret_ocr_paastand i stedet for at lægge en ny påstand ved siden af (red_edit_oplysning). Ren logik;
// databasen er den autoritative grænse — dette er kun hvad editoren tilbyder og sender.
import { normaliserOcrDato } from '@daa/core';
import type { FeltEvidens, Oplysning } from './redaktionRead';
import { DATE_FELT } from './redaktionWrite';

export type OcrPaastandArgs = {
  p_assertion_id: number;
  p_forventet: Record<string, unknown>;
  p_ny: Record<string, unknown>;
};

function kildeIds(o: Oplysning): { ids: number[]; fritekst: boolean } {
  const ids = [...new Set(o.kilder.map((k) => k.sourceId).filter((id): id is number => id != null))].sort((a, b) => a - b);
  return { ids, fritekst: o.kilder.some((k) => k.sourceId == null) };
}

// Formen følger feltet (DATE_FELT → date_raw, ellers vaerdi_tekst), ikke hvad påstanden tilfældigvis bærer: en titel
// kan have både tekst og dato (183 i prod, målt 2026-11-20), og den skal rettes som tekst.
export type LaesefejlForm = 'tekst' | 'dato';
// Feltets egen form; en kalder, der lader redaktøren vælge mellem tekst og dato, giver formen med.
export const feltetsForm = (f: FeltEvidens): LaesefejlForm => (DATE_FELT.has(f.felt) ? 'dato' : 'tekst');
function formensVaerdi(f: FeltEvidens, o: Oplysning, form = feltetsForm(f)): string | null | undefined {
  return form === 'dato' ? o.dateRaw : o.vaerdiTekst;
}

// Bogens ord med datogrænser, der er læst ud af dem (databasens regel tekst_dato for disse slags, #883): ingen datotekst og
// mindst én grænse. red_ret_ocr_paastand afviser altid sådan en påstand, for de nye ord ville beholde de gamle grænser.
const TEKST_DATO_TYPER = new Set(['floruit', 'dåb', 'begravelse']);
export const harLaesteGraenser = (f: FeltEvidens, o: Oplysning): boolean =>
  TEKST_DATO_TYPER.has(f.faktatype) && o.dateRaw === null && (o.dato?.min != null || o.dato?.max != null);
export const LAESTE_GRAENSER = 'Kan ikke rettes som læsefejl her, fordi datoen er læst ud af ordene. Skriv i stedet en ny oplysning med datoen.';

// Importeret kildepåstand med præcis én kilde og ingen fritekst-citation (samme regel som RPC'en), og formens
// kolonne findes på påstanden.
export function kanRetteLaesefejl(f: FeltEvidens, o: Oplysning, form?: LaesefejlForm): boolean {
  if (o.uforanderlig === false || o.vaerdiTekst === undefined || o.dateRaw === undefined || harLaesteGraenser(f, o)) return false;
  if (formensVaerdi(f, o, form) == null) return false;
  const { ids, fritekst } = kildeIds(o);
  return ids.length === 1 && !fritekst;
}

// Formularens startværdi: den kolonne, rettelsen skriver.
export function laesefejlStartvaerdi(f: FeltEvidens, o: Oplysning, form?: LaesefejlForm): string {
  return formensVaerdi(f, o, form) ?? '';
}

// null = intet at sende: kan ikke rettes, mangler rå kolonner, tom/uændret værdi, eller dato der ikke kan fortolkes
// og ikke er bekræftet.
export function byggOcrPaastand(
  f: FeltEvidens, o: Oplysning, ny: string, bekraeftUfortolkelig: boolean, form = feltetsForm(f),
): OcrPaastandArgs | null {
  if (!kanRetteLaesefejl(f, o, form)) return null;
  const vaerdi = ny.trim();
  if (vaerdi === '') return null;
  const p_forventet = {
    fact_id: f.factId, faktatype: f.faktatype, vaerdi_tekst: o.vaerdiTekst, date_raw: o.dateRaw,
    valgt_assertion_id: f.konklusionAssertionId, citation_sources: kildeIds(o).ids,
  };
  if (form === 'dato') {
    if (o.dateRaw == null || vaerdi === o.dateRaw) return null;
    const info = normaliserOcrDato(vaerdi);
    if (!info.understood && !bekraeftUfortolkelig) return null;
    return {
      p_assertion_id: o.assertionId, p_forventet,
      p_ny: {
        date_raw: vaerdi,
        date_min: info.understood ? info.min : null,
        date_max: info.understood ? info.max : null,
        date_qualifier: info.understood ? info.qualifier : null,
        date_certainty: info.understood ? info.certainty : null,
      },
    };
  }
  if (o.vaerdiTekst == null || vaerdi === o.vaerdiTekst) return null;
  return { p_assertion_id: o.assertionId, p_forventet, p_ny: { vaerdi_tekst: vaerdi } };
}
