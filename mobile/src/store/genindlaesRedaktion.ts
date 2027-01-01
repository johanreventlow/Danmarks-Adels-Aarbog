import { Alert } from 'react-native';
import { useStore } from './useStore';

const brugerId = () => useStore.getState().session?.user?.id;

// Hent redaktionens data igen, fx efter en gemt ændring. Skærmene beholder de hidtidige data imens og ved en fejl
// (R39-13), så en fejl skal siges højt: ellers ligner en forældet liste en opdateret. `efter` køres, når hentningen er
// lykkedes (også efter »Prøv igen«) eller en nyere har taget over. Er brugeren logget ud eller skiftet, sker der intet.
// `uafklaret`: skrivningen fik intet svar, så beskeden må ikke påstå, at noget er gemt.
export async function genindlaesRedaktion(efter?: () => void, { uafklaret = false } = {}): Promise<void> {
  const bruger = brugerId();
  if (!bruger) return; // et gem, der lander efter logout
  const udfald = await useStore.getState().loadRedaktionModel(true);
  if (brugerId() !== bruger) return;
  if (udfald !== 'fejl') { efter?.(); return; }
  Alert.alert('Listerne er ikke opdateret',
    `De nyeste data kunne ikke hentes, så du ser de hidtidige.${uafklaret ? '' : ' Ændringer, du har gemt, er gemt.'}`, [
      { text: 'Luk', style: 'cancel' },
      { text: 'Prøv igen', onPress: () => { if (brugerId() === bruger) void genindlaesRedaktion(efter, { uafklaret }); } },
    ]);
}
