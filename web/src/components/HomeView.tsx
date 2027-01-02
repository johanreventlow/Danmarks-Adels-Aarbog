// Hovedsiden (webredesign fase 4, tegningen »Hovedside A · Værket«): titel, søgning og »Er vi i familie?« ·
// højst seks slægter, de fulgte først, og link til resten (trin A2) · feedet.
//
// Bevidst udeladt: »Nyt i Aarbogen« (der findes ingen nyhedsdata), slægtsbeskrivelse og våben på
// registerkortet (intet opdigtet; våbnet står som mærke, når slægten har et), filterknapper og sidefod fra tegningen.
// »Redaktionen foreslår« (forsideStartpersoner i data/home.ts) flytter til slægtens forside (fase 5).
import { useEffect, useMemo, useState } from 'react';
import { T } from '../theme';
import { radius } from '@daa/theme';
import { Link } from '../Link';
import { navigate } from '../router';
import { forsideSlaegter } from '@daa/core';
import { soegPath } from '../data/nav';
import { useSlaegter } from '../data/useSlaegter';
import { FeedStreamView } from './feed/FeedStreamView';
import { SlaegtsKortListe } from './SlaegtsKort';
import { fetchFeedPins } from '../data/feedPins';
import { laesBesoegte, laesFulgte } from '../data/egneSlaegter';
import type { FeedPinInput } from '@daa/feed';
import type { Model } from '../data/types';
import type { ArmsItem, EstateItem } from '../data/public';

// Foreløbig farve til forsidens søgeboks (projektejeren 6/12): dæmpet rosenbrun mellem beige og bordeaux.
// Findes ikke i designsystemet endnu; bliver den, skal den ind i Claude Design og derfra i packages/theme.
const SOEGEBOKS_ROSENBRUN = '#e8d5cf';

const etiket = { margin: 0, fontFamily: T.mono, fontSize: 11, letterSpacing: '.16em', textTransform: 'uppercase', color: T.goldInk, fontWeight: 400 } as const;

export function HomeView({
  model, estates, onPickPerson, onBrowseAll, onOpenEstate,
  arms, meId, focusId, bookmarkedIds, bookmarksReady, bookmarkHydrationVersion, bookmarkOwnerId,
  hasBookmark, onSaveBookmark, onOpenArms, onOpenSlaegt,
}: {
  model: Model | null;
  estates: EstateItem[] | null;
  onPickPerson: (id: string) => void;
  onBrowseAll: () => void;
  onOpenEstate: (id: string) => void;
  arms: ArmsItem[] | null;
  meId: string | null;
  focusId: string | null;
  bookmarkedIds: string[];
  bookmarksReady: boolean;
  bookmarkHydrationVersion: number;
  bookmarkOwnerId: string | null;
  hasBookmark: (id: string) => boolean;
  onSaveBookmark: (id: string) => void;
  onOpenArms: (slug?: string) => void;
  onOpenSlaegt: (aId: string, bId: string) => void;
}) {
  // Redaktionens fastgjorte kort skal stå først i feedet; feedet monteres derfor først, når
  // pins er hentet (ellers kom de efter første uddeling). fetchFeedPins giver [] ved fejl.
  const [feedPins, setFeedPins] = useState<FeedPinInput[] | null>(null);
  const [q, setQ] = useState('');
  useEffect(() => {
    let alive = true;
    void fetchFeedPins().then((pins) => { if (alive) setFeedPins(pins); }, () => { if (alive) setFeedPins([]); });
    return () => { alive = false; };
  }, []);

  const { slaegter } = useSlaegter();
  const vist = useMemo(() => forsideSlaegter(slaegter, laesFulgte(), laesBesoegte()), [slaegter]);

  return (
    <div style={{ padding: 'clamp(24px, 4vw, 40px) clamp(16px, 4vw, 44px) 54px', maxWidth: 1140, margin: '0 auto' }}>
      {/* Toppen står i en dæmpet rosenbrun med bordeaux-kant, så søgningen skiller sig ud fra registret og feedet
          uden at dominere (projektejeren 6/12: fuld bordeaux var for dominerende, beige for bleg). */}
      <header style={{ background: SOEGEBOKS_ROSENBRUN, border: '1px solid rgba(136,26,51,0.18)', borderRadius: radius.sheet, padding: 'clamp(24px, 5vw, 56px)' }}>
        <div style={{ maxWidth: 720 }}>
          <p style={{ ...etiket, color: T.bordeauxStrong }}>Danmarks Adels Aarbog</p>
          <h1 style={{ margin: '10px 0 0', fontFamily: T.serif, fontSize: 'clamp(34px, 6vw, 52px)', lineHeight: 1.05, fontWeight: 600, color: T.ink }}>Slå op i Aarbogen</h1>
          <p style={{ margin: '12px 0 0', fontFamily: T.sans, fontSize: 16, lineHeight: 1.5, color: T.inkSecondary }}>
            Find en person i de slægter, Aarbogen har lagt ind, eller begynd i en slægt.
          </p>
          <form role="search" onSubmit={(e) => { e.preventDefault(); navigate(soegPath(q.trim())); }} style={{ display: 'flex', gap: 8, marginTop: 24 }}>
            <label htmlFor="forside-soeg" style={{ position: 'absolute', left: -9999 }}>Søg efter en person</label>
            <input id="forside-soeg" type="search" value={q} onChange={(e) => setQ(e.target.value)} placeholder="Søg efter navn eller årstal"
              style={{ flex: 1, minWidth: 0, fontFamily: T.sans, fontSize: 16, lineHeight: '22px', padding: '13px 16px', borderRadius: radius.field, border: `1px solid ${T.lineStrong}`, background: T.surfaceRaised, color: T.ink }} />
            <button type="submit" style={{ fontFamily: T.sans, fontSize: 15, fontWeight: 600, padding: '13px 22px', borderRadius: radius.field, border: 0, background: T.bordeaux, color: T.onBordeaux, cursor: 'pointer' }}>Søg</button>
          </form>
          <Link href="/slaegtskab" style={{ display: 'inline-flex', alignItems: 'center', minHeight: 44, marginTop: 8, fontFamily: T.sans, fontSize: 15, fontWeight: 600, color: T.bordeauxStrong }}>Er vi i familie? Find slægtskabet mellem to personer →</Link>
        </div>
      </header>

      <section aria-labelledby="forside-register" style={{ marginTop: 40 }}>
        <h2 id="forside-register" style={etiket}>Slægtsregistret</h2>
        <SlaegtsKortListe slaegter={vist} model={model} flere={slaegter.length > 1} />
        {vist.length < slaegter.length && (
          <p style={{ margin: '14px 0 0', fontFamily: T.sans, fontSize: 14 }}>
            <Link href="/slaegter" style={{ color: T.bordeaux, fontWeight: 600 }}>Se alle {slaegter.length} slægter →</Link>
          </p>
        )}
      </section>

      <section aria-labelledby="forside-feed" style={{ marginTop: 40 }}>
        <h2 id="forside-feed" style={{ ...etiket, marginBottom: 14 }}>Fra Aarbogen</h2>
        {model && feedPins ? (
          <FeedStreamView
            model={model}
            estates={estates}
            arms={arms}
            meId={meId}
            focusId={focusId}
            feedPins={feedPins}
            bookmarkedIds={bookmarkedIds}
            bookmarksReady={bookmarksReady}
            bookmarkHydrationVersion={bookmarkHydrationVersion}
            bookmarkOwnerId={bookmarkOwnerId}
            hasBookmark={hasBookmark}
            onSaveBookmark={onSaveBookmark}
            onOpenPerson={onPickPerson}
            onOpenEstate={onOpenEstate}
            onOpenArms={onOpenArms}
            onOpenSlaegt={onOpenSlaegt}
            onBrowseAll={onBrowseAll}
          />
        ) : (
          <p role="status" style={{ margin: 0, fontSize: 14, color: T.inkMuted }}>Henter blade fra Aarbogen …</p>
        )}
      </section>
    </div>
  );
}
