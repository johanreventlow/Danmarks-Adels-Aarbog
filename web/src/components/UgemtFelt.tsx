// Melder ét felt som ugemt (#552). Som komponent, fordi en formular kan have et skiftende antal felter eller poster, og en hook
// ikke kan kaldes i en løkke. Viser intet.
import { useUgemt } from '../data/ugemt';

export function UgemtFelt(felt: Parameters<typeof useUgemt>[0]) {
  useUgemt(felt);
  return null;
}
