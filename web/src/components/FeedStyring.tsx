import { useEffect, useMemo, useState } from 'react';
import type { FeedPinRow } from '@daa/feed';
import { fetchFeedPinRows } from '../data/feedPins';
import { fetchPubliceredeStories, type StoryPost } from '../data/redaktionRead';
import type { Model } from '../data/types';
import { useMeldGemt, useUgemt } from '../data/ugemt';
import type { Change } from '../data/redaktionWrite';
import { T } from '../theme';
import { bekraeftLinje, type BekraeftValg } from './BekraeftDialog';

export function bygKortNoegle(slags: 'portrait' | 'story' | 'arkiv', id: string | number): string {
  return `${slags}:${id}`;
}

export function pinStatus(noegle: string, personIds: ReadonlySet<string>, storyIds: ReadonlySet<string>): 'ok' | 'dinglende' | 'ukendt' {
  if (noegle.startsWith('portrait:')) return personIds.has(noegle.slice(9)) ? 'ok' : 'dinglende';
  if (noegle.startsWith('story:')) return storyIds.has(noegle.slice(6)) ? 'ok' : 'dinglende';
  return 'ukendt';
}

// #552: menneskelæsbar etiket for et kurerings-kort, så redaktøren ser »Portræt · <navn>« frem for en rå
// nøgle. Ukendte eller forsvundne mål falder tilbage til nøglen (som pinStatus også markerer).
export function kortEtiket(noegle: string, personNavn: (id: string) => string | undefined,
  storyTitel: (id: string) => string | undefined): string {
  if (noegle.startsWith('portrait:')) { const n = personNavn(noegle.slice(9)); return n ? `Portræt · ${n}` : noegle; }
  if (noegle.startsWith('story:')) { const t = storyTitel(noegle.slice(6)); return t ? `Historie · ${t}` : noegle; }
  return noegle;
}

const KURERING_NOEGLE = 'feed:kurering';
type PublicStory = StoryPost & { subjektId: number };

export function FeedStyring({ role, model, run, spoerg, revision = 0 }: {
  role?: string;
  model: Model | null;
  run: (change: Change, titel: string) => Promise<unknown>;
  // Required (#552): »Afpublicér« spørger først. Ejeren (Arbejdsbord) viser dialogen; for medlemmer udfører den straks.
  spoerg: (valg: BekraeftValg) => void;
  /** Stiger efter en fortrydelse: listerne hentes igen. */
  revision?: number;
}) {
  const [pins, setPins] = useState<FeedPinRow[]>([]);
  const [stories, setStories] = useState<PublicStory[]>([]);
  const [error, setError] = useState('');
  const [refresh, setRefresh] = useState(0);
  const [query, setQuery] = useState('');
  const [personId, setPersonId] = useState('');
  const [storyId, setStoryId] = useState('');
  const [handling, setHandling] = useState<'pin' | 'skjul'>('pin');

  // Valget, der endnu ikke er gemt. Kun redaktionen advares.
  const redaktion = role === 'redaktion';
  const [gemmer, setGemmer] = useState(false);
  const meldGemt = useMeldGemt();
  const ryd = () => { setPersonId(''); setStoryId(''); setHandling('pin'); };
  const valgtNavn = personId ? model?.byId[personId]?.name : stories.find((s) => String(s.id) === storyId)?.titel;
  useUgemt({
    noegle: KURERING_NOEGLE, navn: 'Pin eller skjul et kort', tekst: [handling, valgtNavn].filter(Boolean).join(' '),
    aendret: redaktion && (!!personId || !!storyId), nulstil: ryd,
  });

  useEffect(() => {
    let alive = true;
    setError('');
    Promise.all([fetchFeedPinRows(), fetchPubliceredeStories()])
      .then(([p, s]) => { if (alive) { setPins(p); setStories(s); } })
      .catch((e) => alive && setError(String((e as Error)?.message ?? e)));
    return () => { alive = false; };
  }, [refresh, revision]);

  const personIds = useMemo(() => new Set(Object.keys(model?.byId ?? {})), [model]);
  const storyIds = useMemo(() => new Set(stories.map((s) => String(s.id))), [stories]);
  const people = useMemo(() => {
    const q = query.trim().toLocaleLowerCase('da');
    return Object.values(model?.byId ?? {}).filter((p) => !q || p.name.toLocaleLowerCase('da').includes(q)).slice(0, 25);
  }, [model, query]);
  const act = async (change: Change, title: string) => { const svar = await run(change, title); setRefresh((x) => x + 1); return svar; };
  const gemKurering = async () => {
    if (gemmer || (!personId && !storyId)) return;
    const noegle = personId ? bygKortNoegle('portrait', personId) : bygKortNoegle('story', storyId);
    setGemmer(redaktion); // et medlems forslag låser intet, som før
    try {
      const svar = await act({ art: 'setFeedPin', subjektType: 'feed_pin', subjektId: '', kortNoegle: noegle, handling }, 'Kurér feed');
      if (redaktion && (svar as { dryRun?: boolean } | undefined)?.dryRun === false) { ryd(); meldGemt(KURERING_NOEGLE); }
    } finally { setGemmer(false); }
  };
  // Historien forsvinder for læserne, så der spørges først. Historien og personen er dem, der står på skærmen nu; udfoer rammer præcis den.
  const spoergAfpublicer = (story: PublicStory) => {
    const change: Change = { art: 'setStoryStatus', subjektType: 'person', subjektId: String(story.subjektId), storyId: story.id, storyStatus: 'klar' };
    spoerg({
      titel: 'Skjul historien for læserne?',
      tekst: <>{bekraeftLinje('Historie', story.titel || 'Historie uden titel')}
        {bekraeftLinje('Person', model?.byId[String(story.subjektId)]?.name ?? `Person #${story.subjektId}`)}
        <div style={{ marginTop: 6 }}>Historien er publiceret og skjules for læserne.</div></>,
      knap: 'Skjul historien', fortrydelse: 'Kan fortrydes i personens historik.',
      udfoer: () => act(change, 'Afpublicér historie'),
    });
  };
  const box = { background: T.surfaceRaised, border: `1px solid ${T.line}`, borderRadius: 11, padding: 14 } as const;
  const pill = (active: boolean) => ({ border: 0, borderRadius: 6, padding: '5px 8px', cursor: 'pointer',
    background: active ? T.bordeaux : T.surfaceSunken, color: active ? T.onBordeaux : T.inkMuted, fontFamily: T.mono, fontSize: 10 } as const);

  return <div style={{ maxWidth: 1080, margin: '0 auto', padding: '24px 28px 60px', color: T.ink }}>
    <h1 style={{ fontFamily: T.serif, fontSize: 29, margin: 0 }}>Feed-styring</h1>
    <div style={{ fontFamily: T.mono, fontSize: 10, color: T.inkMuted, marginTop: 3 }}>
      {role === 'redaktion' ? 'Direkte redaktion' : 'Handlinger sendes som forslag'} · kurerende lag
    </div>
    {error && <div style={{ ...box, marginTop: 14, color: T.bordeaux }}>{error}</div>}

    <h2 style={{ fontFamily: T.serif, marginTop: 24 }}>Pins og skjul</h2>
    <div style={{ display: 'grid', gap: 7 }}>
      {pins.map((pin) => {
        const status = pinStatus(pin.kort_noegle, personIds, storyIds);
        const etiket = kortEtiket(pin.kort_noegle, (id) => model?.byId[id]?.name,
          (id) => { const s = stories.find((x) => String(x.id) === id); return s ? (s.titel || `Historie #${s.id}`) : undefined; });
        return <div key={pin.kort_noegle} style={{ ...box, display: 'flex', alignItems: 'center', gap: 10 }}>
          <span style={{ fontSize: 14, fontWeight: 600 }}>{etiket}</span>
          {etiket !== pin.kort_noegle && <code style={{ fontFamily: T.mono, fontSize: 10, color: T.inkMuted }}>{pin.kort_noegle}</code>}
          <span style={{ ...pill(pin.handling === 'pin'), cursor: 'default' }}>{pin.handling}</span>
          <span style={{ fontFamily: T.mono, fontSize: 10, color: T.inkMuted }}>{pin.oprettet_naar ?? 'tid ukendt'}</span>
          {status !== 'ok' && <span style={{ fontFamily: T.mono, fontSize: 10, color: status === 'dinglende' ? T.bordeaux : T.inkMuted }}>{status}</span>}
          <span style={{ flex: 1 }} />
          <button onClick={() => act({ art: 'fjernFeedPin', subjektType: 'feed_pin', subjektId: '', kortNoegle: pin.kort_noegle }, 'Fjern kurering')} style={pill(false)}>Fjern</button>
        </div>;
      })}
      {!pins.length && <div style={{ color: T.inkMuted }}>Ingen kureringer.</div>}
    </div>

    <h2 style={{ fontFamily: T.serif, marginTop: 24 }}>Publicerede stories</h2>
    <div style={{ display: 'grid', gap: 7 }}>
      {stories.map((story) => <div key={story.id} style={box}>
        <div style={{ display: 'flex', gap: 8, alignItems: 'center' }}>
          <strong style={{ fontFamily: T.serif, fontSize: 17 }}>{story.titel || 'Historie uden titel'}</strong>
          <span style={{ color: T.inkMuted, fontSize: 12 }}>{model?.byId[String(story.subjektId)]?.name ?? `Person #${story.subjektId}`}</span>
          <span style={{ flex: 1 }} />
          <button style={pill(false)} onClick={() => spoergAfpublicer(story)}>Afpublicér</button>
        </div>
        <div style={{ color: T.inkMuted, fontSize: 13.5, marginTop: 4 }}>{story.tekst.slice(0, 180)}{story.tekst.length > 180 ? '…' : ''}</div>
        <div style={{ fontFamily: T.mono, color: T.inkMuted, fontSize: 9.5, marginTop: 5 }}>{story.publiceretDato ?? 'publiceringsdato ukendt'}</div>
      </div>)}
      {!stories.length && <div style={{ color: T.inkMuted }}>Ingen publicerede stories.</div>}
    </div>

    <h2 style={{ fontFamily: T.serif, marginTop: 24 }}>Pin eller skjul et kort</h2>
    <fieldset disabled={gemmer} style={{ ...box, margin: 0, minWidth: 0 }}>
      <input value={query} onChange={(e) => setQuery(e.target.value)} placeholder="Søg person"
        style={{ width: '100%', padding: 9, border: '1px solid rgba(34,31,26,.15)', borderRadius: 7, background: T.surfaceGround }} />
      <div style={{ display: 'flex', gap: 5, flexWrap: 'wrap', marginTop: 8 }}>
        {people.map((p) => <button key={p.id} onClick={() => { setPersonId(p.id); setStoryId(''); }} style={pill(personId === p.id)}>{p.name}</button>)}
      </div>
      <div style={{ fontFamily: T.mono, fontSize: 10, color: T.goldInk, marginTop: 13 }}>ELLER STORY</div>
      <div style={{ display: 'flex', gap: 5, flexWrap: 'wrap', marginTop: 6 }}>
        {stories.map((s) => <button key={s.id} onClick={() => { setStoryId(String(s.id)); setPersonId(''); }} style={pill(storyId === String(s.id))}>{s.titel || `Story #${s.id}`}</button>)}
      </div>
      <div style={{ display: 'flex', gap: 7, marginTop: 14 }}>
        {(['pin', 'skjul'] as const).map((h) => <button key={h} onClick={() => setHandling(h)} style={pill(handling === h)}>{h}</button>)}
        <button disabled={!personId && !storyId} style={{ ...pill(true), opacity: personId || storyId ? 1 : .45 }}
          onClick={() => void gemKurering()}>Gem kurering</button>
      </div>
    </fieldset>
  </div>;
}
