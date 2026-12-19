const MAANEDER = [
  'januar', 'februar', 'marts', 'april', 'maj', 'juni',
  'juli', 'august', 'september', 'oktober', 'november', 'december',
];

export function formaterKopiDato(skrevet: number | null): string | null {
  if (skrevet === null) return null;
  const dato = new Date(skrevet);
  if (Number.isNaN(dato.getTime())) return null;
  return `${dato.getDate()}. ${MAANEDER[dato.getMonth()]}`;
}
