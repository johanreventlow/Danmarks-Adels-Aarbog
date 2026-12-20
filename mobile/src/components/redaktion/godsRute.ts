// #749: et ejerforhold kræver kilde, så personsiden skriver det ikke selv, men sender redaktøren til godsets skærm
// med personen forvalgt. Intet åbner af sig selv; godsets skærm viser en fremhævet knap »+ Tilføj <navn> som ejer«.
export function godsRuteMedForvalg(personId: string, v: { objektId: string; navn: string }) {
  return {
    pathname: '/redaktion/entitet/materiale',
    params: { type: 'gods', id: v.objektId, navn: v.navn, forvalgtPersonId: personId },
  };
}
