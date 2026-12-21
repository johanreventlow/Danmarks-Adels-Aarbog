// Spejler private.er_relativ_ordlyd i SQL med samme blanktegn ved markørerne (»Y Kirke s.st.«, »smst.«, »s.m.«, »s.å.«).
// Delt mellem web og mobil: en relativ ordlyd må aldrig være en navneform.
const RELATIV_ORDLYD = /(^|[ \t\n\r\f\v(,])(s\.[ \t\n\r\f\v]?st\.|smst\.|s\.[ \t\n\r\f\v]?m\.|s\.[ \t\n\r\f\v]?[åÅ]\.)($|[ \t\n\r\f\v),;])/i;

export function erRelativOrdlyd(tekst: string | null): boolean {
  return tekst !== null && RELATIV_ORDLYD.test(tekst);
}
