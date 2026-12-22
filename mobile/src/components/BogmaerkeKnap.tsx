import { useRouter } from 'expo-router';
import { Pressable } from 'react-native';
import { useFaellesBogmaerker } from '../navigation/BogmaerkerProvider';
import { NavigationSize } from '../theme/tokens';
import { BookmarkIcon } from './BookmarkIcon';

/** Gem eller fjern en person (#820, R38-17). Uden login fører den til Min side, som på forsidens kort. */
export function BogmaerkeKnap({ id, navn }: { id: string; navn: string }) {
  const router = useRouter();
  const { has, toggle, canSave } = useFaellesBogmaerker();
  const gemt = has(id);
  return (
    <Pressable accessibilityRole="button" accessibilityLabel={gemt ? `Fjern gemning af ${navn}` : `Gem ${navn}`}
      onPress={() => (canSave ? toggle(id) : router.push('/min-side'))}
      style={{ width: NavigationSize.pressTarget, height: NavigationSize.pressTarget, alignItems: 'center', justifyContent: 'center' }}>
      <BookmarkIcon filled={gemt} />
    </Pressable>
  );
}
