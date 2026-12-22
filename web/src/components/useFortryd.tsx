// Den fælles fortrydelse (#552): historikpanelet (og kvitteringen) kalder `fortryd`, som spørger først, når ændringen rører
// andet end den post, man står på. Selve skrivningen (`udfoer`) ejes af Arbejdsbordet.
import { useCallback, useRef, useState, type ReactNode } from 'react';
import { skalVisePoster, type HistorikSaet } from '@daa/core';
import { usePath } from '../router';
import { useBekraeft } from './BekraeftDialog';

// 'afbrudt': intet er sket (endnu). 'uafklaret': svaret gik tabt, så fortrydelsen kan være slået igennem.
export type FortrydUdfald = 'ok' | 'konflikt' | 'fejl' | 'uafklaret' | 'afbrudt';

const VIST = 10;

function PostListe({ saet }: { saet: HistorikSaet }) {
  const [alle, setAlle] = useState(false);
  const poster = alle ? saet.poster : saet.poster.slice(0, VIST);
  return <>
    <div>Ændringen rører:</div>
    <ul style={{ margin: '4px 0 0', paddingLeft: 20, maxHeight: 260, overflowY: 'auto' }}>
      {poster.map((p) => <li key={`${p.type}:${p.id}`}>{p.navn ?? '(uden navn)'}</li>)}
    </ul>
    {!alle && saet.poster.length > VIST
      ? <button type="button" onClick={() => setAlle(true)}>Vis alle {saet.antal_poster}</button> : null}
  </>;
}

/** Det, fortrydelsen gør ud over at rulle værdier tilbage, og som ikke kan ses af postlisten. */
function tillaeg(s: HistorikSaet): string {
  switch (s.handling) {
    case 'red_samme_som':
    case 'red_fjern_samme_som':
      return 'Synligheden af de andre poster i gruppen kan ændre sig.';
    case 'red_publicer_personer':
    case 'red_publicer_udgave': {
      const n = s.poster.filter((p) => p.type === 'person').length;
      return `${n} ${n === 1 ? 'person' : 'personer'} sættes tilbage til ikke-publiceret.`;
    }
    case 'red_flyt_barn':
      return 'Barnet flyttes tilbage til den familie, det kom fra.';
    default:
      return '';
  }
}

type Valgt = { type: string; id: number } | null; // posten, hvis historikpanel fortrydelsen kom fra; null: kvitteringen

export function useFortryd(udfoer: (s: HistorikSaet, force: boolean, valgt: Valgt) => Promise<FortrydUdfald>): {
  fortryd: (s: HistorikSaet, valgt: { type: string; id: number } | null, force?: boolean) => Promise<FortrydUdfald>;
  dialog: ReactNode;
} {
  // Et sideskift lukker en åben dialog.
  const { spoerg, dialog } = useBekraeft(usePath());
  const spoergRef = useRef(spoerg);
  spoergRef.current = spoerg;
  const udfoerRef = useRef(udfoer);
  udfoerRef.current = udfoer;

  const fortryd = useCallback((s: HistorikSaet, valgt: { type: string; id: number } | null, force = false) => {
    // Tvang vælges kun efter en konflikt, altså efter at der er sagt ja én gang.
    if (force || !skalVisePoster(s, valgt)) return udfoerRef.current(s, force, valgt);
    return new Promise<FortrydUdfald>((resolve, reject) => {
      spoergRef.current({
        titel: 'Fortryd ændringen?',
        tekst: <PostListe key={s.id} saet={s} />,
        knap: s.antal_poster > 1 ? `Fortryd for ${s.antal_poster} poster` : 'Fortryd',
        fortrydelse: tillaeg(s),
        annuller: () => resolve('afbrudt'),
        // Dialogen lukker straks: fortrydelsen kan selv stille et spørgsmål (ugemt tekst), som ikke må ligge under den.
        udfoer: async () => { udfoerRef.current(s, false, valgt).then(resolve, reject); },
      });
    });
  }, []);

  return { fortryd, dialog };
}
