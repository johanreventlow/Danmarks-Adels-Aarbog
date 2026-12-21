// Tastaturets højde (0 når det er nede), holdt på skærmen selv.
//
// Hvorfor ikke ScrollView's automaticallyAdjustKeyboardInsets: iOS-koden sætter kun indsættet,
// når tastaturet ændrer sig. Søg-fanen skifter fra alfabet-listen til resultatlisten, MENS
// tastaturet er oppe; den nye liste hørte aldrig om tastaturet, og de nederste resultater lå
// bag det (set på iPhone 29/11). En hook på skærmen overlever skiftet, og Keyboard.metrics()
// giver højden, hvis tastaturet allerede er oppe, når skærmen monteres.
import { useEffect, useState } from 'react';
import { Keyboard, Platform } from 'react-native';

export function useTastaturHoejde(): number {
  const [hoejde, setHoejde] = useState(() => Keyboard.metrics()?.height ?? 0);
  useEffect(() => {
    const vis = Platform.OS === 'ios' ? 'keyboardWillShow' : 'keyboardDidShow';
    const skjul = Platform.OS === 'ios' ? 'keyboardWillHide' : 'keyboardDidHide';
    const a = Keyboard.addListener(vis, (e) => setHoejde(e.endCoordinates.height));
    const b = Keyboard.addListener(skjul, () => setHoejde(0));
    return () => { a.remove(); b.remove(); };
  }, []);
  return hoejde;
}

// Bundmargen til en liste, der går ned til skærmens bund (evt. over fanebjælken). Hele
// tastaturhøjden er altid mindst lige så stor som det stykke, tastaturet dækker af listen,
// så sidste række kan altid rulles fri; prisen er lidt tom plads under den.
export function listeBundMargen(basis: number, tastatur: number): number {
  return tastatur > 0 ? Math.max(basis, tastatur + 24) : basis;
}
