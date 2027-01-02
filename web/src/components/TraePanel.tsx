// Træets del af personpanelet: linjerne, forældrene og ægteskaberne med deres børn. Et navn vælger personen i træet.
import type { ReactNode } from 'react';
import type { FokusRaekker } from '@daa/core';
import { Link } from '../Link';
import type { Slaegt } from '../data/nav';
import { personSlaegter } from '../data/slaegter';
import type { Model } from '../data/types';
import { Vaaben } from './StortTraeKort';

type Raekke = { id: string | null; navn: string; note?: string };

export function TraePanel({ model, fokus: f, slaegter, noter, bogmaerke, personHref, onVaelg, children }: {
  model: Model; fokus: FokusRaekker; slaegter: readonly Slaegt[]; noter: string; bogmaerke: ReactNode;
  personHref: (id: string) => string; onVaelg: (id: string) => void; children: ReactNode;
}) {
  const liste = (titel: string, raekker: Raekke[]) => raekker.length > 0 && (
    <section key={titel} aria-label={titel}>
      <h3>{titel}</h3>
      <ul>
        {raekker.map(({ id, navn, note }, i) => (
          <li key={id ?? i}>
            <span className="v" aria-hidden="true">{id && <Vaaben model={model} id={id} slaegt={personSlaegter(model, id, slaegter)} size={20} />}</span>
            {id && model.byId[id] ? <Link href={personHref(id)} onNavigate={() => onVaelg(id)}>{navn}</Link> : navn}
            <small>{[note, id && model.byId[id]?.years].filter(Boolean).join(' · ')}</small>
          </li>
        ))}
      </ul>
    </section>
  );
  const aar = (unionId: string | null) => (unionId && model.indexes.unionById?.[unionId]?.year) || '';
  const boern = (g: FokusRaekker['boerneGrupper'][number]) => g.boern.map((b) => ({ id: b.person.id, navn: b.person.name, note: b.udgaveUenig?.kortMaerke ?? b.konf }));
  const gifte = f.aegteskaber.map((a, i) => ({ a, titel: `${a.skilt ? 'Gift og skilt' : 'Gift'}${aar(a.unionId) ? ` ${aar(a.unionId)}` : f.aegteskaber.length > 1 ? ` (${i + 1}.)` : ''}` }));
  return (
    <div className="tp">
      <div className="tp-knapper">{children}{bogmaerke}</div>
      {noter && <p>{noter}</p>}
      {liste('Forældre', f.foraeldre.map((p) => ({ id: p.person.id, navn: p.person.name, note: p.konf })))}
      {gifte.map(({ a, titel }) => liste(titel, [{ id: a.aegtefaelleId, navn: a.navn }]))}
      {f.boerneGrupper.map((g, i) => liste(!g.aegteskab || f.boerneGrupper.length < 2 ? (i ? 'Andre børn' : 'Børn') : `Børn med ${g.aegteskab.navn}`, boern(g)))}
    </div>
  );
}
