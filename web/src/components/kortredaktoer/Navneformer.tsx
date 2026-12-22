import { useEffect, useRef, useState } from 'react';
import { hentNavneformer, type Navneform } from '../../data/kortredaktoer';
import { oversaetFejl, strukturFejl, type Change, type StrukturFejl } from '../../data/redaktionWrite';
import { useUgemt } from '../../data/ugemt';
import { T } from '../../theme';

export const navneformNoegle = (placeId: string, formId: string) => `kort:navneform:${placeId}:${formId}`;

type Props = {
  placeId: string;
  revision: number;
  laast: boolean;
  travl: boolean;
  /** Redaktionen advares om ugemt tekst. */
  advar?: boolean;
  korSted: (change: Change) => Promise<
    { ok: true; result: unknown } | { ok: false; fejl: StrukturFejl } | { ok: 'dryRun' }
  >;
};

// Samme forklaring, bortset fra store/små bogstaver og slutpunktum (en ukendt kode oversættes til sin egen besked).
const samme = (a: string, b: string) => {
  const norm = (t: string) => t.trim().replace(/[.!?…]+$/, '').toLowerCase();
  return norm(a) === norm(b);
};

export function FejlVisning({ fejl }: { fejl: StrukturFejl }) {
  const saetning = oversaetFejl(fejl.kode ? `${fejl.kode}: ${fejl.besked}` : fejl.besked);
  return (
    <div role="alert" style={{ fontSize: 13, color: T.danger, marginTop: 6 }}>
      <div>{saetning}</div>
      {fejl.hint || (fejl.besked && !samme(fejl.besked, saetning)) ? (
        <div style={{ whiteSpace: 'pre-wrap' }}>{fejl.hint || fejl.besked}</div>
      ) : null}
      {fejl.details && (!fejl.hint || fejl.kode === 'PLACE_HAR_HENVISNINGER') ? (
        <div style={{ whiteSpace: 'pre-wrap' }}>{fejl.details}</div>
      ) : null}
    </div>
  );
}

// »foer« er navneformens detalje, da handlingen blev åbnet: en kladde overlever kun en genlæsning, hvis den er uændret.
type Handling = { id: string; foer: string | null; art: 'ret'; tekst: string } | { id: string; foer: string | null; art: 'fjern' };

export function Navneformer(props: Props) {
  // Kun et skift af sted nulstiller afsnittet. En ny revision genlæser stille og bevarer listen og en åben kladde,
  // så en uvedkommende ændring hverken blinker eller æder det, redaktøren er i gang med at skrive.
  return <NavneformListe key={props.placeId} {...props} />;
}

function NavneformListe({ placeId, revision, laast, travl, advar = false, korSted }: Props) {
  const [former, setFormer] = useState<Navneform[] | null>(null);
  const [laesefejl, setLaesefejl] = useState<StrukturFejl | null>(null);
  const [handling, setHandling] = useState<Handling | null>(null);
  const [skrivefejl, setSkrivefejl] = useState<StrukturFejl | null>(null);
  const [tabt, setTabt] = useState<string | null>(null);
  // Er der ændret noget andet end her, kan detaljerne være gamle, til de er hentet igen: intet kan rettes ud fra dem så længe.
  const [foraeldet, setForaeldet] = useState(false);
  const [forsoeg, setForsoeg] = useState(0);
  const egetGem = useRef(false); // den næste revision skyldes et gem herfra, og det gemte vises allerede

  const ugemt = advar && handling?.art === 'ret' && handling.tekst.trim() !== (handling.foer ?? '').trim() ? handling : null;
  const formNavn = former?.find((form) => form.id === handling?.id)?.navneform ?? 'Uden navn';
  useUgemt({
    noegle: navneformNoegle(placeId, handling?.id ?? ''), navn: `Navneform: ${formNavn}`, tekst: ugemt?.tekst,
    aendret: ugemt !== null, nulstil: () => vaelgHandling(null),
  });
  // Det ugemte lige nu, til en genlæsning, der først svarer senere. Tomt, mens formularen selv gemmer.
  const gemmer = useRef(false);
  const ugemtNu = useRef(ugemt);
  useEffect(() => { ugemtNu.current = gemmer.current ? null : ugemt; });

  useEffect(() => {
    let aktuel = true;
    if (!egetGem.current) setForaeldet(true);
    egetGem.current = false;
    hentNavneformer(placeId).then(
      (data) => {
        if (!aktuel) return;
        setFormer(data);
        setLaesefejl(null);
        setForaeldet(false);
        // Kladden hører til en bestemt navneform: forsvinder den, mister kladden sit formål.
        const gaelder = (h: Handling) => data.some((form) => form.id === h.id && form.detalje === h.foer);
        setHandling((h) => h && gaelder(h) ? h : null);
        // Står netop den tekst der nu, er den gemt (et tidligere gem uden svar slog igennem).
        const { current: ugemt } = ugemtNu;
        const erGemt = (h: Handling & { art: 'ret' }) => data.some((form) => form.id === h.id && (form.detalje ?? '').trim() === h.tekst.trim());
        if (ugemt && !gaelder(ugemt) && !erGemt(ugemt)) setTabt(ugemt.tekst.trim());
      },
      (e) => { if (aktuel) setLaesefejl(strukturFejl(e)); },
    );
    return () => { aktuel = false; };
  }, [placeId, revision, forsoeg]);

  function vaelgHandling(naeste: Handling | null) {
    setSkrivefejl(null);
    setTabt(null);
    setHandling(naeste);
  }

  async function gem(form: Navneform, detalje: string | null) {
    if (laast || travl || foraeldet) return;
    setSkrivefejl(null);
    gemmer.current = true;
    egetGem.current = true;
    let gemt = false;
    try {
      const svar = await korSted({
        art: 'retNavneformDetalje', subjektType: 'place', subjektId: placeId,
        payload: { navneformId: form.id, detalje },
      });
      if (svar.ok === false) setSkrivefejl(svar.fejl);
      if (svar.ok === true) {
        gemt = true;
        // Det gemte vises straks, så »Ret« ikke åbner med den gamle detalje, hvis listen hentes langsomt eller slet ikke.
        setFormer((nu) => nu?.map((f) => f.id === form.id ? { ...f, detalje, detalje_redaktion: true } : f) ?? null);
        setHandling(null);
      }
    } catch (e) {
      setSkrivefejl(strukturFejl(e));
    } finally {
      gemmer.current = false;
      if (!gemt) egetGem.current = false;
    }
  }

  const spaerret = laast || travl;
  const kanIkkeGemme = spaerret || foraeldet;
  return (
    <>
    {tabt !== null ? (
      <div style={{ fontSize: 13, color: T.danger, marginTop: 10 }}>Navneformen er ændret imens, så din rettelse er ikke gemt: »{tabt}«</div>
    ) : null}
    <details open={!!laesefejl || (former?.length ?? 0) > 0} style={{ marginTop: 10 }}>
      <summary style={{ cursor: 'pointer', fontFamily: T.mono, fontSize: 10, letterSpacing: '.14em', textTransform: 'uppercase', color: T.goldInk }}>
        Navneformer
        {former?.length === 0 ? <> · <span style={{ textTransform: 'none' }}>Ingen navneformer</span></> : null}
      </summary>
      {laesefejl ? (
        <>
          <FejlVisning fejl={laesefejl} />
          <button type="button" onClick={() => setForsoeg((n) => n + 1)}>Hent navneformerne igen</button>
        </>
      ) : null}
      {former?.length ? (
        <div style={{ fontSize: 13, color: T.ink }}>
          {laast ? <div style={{ marginTop: 6 }}>Låst: ny import kan stadig fortrydes</div> : null}
          <ul style={{ listStyle: 'none', margin: 0, padding: 0 }}>
            {former.map((form) => {
              const aktiv = handling?.id === form.id ? handling : null;
              const tekst = aktiv?.art === 'ret' ? aktiv.tekst.trim() : '';
              return (
                <li key={form.id} style={{ padding: '6px 0', borderBottom: `1px solid ${T.line}` }}>
                  <div style={{ display: 'flex', flexWrap: 'wrap', alignItems: 'baseline', gap: '3px 8px' }}>
                    <strong>{form.navneform}</strong>
                    <span>{form.detalje ?? '—'}</span>
                    <span style={{ color: T.inkMuted }}>gælder {form.antal_fakta} begivenheder</span>
                    {form.detalje_redaktion ? <span>rettet af redaktionen</span> : null}
                    {!form.opslag ? <span>importgenkendelse fra</span> : null}
                    {form.detalje !== null && !aktiv ? (
                      <>
                        <button type="button" disabled={kanIkkeGemme || !!handling}
                          onClick={() => vaelgHandling({ id: form.id, foer: form.detalje, art: 'ret', tekst: form.detalje ?? '' })}>Ret</button>
                        <button type="button" disabled={kanIkkeGemme || !!handling}
                          onClick={() => vaelgHandling({ id: form.id, foer: form.detalje, art: 'fjern' })}>Fjern</button>
                      </>
                    ) : null}
                  </div>
                  {aktiv ? (
                    <div style={{ marginTop: 6 }}>
                      {aktiv.art === 'ret' ? (
                        <>
                          <div>Gælder alle {form.antal_fakta} begivenheder med denne navneform. Detaljen er offentlig stedtekst — skriv aldrig noget om en person her.</div>
                          <label style={{ display: 'block', margin: '6px 0' }}>
                            Detalje (vises ved begivenheden i Livsrejse og på kortet)
                            <input autoFocus style={{ display: 'block', width: '100%' }} disabled={spaerret} value={aktiv.tekst}
                              onChange={(e) => setHandling({ ...aktiv, tekst: e.target.value })} />
                          </label>
                          <button type="button" disabled={kanIkkeGemme || !tekst || tekst === form.detalje?.trim()}
                            onClick={() => void gem(form, tekst)}>Gem</button>
                        </>
                      ) : (
                        <>
                          <div>Detaljen fjernes fra {form.antal_fakta} begivenheder. Den kan ikke tilføjes igen her, men fjernelsen kan fortrydes i Historik.</div>
                          <button type="button" disabled={kanIkkeGemme} onClick={() => void gem(form, null)}>Bekræft fjernelse</button>
                        </>
                      )}
                      {' '}<button type="button" autoFocus={aktiv.art === 'fjern'} disabled={travl} onClick={() => vaelgHandling(null)}>Annullér</button>
                      {skrivefejl ? <FejlVisning fejl={skrivefejl} /> : null}
                    </div>
                  ) : null}
                </li>
              );
            })}
          </ul>
        </div>
      ) : null}
    </details>
    </>
  );
}
