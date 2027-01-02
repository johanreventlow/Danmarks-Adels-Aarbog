// Felterne om personens poster i andre årbøger på den gamle personside (#552): ét øverst og ét under Familie.
import { Fragment } from 'react';
import { FAMILIE_ARTER, type Model, type PersonFamilie } from '@daa/core';
import { Link } from '../Link';
import { redaktionSamletPath } from '../data/nav';
import { T } from '../theme';
import { redaktionPath } from './adresse';
import { aarbogFor, kunPaaAndenPost, type AndrePoster } from './andrePosterData';

type Props = { model: Model | null; andre: AndrePoster | null; onAabn: (id: string) => void };
const LINK = { color: T.bordeaux, fontWeight: 600 } as const;
const antal = (n: number, en: string, flere: string) => (n === 1 ? `1 ${en}` : `${n} ${flere}`);
const iAarbog = (model: Model | null, id: string) => aarbogFor(model, id)?.navn ?? 'en post uden årbog';

const Plads = ({ tekst }: { tekst: string }) => (tekst ? <span style={{ color: T.inkMuted }}> ({tekst})</span> : null);

function staarDer({ somPartner }: PersonFamilie): string {
  const boern = new Set(somPartner.flatMap((u) => u.boern.map((b) => b.personId))).size;
  return somPartner.length ? `Dér står ${antal(somPartner.length, 'forhold', 'forhold')} og ${antal(boern, 'barn', 'børn')}.` : 'Dér står ingen forhold.';
}

export function PostensAarbog({ id, model, andre, onAabn, samlet }: Props & { id: string; samlet: boolean }) {
  const her = aarbogFor(model, id);
  const poster = andre?.poster ?? [];
  if (!her && !poster.length) return null;
  const linje = her ? <div><b>Du ser posten fra {her.navn}</b><Plads tekst={her.plads} /></div> : <div><b>Du ser en post uden årbog</b></div>;
  if (!poster.length) return <div style={{ marginTop: 12, fontSize: 13.5 }}>{linje}</div>;
  return (
    <div role="note" aria-label="Personens andre poster" style={{ marginTop: 16, background: T.surfaceGround, border: `1px solid ${T.bordeaux}`, borderLeftWidth: 4, borderRadius: 10, padding: '11px 14px', fontSize: 14, lineHeight: 1.5 }}>
      {linje}
      {poster.map((p) => (
        <div key={p.id}>
          Personen har også <Link href={redaktionPath('person', p.id)} onNavigate={() => onAabn(p.id)} style={LINK}>{aarbogFor(model, p.id) ? `en post i ${iAarbog(model, p.id)}` : iAarbog(model, p.id)} →</Link>
          <Plads tekst={aarbogFor(model, p.id)?.plads ?? ''} />. {staarDer(p.familie)}
        </div>
      ))}
      {samlet && <Link href={redaktionSamletPath(id)} style={LINK}>Se dem samlet</Link>}
    </div>
  );
}

export function FamiliePaaAndrePoster({ familie, model, andre, onAabn }: Props & { familie: PersonFamilie }) {
  const person = (p: { personId: string; navn: string }) => <Link href={redaktionPath('person', p.personId)} onNavigate={() => onAabn(p.personId)} style={LINK}>{p.navn}</Link>;
  return (andre?.poster ?? []).map((post) => {
    const forhold = kunPaaAndenPost(familie, post.familie, andre!.par);
    if (!forhold.length) return null;
    const bog = iAarbog(model, post.id);
    return (
      <div key={post.id} role="group" aria-label={`Familie i ${bog}`} style={{ border: `1px dashed ${T.lineStrong}`, borderRadius: 10, padding: '9px 12px', marginBottom: 10, fontSize: 13.5, lineHeight: 1.6 }}>
        <div style={{ color: T.inkMuted, fontWeight: 600 }}>Står i {bog}, ikke her:</div>
        {forhold.map((u) => {
          const art = FAMILIE_ARTER.find((a) => a.type === u.type)?.tekst ?? 'forhold';
          return (
            <div key={u.familyId}>
              {art} med {u.partnere.length ? u.partnere.map((p, i) => <Fragment key={p.personId}>{i > 0 && ', '}{person(p)}</Fragment>) : 'ukendt partner'}
              {u.boern.length > 0 && <> · børn: {u.boern.map((b, i) => <Fragment key={b.personId}>{i > 0 && ', '}{person(b)}</Fragment>)}</>}
            </div>
          );
        })}
        <Link href={redaktionPath('person', post.id)} onNavigate={() => onAabn(post.id)} style={LINK}>Ret familien på den post →</Link>
      </div>
    );
  });
}
