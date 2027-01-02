// Det store stamtræ (spec 2026-12-29-web-og-kort-flere-slaegter-design.md §A3): ét træ, man flytter, zoomer og folder ud. Familie viser
// de nærmeste, Slægt flere led; »I familie?«, linjerne og de flere veje til samme ane tegnes i det samme træ.
// Hvor kort og streger står, afgør @daa/core (stortTrae.ts). Her er betjeningen: valg, udsnit, Tilbage og det, der er foldet ud.
//
// To slags valg: et tryk på et kort vælger personen (onFocus, ingen ny historik), »Sæt i midten« bygger træet om personen (onMidte).
import { useEffect, useLayoutEffect, useMemo, useRef, useState, type KeyboardEvent, type PointerEvent, type ReactNode } from 'react';
import { createPortal } from 'react-dom';
import {
  byggFokusRaekker, computeRelationship, faellesAneTekst, foelgLinjen, generationsNavn, grenNavn, ingenForbindelseTekst, medStort, moedeAner, nodeHoejde, nodeTop,
  opstilGrene, opstilTrae, parentsOf, slaegtledTekst, slaegtskabsSaetning, talord, traeTitel, TRAE, uenighedsTekst, vejeOp, vejeTekst, ejefald, konfTekst,
  type Opstilling, type TraeKort, type TraeNode, type TraeSpor,
} from '@daa/core';
import { Link } from '../Link';
import { useErForfar } from '../data/migRolle';
import { personPath, slaegtskabPath } from '../data/nav';
import type { Model } from '../data/types';
import { personSlaegter } from '../data/slaegter';
import { HELE, type Resten, type Ventende } from '../data/traeResten';
import { useSlaegter } from '../data/useSlaegter';
import { BookmarkFlag } from './primitives';
import { Kort, Gren, Streger, Vaaben } from './StortTraeKort';
import { TraePanel } from './TraePanel';
import './stortTrae.css';

export type TraeVisning = 'familie' | 'slaegt';
type Spor = TraeSpor & { kanter: ReadonlySet<string>; titel: string; tekst: string; par?: [string, string]; trin: number };
type Tilstand = {
  midte: string; op: number; form: 'alle' | 'grene' | null;
  aabne: Record<string, boolean>; alle: Record<string, boolean>;
  gren: string[] | null; // vejen op fra midten til den åbne gren
  spor: Spor | null;
  ingen: { par: [string, string]; titel: string; tekst: string } | null; // »I familie?« uden svar
  soeger: string | null; // »I familie?« venter på den anden person
  bredde: number; // fladens bredde, da træet blev valgt: så skifter det ikke form, fordi personpanelet åbnes
};
type Udsnit = { x: number; y: number; z: number };
type Skridt = { s: Tilstand; udsnit: Udsnit; valgt: string; vis: TraeVisning };
// Hvad udsnittet skal gøre, når den nye opstilling er tegnet.
type Kamera = { slags: 'vis' } | { slags: 'tilpas' } | { slags: 'udsnit'; udsnit: Udsnit } | { slags: 'hold'; noegle: string; x: number; top: number; foer: Set<string> };

const NAER = 0.62, FJERN = 0.36, FJERNEST = 0.2;
const { bredde: B, hoejde: H, trin: TRIN, grenLed: GREN_LED } = TRAE;
const nyTilstand = (midte: string): Tilstand => ({ midte, op: 3, form: null, aabne: {}, alle: {}, gren: null, spor: null, ingen: null, soeger: null, bredde: 1000 });
const erAne = (n: TraeNode): n is TraeKort => n.slags === 'kort' && n.id != null && /^0(\^[^+~*/]+)+$/.test(n.noegle);

export function StortTrae({ model, resten = HELE, valgt, meId = null, vis, onVis, onFocus, onNoter, onOpen, onMidte, nulstilToken, smal, personHref, hasBookmark, onToggleBookmark, oppe, nede, panelPlads = null }: {
  model: Model; valgt: string; meId?: string | null;
  resten?: Resten; // er modellen kun slægtens udsnit, venter det, der kræver andre, på hele registret
  vis: TraeVisning; onVis: (v: TraeVisning) => void;
  onFocus: (id: string) => void; onNoter?: (id: string) => void; onOpen?: (id: string) => void; onMidte?: (id: string) => void;
  nulstilToken: number; smal: boolean; personHref: (id: string) => string;
  hasBookmark: (id: string) => boolean; onToggleBookmark: (id: string) => void;
  oppe?: ReactNode; nede?: ReactNode; // »Viser« og valget af visning, som Aarbogen også har
  panelPlads?: HTMLElement | null; // pladsen i personpanelet; er det lukket, står handlingerne under træet
}) {
  const { slaegter } = useSlaegter();
  const [s, setS] = useState<Tilstand>(() => nyTilstand(valgt));
  const [historik, setHistorik] = useState<Skridt[]>([]);
  const [fremhaevet, setFremhaevet] = useState('');
  const [trykket, setTrykket] = useState('');
  const flade = useRef<HTMLDivElement>(null), lag = useRef<HTMLDivElement>(null), gen = useRef<HTMLDivElement>(null), over = useRef<HTMLDivElement>(null), under = useRef<HTMLDivElement>(null);
  const udsnit = useRef<Udsnit>({ x: 0, y: 0, z: 1 });
  const kamera = useRef<Kamera | null>({ slags: 'vis' });
  const navn = (id: string) => model.byId[id]?.name ?? '';
  const mig = meId && model.byId[meId] ? meId : null;
  const erForfar = useErForfar();
  const jeg = erForfar ? null : mig; // læseren selv: kun da siger teksterne »dig« og »din«

  // ── Opstillingen ──────────────────────────────────────────────────────────
  const { spor, gren, midte, op, aabne, alle, form, bredde } = s;
  // På telefon får træet pladsen: personens linje kommer, når man trykker på et kort, og viger for det næste billede.
  const billede = [midte, vis, op, gren?.join('^'), spor?.titel].join();
  const visPerson = !smal || trykket === billede;
  const almindelig = useMemo<Opstilling>(() => opstilTrae(model, {
    midte, op: vis === 'slaegt' ? op : smal ? 1 : 2, ned: vis === 'slaegt' ? 2 : smal ? 0 : 1, soeskende: !smal || vis === 'slaegt', aabne, alle, spor,
  }), [model, midte, op, vis, smal, aabne, alle, spor]);
  // De ældste led samles i grene, når træet ellers blev så bredt, at navnene ikke kunne læses.
  const kanGrene = vis === 'slaegt' && !spor && op > (smal ? 2 : 3);
  const forBredt = useMemo(() => {
    if (!kanGrene) return false;
    const x = almindelig.noder.map((n) => n.x);
    return smal || (op > 4 && (bredde - 150) / (Math.max(...x) - Math.min(...x) + B) < FJERN);
  }, [kanGrene, almindelig, smal, op, bredde]);
  const iGrene = !!gren || (kanGrene && (form ? form === 'grene' : forBredt));
  const o = useMemo(() => (iGrene ? opstilGrene(model, { vej: gren ?? [midte], op, smal }) : almindelig), [iGrene, model, gren, midte, op, smal, almindelig]);
  const noder = useRef(o.noder);
  noder.current = o.noder;
  const antalKort = useMemo(() => {
    const m = new Map<string, number>();
    for (const n of o.noder) if (n.slags === 'kort' && n.id && n.rolle !== 'mage') m.set(n.id, (m.get(n.id) ?? 0) + 1);
    return m;
  }, [o]);
  const slaegtAf = useMemo(() => new Map(o.noder.flatMap((n) => (n.slags === 'kort' && n.id ? [[n.id, personSlaegter(model, n.id, slaegter)] as const] : []))), [o, model, slaegter]);
  const slaegtsnavne = [...new Set([...slaegtAf.values()].flatMap((l) => l.map((x) => x.navn)))].sort((a, b) => a.localeCompare(b, 'da'));
  const frem = slaegtsnavne.includes(fremhaevet) ? fremhaevet : '';

  // ── Udsnittet ─────────────────────────────────────────────────────────────
  const ramme = () => {
    const el = flade.current!, top = over.current?.offsetHeight ?? 0;
    return { v: smal || spor ? 14 : 150, h: (el.clientWidth || 1000) - (smal ? 14 : 78), o: top + (smal ? 24 : 44), n: (el.clientHeight || 600) - (under.current?.offsetHeight ?? 0) - (smal ? 18 : 34) };
  };
  const anvend = (u: Udsnit, glid: boolean) => {
    udsnit.current = u;
    const { z } = u;
    lag.current?.classList.toggle('glid', glid);
    if (lag.current) lag.current.style.transform = `translate(${u.x}px, ${u.y}px) scale(${z})`;
    flade.current?.setAttribute('data-afstand', z >= NAER ? 'naer' : z >= FJERN ? 'mellem' : z >= FJERNEST ? 'fjern' : 'fjernest');
    gen.current?.classList.toggle('glid', glid);
    gen.current?.classList.toggle('taet', z * TRIN < 42);
    for (const d of Array.from(gen.current?.children ?? []) as HTMLElement[]) d.style.transform = `translateY(${u.y + Number(d.dataset.y) * z}px) translateY(-50%)`;
  };
  const boks = (l: readonly TraeNode[]) => ({
    v: Math.min(...l.map((n) => n.x - n.w / 2)), h: Math.max(...l.map((n) => n.x + n.w / 2)), o: Math.min(...l.map(nodeTop)), n: Math.max(...l.map((n) => nodeTop(n) + nodeHoejde(n))),
  });
  const tilpas = (mindst: number, glid: boolean) => {
    const r = ramme(), b = boks(noder.current);
    const z = Math.max(mindst, Math.min(1, (r.h - r.v) / (b.h - b.v + 30), (r.n - r.o) / (b.n - b.o + 30)));
    anvend({ z, x: (r.v + r.h) / 2 - ((b.v + b.h) / 2) * z, y: (r.o + r.n) / 2 - ((b.o + b.n) / 2) * z }, glid);
    return z;
  };
  const centrer = (n: TraeNode, z: number, glid: boolean) => {
    const r = ramme();
    anvend({ z, x: (r.v + r.h) / 2 - n.x * z, y: (r.o + r.n) / 2 - (nodeTop(n) + nodeHoejde(n) / 2) * z }, glid);
  };
  const startudsnit = (glid: boolean) => {
    const mindst = iGrene || (vis === 'slaegt' && !smal) ? 0.05 : vis === 'slaegt' ? 0.3 : smal ? 0.5 : NAER;
    const z = tilpas(mindst, glid), m = noder.current.find((n) => n.noegle === '0');
    if (z === mindst && m) centrer(m, z, glid); // ikke plads til det hele: personen i midten først
  };
  // Flyt kun så meget, at `nye` kan ses, og `anker` stadig er der.
  const visNye = (nye: readonly TraeNode[], anker: TraeNode, maaZoome: boolean) => {
    const r = ramme(), a = boks([...nye, anker]), c = boks([anker]), u = { ...udsnit.current };
    const z = maaZoome ? Math.min(u.z, Math.max(Math.min(u.z, NAER), Math.min((r.h - r.v) / (a.h - a.v), (r.n - r.o) / (a.n - a.o)))) : u.z;
    u.x += anker.x * (u.z - z); u.y += nodeTop(anker) * (u.z - z); u.z = z;
    const ryk = (t: number, [a0, a1]: number[], [c0, c1]: number[], lo: number, hi: number) => {
      const p = (q: number) => q * z + t;
      let d = 0;
      if (p(a1) > hi) d = hi - p(a1);
      if (p(a0) + d < lo) d = lo - p(a0);
      if (p(c1) + d > hi) d = hi - p(c1);
      if (p(c0) + d < lo) d = lo - p(c0);
      return d;
    };
    u.x += ryk(u.x, [a.v, a.h], [c.v, c.h], r.v, r.h);
    u.y += ryk(u.y, [a.o, a.n], [c.o, c.n], r.o, r.n);
    anvend(u, true);
  };
  const zoom = (f: number, x?: number, y?: number) => {
    const r = ramme(), u = udsnit.current, z = Math.min(1.8, Math.max(0.05, u.z * f)), k = z / u.z, px = x ?? (r.v + r.h) / 2, py = y ?? (r.o + r.n) / 2;
    anvend({ z, x: px - (px - u.x) * k, y: py - (py - u.y) * k }, x == null);
  };
  useLayoutEffect(() => {
    const k = kamera.current;
    kamera.current = null;
    if (!k) { anvend(udsnit.current, false); return; } // generationernes navne kan være nye
    if (k.slags === 'udsnit') anvend(k.udsnit, true);
    else if (k.slags === 'tilpas') tilpas(0.05, true);
    else if (k.slags === 'vis') startudsnit(true);
    else {
      const n = noder.current.find((q) => q.noegle === k.noegle);
      if (!n) { startudsnit(true); return; }
      const u = udsnit.current; // det trykkede kort bliver stående, mens resten flytter sig
      anvend({ z: u.z, x: u.x + (k.x - n.x) * u.z, y: u.y + (k.top - nodeTop(n)) * u.z }, false);
      const nye = noder.current.filter((q) => !k.foer.has(q.noegle));
      if (nye.length) visNye(nye, n, true);
    }
  });
  // Personpanelet og vinduet ændrer fladens bredde: hold den valgte i billedet.
  const valgtRef = useRef(valgt);
  valgtRef.current = valgt;
  const visNyeRef = useRef(visNye);
  visNyeRef.current = visNye;
  const zoomRef = useRef(zoom);
  zoomRef.current = zoom;
  useEffect(() => {
    const el = flade.current;
    if (!el || typeof ResizeObserver === 'undefined') return;
    let w = el.clientWidth;
    const maaler = new ResizeObserver(() => {
      if (!el.clientWidth || el.clientWidth === w) return; // 0: skjult bag søgeresultaterne
      w = el.clientWidth;
      const n = noder.current.find((q) => q.slags === 'kort' && q.id === valgtRef.current) ?? noder.current.find((q) => q.noegle === '0');
      if (n) visNyeRef.current([n], n, false);
    });
    maaler.observe(el);
    return () => maaler.disconnect();
  }, []);

  // ── Skridt frem og tilbage ────────────────────────────────────────────────
  const egetValg = useRef(valgt); // den person, træet selv sidst har valgt; alt andet kommer udefra
  const egenVis = useRef(vis);
  const gem = (ogsaaVis: TraeVisning = vis, ogsaaValgt: string = valgt) => {
    const skridt: Skridt = { s: { ...s, soeger: null }, udsnit: udsnit.current, valgt: ogsaaValgt, vis: ogsaaVis };
    setHistorik((h) => [...h.slice(-59), skridt]);
  };
  // Gør læseren noget andet i træet, glemmes det, der venter på hele registret: det hørte til det træ, der stod der.
  const glemVentende = () => { if (resten.venter) resten.vent(null); };
  const saet = (ny: Partial<Tilstand>, k: Kamera, nyVis: TraeVisning = vis) => {
    glemVentende();
    kamera.current = k;
    setS((g) => ({ ...g, ...ny, bredde: flade.current?.clientWidth || 1000 }));
    if (nyVis !== vis) { egenVis.current = nyVis; onVis(nyVis); }
  };
  // Må det ske nu? Ellers venter det på hele registret, og intet i træet er ændret endnu. Et nyt valg afløser det, der ventede.
  const klar = (v: Ventende, ja: boolean) => { if (ja) glemVentende(); else resten.vent(v); return ja; };
  const vaelg = (id: string) => { if (id === valgt || !klar({ slags: 'vaelg', id }, resten.kender(id))) return; egetValg.current = id; onFocus(id); onNoter?.(id); };
  const RENT = { gren: null, spor: null, ingen: null, soeger: null, aabne: {}, alle: {} };
  const gaaTil = (i: number) => {
    const h = historik[i];
    if (!h) return;
    glemVentende();
    setHistorik(historik.slice(0, i));
    kamera.current = { slags: 'udsnit', udsnit: h.udsnit };
    setS(h.s);
    if (h.vis !== vis) { egenVis.current = h.vis; onVis(h.vis); }
    if (h.valgt !== valgt) { egetValg.current = h.valgt; onFocus(h.valgt); }
  };
  const tilbage = () => gaaTil(historik.length - 1);
  // »Luk« går tilbage til det, man så, før vejen blev vist, også når man har gjort andet undervejs.
  const luk = () => { if (s.soeger || s.ingen || !spor) saet({ soeger: null, ingen: null }, { slags: 'udsnit', udsnit: udsnit.current }); else gaaTil(Math.min(spor.trin, historik.length - 1)); };

  // Knapperne Familie og Slægt sidder over træet; skiftet er et skridt, man kan gå tilbage fra.
  useEffect(() => {
    if (egenVis.current === vis) return;
    gem(egenVis.current);
    egenVis.current = vis;
    saet(RENT, { slags: 'vis' });
    // Kun selve skiftet er et skridt; resten læses, som det er i samme øjeblik.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [vis]);
  // Et valg udefra (søgning, »Skift«, »Sæt i midten«, browserens Tilbage) gør personen til ny midte, eller til svaret på »I familie med hvem?«.
  const foerste = useRef(true);
  const sidsteToken = useRef(nulstilToken);
  useEffect(() => {
    if (foerste.current) { foerste.current = false; return; }
    const aktivt = nulstilToken !== sidsteToken.current;
    sidsteToken.current = nulstilToken;
    if (!aktivt && valgt === egetValg.current) return;
    const foer = egetValg.current;
    egetValg.current = valgt;
    if (s.soeger && valgt !== s.soeger) { iFamilie(s.soeger, valgt); return; }
    if (valgt === midte && !spor && !gren) { kamera.current = { slags: 'vis' }; setS((g) => ({ ...g, ingen: null, soeger: null })); return; }
    gem(vis, foer);
    saet({ ...RENT, midte: valgt }, { slags: 'vis' });
    // Kun et nyt valg flytter træet; ellers ville hver udfoldning blive læst som et valg udefra.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [valgt, nulstilToken]);

  // ── Handlinger ────────────────────────────────────────────────────────────
  const fold = (r: 'o' | 'n' | 's', n: TraeKort) => {
    gem();
    const aaben = r === 'o' ? n.foraeldreAabne : r === 'n' ? n.boernAabne : n.soeskendeAabne;
    saet({ aabne: { ...aabne, [r + n.id]: !aaben } }, holdKort(n.noegle));
  };
  const holdKort = (noegle: string): Kamera => {
    const n = noder.current.find((q) => q.noegle === noegle)!;
    return { slags: 'hold', noegle, x: n.x, top: nodeTop(n), foer: new Set(noder.current.map((q) => q.noegle)) };
  };
  const aabnGren = (vej: string[]) => { if (!klar({ slags: 'gren', vej }, resten.kender(vej[vej.length - 1]))) return; gem(); saet({ ...RENT, gren: vej }, { slags: 'vis' }, 'slaegt'); vaelg(vej[vej.length - 1]); };
  const usikkertLed = (v: readonly string[]) => v.slice(1).some((p, i) => !!konfTekst(model.indexes.konfByEdge?.[`${v[i]}|${p}`]));
  const kanterAf = (veje: readonly (readonly string[])[]) => new Set(veje.flatMap((v) => v.slice(1).map((p, i) => `${v[i]}|${p}`)));
  const opAabne = (veje: readonly (readonly string[])[]) => Object.fromEntries(veje.flatMap((v) => v.slice(0, -1).map((id) => [`o${id}`, true])));
  const foelg = (koen: 'mand' | 'kvinde') => {
    const v = foelgLinjen(model, valgt, koen), sidst = v[v.length - 1], aar = model.byId[sidst]?.born;
    gem();
    saet({ ...RENT, midte: valgt, aabne: opAabne([v]), spor: {
      personer: new Set(v), lodret: new Map(v.slice(0, -1).map((id, i) => [id, v[i + 1]])), kanter: kanterAf([v]), trin: historik.length,
      titel: `${medStort(talord(v.length - 1))} led op til ${navn(sidst)}${aar ? `, født ${aar}` : ''}.`,
      tekst: `Linjen går fra ${koen === 'mand' ? 'far til far' : 'mor til mor'}.${usikkertLed(v) ? ' Et led er formodet eller omstridt.' : ''}`,
    } }, { slags: 'tilpas' }, 'slaegt');
  };
  const visVeje = (til: string) => {
    const veje = vejeOp(model, midte, til);
    if (veje.length < 2 || !klar({ slags: 'veje', id: til }, resten.kender(til))) return;
    gem();
    saet({ ...RENT, aabne: opAabne(veje), spor: { personer: new Set(veje.flat()), kanter: kanterAf(veje), trin: historik.length, ...vejeTekst(model, veje, jeg) } }, { slags: 'tilpas' }, 'slaegt');
    vaelg(til);
  };
  function iFamilie(a: string, b: string) {
    if (!klar({ slags: 'iFamilie', a, b }, resten.helt)) return;
    const r = computeRelationship(model, a, b), par: [string, string] = [a, b];
    gem(vis, a);
    if (!r.found) {
      const t = ingenForbindelseTekst(model, a, b);
      saet({ ...RENT, midte: b, ingen: { par, titel: t.overskrift, tekst: t.tekst } }, { slags: 'vis' });
    } else {
      const l = r.lines[0], id = l.steps.map((t) => t.id), v = id.slice(0, l.d1 + 1), w = id.slice(l.d1).reverse();
      const usikker = !l.usikker ? '' : ` Et led er ${l.weakestKonfidens}, så slægtskabet er ikke sikkert.`;
      const uenig = uenighedsTekst(model, l), flere = r.lines.length - 1;
      saet({ ...RENT, midte: l.lcaId, aabne: Object.fromEntries([...v.slice(1), ...w.slice(1)].map((p) => [`n${p}`, true])), spor: {
        personer: new Set(id), kanter: kanterAf([v, w]), par, trin: historik.length, titel: slaegtskabsSaetning(model, l, jeg),
        tekst: `${faellesAneTekst(l)}. ${slaegtledTekst(l)}.${usikker}${uenig ? ` ${uenig}` : ''}${flere ? ` Der findes også ${flere === 1 ? 'en anden vej' : `${talord(flere)} andre veje`}.` : ''}`,
      } }, { slags: 'tilpas' }, 'slaegt');
    }
    vaelg(b);
  }
  const begyndSoegning = (fra: string) => saet({ soeger: fra, ingen: null }, { slags: 'udsnit', udsnit: udsnit.current });
  const medMig = () => {
    if (meId && !mig && !resten.helt) { klar({ slags: 'iFamilie', a: null, b: valgt }, false); return; }
    if (mig && valgt !== mig && !par) iFamilie(mig, valgt); else begyndSoegning(valgt);
  };
  // Hele registret er landet: gør det, læseren bad om.
  useEffect(() => {
    const v = resten.venter;
    if (!resten.helt || !v || v.slags === 'midte' || v.slags === 'aarbog') return;
    resten.vent(null);
    if (v.slags === 'vaelg') vaelg(v.id);
    else if (v.slags === 'panel') fraPanel(v.id);
    else if (v.slags === 'veje') visVeje(v.id);
    else if (v.slags === 'gren') aabnGren(v.vej);
    else if (v.slags === 'iFamilie') {
      const a = v.a ?? mig;
      if (a && a !== v.b) iFamilie(a, v.b); else begyndSoegning(v.b);
    }
    // Kun når det lander; handlingerne læses, som de er dér.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [resten.helt, resten.venter]);
  const trykKort = (id: string) => {
    if (s.soeger) { if (id !== s.soeger) iFamilie(s.soeger, id); } else if (id !== valgt) { setTrykket(billede); vaelg(id); } else if (!visPerson) setTrykket(billede); else onOpen?.(id);
  };

  // ── Mus, finger og tastatur ───────────────────────────────────────────────
  const fingre = useRef(new Map<number, [number, number]>()), flyttet = useRef(0), knib = useRef(0);
  const ned = (e: PointerEvent) => {
    if ((e.target as HTMLElement).closest('.st-zoom')) return;
    fingre.current.set(e.pointerId, [e.clientX, e.clientY]);
    if (fingre.current.size === 1) flyttet.current = 0;
    knib.current = 0;
  };
  useEffect(() => {
    const flyt = (e: globalThis.PointerEvent) => {
      const f = fingre.current.get(e.pointerId);
      if (!f) return;
      const dx = e.clientX - f[0], dy = e.clientY - f[1], u = udsnit.current;
      fingre.current.set(e.pointerId, [e.clientX, e.clientY]);
      flyttet.current += Math.abs(dx) + Math.abs(dy);
      if (fingre.current.size === 1) {
        if (flyttet.current > 6) { flade.current?.classList.add('greb'); anvend({ ...u, x: u.x + dx, y: u.y + dy }, false); }
        return;
      }
      const [a, b] = [...fingre.current.values()], d = Math.hypot(a[0] - b[0], a[1] - b[1]), r = flade.current!.getBoundingClientRect();
      anvend({ ...u, x: u.x + dx / 2, y: u.y + dy / 2 }, false);
      if (knib.current) zoomRef.current(d / knib.current, (a[0] + b[0]) / 2 - r.left, (a[1] + b[1]) / 2 - r.top);
      knib.current = d;
      flyttet.current = 99;
    };
    const slip = (e: globalThis.PointerEvent) => { fingre.current.delete(e.pointerId); knib.current = 0; flade.current?.classList.remove('greb'); };
    // React lytter passivt på hjulet, så siden ville rulle med.
    const hjul = (e: WheelEvent) => {
      e.preventDefault();
      const r = flade.current!.getBoundingClientRect(), u = udsnit.current, mus = !e.deltaX && Math.abs(e.deltaY) >= 50 && Number.isInteger(e.deltaY);
      if (e.ctrlKey || e.metaKey || mus) zoomRef.current(Math.exp(-Math.max(-60, Math.min(60, e.deltaY)) * (e.ctrlKey ? 0.012 : 0.004)), e.clientX - r.left, e.clientY - r.top);
      else anvend({ ...u, x: u.x - e.deltaX, y: u.y - e.deltaY }, false);
    };
    const el = flade.current!;
    addEventListener('pointermove', flyt); addEventListener('pointerup', slip); addEventListener('pointercancel', slip);
    el.addEventListener('wheel', hjul, { passive: false });
    return () => { removeEventListener('pointermove', flyt); removeEventListener('pointerup', slip); removeEventListener('pointercancel', slip); el.removeEventListener('wheel', hjul); };
  }, []);
  // Piletaster: det nærmeste kort i retningen. Enter vælger det, som på ethvert andet link.
  const taster = (e: KeyboardEvent) => {
    if (e.key === '+' || e.key === '-') { zoom(e.key === '+' ? 1.3 : 1 / 1.3); return; }
    const r = ({ ArrowUp: [0, -1], ArrowDown: [0, 1], ArrowLeft: [-1, 0], ArrowRight: [1, 0] } as Record<string, [number, number]>)[e.key];
    const noegle = (e.target as HTMLElement).closest<HTMLElement>('[data-noegle]')?.dataset.noegle;
    const fra = noder.current.find((n) => n.noegle === noegle);
    if (!r || !fra) return;
    e.preventDefault();
    const naeste = noder.current.filter((q) => q !== fra && (r[1] ? q.y - fra.y === r[1] : q.y === fra.y && (q.x - fra.x) * r[0] > 0))
      .sort((a, b) => Math.abs(a.x - fra.x) - Math.abs(b.x - fra.x))[0];
    if (naeste) [...flade.current!.querySelectorAll<HTMLElement>('[data-noegle]')].find((k) => k.dataset.noegle === naeste.noegle)?.querySelector<HTMLElement>('.st-maal')?.focus({ preventScroll: true });
  };
  const fikFokus = (n: TraeNode) => { if (!fingre.current.size) visNye([n], n, false); };

  // ── Det omkring træet ─────────────────────────────────────────────────────
  const generationer = (() => {
    const r = new Map<number, { top: number; aar: number[]; antal: number }>();
    for (const n of o.noder) if (n.slags === 'kort' && n.id && n.rolle !== 'mage') {
      const g = r.get(n.y) ?? r.set(n.y, { top: nodeTop(n), aar: [], antal: 0 }).get(n.y)!, f = model.byId[n.id]?.born;
      g.antal++;
      if (f) g.aar.push(f);
    }
    const ud = [...r].map(([y, g]) => {
      const fra = Math.min(...g.aar), til = Math.max(...g.aar);
      return { y: g.top + H / 2, navn: y ? generationsNavn(y) : midte === jeg ? (g.antal > 1 ? 'Din generation' : 'Dig') : g.antal > 1 ? 'Samme generation' : 'I midten', aar: !g.aar.length ? '' : fra === til ? `født ${fra}` : `født ${fra}–${til}` };
    });
    const g = o.noder.find((n) => n.slags === 'gren');
    if (g?.slags === 'gren' && !smal) for (let q = 1; q <= Math.max(...o.noder.map((n) => (n.slags === 'gren' ? n.led : 0))); q++) ud.push({ y: g.top + g.h - 8 - (q - 0.5) * GREN_LED, navn: generationsNavn(g.y + 1 - q), aar: '' });
    return ud;
  })();
  const fokus = useMemo(() => byggFokusRaekker(model, valgt), [model, valgt]);
  const ane = !spor && o.noder.find((n) => erAne(n) && n.id === valgt);
  const vejTilValgt = ane ? [midte, ...ane.noegle.split('^').slice(1)] : null;
  const antalVeje = useMemo(() => (spor || valgt === midte ? 0 : vejeOp(model, midte, valgt).length), [model, midte, valgt, spor]);
  const moeder = useMemo(() => (vis === 'slaegt' && !spor ? moedeAner(model, midte, op) : []), [model, midte, op, vis, spor]);
  const par = spor?.par ?? s.ingen?.par, besked = s.soeger ? null : spor ?? s.ingen;
  const titel = traeTitel(model, valgt), noter = fokus ? [fokus.manglendeForaelder, ...fokus.aegteskaber.filter((a) => a.skilt).map((a) => `Skilt fra ${a.navn}`), fokus.antalBoern ? fokus.boerneNote : null].filter(Boolean) : [];
  const bedste = useMemo(() => parentsOf(model, midte).flatMap((p) => parentsOf(model, p.id).map((g) => [midte, p.id, g.id])).filter((v) => parentsOf(model, v[2]).length), [model, midte]);
  const harFar = parentsOf(model, valgt).some((p) => p.koen === 'mand'), harMor = parentsOf(model, valgt).some((p) => p.koen === 'kvinde');

  const handlinger = (
    <>
      {(valgt !== midte || spor || gren) && <button type="button" className="st-knap fyldt" onClick={() => onMidte?.(valgt)}>Sæt i midten</button>}
      {vejTilValgt && vejTilValgt.join() !== gren?.join() && parentsOf(model, valgt).length > 0 && <button type="button" className="st-knap" onClick={() => aabnGren(vejTilValgt)}>Åbn denne gren</button>}
      {antalVeje > 1 && <button type="button" className="st-knap" onClick={() => visVeje(valgt)}>{antalVeje === 2 ? 'Vis begge veje' : `Vis de ${talord(antalVeje)} veje`}</button>}
      {harFar && <button type="button" className="st-knap" aria-label={`Følg ${ejefald(navn(valgt))} fædrene linje`} onClick={() => foelg('mand')}>Følg fædrene</button>}
      {harMor && <button type="button" className="st-knap" aria-label={`Følg ${ejefald(navn(valgt))} mødrene linje`} onClick={() => foelg('kvinde')}>Følg mødrene</button>}
    </>
  );
  // Fra listerne i panelet: står personen i træet, vælges den dér; ellers bygges træet om den.
  const fraPanel = (id: string) => {
    if (s.soeger || noder.current.some((n) => n.slags === 'kort' && n.id === id)) { if (id !== valgt) trykKort(id); return; }
    if (!klar({ slags: 'panel', id }, resten.kender(id))) return;
    gem();
    saet({ ...RENT, midte: id }, { slags: 'vis' });
    vaelg(id);
  };

  return (
    <div className="st">
      <div className="st-ramme">
      <div ref={over} className="st-over">
        <div className="st-piller">
          {historik.length > 0 && <button type="button" className="st-pille" onClick={tilbage}>‹ Tilbage</button>}
          {oppe}
          {slaegtsnavne.length > 1 && (
            <select aria-label="Fremhæv slægt" value={frem} onChange={(e) => setFremhaevet(e.target.value)}>
              <option value="">Fremhæv slægt</option>
              {slaegtsnavne.map((n) => <option key={n} value={n}>{n}</option>)}
            </select>
          )}
          {moeder.length > 0 && (
            <select aria-label="Aner, der står flere steder" value="" onChange={(e) => visVeje(e.target.value)}>
              <option value="">{smal ? 'Flere steder' : `Aner på flere steder (${moeder.length})`}</option>
              {moeder.map((id) => <option key={id} value={id}>{[navn(id), model.byId[id]?.years].filter(Boolean).join(', ')}</option>)}
            </select>
          )}
        </div>
        {resten.henter && (
          <div className="st-besked" role="status">
            <div>{resten.fejlede ? <><b>Resten af stamtræet kunne ikke hentes</b>Træet her kan stadig bruges.</> : 'Henter resten af stamtræet …'}</div>
            {resten.fejlede && <button type="button" className="st-knap" onClick={resten.proevIgen}>Prøv igen</button>}
            {resten.venter && <button type="button" className="st-knap" onClick={() => resten.vent(null)}>Fortryd</button>}
          </div>
        )}
        {s.soeger && (
          <div className="st-besked" role="status">
            <div><b>Hvem vil du sammenligne {s.soeger === jeg ? 'dig' : navn(s.soeger)} med?</b>Tryk på et kort, eller søg efter en person.</div>
          </div>
        )}
        {besked && (
          <div className={par ? 'st-besked svar' : 'st-besked'} role="status">
            <div><b>{besked.titel}</b>{besked.tekst}</div>
            {par && par.map((id, i) => <button key={i} type="button" className="st-knap" aria-label={`Skift ${navn(id)} ud`} onClick={() => begyndSoegning(par[1 - i])}>{navn(id)} ▾</button>)}
            {par && <Link className="st-knap" href={slaegtskabPath(par[0], par[1])} style={{ color: '#881a33', display: 'inline-flex', alignItems: 'center' }}>Se hele svaret</Link>}
            <button type="button" className="st-knap" onClick={luk}>Luk</button>
          </div>
        )}
        {gren && !spor && !s.ingen && (
          <div className="st-grene" role="group" aria-label="Grene">
            <button type="button" onClick={() => { gem(); saet({ gren: null }, { slags: 'vis' }); vaelg(midte); }}>‹ {form !== 'alle' && (smal || op > 4) ? 'Alle grene' : 'Hele træet'}</button>
            {bedste.map((v) => <button key={v.join('^')} type="button" aria-label={grenNavn(model, v)} aria-pressed={v[1] === gren[1] && v[2] === gren[2]} onClick={() => aabnGren(v)}>{smal ? grenNavn(model, v).replace(/s aner$/, '') : <><Vaaben model={model} id={v[2]} slaegt={personSlaegter(model, v[2], slaegter)} size={18} />{grenNavn(model, v)}</>}</button>)}
          </div>
        )}
      </div>
      <div ref={under} className="st-nede">
        {nede}
        {vis === 'slaegt' && !spor && (
          <select aria-label="Antal led op" value={op} onChange={(e) => { gem(); saet({ ...RENT, op: Number(e.target.value), form: null }, { slags: 'vis' }); }}>
            {[2, 3, 4, 5, 6].map((n) => <option key={n} value={n}>{n} led op</option>)}
          </select>
        )}
        {kanGrene && !gren && <button type="button" className="st-pille" onClick={() => { gem(); saet({ form: iGrene ? 'alle' : 'grene' }, { slags: 'vis' }); }}>{iGrene ? 'Vis alle personer' : 'Vis i grene'}</button>}
        {s.soeger ? <button type="button" className="st-pille" onClick={luk}>Fortryd valget</button>
          : <button type="button" className="st-pille" onClick={medMig}>I familie?</button>}
        {mig && (midte !== mig || spor || gren) && <button type="button" className="st-pille" onClick={() => onMidte?.(mig)}>{erForfar ? 'Til din forfar' : 'Til dig'}</button>}
      </div>
      <div ref={flade} className="st-flade" role="group" aria-label="Stamtræet. Træk for at flytte det, og rul for at zoome. Piletasterne går mellem personerne." onPointerDown={ned} onKeyDown={taster}
        onDragStart={(e) => e.preventDefault()}
        onClickCapture={(e) => { if (flyttet.current > 6) { flyttet.current = 0; e.preventDefault(); e.stopPropagation(); } }}>
        <div ref={lag} className="st-lag">
          <Streger streger={o.streger} roede={spor?.kanter ?? null} />
          {o.noder.map((n) => {
            const plads = { left: n.x - n.w / 2, top: nodeTop(n), width: n.w, height: nodeHoejde(n) };
            if (n.slags === 'flere') return (
              <div key={n.noegle} className="st-k" data-noegle={n.noegle} style={plads}>
                <button type="button" className="st-flere st-maal" onFocus={() => fikFokus(n)} onClick={() => { const a = n.noegle.replace(/[~/][^~/]*$/, ''); gem(); saet({ alle: { ...alle, [n.aabner]: true } }, holdKort(a)); }}>{n.tekst}</button>
              </div>
            );
            if (n.slags === 'gren') {
              const vej = [midte, ...n.noegle.slice(0, -1).split('^').slice(1)];
              return <div key={n.noegle} className="st-k" data-noegle={n.noegle} style={plads}><Gren model={model} gren={n} navn={vej.length === 3 ? grenNavn(model, vej) : 'Aner'} fuldtNavn={grenNavn(model, vej)} slaegter={slaegter} onAabn={() => aabnGren(vej)} onFocus={() => fikFokus(n)} /></div>;
            }
            const steder = n.id ? antalKort.get(n.id) ?? 0 : 0;
            return (
              <div key={n.noegle} data-noegle={n.noegle} style={plads} className={['st-k', n.id === valgt && 'valgt', n.noegle === '0' && 'midte', n.id && spor?.personer.has(n.id) && 'paavej', frem && !(n.id && slaegtAf.get(n.id)?.some((x) => x.navn === frem)) && 'svag'].filter(Boolean).join(' ')}>
                <Kort model={model} kort={n} valgt={n.id === valgt} erMig={!!n.id && n.id === mig} steder={n.rolle === 'mage' ? 1 : steder} slaegt={n.id ? slaegtAf.get(n.id) ?? [] : []}
                  href={n.id === valgt ? personPath(valgt) : n.id ? personHref(n.id) : null} onTryk={trykKort} onFold={fold} onFocus={() => fikFokus(n)} />
              </div>
            );
          })}
        </div>
        {!smal && !spor && (
          <div ref={gen} className="st-gen" aria-hidden="true">
            {generationer.map((g) => <div key={g.navn} data-y={g.y} className={g.aar || g.y > -TRIN * 2 ? undefined : 'led'}><b>{g.navn}</b>{g.aar && <small>{g.aar}</small>}</div>)}
          </div>
        )}
        <div className="st-zoom">
          <button type="button" aria-label="Zoom ind" onClick={() => zoom(1.35)}>+</button>
          <button type="button" aria-label="Zoom ud" onClick={() => zoom(1 / 1.35)}>−</button>
          <button type="button" aria-label="Vis hele træet" title="Vis hele træet" onClick={() => tilpas(0.05, true)}><svg width="20" height="20" viewBox="0 0 20 20" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true"><path d="M2 7V2h5M13 2h5v5M18 13v5h-5M7 18H2v-5" /></svg></button>
        </div>
      </div>

      </div>

      {fokus && (panelPlads ? createPortal(
        <TraePanel model={model} fokus={fokus} slaegter={slaegter} noter={noter.join(' · ')} onVaelg={fraPanel} personHref={personHref}
          bogmaerke={<BookmarkFlag active={hasBookmark(valgt)} onClick={() => onToggleBookmark(valgt)} />}>{handlinger}</TraePanel>, panelPlads) : visPerson && (
        <div className="st-person" role="group" aria-label={`Valgt: ${navn(valgt)}`}>
          <div className="hvem"><b>{navn(valgt)}</b><span>{[model.byId[valgt]?.years, titel, ...noter].filter(Boolean).join(' · ')}</span></div>
          <BookmarkFlag active={hasBookmark(valgt)} onClick={() => onToggleBookmark(valgt)} />
          {handlinger}
          <Link className="st-knap" href={personPath(valgt)} aria-label={`Åbn personsiden for ${navn(valgt)}`} style={{ color: '#881a33', display: 'inline-flex', alignItems: 'center' }}>Åbn personsiden</Link>
        </div>
      ))}
    </div>
  );
}
