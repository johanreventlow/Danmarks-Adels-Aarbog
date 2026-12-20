// #749: et ejerforhold kræver kilde, så personsiden skriver det ikke selv, men sender redaktøren til godsets skærm
// med personen forvalgt (Tilføj ejer-arket åbner dér).
export function godsRuteMedForvalg(personId: string, v: { objektId: string; navn: string }) {
  return {
    pathname: '/redaktion/entitet/materiale',
    params: { type: 'gods', id: v.objektId, navn: v.navn, forvalgtPersonId: personId },
  };
}
