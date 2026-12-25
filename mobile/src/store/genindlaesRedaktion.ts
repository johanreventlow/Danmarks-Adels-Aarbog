import { Alert } from 'react-native';
import { useStore } from './useStore';

// Hent redaktionens data igen efter en gemt ændring. Skærmene beholder de hidtidige data imens og ved en fejl (R39-13),
// så en fejl skal siges højt: ellers ligner en forældet liste en opdateret.
export async function genindlaesRedaktion(): Promise<void> {
  if (await useStore.getState().loadRedaktionModel(true) !== 'fejl') return;
  Alert.alert('Listerne er ikke opdateret', 'Ændringen er gemt, men de nyeste data kunne ikke hentes. Du ser de hidtidige.', [
    { text: 'Luk', style: 'cancel' },
    { text: 'Prøv igen', onPress: () => { void genindlaesRedaktion(); } },
  ]);
}
