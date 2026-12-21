import { Redirect, useLocalSearchParams } from 'expo-router';

export default function Omdirigering() {
  const { q } = useLocalSearchParams<{ q?: string }>();
  return <Redirect href={{ pathname: '/soeg', params: { q } }} />;
}
