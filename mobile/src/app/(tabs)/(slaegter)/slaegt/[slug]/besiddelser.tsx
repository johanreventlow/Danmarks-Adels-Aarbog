import { useLocalSearchParams } from 'expo-router';
import BesiddelserSkaerm from '@/components/BesiddelserSkaerm';
import KortSkaerm from '@/components/KortSkaerm';

export default function Besiddelser() {
  const { slug, visning } = useLocalSearchParams<{ slug: string; visning?: string }>();
  return visning === 'kort' ? <KortSkaerm fane={false} slug={slug} /> : <BesiddelserSkaerm slug={slug} />;
}
