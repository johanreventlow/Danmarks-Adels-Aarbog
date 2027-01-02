// »Det er mig« på en side, der kun har én slægts udsnit (#622): læserens egen person kan være i en anden slægt. Så hentes navnet, så knappen i
// sidehovedet ikke forsvinder. Alt andet om personen hører til personens egen side.
import { useEffect, useState } from 'react';
import { supabase } from '../supabase';
import { hentKreds } from './kreds';
import type { FamilieModel } from './types';

export type Mig = { id: string; navn: string };

const iModellen = (m: FamilieModel, id: string): Mig | null => {
  const kanon = m.canonicalIdById?.[id] ?? id;
  return m.byId[kanon] ? { id: kanon, navn: m.byId[kanon].name } : null;
};

/** `model`: sidens model, eller null, mens den hentes. `slaaOp`: må navnet hentes? `bruger`: et skift af læser glemmer svaret. */
export function useMig(meId: string | null, model: FamilieModel | null, slaaOp: boolean, bruger: string | null): Mig | null {
  const [hentet, setHentet] = useState<{ noegle: string; mig: Mig | null } | null>(null);
  const noegle = `${bruger ?? ''}|${meId}`;
  const her = meId && model ? iModellen(model, meId) : null;
  const skalHente = !!meId && !!model && !her && slaaOp && hentet?.noegle !== noegle;
  useEffect(() => {
    if (!skalHente || !meId) return;
    let aktiv = true;
    const vis = (mig: Mig | null) => { if (aktiv) setHentet({ noegle, mig }); };
    void hentKreds(supabase, meId).then(async (svar) => {
      if ('kreds' in svar) return vis(iModellen(svar.kreds, meId));
      if ('findesIkke' in svar) return vis(null);
      const { data, error } = await supabase.from('person').select('visning_navn,visning_fuldt_navn').eq('id', meId as never).limit(1);
      if (error) throw error;
      const p = (data as { visning_navn: string | null; visning_fuldt_navn: string | null }[] | null)?.[0];
      const navn = p?.visning_fuldt_navn ?? p?.visning_navn;
      vis(navn ? { id: meId, navn } : null);
    }).catch((e) => console.warn('[mig] kunne ikke hentes:', e)); // huskes ikke som »ingen«: næste side, der skal hentes, prøver igen
    return () => { aktiv = false; };
  }, [skalHente, meId, noegle]);
  return her ?? (model && slaaOp && hentet?.noegle === noegle ? hentet.mig : null);
}
