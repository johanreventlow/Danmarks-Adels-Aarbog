import { useLocalSearchParams } from 'expo-router';
import { TraeSkaerm } from '@/components/TraeSkaerm';

export default function SlaegtensStamtrae() {
  const { fokus } = useLocalSearchParams<{ fokus?: string }>();
  return <TraeSkaerm trae="slaegt" fokus={fokus} />;
}
