// Kildeangivelsen på en oplysning, som redaktionen ser den. Delt af oplysningskortene (Redaktion.tsx) og
// ejerforholdenes »Tilføjet af redaktionen · <kilde, side>« (redaktionRead.ts). Kun typeimport: ingen kørselscyklus.
import type { Oplysning } from './redaktionRead';

// Redaktørens egne noter til oplysningen; de vises kun i redaktionen (#552). Samme regel som kildeAf: ved en registreret kilde
// er teksten kun en note, når citationen har kvalitet.
export function noteAf(o: Oplysning): string | null {
  const noter = o.uforanderlig === false
    ? o.kilder.filter((k) => k.sourceId == null || k.kvalitet != null).map((k) => k.citatTekst?.trim() ?? '').filter((t) => t !== '' && t !== '(kilde mangler)') : [];
  return noter.length ? [...new Set(noter)].join('; ') : null;
}

// Eksporteret for testbarhed. Redaktionelt tilføjede oplysninger (opretFakta/tilfoejOplysning/
// redigerOplysning) har ALDRIG en linket source (source_id er hardkodet NULL i red_*_fakta —
// "PoC: kilde er fritekst", schema.sql) — deres eneste kilde-spor er citat_tekst (fritekst-feltet
// redaktøren selv udfylder). At kun vise sourceTitel/side betød derfor at ALLE redaktionelt
// tilføjede oplysninger fremstod som "ingen kilde", selvom redaktøren rent faktisk havde
// indtastet en kildeangivelse (brugerfund 2026-07-23).
export const kildeAf = (o: Oplysning): string => {
  const k = o.kilder[0];
  if (!k) return 'ingen kilde';
  // #389: samme regel som databasens udgavens_ord — en citation er kun »vurdering«, når den er sekundær, påstanden
  // er redaktørens egen (uforanderlig === false; mangler feltet, regnes den som importeret) og kilden er en DAA-udgave.
  const vurdering = k.kvalitet === 'sekundær' && o.uforanderlig === false && k.sourceSlags === 'DAA-udgave';
  // #388: citation.side er PDF-siden; vis kun bogens trykte side (side_trykt), ellers kun værket — som læserfladen.
  const kilde = [k.sourceUdgave ?? k.sourceTitel, k.sideTrykt ? `s. ${k.sideTrykt}` : null].filter(Boolean).join(', ');
  // Noten (citat_tekst) vises kun på redaktørens egen påstand (uforanderlig === false) med en citation, der har kvalitet,
  // dvs. bundet gennem kildevælgeren. En importeret citations citat_tekst er bogens ordlyd, og #388's 22 scriptbundne
  // rettelser (kvalitet NULL) har en citat_tekst, der gentager hele kildeangivelsen — den ville stå dobbelt (valg A 1/12).
  const note = o.uforanderlig === false && k.kvalitet != null && k.citatTekst ? ` · ${k.citatTekst}` : '';
  return (kilde ? `${kilde}${note}${vurdering ? ' (vurdering)' : ''}` : '') || k.citatTekst || 'ingen kilde';
};
