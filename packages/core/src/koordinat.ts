// Koordinat-tekst til/fra kortredaktøren (#602): redaktøren indsætter fx »54.265224, 10.391033« fra
// et kort eller »54,265224 10,391033« fra et dansk regneark. Lat står først.

export type KoordinatSvar = { lat: number; lon: number } | { fejl: string };

const TAL = /^[+-]?\d+(?:[.,]\d+)?$/;

export function parseKoordinat(tekst: string): KoordinatSvar {
  const t = (tekst ?? '').trim();
  if (!t) return { fejl: 'Skriv to tal: bredde og længde, fx 55.123457, 10.876543.' };

  let dele: string[];
  if (t.includes(';')) {
    dele = t.split(';').map((d) => d.trim());
  } else if (/,\s/.test(t) && t.split(/,\s+/).length === 2) {
    // »54,2, 10,3«: komma + mellemrum skiller de to tal; komma uden mellemrum er decimaltegn.
    dele = t.split(/,\s+/).map((d) => d.trim());
  } else {
    dele = t.split(/\s+/);
  }
  if (dele.length !== 2 || !dele.every((d) => TAL.test(d))) {
    return { fejl: 'Kunne ikke læse to tal. Skriv fx 55.123457, 10.876543 (komma + mellemrum mellem tallene).' };
  }
  const lat = Number(dele[0].replace(',', '.'));
  const lon = Number(dele[1].replace(',', '.'));
  if (!Number.isFinite(lat) || !Number.isFinite(lon)) return { fejl: 'Kunne ikke læse to tal.' };
  if (lat < -90 || lat > 90) return { fejl: 'Bredden skal ligge mellem -90 og 90.' };
  if (lon < -180 || lon > 180) return { fejl: 'Længden skal ligge mellem -180 og 180.' };
  return { lat, lon };
}

export function formatKoordinat(lat: number, lon: number): string {
  return `${lat.toFixed(6)}, ${lon.toFixed(6)}`;
}

// Sand når punktet ligger uden for Nordeuropa (lat 30–72, lon −30–60) — typisk fordi længde og bredde er byttet.
export function muligvisByttet(lat: number, lon: number): boolean {
  return lat < 30 || lat > 72 || lon < -30 || lon > 60;
}
