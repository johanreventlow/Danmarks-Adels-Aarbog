"""Steder fase 4, Task 2: godkendte afgørelser -> ordnede writer-kald (regel 0-6 og 8). Kun stdlib.

Ingen databaseadgang. Kaldene simuleres af simuler.py, som også håndhæver regel 5 og 7 og writernes egne afvisninger.
Fejlmeddelelser nævner kun id'er og nøgler, aldrig stednavne, ordlyd eller detaljer.

Kørselsrækkefølge: 1) nye steder (forældre før børn), 2) omdøbninger og behold (inkl. regel 5), 3) sammenlægninger,
dybeste kilde først, 4) pr_faktum.

Sted-referencer er internt strenge: et eksisterende id som str(id), et nyt sted som nøglen
"ny:<norm>|<type>|<forælder-ref>". I kaldenes args står eksisterende id'er som int og nye nøgler som str.
"""
from __future__ import annotations

import importlib.util
import sys
from dataclasses import dataclass
from pathlib import Path

HER = Path(__file__).resolve().parent


def _laes_modul(navn: str, fil: str):
    # `python3 -I` lægger ikke scriptets mappe på sys.path: indlæs søskende via sti (som kort-wikidata/runbook.py).
    if navn in sys.modules:
        return sys.modules[navn]
    spec = importlib.util.spec_from_file_location(navn, HER / fil)
    mod = importlib.util.module_from_spec(spec)
    sys.modules[navn] = mod
    spec.loader.exec_module(mod)
    return mod


ind = _laes_modul("steder_fase4_indlaes", "indlaes.py")

RELATIV = "relativ_henvisning"
FLYT_MAKS = 200
HANDLINGER = ("behold", "omdoeb", "sammenlaeg", "pr_faktum")
NYE_FORAELDRE = "afvigelse:nye_foraeldre"
FLERE_STEDER = "flere steder"


def regel(n, tekst: str) -> SystemExit:
    return SystemExit(f"STEDER_FASE4_REGEL {n}: {tekst}")


def btrim(s):
    """Postgres' btrim(text): kun mellemrum fjernes."""
    return None if s is None else s.strip(" ")


def norm(s):
    return None if s is None else ind.stedform_norm(s)


def arg_ref(ref):
    """Intern sted-reference -> kaldsargument: eksisterende id som int, ny nøgle som str."""
    if ref is None:
        return None
    return ref if ref.startswith("ny:") else int(ref)


@dataclass
class Kald:
    nr: int
    afgoerelse: int | str
    fn: str
    args: dict
    noegle_ud: str | None = None


class _BeholdType:
    pass


_BEHOLD = _BeholdType()  # forælder ikke angivet: behold den nuværende


class _Oploeser:
    def __init__(self, inp):
        self.inp = inp
        foer = inp.foer
        self.steder = {str(s["id"]): s for s in foer.get("steder", [])}
        self.fakta_paa: dict = {}
        for f in foer.get("fakta", []):
            if f.get("sted_id") is not None:
                self.fakta_paa.setdefault(str(f["sted_id"]), []).append(int(f["id"]))
        for v in self.fakta_paa.values():
            v.sort()
        self.har_former = {str(n["place_id"]) for n in foer.get("navneformer", [])}
        self.har_boern = {str(s["parent_id"]) for s in foer.get("steder", []) if s.get("parent_id") is not None}
        afv = inp.afvigelser or {}
        self.detalje_ret = {int(k): v for k, v in (afv.get("detalje_ret") or {}).items()}
        self.afv_saml = {int(k): int(v) for k, v in (afv.get("sammenlaeg") or {}).items()}
        self.opslag_false = {int(x) for x in (afv.get("opslag_false") or [])}
        self.nye_foraeldre = list(afv.get("nye_foraeldre") or [])

        self.orden: list = []          # afgørelses-id'er i inputrækkefølge
        self.afg: dict = {}            # pid -> afgørelse
        self.handling: dict = {}       # pid -> effektiv handling
        self.poster: dict = {}         # pid -> {"handling", "regler", "kald"}
        self.merge: dict = {}          # kilde-ref -> direkte mål-ref
        self.merge_detalje: dict = {}  # kilde-ref -> detalje eller None
        self.omdoeb_navn: dict = {}    # pid -> nyt navn (behold/omdoeb med rent_navn)

        self.specs: list = []          # nye steder: {navn, type, foraelder_id, foraelder_navn, ejer}
        self.memo_noegle: dict = {}
        self.spec_info: dict = {}      # i -> (norm, type, forælder-ref, nøgle)
        self.spec_bundet: dict = {}    # i -> bundet eksisterende ref (regel 1b)
        self.besoeger_spec: set = set()
        self.memo_omd: dict = {}
        self.besoeger_omd: set = set()

    # ---------- grundlag ----------

    def _post(self, ejer, handling):
        return self.poster.setdefault(ejer, {"handling": handling, "regler": [], "kald": []})

    def _regel(self, ejer, r):
        p = self.poster[ejer]
        if r not in p["regler"]:
            p["regler"].append(r)

    def forbered(self):
        for a in self.inp.afgoerelser:
            pid = int(a["place_id"])
            if (a.get("afgoerelse") or {}).get("valg") != "godkend":
                raise regel(0, f"afgørelse {pid} er ikke godkendt")
            if pid in self.afg:
                raise regel(0, f"afgørelse {pid} står flere gange")
            s = self.steder.get(str(pid))
            if s is None:
                raise regel(8, f"afgørelse {pid}: stedet findes ikke i foer.json")
            if a.get("navn") != s.get("navn"):
                raise regel(8, f"afgørelse {pid}: navnet passer ikke til id'et")
            fs = a.get("forslag") or {}
            h = fs.get("handling")
            if pid in self.afv_saml:
                h = "sammenlaeg"
            if h not in HANDLINGER:
                raise regel(0, f"afgørelse {pid}: ukendt handling")
            self.orden.append(pid)
            self.afg[pid] = a
            self.handling[pid] = h
            self._post(pid, h)
            self._regel(pid, "0")
            self._regel(pid, "8")
            if pid in self.afv_saml:
                self._regel(pid, "afvigelse:sammenlaeg")
            if h == "sammenlaeg":
                til = self.afv_saml.get(pid, fs.get("sammenlaeg_med"))
                if til is None or str(int(til)) not in self.steder:
                    raise regel(3, f"afgørelse {pid}: sammenlægningens mål findes ikke i foer.json")
                if int(til) == pid:
                    raise regel(3, f"afgørelse {pid}: sammenlægning med sig selv")
                self.merge[str(pid)] = str(int(til))
            elif h in ("behold", "omdoeb"):
                rent = btrim(fs.get("rent_navn"))
                if rent:
                    self.omdoeb_navn[pid] = rent
        # Nye steder: fra afgørelserne (ikke de, en afvigelse har gjort til sammenlægning), derefter afvigelsernes.
        for pid in self.orden:
            if pid in self.afv_saml:
                continue
            for sp in (self.afg[pid].get("forslag") or {}).get("nye_steder") or []:
                self.specs.append({**sp, "ejer": pid})
        for sp in self.nye_foraeldre:
            self.specs.append({**sp, "ejer": NYE_FORAELDRE})
        if any(sp["ejer"] == NYE_FORAELDRE for sp in self.specs):
            self._post(NYE_FORAELDRE, "nye_foraeldre")
            self._regel(NYE_FORAELDRE, "afvigelse:nye_foraeldre")
        for src in self.merge:
            self.endemaal(src)  # cyklus -> regel 3

    def detalje(self, pid, n_regel):
        """Afgørelsens ene detalje (merge/omdøbning): afvigelsen, ellers de udfyldte detaljer i samlet.json."""
        if pid in self.detalje_ret:
            return btrim(self.detalje_ret[pid]) or None
        rk = self.inp.samlet.get(pid) or {}
        ds = {btrim(x.get("detalje")) for x in (rk.get("detaljer") or []) if btrim(x.get("detalje"))}
        if len(ds) > 1:
            raise regel(n_regel, f"afgørelse {pid}: flere forskellige detaljer, men kaldet bærer én")
        return ds.pop() if ds else None

    # ---------- regel 3: kæder ----------

    def endemaal(self, ref):
        set_ = set()
        while ref in self.merge:
            if ref in set_:
                raise regel(3, f"sammenlægningskæden gennem {ref} har en cyklus")
            set_.add(ref)
            ref = self.merge[ref]
        return ref

    def dybde(self, ref):
        d = 0
        while ref in self.merge:
            ref = self.merge[ref]
            d += 1
        return d

    # ---------- forælder, navneopslag (regel 2, 8) og nye nøgler (regel 1, 1b) ----------

    def _navne_for(self, ref):
        s = self.steder[ref]
        ok = {s.get("norm")}
        if int(ref) in self.omdoeb_navn:
            ok.add(norm(self.omdoeb_navn[int(ref)]))
        ok.discard(None)
        # Arkets visningsnavn kan bære forælderen som tillæg: »Adelgade, København« for Adelgade under København.
        # Forælderen er den nuværende eller den, stedets egen afgørelse giver det.
        fider = {s.get("parent_id")}
        egen = ((self.afg.get(int(ref)) or {}).get("forslag") or {}).get("foraelder") or {}
        fider.add(egen.get("id"))
        fider.discard(None)
        for fid in fider:
            far = self.steder.get(str(int(fid)))
            if far is not None and far.get("navn"):
                for n in [x for x in ok if "," not in x]:
                    ok.add(norm(f"{n}, {far['navn']}"))
        return ok

    def foraelder(self, fid, fnavn, hvor, behold=True):
        if fid is not None:
            ref = str(int(fid))
            if ref not in self.steder:
                raise regel(8, f"{hvor}: forælder {fid} findes ikke i foer.json")
            if fnavn is not None and norm(fnavn) not in self._navne_for(ref):
                raise regel(8, f"{hvor}: forælderens navn passer ikke til id {fid}")
            return self.endemaal(ref)
        if fnavn is not None and btrim(fnavn):
            return self.opslag_navn(fnavn, hvor)
        return _BEHOLD if behold else None

    def opslag_navn(self, navn, hvor):
        """Regel 2: først blandt nye nøgler, så blandt eksisterende ikke-relative steder. Præcis én kandidat."""
        n = norm(navn)
        nye = {self.noegle(i) for i, sp in enumerate(self.specs) if norm(sp.get("navn")) == n}
        if len(nye) > 1:
            raise regel(2, f"{hvor}: navnet er flertydigt blandt nye steder ({len(nye)} kandidater)")
        if nye:
            return nye.pop()
        kand = set()
        for ref, s in self.steder.items():
            if s.get("type") == RELATIV or self.handling.get(int(ref)) == "pr_faktum":
                continue
            if n in self._navne_for(ref):
                kand.add(self.endemaal(ref))
        if len(kand) != 1:
            raise regel(2, f"{hvor}: navnet har {len(kand)} kandidater blandt eksisterende steder")
        return kand.pop()

    def omdoeb_maal(self, pid):
        """(navn, type, forælder-ref) efter behold/omdoeb. Ikke angivet type/forælder = behold den nuværende."""
        if pid in self.memo_omd:
            return self.memo_omd[pid]
        if pid in self.besoeger_omd:
            raise regel(2, f"afgørelse {pid}: forælderopslaget danner en cyklus")
        self.besoeger_omd.add(pid)
        s = self.steder[str(pid)]
        fs = self.afg[pid].get("forslag") or {}
        navn = self.omdoeb_navn.get(pid, s.get("navn"))
        typ = fs.get("type") if fs.get("type") is not None else s.get("type")
        f = fs.get("foraelder") or {}
        parent = self.foraelder(f.get("id"), f.get("navn"), f"afgørelse {pid}")
        if isinstance(parent, _BeholdType):
            parent = None if s.get("parent_id") is None else str(s["parent_id"])
        self.besoeger_omd.discard(pid)
        self.memo_omd[pid] = (navn, typ, parent)
        return self.memo_omd[pid]

    def _noeglen_aendres(self, ref):
        pid = int(ref)
        h = self.handling.get(pid)
        if h in ("sammenlaeg", "pr_faktum"):
            return True
        s = self.steder[ref]
        fp = None if s.get("parent_id") is None else str(s["parent_id"])
        if fp is not None and fp in self.merge:
            return True  # forælderen lægges sammen: sammenlægningen omhænger stedet til et andet sted
        if h in ("behold", "omdoeb"):
            navn, typ, parent = self.omdoeb_maal(pid)
            return (norm(navn), typ, parent) != (s.get("norm"), s.get("type"), fp)
        return False

    def bind_1b(self, n, typ, parent, hvor):
        """Regel 1b: et nyt sted bindes til et eksisterende, der omdøbes, når hele nøglen er ens efter omdøbningen."""
        bundet = set()
        for pid in self.orden:
            if self.handling[pid] not in ("behold", "omdoeb"):
                continue
            s = self.steder[str(pid)]
            navn = self.omdoeb_navn.get(pid, s.get("navn"))
            if norm(navn) != n:
                continue
            _, ptyp, pparent = self.omdoeb_maal(pid)
            if (None if pparent is None else self.endemaal(pparent)) != parent:
                continue
            if ptyp != typ:
                raise regel(1, f"{hvor}: samme navn og forælder som sted {pid} efter omdøbning, men anden type")
            bundet.add(str(pid))
        if len(bundet) > 1:
            raise regel(1, f"{hvor}: {len(bundet)} omdøbte steder får samme nøgle")
        if bundet:
            return bundet.pop()
        # Et eksisterende sted med samme nøgle i før-billedet, hvis nøgle ændres i kørslen: red_opret_sted ville
        # genbruge det, før det omdøbes, lægges sammen eller gøres relativt.
        # Regel 1 med opløste forældre: et eksisterende sted, der via en sammenlægning af dets forælder ender under
        # samme (opløste) forælder med samme navn og type, ville blive en dublet af det nye sted.
        for ref, s in self.steder.items():
            if s.get("type") == RELATIV or (s.get("norm"), s.get("type")) != (n, typ):
                continue
            fp = None if s.get("parent_id") is None else str(s["parent_id"])
            if fp == parent:
                if self._noeglen_aendres(ref):
                    raise regel("1b", f"{hvor}: nøglen rammer sted {ref}, hvis nøgle ændres i kørslen")
            elif fp is not None and self.endemaal(fp) == parent:
                raise regel("1b", f"{hvor}: sted {ref} ender under samme forælder efter en sammenlægning")
        return None

    def noegle(self, i):
        if i in self.memo_noegle:
            return self.memo_noegle[i]
        if i in self.besoeger_spec:
            raise regel(2, "de nye steders forældre danner en cyklus")
        self.besoeger_spec.add(i)
        sp = self.specs[i]
        hvor = f"nyt sted fra {sp['ejer']}"
        if not btrim(sp.get("navn")):
            raise regel(1, f"{hvor}: et nyt sted skal have et navn")
        parent = self.foraelder(sp.get("foraelder_id"), sp.get("foraelder_navn"), hvor, behold=False)
        typ = sp.get("type")
        n = norm(sp["navn"])
        k = f"ny:{n}|{typ or ''}|{parent or ''}"
        bundet = self.bind_1b(n, typ, parent, hvor)
        self.besoeger_spec.discard(i)
        self.spec_info[i] = (n, typ, parent, k)
        if bundet is not None:
            self.spec_bundet[i] = bundet
        self.memo_noegle[i] = bundet if bundet is not None else k
        return self.memo_noegle[i]

    # ---------- opløsning ----------

    def oploes(self):
        # Fasernes rækkefølge er fast (spec'ens »Faste opløsningsregler«): nye steder -> omdøbninger/behold ->
        # sammenlægninger (dybeste kilde først) -> pr_faktum. Rækkefølgen ændres ikke for at undgå en konflikt:
        # nye steder skal findes, før de bruges som forælder; regel 5's flyt kører på stedets før-fakta, før
        # sammenlægninger lægger fremmede fakta på det; og pr_faktum kører sidst, så alle endemål og lånte former
        # findes. Konsekvens: en omdøbning til
        # navnet på et søskende-sted, der først senere lægges sammen ind under samme forælder (eller omvendt), er
        # ikke en dublet på omdøbningstidspunktet, men bliver det efter sammenlægningen. Det fanges af simuleringens
        # sluttjek og stopper med REGEL 1; generatoren ombytter ikke kaldene.
        self.forbered()
        fase1, fase2, fase3, fase4 = [], [], [], []

        # 1) Nye steder.
        foerste: dict = {}
        for i in range(len(self.specs)):
            r = self.noegle(i)
            ejer = self.specs[i]["ejer"]
            if i in self.spec_bundet:
                self._regel(ejer, "1b")
                continue
            if r in foerste:
                self._regel(ejer, "1")
            else:
                foerste[r] = i
        typer: dict = {}
        for k, i in foerste.items():
            n, typ, parent, _ = self.spec_info[i]
            typer.setdefault((n, parent), set()).add(typ)
        for (n, parent), ts in typer.items():
            if len(ts) > 1:
                raise regel(1, f"nye steder med samme navn under {parent} har forskellige typer")

        def dybde_ny(k):
            parent = self.spec_info[foerste[k]][2]
            if parent is None or parent not in foerste:
                return 0
            return 1 + dybde_ny(parent)

        for k in sorted(foerste, key=lambda k: (dybde_ny(k), k)):
            i = foerste[k]
            sp = self.specs[i]
            parent = self.spec_info[i][2]
            self._regel(sp["ejer"], "1")
            if sp.get("foraelder_id") is None and sp.get("foraelder_navn"):
                self._regel(sp["ejer"], "2")
            fase1.append((sp["ejer"], "red_opret_sted",
                          {"p_navn": btrim(sp["navn"]), "p_type": sp.get("type"), "p_parent_id": arg_ref(parent)}, k))

        # 2) Omdøbninger og behold (regel 4 og 5).
        for pid in self.orden:
            h = self.handling[pid]
            if h not in ("behold", "omdoeb"):
                continue
            s = self.steder[str(pid)]
            navn, typ, parent = self.omdoeb_maal(pid)
            if h == "behold" and pid in self.omdoeb_navn and self.omdoeb_navn[pid] != s.get("navn"):
                self._regel(pid, "4")
            f = (self.afg[pid].get("forslag") or {}).get("foraelder") or {}
            if f.get("id") is None and f.get("navn"):
                self._regel(pid, "2")
            if f.get("id") is not None and self.endemaal(str(int(f["id"]))) != str(int(f["id"])):
                self._regel(pid, "3")
            fase2.append((pid, "red_ret_sted",
                          {"p_id": pid, "p_navn": navn, "p_type": typ, "p_parent_id": arg_ref(parent)}, None))
            d = self.detalje(pid, 5)
            if d is None:
                continue
            if norm(navn) == s.get("norm"):
                raise regel(5, f"afgørelse {pid}: en detalje kræver en omdøbning (det gamle navn bliver navneform)")
            self._regel(pid, "5")
            fakta = self.fakta_paa.get(str(pid), [])
            for j in range(0, len(fakta), FLYT_MAKS):
                fase2.append((pid, "red_flyt_fakta_sted",
                              {"p_fact_ids": fakta[j:j + FLYT_MAKS], "p_til": pid,
                               "p_navneform": btrim(s.get("navn")), "p_detalje": d}, None))

        # 3) Sammenlægninger, dybeste kilde først (regel 3 og 4b).
        maal = set(self.merge.values())
        for pid in self.orden:
            if self.handling[pid] == "sammenlaeg":
                self.merge_detalje[str(pid)] = self.detalje(pid, 3)
        kilder = [pid for pid in self.orden if self.handling[pid] == "sammenlaeg"]
        kilder.sort(key=lambda pid: -self.dybde(str(pid)))  # stabil: inputrækkefølge ved lige dybde
        for pid in kilder:
            ref = str(pid)
            fs = self.afg[pid].get("forslag") or {}
            flere = any(FLERE_STEDER in (o.get("hvad") or "") for o in (fs.get("opgaver") or []))
            opslag = not (pid in self.opslag_false or flere)
            if not opslag:
                self._regel(pid, "4b")
            if self.dybde(ref) > 1 or ref in maal:
                self._regel(pid, "3")
            fase3.append((pid, "red_sammenlaeg_sted",
                          {"p_fra": pid, "p_til": int(self.merge[ref]), "p_detalje": self.merge_detalje[ref],
                           "p_opslag": opslag}, None))

        # 4) pr_faktum (regel 6).
        for pid in self.orden:
            if self.handling[pid] != "pr_faktum":
                continue
            ref = str(pid)
            s = self.steder[ref]
            self._regel(pid, "6")
            if ref in self.har_boern or ref in self.har_former:
                raise regel(6, f"afgørelse {pid}: stedet har børn eller navneformer og kan ikke blive relativt")
            parent = None if s.get("parent_id") is None else self.endemaal(str(s["parent_id"]))
            fase4.append((pid, "red_ret_sted",
                          {"p_id": pid, "p_navn": s.get("navn"), "p_type": RELATIV, "p_parent_id": arg_ref(parent)},
                          None))
            egne = set(self.fakta_paa.get(ref, []))
            set_ = set()
            grupper: dict = {}
            for e in (self.afg[pid].get("forslag") or {}).get("fakta") or []:
                fid = int(e["fact_id"])
                if fid not in egne or fid in set_:
                    raise regel(6, f"afgørelse {pid}: faktum {fid} står ikke (én gang) på stedet i foer.json")
                set_.add(fid)
                if e.get("status") != "afklaret":
                    continue
                hvor = f"afgørelse {pid}, faktum {fid}"
                if e.get("til_id") is not None:
                    til = self.foraelder(e["til_id"], e.get("til_navn"), hvor)
                    if til != str(int(e["til_id"])):
                        self._regel(pid, "3")
                elif e.get("til_navn"):
                    til = self.opslag_navn(e["til_navn"], hvor)
                    self._regel(pid, "2")
                else:
                    raise regel(6, f"{hvor}: afklaret faktum uden mål")
                if til == ref:
                    raise regel(6, f"{hvor}: målet er stedet selv")
                d = btrim(e.get("detalje")) or None
                if d is not None and pid in self.detalje_ret:
                    d = btrim(self.detalje_ret[pid]) or None
                form = self.laant_form(til, d, hvor) if d is not None else None
                if d is not None:
                    self._regel(pid, "7")
                grupper.setdefault((til, form, d), []).append(fid)
            for (til, form, d), fids in grupper.items():
                fids.sort()
                for j in range(0, len(fids), FLYT_MAKS):
                    fase4.append((pid, "red_flyt_fakta_sted",
                                  {"p_fact_ids": fids[j:j + FLYT_MAKS], "p_til": arg_ref(til),
                                   "p_navneform": form, "p_detalje": d}, None))

        kald = []
        for ejer, fn, args, ud in fase1 + fase2 + fase3 + fase4:
            nr = len(kald) + 1
            kald.append(Kald(nr, ejer, fn, args, ud))
            self.poster[ejer]["kald"].append(nr)
        return kald, self.poster

    def laant_form(self, til, d, hvor):
        """Regel 6: et pr_faktum-faktum med detalje bruger formen fra sammenlægningen med samme mål og detalje."""
        former = {}
        for pid in self.orden:
            ref = str(pid)
            if self.handling[pid] != "sammenlaeg" or self.merge_detalje.get(ref) != d:
                continue
            if self.endemaal(ref) != til:
                continue
            navn = btrim(self.steder[ref].get("navn"))
            if navn:
                former.setdefault(norm(navn), navn)
        if len(former) != 1:
            raise regel(6, f"{hvor}: {len(former)} sammenlægninger med samme mål og detalje (kræver præcis én form)")
        return next(iter(former.values()))


def oploes(inp) -> tuple:
    """Returnerer (kald i kørselsrækkefølge, {afgørelse: {"handling", "regler", "kald"}}) for alle afgørelser.

    Nye steder fra afvigelserne står under nøglen NYE_FORAELDRE."""
    return _Oploeser(inp).oploes()
