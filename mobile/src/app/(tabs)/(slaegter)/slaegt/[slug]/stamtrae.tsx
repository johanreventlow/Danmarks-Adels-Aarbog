import { useLocalSearchParams } from 'expo-router';
import { TraeSkaerm } from '@/components/TraeSkaerm';
import { MinimumTypeSize } from '@/components/Typography';
import { Type } from '@/theme/tokens';

export default function SlaegtensStamtrae() {
  const { fokus } = useLocalSearchParams<{ fokus?: string }>();
  return (
    <MinimumTypeSize.Provider value={Type.label.fontSize}>
      <TraeSkaerm trae="slaegt" fokus={fokus} />
    </MinimumTypeSize.Provider>
  );
}
