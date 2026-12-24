// Beskeder, som svarene på den samlede side deler (#552).

/** Noget andet er gemt, siden formularen åbnede. `henter`: siden viser stadig det gamle. */
export const aendretImens = (genhentFejl: boolean, henter: boolean, hvad = 'Oplysningen'): string =>
  (genhentFejl ? `${hvad} er ændret imens, men siden kunne ikke hentes igen. Tryk på »Prøv igen«, før du retter.`
    : henter ? `${hvad} er ændret imens. Siden hentes igen…`
      : `${hvad} er ændret imens. Siden er hentet igen, så se på den, før du retter.`);

export const UDEN_EVIDENS = 'Oplysningen kan ikke rettes, før redaktionens oplysninger er hentet igen.';
