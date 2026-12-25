import { useLocalSearchParams } from 'expo-router';
import { TraeSkaerm } from '@/components/TraeSkaerm';
import { MinimumTypeSize } from '@/components/Typography';
import { Type } from '@/theme/tokens';

export default function SlaegtensStamtrae() {
  const { slug, fokus } = useLocalSearchParams<{ slug: string; fokus?: string }>();
  return (
    <MinimumTypeSize.Provider value={Type.label.fontSize}>
      <TraeSkaerm trae="slaegt" slug={slug} fokus={fokus} />
    </MinimumTypeSize.Provider>
  );
}
