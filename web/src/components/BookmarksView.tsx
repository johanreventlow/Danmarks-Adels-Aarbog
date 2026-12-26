// Fuld "Mine bogmærker"-center-visning (web v3 Slice 1 — spec §3.3). Ren præsentationskomponent:
// al lager-/sorteringslogik bor i data/bookmarks.ts (buildBookmarkList), her kun rendering + wiring.
import { useMemo } from 'react';
import { T } from '../theme';
import { Link } from '../Link';
import { personPath } from '../data/nav';
import { ViewHeader, Avatar, BookmarkFlag } from './primitives';
import { Tilstand, tilstandSekundaer } from './Tilstand';
import { buildBookmarkList, type BookmarkSort } from '../data/bookmarks';
import type { Model } from '../data/types';
import { sammeSlaegtsnavn, slaegtIdAfNoegle } from '@daa/core';
import { slaegtOgLinje } from '../data/slaegter';
import { useSlaegter } from '../data/useSlaegter';

export function BookmarksView({ model, ids, sort, setSort, onPick, onRemove, loggedIn, onRequireLogin, fejl = false, onRetry }: {
  model: Model; ids: string[]; sort: BookmarkSort; setSort: (s: BookmarkSort) => void;
  onPick: (id: string) => void; onRemove: (id: string) => void;
  loggedIn: boolean; onRequireLogin: () => void;
  // Review 37 W12: hentningen fejlede — sig det i stedet for »Ingen bogmærker endnu«.
  fejl?: boolean; onRetry?: () => void;
}) {
  // ids er nu en stabil array-reference fra Folgesvend (useMemo på bookmarks.ids) — memoisér
  // også selve grupperingen her, så et re-render der ikke ændrer bogmærker ikke sorterer igen.
  const groups = useMemo(() => buildBookmarkList(ids, model, sort), [ids, model, sort]);
  const { slaegter } = useSlaegter();
  // Med flere slægter siger gruppens overskrift slægten; uden grupper (A–Å) står den ved hver person.
  const overskrift = (linje: string, navn: string) => {
    const s = slaegter.length > 1 ? slaegter.find((x) => x.id != null && x.id === slaegtIdAfNoegle(linje))?.navn : undefined;
    return s && !sammeSlaegtsnavn(s, navn) ? `${s} · ${navn}` : navn;
  };
  const undertekst = (p: Model['persons'][number]) =>
    [p.years, sort === 'navn' && slaegter.length > 1 ? slaegtOgLinje(model, p.id, null, slaegter) : null].filter(Boolean).join(' · ');
  const total = groups.reduce((n, g) => n + g.people.length, 0);

  return (
    <div style={{ padding: '30px clamp(16px, 4vw, 40px) 50px', maxWidth: 640 }}>
      <div style={{ display: 'flex', alignItems: 'flex-end', justifyContent: 'space-between', marginBottom: 18 }}>
        <div>
          <ViewHeader title="Mine bogmærker" slaegt={slaegter.length > 1 ? null : undefined} />
          <div style={{ fontFamily: T.mono, fontSize: 11.5, color: T.inkMuted, marginTop: -4 }}>{total} {total === 1 ? 'bogmærke' : 'bogmærker'}</div>
        </div>
        <div role="group" aria-label="Sortering" style={{ display: 'flex', background: T.surfaceSunken, borderRadius: 10, padding: 3, gap: 3, flex: 'none' }}>
          {([['linje', 'Linje'], ['navn', 'A–Å']] as const).map(([key, label]) => {
            const active = sort === key;
            return (
              <button key={key} type="button" aria-pressed={active} onClick={() => setSort(key)} style={{ border: 0, padding: '7px 16px', borderRadius: 7, fontFamily: T.sans, fontSize: 13.5, fontWeight: 600, cursor: 'pointer', background: active ? T.surfaceRaised : 'transparent', color: active ? T.bordeaux : T.inkMuted }}>{label}</button>
            );
          })}
        </div>
      </div>

      {fejl && (
        <div style={{ marginBottom: 20 }}>
          <Tilstand fejl etiket="Kunne ikke hente" titel="Dine bogmærker kunne ikke hentes"
            handlinger={onRetry && <button type="button" onClick={onRetry} style={tilstandSekundaer}>Prøv igen</button>}>
            Forbindelsen til arkivet svigtede et øjeblik. Dine bogmærker er ikke væk — prøv igen om lidt.
          </Tilstand>
        </div>
      )}
      {fejl && total === 0 ? null : total === 0 ? (
        <div style={{ border: '1px dashed rgba(34,31,26,.2)', borderRadius: 11, padding: 20, background: T.surfaceRaised, fontSize: 14, color: T.inkMuted, textAlign: 'center' }}>
          {loggedIn ? (
            'Ingen bogmærker endnu — tryk flaget på en person for at gemme den her.'
          ) : (
            <>
              Log ind for at samle dine bogmærker på tværs af dine enheder.
              <br /><button type="button" onClick={onRequireLogin} style={{ font: 'inherit', background: 'none', border: 0, padding: 4, marginTop: 6, fontWeight: 600, color: T.bordeaux, cursor: 'pointer' }}>Log ind ›</button>
            </>
          )}
        </div>
      ) : (
        groups.map((g) => (
          <div key={g.linje ?? 'flat'} style={{ marginBottom: 20 }}>
            {g.linje != null && (
              <div style={{ fontFamily: T.mono, fontSize: 10, letterSpacing: '.14em', textTransform: 'uppercase', color: T.inkMuted, margin: '6px 0 10px' }}>{overskrift(g.linje, g.navn)}</div>
            )}
            <div style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
              {g.people.map((p) => (
                <div key={p.id} onClick={() => onPick(p.id)} style={{ display: 'flex', alignItems: 'center', gap: 12, padding: '9px 12px', borderRadius: 10, background: T.surfaceRaised, border: `1px solid ${T.line}`, cursor: 'pointer' }}>
                  <Avatar n={p.name} size={32} />
                  <div style={{ flex: 1, minWidth: 0 }}>
                    <Link href={personPath(p.id)} onNavigate={() => onPick(p.id)} stopPropagation style={{ fontFamily: T.serif, fontSize: 17, fontWeight: 600, lineHeight: 1.05, display: 'block' }}>{p.name}</Link>
                    {undertekst(p) && <div style={{ fontFamily: T.mono, fontSize: 10, color: T.inkMuted, marginTop: 1 }}>{undertekst(p)}</div>}
                  </div>
                  <BookmarkFlag active onClick={() => onRemove(p.id)} />
                </div>
              ))}
            </div>
          </div>
        ))
      )}
    </div>
  );
}
