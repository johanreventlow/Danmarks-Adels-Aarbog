import { useLocalSearchParams } from 'expo-router';
import BesiddelserSkaerm from '@/components/BesiddelserSkaerm';
import KortSkaerm from '@/components/KortSkaerm';

export default function Besiddelser() {
  const { visning } = useLocalSearchParams<{ visning?: string }>();
  return visning === 'kort' ? <KortSkaerm fane={false} /> : <BesiddelserSkaerm />;
}
