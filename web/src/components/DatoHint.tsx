// Datoen i redaktionens oplysningsformularer: hvornår den har sit eget felt, hvad der sendes, og hvordan den bliver forstået.
// Delt af den gamle personskærm og den samlede side (#552).
import { TEKST_DATO_TYPER } from '@daa/core';
import { datoGraenserFor, DATE_FELT, FELT_FAKTATYPE, TEKST_DATO_FELT } from '../data/redaktionWrite';
import { T } from '../theme';
import { datoForstaaet } from './KildeFelt';

// skilt (#564): et rent datofelt (fødsel, død …), hvis viste værdi er mere end datoen (»21. nov. 1943 i Tegernsee«,
// »Altenhof«), får ved redigering et eget datofelt, så værdien ikke bliver til datoteksten.
export const harEgetDatofelt = (felt: string, skilt: boolean): boolean => TEKST_DATO_FELT.has(felt) || (skilt && DATE_FELT.has(felt));

export const datoPayload = (felt: string, skilt: boolean, dato: string): { payload?: { dateRaw: string } } =>
  (harEgetDatofelt(felt, skilt) ? { payload: { dateRaw: dato } } : {});

// »Forstået som …« under datoen: viser de grænser, der faktisk gemmes (samme datoGraenserFor som skrivningen). Datoteksten
// står i det separate datofelt, når formularen har et, ellers i værdifeltet.
// Ved redigering (gammel) beholder databasen de gamle grænser, når datoteksten er uændret og de findes (fx importens
// udledte grænser for »s.å.«), og et tomt datofelt beholder den gamle dato — så det vises i stedet for læserens bud.
// Har den gamle grænser uden datotekst, og er det et »nævnt«-år, en dåb eller en begravelse, er de læst ud af ordene (#883): nye ord uden dato
// får ingen (red_edit_oplysning).
export function DatoHint({ felt, vaerdi, dato, skilt = false, gammel }: {
  felt: string; vaerdi: string; dato: string; skilt?: boolean;
  gammel?: { dateRaw?: string | null; min?: string | null; max?: string | null };
}) {
  if (!DATE_FELT.has(felt) && !TEKST_DATO_FELT.has(felt)) return null;
  const egetFelt = harEgetDatofelt(felt, skilt);
  const sendt = egetFelt ? dato.trim() : vaerdi;
  const raw = sendt.trim();
  const stil = { fontSize: 12.5, color: T.inkMuted, marginTop: 6 } as const;
  if (!raw) {
    if (!gammel || !egetFelt) return null;
    if (gammel.dateRaw) return <div style={stil}>Tomt datofelt: den gamle dato ({gammel.dateRaw}) beholdes.</div>;
    return TEKST_DATO_TYPER.has(FELT_FAKTATYPE[felt]) && (gammel.min || gammel.max)
      ? <div style={stil}>Skriv datoen i datofeltet, hvis du ændrer ordene. Ellers tæller oplysningen ikke med i »nævnt«-år.</div>
      : null;
  }
  if (gammel && sendt === gammel.dateRaw && (gammel.min || gammel.max)) {
    return <div style={stil}>Forstået som {datoForstaaet(gammel.min ?? null, gammel.max ?? null)} (uændret)</div>;
  }
  const nye = datoGraenserFor(raw, felt);
  return nye
    ? <div style={stil}>Forstået som {datoForstaaet(nye.min, nye.max)}</div>
    : <div style={{ ...stil, color: T.danger }}>Kan ikke læses som dato. Den gemmes uden datogrænser og tæller derfor ikke med i fx »på denne dag«.</div>;
}
