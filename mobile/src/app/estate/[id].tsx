import { Redirect, useLocalSearchParams } from 'expo-router';

export default function Omdirigering() {
  const { id } = useLocalSearchParams<{ id: string }>();
  return <Redirect href={{ pathname: '/besiddelse/[id]', params: { id } }} />;
}
