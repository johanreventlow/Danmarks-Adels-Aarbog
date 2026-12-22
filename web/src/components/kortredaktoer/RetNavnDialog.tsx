import { useId, useState } from 'react';
import type { RegisterSted } from '../../data/kortredaktoer';
import { strukturFejl, type StrukturFejl } from '../../data/redaktionWrite';
import { forladSikkert, useUgemt } from '../../data/ugemt';
import { Dialog, dialogFelt, dialogFeltgruppe, dialogLabel, type DryRunTekst } from './Dialog';
import { FejlVisning } from './Navneformer';
import type { StedDialogProps } from './StedPlacering';
import { StedVaelger } from './StedVaelger';

const FORAELDER_UDELAD_TYPER = new Set(['relativ_henvisning']);
const UDELAD_TYPER = new Set(['relativ_henvisning', 'land', 'region']);

export const retNavnNoegle = (id: string) => `kort:ret-navn:${id}`;

export function RetNavnDialog({ sted, register, typer, korSted, dryRunTekst, advar = false, spaerret = false, onFaerdig, onLuk, onSammenlaegMed }: {
  sted: RegisterSted;
  register: Map<string, RegisterSted>;
  typer: StedDialogProps['typer'];
  korSted: StedDialogProps['korSted'];
  dryRunTekst?: DryRunTekst | null;
  advar?: boolean;
  /** Siden er optaget eller viser gamle data: der kan skrives i felterne, men hverken gemmes eller gås videre på dem. */
  spaerret?: boolean;
  onFaerdig: (id: string) => void;
  onLuk: () => void;
  onSammenlaegMed: (maalId: string) => void;
}) {
  const feltId = useId();
  const [oprindelig] = useState(sted);
  const [navn, setNavn] = useState(oprindelig.navn ?? '');
  const [type, setType] = useState(oprindelig.type);
  const [parentId, setParentId] = useState(oprindelig.parent_id);
  const [fejl, setFejl] = useState<StrukturFejl | null>(null);
  // En fortrydelse udefra kan have fjernet den forælder, redaktøren netop har valgt. Der er ingen fremmednøgle.
  const [foraelderVaek, setForaelderVaek] = useState(false);
  if (parentId !== null && parentId !== oprindelig.parent_id && register.size > 0 && !register.has(parentId)) {
    setParentId(oprindelig.parent_id);
    setForaelderVaek(true);
  }
  const [travl, setTravl] = useState(false);
  const tilladteTyper = typer.filter(({ code }) => !UDELAD_TYPER.has(code));
  const nuvaerendeType = oprindelig.type;
  const visNuvaerendeType = nuvaerendeType !== null && !tilladteTyper.some(({ code }) => code === nuvaerendeType);
  const dubletId = fejl?.kode === 'PLACE_DUBLET' ? /^place_id=([1-9]\d*)$/.exec(fejl.details?.trim() ?? '')?.[1] : undefined;
  const trimmetNavn = navn.trim();
  const navnAendret = trimmetNavn !== (oprindelig.navn ?? '').trim();
  const aendret = navnAendret || type !== oprindelig.type || parentId !== oprindelig.parent_id;
  const kanGemme = !!trimmetNavn && aendret && !travl && !spaerret;
  const luk = () => { if (!travl) onLuk(); };
  const noegle = retNavnNoegle(sted.id);
  useUgemt({
    noegle, navn: `Ret navn: ${oprindelig.navn || 'Uden navn'}`, tekst: navn, aendret: advar && aendret,
    nulstil: () => { setNavn(oprindelig.navn ?? ''); setType(oprindelig.type); setParentId(oprindelig.parent_id); },
  });

  function rediger(opdater: () => void) {
    setFejl(null);
    opdater();
  }

  async function gem() {
    if (!kanGemme) return;
    setTravl(true);
    setFejl(null);
    try {
      const svar = await korSted({
        art: 'retSted', subjektType: 'place', subjektId: sted.id, placeId: sted.id,
        payload: { navn: navnAendret ? trimmetNavn : oprindelig.navn, type, parentId },
      });
      if (svar.ok === false) setFejl(svar.fejl);
      if (svar.ok === true) onFaerdig(sted.id);
    } catch (e) {
      setFejl(strukturFejl(e));
    } finally {
      setTravl(false);
    }
  }

  return (
    <Dialog titel="Ret navn" onLuk={() => { if (!travl) forladSikkert(onLuk, noegle); }} dryRunTekst={dryRunTekst}>
      <fieldset disabled={travl} style={dialogFeltgruppe}>
      <label htmlFor={`${feltId}-navn`} style={dialogLabel}>Navn</label>
      <input id={`${feltId}-navn`} aria-describedby={`${feltId}-offentlig`} value={navn}
        onChange={(e) => rediger(() => setNavn(e.target.value))} style={dialogFelt} />
      <div id={`${feltId}-offentlig`} style={{ fontSize: 13, marginTop: 4 }}>Stedets navn er offentligt.</div>
      <label htmlFor={`${feltId}-type`} style={dialogLabel}>Type</label>
      <select id={`${feltId}-type`} value={type ?? ''} onChange={(e) => rediger(() => setType(e.target.value || null))} style={dialogFelt}>
        {nuvaerendeType === null ? <option value="">Ikke angivet</option> : null}
        {visNuvaerendeType ? (
          <option value={nuvaerendeType}>{typer.find(({ code }) => code === nuvaerendeType)?.label ?? nuvaerendeType}</option>
        ) : null}
        {tilladteTyper.map(({ code, label }) => <option key={code} value={code}>{label}</option>)}
      </select>
      <StedVaelger label="Forælder" register={register} udelad={new Set([sted.id])}
        udeladTyper={FORAELDER_UDELAD_TYPER} valgt={parentId} onVaelg={(id) => { setForaelderVaek(false); rediger(() => setParentId(id)); }} />
      {foraelderVaek ? <p role="status" style={{ fontSize: 13 }}>Den valgte forælder findes ikke længere, så valget er taget tilbage.</p> : null}
      </fieldset>
      <p style={{ fontSize: 13 }}>
        Det gamle navn gemmes som navneform, når stedet havde et navn, navnet ikke er en relativ henvisning (fx ›s.st.‹), og det ændres mere end i stavemåde.
      </p>
      {fejl ? <FejlVisning fejl={fejl} /> : null}
      {dubletId ? <button type="button" disabled={travl || spaerret} onClick={() => forladSikkert(() => onSammenlaegMed(dubletId), noegle)}>Læg sammen med det i stedet</button> : null}
      <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8, marginTop: 14 }}>
        <button type="button" disabled={travl} onClick={luk}>Annullér</button>
        <button type="button" disabled={!kanGemme} onClick={() => void gem()}>Gem</button>
      </div>
    </Dialog>
  );
}
