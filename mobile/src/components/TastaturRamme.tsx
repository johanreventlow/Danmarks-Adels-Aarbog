// Ramme til bund-ark med søgefelt i en <Modal>. Tastaturet på iOS dækker ellers arkets
// nederste del: en kort resultatliste lå helt bag tastaturet og kunne ikke vælges.
// KeyboardAvoidingView gør rammen lavere med tastaturets højde, så arket (lagt i bunden)
// står oven på tastaturet. Kun iOS (som LoginSheet); ikke afprøvet på Android.
import type { ReactNode } from 'react';
import { KeyboardAvoidingView, Platform } from 'react-native';

export function TastaturRamme({ children }: { children: ReactNode }) {
  return (
    <KeyboardAvoidingView
      testID="tastatur-ramme"
      style={{ flex: 1 }}
      behavior={Platform.OS === 'ios' ? 'padding' : undefined}>
      {children}
    </KeyboardAvoidingView>
  );
}
