import { createContext, useContext, type ReactNode } from 'react';
import { useBookmarks } from '../lib/bookmarks';
import { useStore } from '../store/useStore';

const BogmaerkerContext = createContext<ReturnType<typeof useBookmarks> | null>(null);

export function BogmaerkerProvider({ children }: { children: ReactNode }) {
  const brugerId = useStore((s) => s.session?.user.id ?? null);
  const canonMap = useStore((s) => s.canonicalIdById);
  const bogmaerker = useBookmarks(brugerId, canonMap);

  return <BogmaerkerContext.Provider value={bogmaerker}>{children}</BogmaerkerContext.Provider>;
}

export function useFaellesBogmaerker() {
  const bogmaerker = useContext(BogmaerkerContext);
  if (!bogmaerker) throw new Error('Bogmærker kræver BogmaerkerProvider');
  return bogmaerker;
}
