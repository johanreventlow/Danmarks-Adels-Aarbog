import { useEffect, useState } from 'react';
import { hentNavneformer, type Navneform } from '../../data/kortredaktoer';
import { oversaetFejl, strukturFejl, type Change, type StrukturFejl } from '../../data/redaktionWrite';
import { T } from '../../theme';

type Props = {
  placeId: string;
  revision: number;
  laast: boolean;
  travl: boolean;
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

function NavneformListe({ placeId, revision, laast, travl, korSted }: Props) {
  const [former, setFormer] = useState<Navneform[] | null>(null);
  const [laesefejl, setLaesefejl] = useState<StrukturFejl | null>(null);
  const [handling, setHandling] = useState<Handling | null>(null);
  const [skrivefejl, setSkrivefejl] = useState<StrukturFejl | null>(null);

  useEffect(() => {
    let aktuel = true;
    hentNavneformer(placeId).then(
      (data) => {
        if (!aktuel) return;
        setFormer(data);
        setLaesefejl(null);
        // Kladden hører til en bestemt navneform: forsvinder den, mister kladden sit formål.
        setHandling((h) => h && data.some((form) => form.id === h.id && form.detalje === h.foer) ? h : null);
      },
      (e) => { if (aktuel) setLaesefejl(strukturFejl(e)); },
    );
    return () => { aktuel = false; };
  }, [placeId, revision]);

  function vaelgHandling(naeste: Handling | null) {
    setSkrivefejl(null);
    setHandling(naeste);
  }

  async function gem(form: Navneform, detalje: string | null) {
    if (laast || travl) return;
    setSkrivefejl(null);
    try {
      const svar = await korSted({
        art: 'retNavneformDetalje', subjektType: 'place', subjektId: placeId,
        payload: { navneformId: form.id, detalje },
      });
      if (svar.ok === false) setSkrivefejl(svar.fejl);
      if (svar.ok === true) setHandling(null);
    } catch (e) {
      setSkrivefejl(strukturFejl(e));
    }
  }

  const spaerret = laast || travl;
  return (
    <details open={!!laesefejl || (former?.length ?? 0) > 0} style={{ marginTop: 10 }}>
      <summary style={{ cursor: 'pointer', fontFamily: T.mono, fontSize: 10, letterSpacing: '.14em', textTransform: 'uppercase', color: T.goldInk }}>
        Navneformer
        {former?.length === 0 ? <> · <span style={{ textTransform: 'none' }}>Ingen navneformer</span></> : null}
      </summary>
      {laesefejl ? <FejlVisning fejl={laesefejl} /> : null}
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
                        <button type="button" disabled={spaerret || !!handling}
                          onClick={() => vaelgHandling({ id: form.id, foer: form.detalje, art: 'ret', tekst: form.detalje ?? '' })}>Ret</button>
                        <button type="button" disabled={spaerret || !!handling}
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
                          <button type="button" disabled={spaerret || !tekst || tekst === form.detalje?.trim()}
                            onClick={() => void gem(form, tekst)}>Gem</button>
                        </>
                      ) : (
                        <>
                          <div>Detaljen fjernes fra {form.antal_fakta} begivenheder. Den kan ikke tilføjes igen her, men fjernelsen kan fortrydes i Historik.</div>
                          <button type="button" disabled={spaerret} onClick={() => void gem(form, null)}>Bekræft fjernelse</button>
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
  );
}
