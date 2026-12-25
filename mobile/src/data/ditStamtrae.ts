import { computeRelationship, slaegtskabsKontekst, uenighedsTekst, vejTrin, type Model, type ModelPerson, type VejTrin } from '@daa/core';
import { selectMeId, type State } from '@/store/useStore';
import { linjeTekst, slaegtskabsLinje } from './slaegtskabsLinje';

export function selectMeBeskrivelse(s: State): string | null {
  const id = selectMeId(s);
  const navn = id ? s.model?.byId[id]?.name : null;
  if (!navn) return null;
  return s.meRolle === 'forfar' ? `Din forfar i Aarbogen: ${navn}` : `Det er dig: ${navn}`;
}

export type StartEtiket = 'Dig' | 'Din forfar' | 'Startperson';

export type SammenlignTrin = VejTrin & { aegteskab?: true };

export type SammenlignSvar =
  | { art: 'foer-valg' }
  | { art: 'samme'; til: ModelPerson; svar: string }
  | { art: 'blod'; til: ModelPerson; svar: string; trin: SammenlignTrin[]; uenighed?: string }
  | { art: 'aegteskab'; til: ModelPerson; svar: string; trin: SammenlignTrin[] }
  | { art: 'ingen'; til: ModelPerson; svar: 'Ingen blodsforbindelse registreret' };

export function selvSvar(startEtiket: StartEtiket): string {
  switch (startEtiket) {
    case 'Dig': return 'Det er dig selv';
    case 'Din forfar': return 'Det er din forfar';
    case 'Startperson': return 'Det er startpersonen';
  }
}

export function sammenlignSvar(
  model: Model | null,
  fraId: string | null,
  tilId: string | null,
  startEtiket: StartEtiket,
): SammenlignSvar {
  const til = model && tilId ? model.byId[model.canonicalIdById?.[tilId] ?? tilId] : undefined;
  const fra = model && fraId ? model.byId[fraId] : undefined;
  if (!model || !fraId || !fra || !til) return { art: 'foer-valg' };
  if (fraId === til.id) return { art: 'samme', til, svar: selvSvar(startEtiket) };

  const rel = computeRelationship(model, fraId, til.id);
  if (rel.found) {
    const linje = rel.lines[0];
    const uenighed = linje ? uenighedsTekst(model, linje) : null;
    return { art: 'blod', til, svar: rel.label, trin: linje ? vejTrin(linje) : [], ...(uenighed ? { uenighed } : {}) };
  }

  const kontekst = slaegtskabsKontekst(model, fraId, til.id);
  if (kontekst.art === 'min-aegtefaelle' || kontekst.art === 'gift') {
    const linje = slaegtskabsLinje(kontekst, fraId, til.id, false);
    if (linje) {
      const trin: SammenlignTrin[] = [];
      if (kontekst.art === 'min-aegtefaelle') {
        trin.push({
          id: fra.id, name: fra.name, years: fra.years,
          foerste: true, anden: false, faellesAne: false, usikkertLed: null, led: null,
        });
      } else {
        const blodsvej = computeRelationship(model, fraId, kontekst.aegtefaelleId).lines[0];
        if (blodsvej) trin.push(...vejTrin(blodsvej));
      }

      const sidste = trin[trin.length - 1];
      if (sidste) {
        sidste.anden = false;
        trin.push({
          id: til.id, name: til.name, years: til.years,
          foerste: false, anden: true, faellesAne: false, usikkertLed: null,
          led: `ægtefælle til ${sidste.name}`, aegteskab: true,
        });
      }
      return { art: 'aegteskab', til, svar: linjeTekst(linje), trin };
    }
  }
  return { art: 'ingen', til, svar: 'Ingen blodsforbindelse registreret' };
}
