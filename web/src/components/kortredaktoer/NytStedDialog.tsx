import { useId, useState } from 'react';
import type { RegisterSted } from '../../data/kortredaktoer';
import { laesOpretStedSvar, strukturFejl, type StrukturFejl } from '../../data/redaktionWrite';
import { Dialog, dialogFelt, dialogLabel, type DryRunTekst } from './Dialog';
import { FejlVisning } from './Navneformer';
import type { StedDialogProps } from './StedPlacering';
import { StedVaelger } from './StedVaelger';

const FORAELDER_UDELAD_TYPER = new Set(['relativ_henvisning']);

export function NytStedDialog({ register, typer, korSted, dryRunTekst, onFaerdig, onLuk }: {
  register: Map<string, RegisterSted>;
  typer: StedDialogProps['typer'];
  korSted: StedDialogProps['korSted'];
  dryRunTekst?: DryRunTekst | null;
  onFaerdig: (id: string, besked: string) => void;
  onLuk: () => void;
}) {
  const feltId = useId();
  const [navn, setNavn] = useState('');
  const [type, setType] = useState<string | null>(null);
  const [parentId, setParentId] = useState<string | null>(null);
  const [fejl, setFejl] = useState<StrukturFejl | null>(null);
  const [travl, setTravl] = useState(false);
  const kanGemme = !!navn.trim() && !travl;
  const luk = () => { if (!travl) onLuk(); };

  async function gem() {
    if (!kanGemme) return;
    setTravl(true);
    setFejl(null);
    try {
      const svar = await korSted({
        art: 'opretSted', subjektType: 'place', subjektId: '', payload: { navn: navn.trim(), type, parentId },
      });
      if (svar.ok === false) setFejl(svar.fejl);
      if (svar.ok === true) {
        const { id, ny } = laesOpretStedSvar(svar.result);
        const udenForListe = type === 'land' || type === 'region';
        const gemt = udenForListe ? `Gemt (#${id}).` : 'Gemt.';
        const besked = ny ? gemt : `Stedet fandtes allerede (#${id}).`;
        onFaerdig(id, udenForListe ? `${besked} Lande og regioner står ikke i arbejdslisten.` : besked);
      }
    } catch (e) {
      setFejl(strukturFejl(e));
    } finally {
      setTravl(false);
    }
  }

  return (
    <Dialog titel="Nyt sted" onLuk={luk} dryRunTekst={dryRunTekst}>
      <label htmlFor={`${feltId}-navn`} style={dialogLabel}>Navn</label>
      <input id={`${feltId}-navn`} aria-describedby={`${feltId}-offentlig`}
        value={navn} onChange={(e) => setNavn(e.target.value)} style={dialogFelt} />
      <div id={`${feltId}-offentlig`} style={{ fontSize: 13, marginTop: 4 }}>Stedets navn er offentligt.</div>
      <label htmlFor={`${feltId}-type`} style={dialogLabel}>Type</label>
      <select id={`${feltId}-type`} value={type ?? ''} onChange={(e) => setType(e.target.value || null)} style={dialogFelt}>
        <option value="">Ikke angivet</option>
        {typer.filter(({ code }) => code !== 'relativ_henvisning').map(({ code, label }) => (
          <option key={code} value={code}>{label}</option>
        ))}
      </select>
      <StedVaelger label="Forælder" register={register} udeladTyper={FORAELDER_UDELAD_TYPER} valgt={parentId} onVaelg={setParentId} />
      {fejl ? <FejlVisning fejl={fejl} /> : null}
      <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8, marginTop: 14 }}>
        <button type="button" disabled={travl} onClick={luk}>Annullér</button>
        <button type="button" disabled={!kanGemme} onClick={() => void gem()}>Gem</button>
      </div>
    </Dialog>
  );
}
