"""Steder fase 4, Task 2: simulering af writerne i hukommelsen (regel 5 og 7 + writernes afvisninger). Kun stdlib.

Hver writer følger sin krop i schema.sql sætning for sætning (red_opret_sted, red_ret_sted, red_sammenlaeg_sted,
red_flyt_fakta_sted) samt triggerne, som før-billedet lader os se (trg_place_domaene, trg_estate_godssted,
trg_place_navneform_regel, trg_place_navneform_detalje og den udskudte trg_fact_stedform_invariant). En afvisning, som
writeren ville rejse, bliver STEDER_FASE4_REGEL <n> med writerens fejlkode i teksten; der forudsiges aldrig et udfald
for et kald, writeren ville afvise.

Ikke synligt fra foer.json (fanges først mod en base i Task 3): 7b-låse, polymorfe henvisninger og klikbare mærker
(private.place_henvisninger ud over de fem kolonner), vocab-gyldighed for typer.

Navneformer: et eksisterende id som str(id); en ny form får ved første INSERT nøglen "nf:<sted-ref>|<norm>", som den
beholder, når den flyttes ved en sammenlægning.
"""
from __future__ import annotations

import importlib.util
import math
import sys
from dataclasses import dataclass
from decimal import ROUND_HALF_UP, Decimal
from pathlib import Path

HER = Path(__file__).resolve().parent


def _laes_modul(navn: str, fil: str):
    if navn in sys.modules:
        return sys.modules[navn]
    spec = importlib.util.spec_from_file_location(navn, HER / fil)
    mod = importlib.util.module_from_spec(spec)
    sys.modules[navn] = mod
    spec.loader.exec_module(mod)
    return mod


ind = _laes_modul("steder_fase4_indlaes", "indlaes.py")
opl = _laes_modul("steder_fase4_oploes", "oploes.py")

RELATIV = opl.RELATIV
FLYT_MAKS = opl.FLYT_MAKS
OMRAADE = ("sogn", "herred", "amt", "land")  # trg_estate_godssted / trg_place_domaene
regel = opl.regel
btrim = opl.btrim
norm = opl.norm


@dataclass
class Forventet:
    saet: dict      # kaldnr -> om kaldet åbner et ændringssæt
    retur: dict     # kaldnr -> forventet returværdi (id'er som ref/nøgle)
    steder: dict    # ref -> {navn, type, parent} eller None (slettet)
    fakta: dict     # fact_id -> sted-ref
    navneformer: dict  # (ejer-ref, norm) -> {id, navneform, detalje, opslag}
    koblinger: dict    # fact_id -> (ejer-ref, norm)
    detaljer: set      # {(fact_id, detalje)}
    offentlige: set    # delmængde af detaljer: kun fakta med offentlig: true
    godser: dict       # estate_id -> (sted-ref, godssted-ref)


def _r(x):
    return None if x is None else str(x)


def _km(fra, til):
    """Writerens haversine (red_sammenlaeg_sted): afstand i km afrundet til 3 decimaler, eller None uden punkt."""
    if fra["lat"] is None or til["lat"] is None or fra["lon"] is None or til["lon"] is None:
        return None
    x = 2 * 6371.0088 * math.asin(math.sqrt(
        math.sin(math.radians(til["lat"] - fra["lat"]) / 2) ** 2
        + math.cos(math.radians(fra["lat"])) * math.cos(math.radians(til["lat"]))
        * math.sin(math.radians(til["lon"] - fra["lon"]) / 2) ** 2))
    # Postgres: double -> numeric (15 betydende cifre) -> round(…, 3), halvdelen væk fra nul.
    return float(Decimal(f"{x:.15g}").quantize(Decimal("0.001"), rounding=ROUND_HALF_UP))


class _Tilstand:
    def __init__(self, inp):
        foer = inp.foer
        self.steder: dict = {}
        self.oprindelige: list = []
        self.foer_noegle: dict = {}
        for s in foer.get("steder", []):
            ref = str(s["id"])
            self.oprindelige.append(ref)
            self.steder[ref] = {"navn": s.get("navn"), "type": s.get("type"), "parent": _r(s.get("parent_id")),
                                "lat": s.get("lat"), "lon": s.get("lon"), "qid": s.get("wikidata_qid"),
                                "norm": s.get("norm"), "ord": (0, int(ref))}
            self.foer_noegle[ref] = (s.get("norm"), s.get("type"), _r(s.get("parent_id")))
        self.nye_steder: list = []
        self.slettet: set = set()
        self.fakta = {int(f["id"]): _r(f.get("sted_id")) for f in foer.get("fakta", [])}
        self.offentlig = {int(f["id"]): bool(f.get("offentlig")) for f in foer.get("fakta", [])}
        self.godser = {int(g["id"]): {"sted": _r(g.get("sted_id")), "godssted": _r(g.get("godssted_id"))}
                       for g in foer.get("godser", [])}
        self.former: dict = {}
        self.seq = 0
        for n in foer.get("navneformer", []):
            self.former[str(n["id"])] = {"place": str(n["place_id"]), "navneform": n["navneform"],
                                         "detalje": n.get("detalje"),
                                         "opslag": True if n.get("opslag") is None else bool(n["opslag"]),
                                         "norm": n.get("norm"), "ord": (0, int(n["id"]))}
        self.koblinger = {int(k["fact_id"]): str(k["navneform_id"]) for k in foer.get("koblinger", [])}
        self.noegler: dict = {}
        self.brugte_formnoegler: set = set(self.former)
        # Regel 7: et fakts egen ordlyd i før-billedet = koblet forms tekst, ellers navnet på dets sted.
        self.ordlyd: dict = {}
        for fid, sted in self.fakta.items():
            k = self.koblinger.get(fid)
            if k is not None and k in self.former:
                self.ordlyd[fid] = self.former[k]["navneform"]
            else:
                self.ordlyd[fid] = (self.steder.get(sted) or {}).get("navn")

    # ---------- hjælpere ----------

    def _ord(self, ref):
        """Sorteringsnøgle som id-orden: eksisterende id'er (numerisk), derefter nye steder i oprettelsesorden."""
        return self.steder[ref]["ord"]

    def ref(self, x, n_regel):
        if x is None:
            return None
        if isinstance(x, str) and x.startswith("ny:"):
            if x not in self.noegler:
                raise regel(n_regel, f"nøglen {x} bruges, før stedet er oprettet")
            return self.noegler[x]
        return str(int(x))

    def sted(self, ref, n_regel, kode="PLACE_UKENDT"):
        s = self.steder.get(ref)
        if s is None:
            raise regel(n_regel, f"{kode}: sted {ref} findes ikke")
        return s

    def form_paa(self, place, n):
        for fref, f in self.former.items():
            if f["place"] == place and f["norm"] == n:
                return fref
        return None

    def koblet(self, fref):
        return [fid for fid, k in self.koblinger.items() if k == fref]

    def detalje_af(self, fid):
        k = self.koblinger.get(fid)
        return None if k is None else self.former[k]["detalje"]

    def _tjek_detalje(self, tekst, detalje, n_regel):
        # trg_place_navneform_detalje
        if detalje is None:
            return
        if norm(detalje) == "":
            raise regel(n_regel, "PLACE_DETALJE_TOM: en navneforms detalje må ikke være tom")
        if norm(detalje) not in norm(tekst):
            raise regel(7, "PLACE_DETALJE_UDENFOR_ORDLYD: detaljen står ikke i navneformens ordlyd")

    def ny_form(self, place, tekst, detalje, opslag, n_regel):
        # trg_place_navneform_regel + trg_place_navneform_detalje
        if ind.er_relativ_ordlyd(tekst):
            raise regel(n_regel, f"PLACE_NAVNEFORM_RELATIV: navneform på sted {place} er en relativ ordlyd")
        if self.steder[place]["type"] == RELATIV:
            raise regel(n_regel, f"PLACE_NAVNEFORM_RELATIV: sted {place} er relativt og kan ikke have navneformer")
        self._tjek_detalje(tekst, detalje, n_regel)
        n = norm(tekst)
        fref = f"nf:{place}|{n}"
        i = 2
        while fref in self.brugte_formnoegler:
            fref = f"nf:{place}|{n}#{i}"
            i += 1
        self.brugte_formnoegler.add(fref)
        self.seq += 1
        self.former[fref] = {"place": place, "navneform": tekst, "detalje": detalje, "opslag": opslag, "norm": n,
                             "ord": (1, self.seq)}
        return fref

    def saet_detalje(self, fref, detalje, n_regel):
        f = self.former[fref]
        self._tjek_detalje(f["navneform"], detalje, n_regel)
        f["detalje"] = detalje

    def _forfaedre_tjek(self, ref, parent, n_regel):
        # trg_place_domaene: hele kæden over den nye forælder; stedet selv eller en cyklus afvises.
        if parent is None:
            return
        set_ = set()
        p = parent
        while p is not None:
            if p == ref:
                raise regel(n_regel, f"PLACE_PARENT_CYKEL: sted {ref} ville blive sin egen forfader")
            if p in set_:
                raise regel(n_regel, f"PLACE_PARENT_CYKEL: forfædrekæden over sted {ref} har en cyklus")
            set_.add(p)
            p = (self.steder.get(p) or {}).get("parent")

    def _foraelder_tjek(self, parent, n_regel):
        if parent is None:
            return
        p = self.steder.get(parent)
        if p is None:
            raise regel(n_regel, f"PLACE_FORAELDER_UKENDT: forælder {parent} findes ikke")
        if p["type"] == RELATIV:
            raise regel(n_regel, f"PLACE_RELATIV: sted {parent} er relativt og kan ikke være forælder")

    def slet_sted(self, ref):
        del self.steder[ref]
        self.slettet.add(ref)

    # ---------- writerne ----------

    def red_opret_sted(self, a, noegle):
        if not noegle:
            raise regel(1, "red_opret_sted uden nøgle")
        navn = btrim(a.get("p_navn")) or None
        if navn is None:
            raise regel(1, "PLACE_NAVN_TOMT: et nyt sted skal have et navn")
        typ = a.get("p_type")
        parent = self.ref(a.get("p_parent_id"), 2)
        self._foraelder_tjek(parent, 2)
        n = norm(navn)
        kand = sorted((r for r, s in self.steder.items()
                       if s["norm"] == n and s["parent"] == parent and s["type"] != RELATIV), key=self._ord)
        samme = [r for r in kand if self.steder[r]["type"] == typ]
        if len(samme) == 1:
            self.noegler[noegle] = samme[0]
            return {"id": samme[0], "ny": False}, False
        if len(kand) >= 2:
            raise regel(1, f"PLACE_FLERE_KANDIDATER: {len(kand)} steder har nøglen {noegle}s navn og forælder")
        if len(kand) == 1:
            raise regel(1, f"PLACE_TYPE_KONFLIKT: sted {kand[0]} har samme navn og forælder som {noegle}, anden type")
        if noegle in self.steder or noegle in self.slettet:
            raise regel(1, f"nøglen {noegle} oprettes to gange")
        self.seq += 1
        self.steder[noegle] = {"navn": navn, "type": typ, "parent": parent, "lat": None, "lon": None, "qid": None,
                               "norm": n, "ord": (1, self.seq)}
        self.nye_steder.append(noegle)
        self.noegler[noegle] = noegle
        return {"id": noegle, "ny": True}, True

    def red_ret_sted(self, a):
        pid = self.ref(a.get("p_id"), 3)
        gl = self.sted(pid, 3)
        navn = btrim(a.get("p_navn")) or None
        if navn is None:
            raise regel(4, f"PLACE_NAVN_TOMT: sted {pid} skal have et navn")
        typ = a.get("p_type")
        parent = self.ref(a.get("p_parent_id"), 2)
        if parent is not None and parent != pid:
            self._foraelder_tjek(parent, 2)
        if navn == gl["navn"] and typ == gl["type"] and parent == gl["parent"]:
            return {"id": pid, "gammel_navneform_id": None}, False  # intet at ændre: intet ændringssæt
        n = norm(navn)
        if typ != RELATIV:
            for q, s in sorted(self.steder.items(), key=lambda x: x[1]["ord"]):
                if q != pid and s["norm"] == n and s["parent"] == parent and s["type"] == typ:
                    raise regel(1, f"PLACE_DUBLET: sted {pid} får samme nøgle som sted {q}")
        giver = (gl["type"] != RELATIV and typ != RELATIV and bool(btrim(gl["navn"]))
                 and not ind.er_relativ_ordlyd(gl["navn"]) and gl["norm"] != n)
        form = self.form_paa(pid, gl["norm"]) if giver else None
        # Domænetriggeren ved UPDATE (efter formens INSERT).
        if parent == pid:
            raise regel(2, f"place_ikke_egen_foraelder: sted {pid}")
        if parent != gl["parent"]:
            self._forfaedre_tjek(pid, parent, 2)
        if typ == RELATIV and gl["type"] != RELATIV:
            har_boern = any(s["parent"] == pid for s in self.steder.values())
            har_former = any(f["place"] == pid for f in self.former.values())
            if har_boern or har_former:
                raise regel(6, f"PLACE_RELATIV: sted {pid} har børn eller navneformer og kan ikke blive relativt")
        if typ in OMRAADE and typ != gl["type"] and any(g["godssted"] == pid for g in self.godser.values()):
            raise regel(4, f"ESTATE_GODSSTED_ART: sted {pid} er godssted og kan ikke blive et område")
        if giver and form is None:
            form = self.ny_form(pid, btrim(gl["navn"]), None, True, 4)
        gl.update({"navn": navn, "type": typ, "parent": parent, "norm": n})
        return {"id": pid, "gammel_navneform_id": form}, True

    def red_sammenlaeg_sted(self, a):
        fra = self.ref(a.get("p_fra"), 3)
        til = self.ref(a.get("p_til"), 3)
        if fra == til:
            raise regel(3, f"PLACE_SAMME: sted {fra}")
        vf = self.sted(fra, 3)
        vt = self.sted(til, 3)
        if vf["type"] == RELATIV or vt["type"] == RELATIV:
            raise regel(3, f"PLACE_RELATIV: sammenlægning {fra} -> {til} rører et relativt sted")
        set_ = set()
        x = vt["parent"]
        while x is not None:
            if x == fra:
                raise regel(3, f"PLACE_EFTERKOMMER: sted {til} ligger under sted {fra}")
            if x in set_:
                raise regel(3, f"PLACE_PARENT_CYKEL: forfædrekæden over sted {til}")
            set_.add(x)
            x = (self.steder.get(x) or {}).get("parent")
        if (vf["lat"] is not None and vt["lat"] is None) or (vf["qid"] is not None and vt["qid"] is None):
            raise regel(3, f"PLACE_PLACER_MAAL_FOERST: sted {fra} har punkt eller QID, som sted {til} mangler")
        if vf["qid"] is not None and vf["qid"] != vt["qid"]:
            raise regel(3, f"PLACE_QID_KONFLIKT: sted {fra} og {til}")
        km = _km(vf, vt) if vf["lat"] is not None else None  # begge har et punkt: målets beholdes, afstanden meldes
        detalje = btrim(a.get("p_detalje")) or None
        navn = btrim(vf["navn"]) or None
        p_opslag = a.get("p_opslag", True)
        if navn is None and detalje is not None:
            raise regel(3, f"PLACE_DETALJE_UDEN_FORM: sted {fra} har intet navn")

        antal_former = 0
        opslag_aendret = False
        kildens = sorted((r for r, f in self.former.items() if f["place"] == fra), key=lambda r: self.former[r]["ord"])
        for fref in kildens:
            antal_former += 1
            f = self.former[fref]
            g = self.form_paa(til, f["norm"])
            if g is None:
                f["place"] = til
                continue
            gf = self.former[g]
            gd, fd = gf["detalje"], f["detalje"]
            if gd is not None and fd is not None and gd != fd:
                raise regel(3, f"PLACE_DETALJE_KONFLIKT: form {fref} og {g} har forskellige detaljer")
            if (gd is None and fd is not None and self.koblet(g)) or (fd is None and gd is not None and self.koblet(fref)):
                raise regel(3, f"PLACE_DETALJE_KONFLIKT: form {fref}/{g} er delt, og den tomme side har koblinger")
            for fid in self.koblet(fref):
                self.koblinger[fid] = g
            if gd is None and fd is not None:
                self.saet_detalje(g, fd, 3)
            if gf["opslag"] and not f["opslag"]:
                gf["opslag"] = False
                opslag_aendret = True
            del self.former[fref]

        form_id = None
        form_det = None
        opslag_fra = False
        if navn is not None:
            form_id = self.form_paa(til, norm(navn))
            if form_id is None:
                form_id = self.ny_form(til, navn, detalje, True if p_opslag is None else bool(p_opslag), 3)
                form_det = detalje
            else:
                g = self.former[form_id]
                fd = g["detalje"]
                if fd is not None and detalje is not None and fd != detalje:
                    raise regel(3, f"PLACE_DETALJE_KONFLIKT: form {form_id} har en anden detalje")
                ny_det = fd is None and detalje is not None
                if ny_det and any(self.fakta.get(fid) != fra for fid in self.koblet(form_id)):
                    raise regel(3, f"PLACE_DETALJE_KONFLIKT: form {form_id} er delt med andre fakta")
                form_det = fd if fd is not None else detalje
                opslag_fra = p_opslag is False and g["opslag"]
                if ny_det or opslag_fra:
                    self.saet_detalje(form_id, form_det, 3)
                    g["opslag"] = g["opslag"] and not opslag_fra

        if form_det is not None:
            for fid in sorted(fid for fid, s in self.fakta.items() if s == fra and fid not in self.koblinger):
                self.koblinger[fid] = form_id
        flyttet_fakta = 0
        for fid, s in self.fakta.items():
            if s == fra:
                self.fakta[fid] = til
                flyttet_fakta += 1
        flyttet_godser = sum(1 for g in self.godser.values() if g["sted"] == fra or g["godssted"] == fra)
        for g in self.godser.values():
            if g["sted"] == fra:
                g["sted"] = til
            if g["godssted"] == fra:
                if vt["type"] in OMRAADE:
                    raise regel(3, f"ESTATE_GODSSTED_ART: sted {til} er et område og kan ikke være godssted")
                g["godssted"] = til
        flyttet_boern = 0
        for s in self.steder.values():
            if s["parent"] == fra:
                s["parent"] = til
                flyttet_boern += 1
        self.slet_sted(fra)
        retur = {"flyttet_fakta": flyttet_fakta, "flyttet_godser": flyttet_godser, "flyttet_boern": flyttet_boern,
                 "flyttet_maerker": 0, "navneformer": antal_former, "navneform_id": form_id,
                 "koordinat": None if km is None else {"afstand_km": km}}
        if opslag_fra or opslag_aendret:
            retur["opslag_aendret"] = True
        return retur, True

    def red_flyt_fakta_sted(self, a):
        raa = list(a.get("p_fact_ids") or [])
        til_raa = self.ref(a.get("p_til"), 6)
        # Regelnummer: regel 5, når faktaene allerede står på målet (omdøbning med detalje), ellers regel 6.
        n_regel = 5 if raa and all(self.fakta.get(int(i)) == til_raa for i in raa) else 6
        if len(raa) > FLYT_MAKS:
            raise regel(n_regel, f"PLACE_FOR_MANGE_FAKTA: {len(raa)} fakta i ét kald")
        if not raa:
            raise regel(n_regel, "PLACE_FAKTA_UKENDT: ingen fakta angivet")
        navn = btrim(a.get("p_navneform")) or None
        detalje = btrim(a.get("p_detalje")) or None
        if detalje is not None and navn is None:
            raise regel(n_regel, "PLACE_DETALJE_UDEN_FORM: detaljen kræver en navneform")
        if navn is not None and ind.er_relativ_ordlyd(navn):
            raise regel(n_regel, "PLACE_NAVNEFORM_RELATIV: navneformen er en relativ ordlyd")
        ids = sorted({int(i) for i in raa})
        til = til_raa
        for fid in ids:
            if fid not in self.fakta:
                raise regel(n_regel, f"PLACE_FAKTA_UKENDT: faktum {fid} findes ikke")
        kilder = sorted({self.fakta[fid] for fid in ids if self.fakta[fid] is not None}, key=self._ord)
        vt = self.sted(til, n_regel)
        if vt["type"] == RELATIV:
            raise regel(n_regel, f"PLACE_RELATIV: sted {til} er relativt og kan ikke være mål")
        idset = set(ids)
        slet = []
        for p in kilder:
            s = self.steder.get(p)
            if s is None or p == til or s["type"] != RELATIV:
                continue
            if any(st == p and fid not in idset for fid, st in self.fakta.items()):
                continue
            if any(x["parent"] == p for x in self.steder.values()) or any(f["place"] == p for f in self.former.values()) \
                    or any(g["sted"] == p or g["godssted"] == p for g in self.godser.values()):
                continue
            slet.append(p)
        form_id = None
        ny_form = False
        ny_det = False
        if navn is not None:
            form_id = self.form_paa(til, norm(navn))
            if form_id is None:
                ny_form = True
            else:
                fd = self.former[form_id]["detalje"]
                if fd is not None and detalje is not None and fd != detalje:
                    raise regel(n_regel, f"PLACE_DETALJE_KONFLIKT: form {form_id} har en anden detalje")
                ny_det = fd is None and detalje is not None
                if ny_det and any(fid not in idset for fid in self.koblet(form_id)):
                    raise regel(n_regel, f"PLACE_DETALJE_KONFLIKT: form {form_id} er delt med andre fakta")
            # Generatorens egen vagt (regel 5): ON CONFLICT DO UPDATE ville tavst omkoble et faktum fra en anden form.
            for fid in ids:
                k = self.koblinger.get(fid)
                if k is not None and k != form_id:
                    raise regel(5, f"faktum {fid} er allerede koblet til en anden navneform ({k})")
        if ny_form:
            form_id = self.ny_form(til, navn, detalje, True, n_regel)
        elif ny_det:
            self.saet_detalje(form_id, detalje, n_regel)
        if form_id is None:
            for fid in ids:
                if self.fakta[fid] != til:
                    self.koblinger.pop(fid, None)
        flyttet = 0
        for fid in ids:
            if self.fakta[fid] != til:
                self.fakta[fid] = til
                flyttet += 1
        if form_id is not None:
            for fid in ids:
                self.koblinger[fid] = form_id
        for p in slet:
            self.slet_sted(p)
        return {"flyttet": flyttet, "navneform_id": form_id, "slettet_relativt": slet}, True

    # ---------- kørsel ----------

    def koer(self, k):
        foer_det = {fid: self.detalje_af(fid) for fid in self.fakta}
        if k.fn == "red_opret_sted":
            retur, saet = self.red_opret_sted(k.args, k.noegle_ud)
        elif k.fn == "red_ret_sted":
            retur, saet = self.red_ret_sted(k.args)
        elif k.fn == "red_sammenlaeg_sted":
            retur, saet = self.red_sammenlaeg_sted(k.args)
        elif k.fn == "red_flyt_fakta_sted":
            retur, saet = self.red_flyt_fakta_sted(k.args)
        else:
            raise regel(0, f"kald {k.nr}: ukendt writer")
        # Regel 7, pr. kald: hvert faktum, hvis detalje opstår eller skifter, skal have detaljen i sin egen ordlyd.
        for fid in self.fakta:
            d = self.detalje_af(fid)
            if d is None or d == foer_det.get(fid):
                continue
            o = self.ordlyd.get(fid)
            if o is None or norm(d) not in norm(o):
                raise regel(7, f"kald {k.nr} (afgørelse {k.afgoerelse}): faktum {fid} får en detalje, "
                               "der ikke står i dets egen ordlyd")
        return retur, saet

    def slut_tjek(self):
        # trg_fact_stedform_invariant (udskudt til COMMIT).
        for fid, fref in self.koblinger.items():
            f = self.former.get(fref)
            if f is None or f["place"] != self.fakta.get(fid):
                raise regel(3, f"PLACE_STEDFORM_INVARIANT: faktum {fid} er koblet til en form på et andet sted")
        for fref, f in self.former.items():
            if f["place"] not in self.steder:
                raise regel(3, f"navneform {fref} hører til et slettet sted")
        # Regel 1 på eftertilstanden: to overlevende ikke-relative steder må ikke dele (norm, type, forælder), medmindre
        # de allerede gjorde det i før-billedet (fx en omdøbning til et søskendes navn, der først bliver en dublet,
        # når en senere sammenlægning omhænger det ene sted; writerne ser det ikke).
        grupper: dict = {}
        for ref, s in self.steder.items():
            if s["type"] != RELATIV:
                grupper.setdefault((s["norm"], s["type"], s["parent"]), []).append(ref)
        for noegle, refs in grupper.items():
            if len(refs) > 1 and not all(self.foer_noegle.get(r) == noegle for r in refs):
                refs = sorted(refs, key=self._ord)
                raise regel(1, f"steder {', '.join(refs)} ender med samme navn, type og forælder")


def simuler(inp, kald: list) -> Forventet:
    t = _Tilstand(inp)
    saet: dict = {}
    retur: dict = {}
    for k in kald:
        r, s = t.koer(k)
        saet[k.nr] = s
        retur[k.nr] = r
    t.slut_tjek()
    steder: dict = {}
    for ref in t.oprindelige + t.nye_steder:
        s = t.steder.get(ref)
        steder[ref] = None if s is None else {"navn": s["navn"], "type": s["type"], "parent": s["parent"]}
    navneformer = {(f["place"], f["norm"]): {"id": fref, "navneform": f["navneform"], "detalje": f["detalje"],
                                             "opslag": f["opslag"]}
                   for fref, f in t.former.items()}
    koblinger = {fid: (t.former[fref]["place"], t.former[fref]["norm"]) for fid, fref in t.koblinger.items()}
    detaljer = {(fid, t.former[fref]["detalje"]) for fid, fref in t.koblinger.items()
                if t.former[fref]["detalje"] is not None}
    offentlige = {(fid, d) for fid, d in detaljer if t.offentlig.get(fid)}
    godser = {eid: (g["sted"], g["godssted"]) for eid, g in t.godser.items()}
    return Forventet(saet, retur, steder, dict(t.fakta), navneformer, koblinger, detaljer, offentlige, godser)
