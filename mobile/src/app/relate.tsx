import { Redirect, useLocalSearchParams } from 'expo-router';

export default function Omdirigering() {
  const { a, b } = useLocalSearchParams<{ a?: string; b?: string }>();
  return <Redirect href={{ pathname: '/slaegtskab', params: { a, b } }} />;
}
