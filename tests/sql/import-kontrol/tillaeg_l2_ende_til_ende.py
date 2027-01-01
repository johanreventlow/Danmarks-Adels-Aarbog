#!/usr/bin/env python3
"""Hele vejen for skriveren til øvrige oplysninger (7b L2, opgave 5). Køres af tests/sql/test-tillaeg-l2-ende-til-ende.sh.

Grundbogen er opdigtet og udgivet (tillaeg-l2-ende-opsaet.sql). Alt andet laves af de rigtige programmer: udtræk, plan, binding af L2 og L3, tillæggets
import, forslagene fra basen, arket med kort og svar, pakken, prøvekørslen og udgivelsen. Bagefter læses der som gæst med sidens egne funktioner, der
fortrydes og udgives igen, L3's binding fornyes mod den rigtige L2, og grundbogen skjules og udgives igen.

Arket, et menneske godkender (ark.html), laver intet program i repoet; her står en pladsholder, og kun dens sum bruges."""
from __future__ import annotations

import hashlib
import json
import os
import re
import subprocess
import sys
from pathlib import Path

import tillaeg_program as tp
from tillaeg_program import AKTOER, BASE, E, PRAEFIKS, ROD, S, TMP, aftryk, forskel, fortryd, json_svar, kraev, psql
from validate import derive_date_info

K = ROD / "tests/sql/import-kontrol"
GRUNDLAG, KILDE, IMPORT = "person-970", 990061, "l2e-l2"
KOPI = f"{PRAEFIKS}_k"
#: Bogens og basens ord og datoer. De må aldrig stå i et programs udskrift.
ORD = re.compile(r"kammerjunker|jægermester|den stille|den yngre|prøveordenen|pilegaard|prøvelund|baronesse|kammerfrue|friherreinde|komtesse|kammerrådinde|"
                 r"mosevogter|s\.m\.|s\.å|marts 1702|juli 1731|maj 1759", re.I)
#: Claudes svar på de åbne udsnit, pr. tekst. Delene nævnes som ord og bliver til pladser i teksten.
UDSNIT = {
    "25. s.m. i Prøvelund": {"dele": {"sted": "Prøvelund"}, "laest": {"dato": "25. marts 1702"}},
    "s.å. i Prøvelund": {"dele": {"dato": "s.å", "sted": "Prøvelund"}},
    "12. juli s.å.": {"dele": {}, "laest": {"dato": "12. juli 1731"}},
}
#: Det, planen skal skrive: (leverance, slags, kode, person, tekst).
SKRIVES = {
    ("L2", "titel", "NY", "A", "Kammerjunker"), ("L2", "titel", "NY", "A", "Jægermester"), ("L2", "tilnavn", "NY", "A", "den Stille"),
    ("L2", "dekoration", "NY", "A", "Ridder af Prøveordenen"), ("L3", "ejerskab", "NY", "A", "til Pilegaard"),
    ("L2", "dåb", "NY", "B", "25. s.m. i Prøvelund"), ("L2", "begravelse", "NY", "B", "s.å. i Prøvelund"),
    ("L2", "titel", "NY", "B", "Baronesse"), ("L2", "titel", "NY", "B", "Kammerfrue"),
    ("L2", "titel", "NY", "C", "Friherreinde"), ("L2", "floruit", "NY", "C", "1731"),
    ("L2", "dåb", "NY", "D", "12. juli s.å."), ("L2", "begravelse", "NY", "D", "1799"), ("L2", "floruit", "NY", "D", "1760-1765"),
    ("L2", "tilnavn", "BEKRAEFTER", "D", "den Yngre"), ("L2", "vielse", "NY", "D", "g. 4. maj 1759 i Prøvelund"), ("L3", "ejerskab", "NY", "D", "til Pilegaard"),
}


def mappe(navn: str) -> Path:
    m = TMP / navn
    m.mkdir(mode=0o700, exist_ok=True)
    return m


def skriv_privat(sti: Path, tekst: "str | bytes") -> None:
    fd = os.open(sti, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "wb") as f:
        f.write(tekst.encode() if isinstance(tekst, str) else tekst)


def laes_json(sti: Path):
    return json.loads(sti.read_text())


def uden_ord(ud: str, hvad: str) -> None:
    kraev(not ORD.search(tp.uden_id(ud)), f"{hvad}: udskriften rummer bogens ord")


def py(navn: str, *args, base: str = BASE, fejl: "str | None" = None) -> str:
    """Et program i kæden. `fejl`: det skal stoppe med netop den kode."""
    r = subprocess.run([sys.executable, str(S / navn), *map(str, args)], capture_output=True, text=True,
                       env=E | {"PGDATABASE": base, "PYTHONDONTWRITEBYTECODE": "1"})
    uden_ord(r.stdout + r.stderr, navn)
    if fejl:
        kraev(r.returncode == 2 and r.stderr.strip() == fejl, f"{navn}: ventede {fejl}: {r.returncode} {r.stdout[-300:]}{r.stderr[-600:]}")
    else:
        kraev(r.returncode == 0, f"{navn}: {r.returncode} {r.stdout[-300:]}{r.stderr[-900:]}")
    return r.stdout


def sql_fil(fil: str, base: str = BASE, **variabler) -> str:
    r = subprocess.run(["psql", "-X", "-q", "-At", "-v", "ON_ERROR_STOP=1", *(x for k, v in variabler.items() for x in ("-v", f"{k}={v}")),
                        "-d", base, "-f", str(fil)], env=E, capture_output=True, text=True)
    kraev(r.returncode == 0, f"{Path(fil).name}: {r.stderr[-900:]}")
    return r.stdout.strip()


def ny_base(navn: str, skabelon: str) -> None:
    subprocess.run(["dropdb", "--if-exists", navn], env=E, check=True, capture_output=True)
    subprocess.run(["createdb", "-T", skabelon, navn], env=E, check=True, capture_output=True)


def personer() -> dict:
    return {n: int(i) for n, i in (l.split("|") for l in psql("SELECT navn,id FROM public.l2e").splitlines())}


# --- 1: udtræk, plan, godkendelse og binding --------------------------------------------------------------------------

def udtraek_og_plan(m: Path) -> "tuple[dict, dict]":
    py("faktatillaeg.py", "udtraek", "--mappe", m, "--import-key", GRUNDLAG)
    udtraek = laes_json(m / "udtraek.json")
    svar = {}
    for f in udtraek["forslag"]:
        if (s := UDSNIT.get(f["tekst"])) is None:
            continue
        dele = {k: [f["tekst"].index(v), f["tekst"].index(v) + len(v)] for k, v in s["dele"].items()}
        svar[f["noegle"]] = {"version": f["version"], "hvorfor": "opdigtet læsning", **s, "dele": dele}
    kraev(len(svar) == len(UDSNIT), f"udtrækket mangler en af de åbne tekster: {len(svar)}")
    skriv_privat(m / "udsnit.json", json.dumps(svar, ensure_ascii=False))
    py("faktatillaeg.py", "plan", "--mappe", m)
    return udtraek, laes_json(m / "plan.json")


def plan_og_binding(p: dict) -> "tuple[Path, dict, dict]":
    """Den godkendte mappe og de to bindinger. Begge bindes, før noget af L2 er skrevet."""
    g = mappe("godkendt")
    udtraek, plan = udtraek_og_plan(g)
    tekst = {f["noegle"]: f for f in udtraek["forslag"]}
    navn = {v: k for k, v in p.items()}
    skrives = {(r["leverance"], r["slags"], r["kode"], navn.get(tekst[r["noegle"]]["person_id"]), tekst[r["noegle"]]["tekst"])
               for r in plan["raekker"] if r["udfald"] == "skriv"}
    kraev(skrives == SKRIVES, f"planen skriver noget andet: mangler {SKRIVES - skrives}, ekstra {skrives - SKRIVES}")
    kraev(not [r for r in plan["raekker"] if r["udfald"] == "kort"], "planen har kort")
    skriv_privat(g / "ark.html", "<!doctype html><title>Opdigtet ark</title>\n")
    skriv_privat(g / "godkendelse.json", json.dumps({
        "ark_sha256": hashlib.sha256((g / "ark.html").read_bytes()).hexdigest(), "plan_sha256": hashlib.sha256((g / "plan.json").read_bytes()).hexdigest(),
        "grundlag": plan["grundlag"], "svar": "alt i orden, ingen rettelser"}))
    bindinger = {}
    for lev in ("L2", "L3"):
        m = mappe(lev)
        udtraek_og_plan(m)
        py("faktatillaeg_binding.py", "--mappe", m, "--godkendt", g, "--leverance", lev)
        bindinger[lev] = laes_json(m / f"binding-{lev}.json")
    maal = {l: bindinger[l]["p_maal"] for l in bindinger}
    # A får nye fakta af L2; D får desuden en bekræftende påstand på et faktum, der fandtes, og en vielse. Begge skal være i L3's mål, så fornyelsen
    # skal kunne se bort fra hver slags række, L2 selv har skrevet.
    kraev(all(p[n] in maal[l]["personer"] for n in "AD" for l in maal), "L2 og L3 skal dele A og D, ellers prøver fornyelsen for lidt")
    return g, bindinger["L2"], bindinger["L3"]


# --- tillæggets import, ark, pakke og udgivelse ------------------------------------------------------------------------

def arket(g: Path, binding: dict) -> "tuple[str, str, list]":
    """(importens id, ark.json's tekst, kortene). Først stopper programmet med kort; svarene gives i afgoerelser.json."""
    m = TMP / "L2"
    imp = sql_fil(K / "tillaeg-l2-ende-import.sql", grundlag=GRUNDLAG, kilde=KILDE).splitlines()[-1]
    skriv_privat(m / "forslag.json", sql_fil(S / "tillaeg_forslag.sql", import_id=imp, maal=json.dumps(binding["p_maal"])) + "\n")
    py("faktatillaeg_ark.py", "--godkendt", g, "--mappe", m, fejl="FAKTATILLAEG_ARK_KORT")
    kraev(not (m / "ark.json").exists(), "arket er skrevet trods kort")
    kort = laes_json(m / "kort.json")
    ark_sha, plan_sha = (hashlib.sha256((g / n).read_bytes()).hexdigest() for n in ("ark.html", "plan.json"))
    svar = {"format": "faktatillaeg-afgoerelser-v1", "ark_sha256": ark_sha, "godkendt_plan_sha256": plan_sha, "besluttet_af": "Prøveredaktør",
            "grund": "opdigtet svar",
            "titler": [{**{k: v for k, v in c.items() if k != "kort"}, "svar": "vis"} for c in kort if c["kort"] == "titel"],
            "datoer": [{**{k: v for k, v in c.items() if k != "kort"},
                        "svar": {"date_min": "1770-01-01", "date_max": "1770-12-31", "date_qualifier": None, "date_certainty": None}}
                       for c in kort if c["kort"] == "dato"]}
    skriv_privat(m / "afgoerelser.json", json.dumps(svar, ensure_ascii=False))
    py("faktatillaeg_ark.py", "--godkendt", g, "--mappe", m)
    return imp, (m / "ark.json").read_text(), kort


class Tillaeg(tp.Proeve):
    """Arbejdskopien med det byggede ark: pakke, autorisation og apply_reimport.R som i programmets egne prøver."""

    def __init__(self, imp: str, ark: str):
        self.mappe, self.imp, self.ark, self.nr = mappe("p"), imp, json.loads(ark), 0
        skriv_privat(self.mappe / "ark.json", ark)
        skriv_privat(self.mappe / "maal.json", sql_fil(S / "maal.sql") + "\n")

    def koer(self, sti, *flag, **valg):
        kode, ud = super().koer(sti, *flag, **valg)
        uden_ord(ud, "apply_reimport.R")
        return kode, ud


def udgiv(t: Tillaeg) -> None:
    foer = aftryk()
    kode, ud = t.koer(t.pakke(), "--dry-run")
    kraev(kode == 0 and json_svar(ud)["status"] == "prøvet", ud)
    kraev(forskel(foer, aftryk()) == [], f"forhåndsvisningen har skrevet: {forskel(foer, aftryk())}")
    kode, ud = t.koer(t.autoriser(t.pakke()), "--apply")
    kraev(kode == 0 and json_svar(ud)["status"] == "publiceret" and t.status()["status"] == "publiceret", ud)


# --- 2: læst som gæst, med sidens egne funktioner ----------------------------------------------------------------------

def gaest(p: dict) -> dict:
    """De rækker, siden henter uden login: personfakta, personernes viste felter og familiens vielse."""
    ider = ",".join(str(p[n]) for n in "ABCDF")
    fam = p["vielse"]
    vf = f"SELECT id FROM public.fact WHERE subjekt_type='family' AND subjekt_id={fam} AND faktatype='vielse'"
    liste = lambda s: f"(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.id),'[]') FROM ({s}) x)"
    return json.loads(psql(
        "SET ROLE anon; SELECT jsonb_build_object("
        f"'rows',(SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY r.person_id,r.fact_id,r.assertion_id,r.source_id),'[]') FROM public.public_person_facts(ARRAY[{ider}]) r),"
        f"'personer',{liste(f'SELECT id,visning_foedt,visning_doed,visning_floruit,visning_titel FROM public.person WHERE id IN ({ider})')},"
        f"'stedfakta_person',{liste(f'SELECT id,subjekt_id,faktatype,sted_id FROM public.fact WHERE subjekt_type=$t$person$t$ AND subjekt_id IN ({ider}) AND sted_id IS NOT NULL')},"
        "'vielse',jsonb_build_object("
        f"'facts',{liste(f'SELECT id,subjekt_id FROM public.fact WHERE id IN ({vf})')},"
        f"'konkl',{liste(f'SELECT id,target_id,valgt_assertion_id,status FROM public.conclusion WHERE target_type=$t$fact$t$ AND target_id IN ({vf})')},"
        f"'assertions',{liste(f'SELECT id,target_id,vaerdi_tekst,date_raw,date_min,date_max,date_qualifier FROM public.assertion WHERE target_type=$t$fact$t$ AND target_id IN ({vf})')},"
        f"'stedfakta',{liste(f'SELECT f.id,f.subjekt_id,f.sted_id,f.faktatype,jsonb_build_object($t$navn$t$,pl.navn,$t$type$t$,pl.type,$t$parent_id$t$,pl.parent_id) AS place FROM public.fact f JOIN public.place pl ON pl.id=f.sted_id WHERE f.id IN ({vf})')},"
        f"'citationer',{liste(f'SELECT c.id,c.assertion_id,c.source_id,a.target_id FROM public.citation c JOIN public.assertion a ON a.id=c.assertion_id WHERE a.target_type=$t$fact$t$ AND a.target_id IN ({vf})')}),"
        f"'citationer',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.id),'[]') FROM (SELECT c.id,c.assertion_id,c.source_id FROM public.citation c WHERE c.assertion_id IN (SELECT assertion_id FROM public.public_person_facts(ARRAY[{ider}]))) x))"
    ).splitlines()[-1])


def siden(g: dict) -> dict:
    v = g["vielse"]
    kilder: dict = {}
    for c in v["citationer"]:
        kilder.setdefault(str(c["target_id"]), []).append(str(c["source_id"]))
    sti = TMP / "gaest.json"
    skriv_privat(sti, json.dumps({"rows": g["rows"], "personer": g["personer"], "vielse": {**v, "kilder": kilder},
                                  "udgave": {"sourceId": str(KILDE), "label": "Prøveudgaven", "aar": 2026}}, ensure_ascii=False))
    r = subprocess.run(["node", str(K / "tillaeg_l2_laeser.mjs"), str(ROD), str(sti)], capture_output=True, text=True, env=E)
    kraev(r.returncode == 0, f"tillaeg_l2_laeser.mjs: {r.stderr[-900:]}")
    return json.loads(r.stdout)


def billede(p: dict) -> dict:
    """Alt, læseren ser, uden id'er: to udgivelser af det samme skal give præcis det samme."""
    g = gaest(p)
    s = siden(g)
    uden = lambda x: {k: v for k, v in x.items() if k not in ("id", "fact_id", "assertion_id", "target_id", "valgt_assertion_id", "factId", "record_ref")}
    ordnet = lambda l: sorted((uden(x) for x in l), key=lambda x: json.dumps(x, sort_keys=True, ensure_ascii=False))
    return {"rows": ordnet(g["rows"]), "personer": g["personer"], "stedfakta": ordnet(g["stedfakta_person"]),
            "vielse": {k: ordnet(v) for k, v in g["vielse"].items()}, "relative": ordnet(s["relative"]),
            "linjer": s["linjer"], "aar": s["aar"], "vielsesvisning": s["vielse"]}


def bundne(noegler: list) -> dict:
    """{nøgle: påstand} for de gældende bindinger. Hver nøgle skal have præcis én."""
    liste = ",".join(f"'{n}'::uuid" for n in noegler)
    r = psql("SELECT i.interpretation_key,b.target_id,private.assertion_binding_current(b.id) FROM private.interpretation_promotion b "
             f"JOIN private.interpretation i ON i.id=b.interpretation_id WHERE b.target_type='assertion' AND i.interpretation_key IN ({liste})").splitlines()
    rk = [l.split("|") for l in r]
    kraev(sorted(k for k, _, _ in rk) == sorted(noegler) and all(c == "t" for _, _, c in rk), f"ikke alle er bundet til netop én påstand: {len(rk)} af {len(noegler)}")
    return {k: int(a) for k, a, _ in rk}


def tjek_gaest(p: dict, ark: dict) -> None:
    g = gaest(p)
    s = siden(g)
    udtraek = laes_json(TMP / "L2" / "udtraek.json")
    tekst = {f["noegle"]: f["tekst"] for f in udtraek["forslag"]}
    noegler = [f["noegle"] for f in ark["fakta"]] + [v["noegle"] for v in ark["vielser"]]
    kraev(len(noegler) == sum(x[0] == "L2" for x in SKRIVES), f"arket har {len(noegler)} oplysninger")
    paastand = bundne(noegler)
    # Hver oplysning: de gemte grænser, kvalifikator og sikkerhed er præcis arkets. Uden dato i arket er alle fire tomme.
    felter = ("date_min", "date_max", "date_qualifier", "date_certainty")
    gemt = {x["id"]: tuple(x[k] for k in felter) for x in json.loads(psql(
        f"SELECT jsonb_agg(to_jsonb(a)) FROM (SELECT id,{','.join(felter)} FROM public.assertion WHERE id IN ({','.join(map(str, paastand.values()))})) a"))}
    for o in ark["fakta"] + ark["vielser"]:
        ventet = tuple((o["dato"] or {}).get(k) for k in felter)
        kraev(gemt[paastand[o["noegle"]]] == ventet, f"gemte grænser afviger fra arkets: {o['noegle']} {gemt[paastand[o['noegle']]]} != {ventet}")
    for f in ark["fakta"]:
        rk = [r for r in g["rows"] if r["assertion_id"] == paastand[f["noegle"]]]
        kraev(rk and all(r["source_id"] == KILDE and r["udgavens_ord"] is True and r["person_id"] == f["person_id"]
                         and tekst[f["noegle"]] in (r["vaerdi_tekst"], r["date_raw"]) for r in rk), f"gæsten ser ikke bogens ord med bogens kilde: {f['noegle']}")
        kraev(any(c["assertion_id"] == paastand[f["noegle"]] and c["source_id"] == KILDE for c in g["citationer"]), "påstanden mangler kilde hos gæsten")
    (v,) = ark["vielser"]
    a = [x for x in g["vielse"]["assertions"] if x["id"] == paastand[v["noegle"]]]
    # En vielses påstand bærer bogens datoord alene (planen: trinnet klipper datoen ud); stedet står på faktummet.
    kraev(len(a) == 1 and a[0]["date_raw"] == "4. maj 1759" and a[0]["date_raw"] in tekst[v["noegle"]] and (a[0]["date_min"], a[0]["date_max"]) == ("1759-05-04", "1759-05-04"),
          f"gæsten ser ikke vielsen: {a}")
    kraev([str(c["source_id"]) for c in g["vielse"]["citationer"] if c["assertion_id"] == a[0]["id"]] == [str(KILDE)], "vielsen mangler sin kilde")
    kraev(s["vielse"]["dato"].get(str(p["vielse"])) and s["vielse"]["sted"].get(str(p["vielse"])), f"siden viser hverken dato eller sted for vielsen: {s['vielse']}")
    steder = sorted((x["subjekt_id"], x["faktatype"], x["sted_id"]) for x in g["stedfakta_person"])
    kraev(steder == sorted([(p["B"], "dåb", p["sted"]), (p["B"], "begravelse", p["sted"])]), f"stederne: {steder}")

    ventet = {(p["B"], "dåb", "25. s.m. i Prøvelund", "25. marts 1702 i Prøvelund"), (p["B"], "begravelse", "s.å. i Prøvelund", "1770 i Prøvelund"),
              (p["D"], "dåb", "12. juli s.å.", "12. juli 1731")}
    vist = {(r["personId"], r["faktatype"], r["bogensTekst"], r["vist"]) for r in s["relative"]}
    kraev(vist == ventet and all(r["oploest"] for r in s["relative"]), f"siden regner de relative datoer anderledes: {s['relative']}")
    for r in s["relative"]:
        rk = [x for x in g["rows"] if str(x["fact_id"]) == str(r["factId"])]
        siden_dato = derive_date_info(r["vist"].removesuffix(" i Prøvelund"))
        kraev(rk and siden_dato["date_min"] and all(x["date_min"] and x["date_max"] and x["date_min"] <= siden_dato["date_min"]
              and siden_dato["date_max"] <= x["date_max"] for x in rk), f"sidens dato ligger uden for de gemte grænser: {r['vist']} {rk}")
        linjer = [l["vaerdi"] for l in s["linjer"][str(r["personId"])] if l["faktatype"] == r["faktatype"]]
        kraev(linjer == [r["vist"]], f"personsiden viser ikke den opløste dato: {linjer}")
    aar = {n: s["aar"][str(p[n])] for n in "ABCDF"}
    floruit = {n: next(x["visning_floruit"] for x in g["personer"] if x["id"] == p[n]) for n in "ABCDF"}
    kraev(floruit["B"] is None and floruit["D"] is None and "Nævnes" not in aar["B"] + aar["D"], f"en person med livsdatoer har et »nævnt«-år: {floruit} {aar}")
    kraev(aar["A"] == "" and aar["C"] == "Nævnes 1731" and floruit["F"] is None and "Nævnes" not in aar["F"], f"»nævnt«-årene: {aar}")


# --- 3: den viste titel -------------------------------------------------------------------------------------------------

def tjek_titler(p: dict, kort: list) -> None:
    """Basens valg mod det, arket forudsagde: kortets nye titel, ellers den, personen havde."""
    udtraek = laes_json(TMP / "L2" / "udtraek.json")
    forud = {p[n]: None for n in "ABCD"}
    for f in udtraek["fakta"]:
        if f["type"] == "titel" and f["subjekt"][1] in forud:
            forud[f["subjekt"][1]] = next(a["tekst"] for a in f["paastande"] if a["valgt"])
    titelkort = {c["person_id"]: c["ny"] for c in kort if c["kort"] == "titel"}
    forud |= titelkort
    # A: to nye uden en i forvejen (den først oprettede). B: ny adelig over en anden i forvejen. C: lighed, den gamle bliver. D: ingen.
    kraev(set(titelkort) == {p["A"], p["B"]} and titelkort[p["A"]] in ("Kammerjunker", "Jægermester") and titelkort[p["B"]] == "Baronesse"
          and forud[p["C"]] == "Komtesse" and forud[p["D"]] is None, f"arkets titelkort: {kort}")
    for pid, ventet in forud.items():
        valgt = psql(f"SELECT coalesce((SELECT a.vaerdi_tekst FROM public.conclusion c JOIN public.assertion a ON a.id=c.valgt_assertion_id "
                     f"WHERE c.target_type='fact' AND c.target_id=private.person_visnings_fakt({pid},'titel')),'')")
        vist = psql(f"SET ROLE anon; SELECT coalesce(visning_titel,'') FROM public.person WHERE id={pid}")
        kraev(valgt == (ventet or "") and vist == valgt, f"person {pid}: basen vælger »{valgt}« og viser »{vist}«, arket forudsagde »{ventet}«")


# --- 5: L3's binding fornyes mod den rigtige L2 --------------------------------------------------------------------------

def som_redaktoer(kald: str) -> str:
    """Ét kald ad redaktionens egen vej på den friske kopi."""
    return psql(f"SELECT set_config('request.jwt.claim.sub','{AKTOER}',false);SET ROLE authenticated;SELECT {kald}", base=KOPI)


def egen(sql: str) -> int:
    """Ét id på kopien; præcis én række, ellers prøver ændringen noget andet, end den siger."""
    ud = psql(sql, base=KOPI).splitlines()
    kraev(len(ud) == 1, f"ventede én række: {len(ud)}")
    return int(ud[0])


def titel(p: dict) -> "tuple[int, int]":
    """(faktum, påstand) for A's titel »Kammerjunker«, som L2 har skrevet."""
    paastand = egen("SELECT a.id FROM public.fact f JOIN public.assertion a ON a.target_type='fact' AND a.target_id=f.id "
                    f"WHERE f.subjekt_type='person' AND f.subjekt_id={p['A']} AND f.faktatype='titel' AND a.vaerdi_tekst='Kammerjunker'")
    return egen(f"SELECT target_id FROM public.assertion WHERE id={paastand}"), paastand


def traek_titel(p: dict) -> None:
    som_redaktoer(f"public.red_tilbagetraek_fakta({titel(p)[0]})")


def traek_vielse(p: dict) -> None:
    fakt = egen("SELECT f.id FROM public.fact f WHERE f.faktatype='vielse' AND f.id IN (SELECT (w.pk->>'id')::bigint FROM private.creation_import_write w "
                f"JOIN private.creation_import i ON i.id=w.import_id WHERE i.import_key='{IMPORT}' AND w.tabel='fact' AND w.op='INSERT')")
    som_redaktoer(f"public.red_tilbagetraek_fakta({fakt})")


def ocr_ret(paastand: int, ord_: str) -> None:
    forventet = psql("SELECT jsonb_build_object('fact_id',f.id,'faktatype',f.faktatype,'vaerdi_tekst',a.vaerdi_tekst,'date_raw',a.date_raw,"
                     f"'valgt_assertion_id',c.valgt_assertion_id,'citation_sources',jsonb_build_array({KILDE})) FROM public.assertion a "
                     "JOIN public.fact f ON a.target_type='fact' AND f.id=a.target_id JOIN public.conclusion c ON c.target_type='fact' AND c.target_id=f.id "
                     f"WHERE a.id={paastand}", base=KOPI)
    som_redaktoer(f"public.red_ret_ocr_paastand({paastand},'{forventet}'::jsonb,'{json.dumps({'vaerdi_tekst': ord_})}'::jsonb)")


def ocr_rettet(p: dict) -> None:
    ocr_ret(titel(p)[1], "kammerjunker")


def rettet_og_sat_tilbage(p: dict) -> None:
    paastand = titel(p)[1]
    ocr_ret(paastand, "kammerjunker")
    ocr_ret(paastand, "Kammerjunker")


def redigeret_og_fortrudt(p: dict) -> None:
    som_redaktoer(f"public.red_edit_oplysning({titel(p)[1]},'Staldmester',NULL,'Opdigtet')")
    som_redaktoer(f"public.red_fortryd_change_set({psql('SELECT max(id) FROM public.change_set', base=KOPI)})")


def rettet_i_maalet(p: dict) -> None:
    kraev(som_redaktoer(f"public.red_upsert_fakta('person',{p['A']},'erhverv','Mosevogter',NULL,NULL,NULL,NULL,'Opdigtet')"), "rettelsen blev ikke skrevet")


#: Hver for sig skal stoppe fornyelsen. De første fem rører kun L2's egne rækker, som summen udelader.
AENDRINGER = {"tilbagetrukket titel": traek_titel, "tilbagetrukket vielse": traek_vielse, "OCR-rettet titel": ocr_rettet,
              "titel rettet og sat tilbage": rettet_og_sat_tilbage, "titel redigeret og fortrudt": redigeret_og_fortrudt,
              "rettelse i målet": rettet_i_maalet}


def forny(l3: dict, p: dict, hvornaar: str) -> None:
    """På en kopi af basen og en kopi af bindingen: først uden andre ændringer end L2's, så med hver sin rettelse fra en anden."""
    gammel = (TMP / "L3" / "binding-L3.json").read_bytes()
    ok = mappe(f"L3-ok-{hvornaar}")
    skriv_privat(ok / "binding-L3.json", gammel)
    ny_base(KOPI, BASE)
    py("faktatillaeg_binding.py", "--mappe", ok, "--leverance", "L3", "--efter-import", IMPORT, base=KOPI)
    ny = laes_json(ok / "binding-L3.json")
    kraev(ny["efter_import"] == IMPORT and ny["tilstand_foer"] == l3["tilstand"] and ny["p_maal"] == l3["p_maal"], "den fornyede binding er forkert")
    kraev(ny["tilstand"]["samlet"] != l3["tilstand"]["samlet"], "L2 har ikke rørt L3's mål; så prøver fornyelsen intet")
    overset = []
    for nr, (navn, aendr) in enumerate(AENDRINGER.items()):
        stop = mappe(f"L3-stop-{hvornaar}-{nr}")
        skriv_privat(stop / "binding-L3.json", gammel)
        ny_base(KOPI, BASE)
        aendr(p)
        try:
            py("faktatillaeg_binding.py", "--mappe", stop, "--leverance", "L3", "--efter-import", IMPORT, base=KOPI,
               fejl="FAKTATILLAEG_AENDRET_SIDEN_GODKENDELSEN")
        except AssertionError:
            overset.append(navn)
            continue
        kraev((stop / "binding-L3.json").read_bytes() == gammel, "en afvist fornyelse har ændret bindingen")
    kraev(not overset, f"fornyelsen overser: {overset}")


def l2_bindinger() -> int:
    """Bindinger til de fire nye regler: det, tilbagerulningen af blokken ser efter (L2_FORTRYD_BRUGT)."""
    return int(psql("SELECT count(*) FROM private.interpretation_promotion WHERE rule_key IN ('person-floruit-v1','person-baptism-v1','person-burial-v1','person-decoration-v1')"))


def main() -> int:
    ny_base(BASE, f"{PRAEFIKS}_grund")
    p = personer()

    g, l2, l3 = plan_og_binding(p)
    imp, ark_tekst, kort = arket(g, l2)
    kraev(sorted(c["kort"] for c in kort) == ["dato", "titel", "titel"], f"kortene: {kort}")
    ark = json.loads(ark_tekst)
    t = Tillaeg(imp, ark_tekst)
    foer, set_foer = aftryk(), billede(p)
    udgiv(t)
    print("OK 1 udtræk, plan, binding af L2 og L3, import, ark med kort og svar, pakke, forhåndsvisning og udgivelse")

    tjek_gaest(p, ark)
    print("OK 2 gæsten ser hver oplysning med bogens ord og kilde, og siden regner de relative datoer inden for de gemte grænser")
    tjek_titler(p, kort)
    print("OK 3 basen viser den titel, arket forudsagde")
    forny(l3, p, "foerste-udgivelse")
    print("OK 5 L3's binding fornyes, når kun L2 har skrevet, og stopper, når en anden har rettet i målet eller i L2's egne rækker")

    set_udgivet = billede(p)
    kraev(l2_bindinger() > 0, "udgivelsen har ingen bindinger til de nye regler")
    fortryd(t)
    kraev(l2_bindinger() == 0, "fortrydelsen efterlader bindinger til de nye regler")
    rest = [x for x in forskel(foer, aftryk()) if x.startswith("public.") and x not in ("public.change_set", "public.change_event")]
    kraev(rest == [] and billede(p) == set_foer, f"fortrydelsen efterlader ændringer i {rest}")
    tp.redaktoer(f"public.red_genaabn_import('{imp}')")
    udgiv(t)
    kraev(billede(p) == set_udgivet, "udgivet igen ser gæsten noget andet")
    tjek_titler(p, kort)
    print("OK 4 fortrydelsen giver basen fra før, og ny udgivelse giver læseren præcis det samme")

    forny(l3, p, "ny-udgivelse")
    print("OK 5 det samme efter fortrydelse og ny udgivelse")

    grund = psql(f"SELECT id FROM private.creation_import WHERE import_key='{GRUNDLAG}'")
    sql_fil(K / "tillaeg-l2-ende-overgang.sql", import_id=grund, op="hide")
    skjult = gaest(p)
    egne = {p[n] for n in "ABCD"}
    kraev(not [r for r in skjult["rows"] if r["person_id"] in egne] and not [x for x in skjult["personer"] if x["id"] in egne]
          and not skjult["vielse"]["facts"] and not skjult["vielse"]["assertions"] and t.status()["status"] == "publiceret",
          "med grundbogen skjult ser gæsten stadig noget, eller tillægget har skiftet status")
    sql_fil(K / "tillaeg-l2-ende-overgang.sql", import_id=grund, op="activate")
    kraev(billede(p) == set_udgivet, "efter ny udgivelse af grundbogen ser gæsten noget andet")
    print("OK 6 grundbogen skjult og udgivet igen med kernens funktioner")
    return 0


if __name__ == "__main__":
    sys.exit(main())
