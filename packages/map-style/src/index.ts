export { daaKortStil } from './stil';
export { standardKortStil } from './standard';
export { protomapsKilde } from './kilde';
export { TRAE_MOENSTRE } from './moenster';
export { KORT_SKRIFTER, KORT_FARVER, PAPIR } from './farver';

// Minikortet (person-/godsside) og dets fuldskærm starter højst på landsdelsniveau, så man kan se, hvor i landet
// stedet ligger — også ved ét punkt (PE 20/12: 8, efter telefontest 7; før 10.5 = byniveau, PE 2/12). Brugeren kan
// selv zoome ind i fuldskærm.
export const MINI_MAX_ZOOM = 7;
export { kirkerOgHerregaarde } from './navnelag';
export { KLYNGE_MAX_ZOOM, KLYNGE_RADIUS_PX, skyggeLag, SKYGGE_ID, SKYGGE_MIN_ZOOM } from './skygge';
