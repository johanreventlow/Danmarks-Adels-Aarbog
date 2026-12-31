#!/usr/bin/env python3
"""Kørescriptet tools/praesensliste-import/liste.py hele vejen med den opdigtede præsensliste fra tillaeg_ende_til_ende.py (#883). Køres af
tests/sql/test-praesensliste-import.sh. Hvert trin køres uden flag, med flag og igen; imellem brydes forbindelsen, planen ændres, og basen byttes ud. Alle rækker i
alle tabeller sammenlignes. »prod« er en anden lokal base: kun forbindelsen og sikkerhedskopien er skiftet ud, resten er prod-vejens egne vagter."""
from __future__ import annotations

import contextlib
import io
import json
import os
import re
import signal
import subprocess
import sys
import tempfile
import time
import types
from pathlib import Path

import tillaeg_ende_til_ende as ee
import tillaeg_program as tp
from tillaeg_ende_til_ende import GERDA, KAREN, NAVNE, STAMTAVLE, TMP, fil
from tillaeg_program import PRAEFIKS, ROD, E, aftryk, forskel, kraev, psql

VAERKTOEJ = ROD / "tools/praesensliste-import"
sys.path.insert(0, str(VAERKTOEJ))
import liste as li  # noqa: E402

KOPI, PROD = f"{PRAEFIKS}_p", f"{PRAEFIKS}_prod"
#: En dato eller et årstal må heller ikke stå i en udskrift; id'er, summer og filnavne er taget ud først.
DATO = re.compile(r"\b(1[89]|20)\d\d\b|\d{1,2}\. ?(jan|feb|mar|apr|maj|jun|jul|aug|sep|okt|nov|dec)", re.I)
OPSAET = {"noegle": ee.LISTE, "kilde": {"titel": "Opdigtet præsensliste", "udgave": "1901", "aar": 1901}, "maerke": "Opdigtet præsensliste til en prøve", "citat": "DAA prøve, s. {page_from}",
          "stamtavle": {"id": STAMTAVLE, "udgave": None}, "plan_udgave": "daa:test"}


def tjek_udskrift(ud: str) -> str:
    ren = re.sub(r"\S*/\S*|-?\b98\d\d\d\b|kernesvar-gammel-\d+", "<id>", tp.uden_id(ud))
    kraev(not NAVNE.search(ren) and not DATO.search(ren), f"udskriften rummer et navn eller en dato: {ud}")
    kraev(not re.search(r"ERROR|DETAIL|CONTEXT|Traceback|Execution halted", ud), f"udskriften rummer databasens eller programmets egen fejltekst: {ud}")
    return ud


def kald(trin: str, *flag, base: str = KOPI, miljoe: "dict | None" = None, kode: int = 0, siger: str = "") -> str:
    r = subprocess.run([sys.executable, str(VAERKTOEJ / "liste.py"), trin, "--mappe", str(fil("")), "--kopi", base, *flag], env=E | {"PYTHONDONTWRITEBYTECODE": "1"} | (miljoe or {}), capture_output=True, text=True)
    ud = tjek_udskrift(r.stdout + r.stderr)
    kraev(r.returncode == kode and siger in ud, f"{trin} {flag}: exit {r.returncode}, ventede {kode} med »{siger}«: {ud}")
    return ud


def som_prod(trin: str, *flag, kode: int = 0, siger: str = "", kopi_frisk: bool = True) -> str:
    """Prod-vejen i samme proces mod en lokal base: kun to funktioner er skiftet ud."""
    gemt = li.prod_miljoe, li.Liste.sikkerhedskopi
    li.prod_miljoe = lambda: li.kopi_miljoe(PROD)
    li.Liste.sikkerhedskopi = lambda self: f"OK kopi_frisk: ja\nOK kopi_sha256: {'0' * 64}\n" if kopi_frisk else ""
    ud = io.StringIO()
    try:
        with contextlib.redirect_stdout(ud), contextlib.redirect_stderr(ud):
            k = li.main([trin, "--mappe", str(fil("")), "--prod", *flag])
    finally:
        li.prod_miljoe, li.Liste.sikkerhedskopi = gemt
    tekst = tjek_udskrift(ud.getvalue())
    kraev(k == kode and siger in tekst, f"prod {trin} {flag}: exit {k}, ventede {kode} med »{siger}«: {tekst}")
    return tekst


def uroert(hvad: str, gjort) -> str:
    foer = aftryk()
    ud = gjort()
    kraev(forskel(foer, aftryk()) == [], f"{hvad} har skrevet: {forskel(foer, aftryk())}")
    return ud


def skrivende(trin: str, siger: str) -> None:
    """Uden flag: en prøve. Med flag: skrevet. Igen: ingen ændring."""
    uroert(f"{trin} uden flag", lambda: kald(trin, siger="Rullet tilbage"))
    foer = aftryk()
    kald(trin, "--skriv", siger=siger)
    kraev(forskel(foer, aftryk()), f"{trin} --skriv har ikke skrevet noget")
    uroert(f"{trin} --skriv igen", lambda: kald(trin, "--skriv"))
    print(f"  {trin}: prøve, skrevet og kørt igen")


@contextlib.contextmanager
def brud(naar: str, handling: str, **mere):
    mappe = Path(tempfile.mkdtemp(prefix="s", dir=os.environ.get("TILLAEG_SOCKET_MAPPE", "/tmp")))
    with tp.Proxy(mappe, tp.VAERT, tp.PORT, KOPI, regler=[{"naar": naar, "handling": handling, **mere}]) as x:
        yield {"PGHOST": str(mappe)}, x
    mappe.rmdir()


def besvar(mappe: Path, **andet) -> None:
    """Som i ende-til-ende-prøven: Ottos nye titel får nej, resten ja."""
    svar, forslag = json.loads((mappe / "kernesvar.json").read_text()), {f["noegle"]: f for f in json.loads((mappe / "forslag-ark.json").read_text())["forslag"]}
    otto = [k for k in svar["svar"] if k.startswith("titel:") and forslag[k.split(":")[1]]["persona_key"].endswith("#005")]
    kraev(len(otto) == 1, "arket spørger ikke om Ottos titel")
    (mappe / "kernesvar.json").write_text(json.dumps(svar | {"hvem": "CL", "svar": {k: "nej" if k in otto else "ja" for k in svar["svar"]}, "begrundelser": {otto[0]: "Han har allerede en titel."}} | andet))


def ctrl_c(trin: str, nr: int = 1) -> str:
    """Et rigtigt SIGINT til scriptet selv, lige efter at den nr'te skrivning er lykkedes; det næste, det gør, er at spørge basen eller begynde på det næste manifest."""
    koer, skrevet = li.Liste.koer, []

    def spion(self, navn, argv, **valg):
        r = koer(self, navn, argv, **valg)
        if valg.get("skriver") and not navn.startswith("autoriser"):
            skrevet.append(navn)
            if len(skrevet) == nr:
                os.kill(os.getpid(), signal.SIGINT)
                time.sleep(1)
        return r
    ud = io.StringIO()
    li.Liste.koer = spion
    try:
        with contextlib.redirect_stdout(ud), contextlib.redirect_stderr(ud):
            kode = li.main([trin, "--mappe", str(fil("")), "--kopi", KOPI, "--skriv"])
    finally:
        li.Liste.koer = koer
    tekst = tjek_udskrift(ud.getvalue())
    kraev(kode == 3 and "STOP LISTE_UDFALD_UKENDT" in tekst and len(skrevet) == nr, f"Ctrl-C efter {trin}: exit {kode}: {tekst}")
    return tekst


def analyseret(base: str) -> str:
    """Hvornår statistikken sidst blev opdateret af et ANALYZE, nogen bad om."""
    return psql("SELECT pg_stat_force_next_flush(); SELECT coalesce(max(last_analyze)::text,'aldrig') FROM pg_stat_all_tables WHERE relid='private.interpretation'::regclass", base).splitlines()[-1]


def med_statistik(base: str, gjort, ventet: bool = True) -> str:
    foer = analyseret(base)
    ud = gjort()
    kraev((analyseret(base) != foer) is ventet and ("BEMÆRK statistikken" in ud) is (not ventet), f"statistikken blev{' ikke' if ventet else ''} opdateret: {ud}")
    return ud


def proev_base() -> None:
    kald("status", base="postgres", kode=1, siger="KAEDE_LOKAL_KOPI_AFVIST")
    kald("status", base=f"{PRAEFIKS}_findes_ikke", kode=1, siger="STOP")
    for navn, v in ((("PGHOST"), "aws-0.pooler.supabase.com"), ("PGHOST", "127.0.0.1"), ("PGHOSTADDR", "127.0.0.1"), ("PGSERVICE", "prod"), ("DATABASE_URL", "postgres://x.supabase.co/postgres")):
        kald("kilde", "--skriv", miljoe={navn: v}, kode=1, siger="KAEDE_LOKAL_KOPI_AFVIST")
    # PGDATABASE og PGOPTIONS må ikke føre kaldet et andet sted hen; de bruges slet ikke.
    kald("status", miljoe={"PGDATABASE": "postgres", "PGOPTIONS": "-c role=anon"}, siger="STATUS kilde: mangler")
    r = subprocess.run([sys.executable, str(VAERKTOEJ / "liste.py"), "status", "--mappe", str(fil(""))], env=E, capture_output=True, text=True)
    kraev(r.returncode == 2, "uden --kopi eller --prod skal der ikke ske noget")
    print("  forkert base og fremmede variabler: afvist")


def proev_synlighed(mappe: Path) -> None:
    """Gerda er kun synlig, fordi vi kender hendes begravelse. Uden den er hun skjult, og listens dødsdato ville vise hende."""
    skjul = "SET session_replication_role=replica; UPDATE public.fact SET faktatype='%s' WHERE subjekt_type='person' AND subjekt_id=%d AND faktatype='%s'"
    foer = aftryk()
    psql(skjul % ("prøve", GERDA, "begravelse"))
    kraev(psql(f"SET ROLE anon; SELECT count(*) FROM public.person WHERE id={GERDA}") == "0", "Gerda er ikke skjult")
    kald("ark", siger="OK ark")
    besvar(mappe)
    ud = uroert("synlighed", lambda: kald("synlighed", kode=1, siger="STOP LISTE_SYNLIGHED"))
    kraev(f"SKIFT gæst bliver synlig: 1 personer: {GERDA}\n" in ud and f"SKIFT medlem bliver synlig: 1 personer: {GERDA}\n" in ud, ud)
    uroert("proev", lambda: kald("proev", kode=1, siger="STOP TILLAEG_VAEKST"))
    kald("udgiv", "--skriv", kode=1, siger="LISTE_RAEKKEFOELGE")
    psql(skjul % ("begravelse", GERDA, "prøve"))
    kraev(forskel(foer, aftryk()) == [], "prøven af synligheden har ikke ryddet op")
    print("  synlighed: én person ville blive vist, og det blev stoppet")


def proev_plan() -> None:
    """Planen er en anden end den, importen er lavet med."""
    sti, gemt = fil("plan.json"), fil("plan.json").read_bytes()
    plan = json.loads(gemt)
    sti.write_text(json.dumps(plan | {"udgave": "daa:anden"}))
    kald("proev", kode=1, siger="FORSLAGSPLAN_AENDRET")
    anden = {k: v for k, v in plan.items() if k != "plan_sha256"} | {"udgave": "daa:anden"}
    sti.write_text(json.dumps(anden | {"plan_sha256": li.pf.kontrolsum(anden)}))
    uroert("en anden listes plan", lambda: kald("opret", "--skriv", kode=1, siger="LISTE_PLAN_UDGAVE"))
    anden = {k: v for k, v in plan.items() if k != "plan_sha256"} | {"proeve": 1}
    sti.write_text(json.dumps(anden | {"plan_sha256": li.pf.kontrolsum(anden)}))
    for trin in ("opret", "ark", "synlighed", "proev"):
        uroert(f"{trin} med en anden plan", lambda: kald(trin, kode=1, siger="LISTE_PLAN_AENDRET"))
    uroert("udgiv med en anden plan", lambda: kald("udgiv", "--skriv", kode=1, siger="LISTE_PLAN_AENDRET"))
    sti.write_bytes(gemt)
    liste = fil("liste.json").read_bytes()
    fil("liste.json").write_text(json.dumps(OPSAET | {"citat": "Et andet citat, s. {page_from}"}))
    for trin in ("opret", "ark", "proev"):
        uroert(f"{trin} med en ændret liste.json", lambda: kald(trin, kode=1, siger="LISTE_JSON_AENDRET"))
    fil("liste.json").write_bytes(liste)
    print("  ændret plan: afvist i alle trin")


def uden_ord_paa_linjen() -> str:
    """Alle underprocessers kommandolinjer i trinnet ark, som rummer flest af bogens ord."""
    koer, linjer, ud = li.Liste.koer, [], io.StringIO()

    def spion(self, navn, argv, **valg):
        linjer.append(" ".join(map(str, argv)).replace(str(fil("")), "").replace(str(ROD), ""))
        return koer(self, navn, argv, **valg)
    li.Liste.koer = spion
    try:
        with contextlib.redirect_stdout(ud):
            kode = li.main(["ark", "--mappe", str(fil("")), "--kopi", KOPI])
    finally:
        li.Liste.koer = koer
    steder = {v["sted"] for v in json.loads(fil("plan.json").read_text())["vielser"] if v["sted"]}
    kraev(kode == 0 and steder and len(linjer) > 8, f"exit {kode}, {len(steder)} steder, {len(linjer)} programmer")
    fundet = [l for l in linjer if NAVNE.search(l) or any(s in l for s in steder)]
    kraev(not fundet, f"bogens ord står på kommandolinjen: {fundet}")
    print(f"  ark: ingen af de {len(linjer)} kommandolinjer har et navn eller et af vielsernes steder")
    return tjek_udskrift(ud.getvalue())


def forbered_afbrudt() -> None:
    """Forbindelsen ryger, mens det andet manifest gemmes: det er i basen, men svaret kom ikke. Så er udfaldet ukendt, og trinnet kan køres igen."""
    uroert("forbered uden flag", lambda: kald("forbered", siger="kilde kan skrives"))
    with brud("^COMMIT$", "tab_svar", nr=4) as (m, _):       # to COMMIT pr. manifest: autorisationen og skrivningen
        ud = kald("forbered", "--skriv", miljoe=m, kode=3, siger="LISTE_UDFALD_UKENDT")
    kraev("OK kilde: skrevet" in ud and "OK klausul: skrevet" not in ud and "intet er skrevet" not in ud, ud)
    kraev("manifester i basen: 2 af 4" in kald("status"), "status ser ikke de to manifester")
    ud = ctrl_c("forbered")              # mellem to manifester: persona er skrevet, forslag er ikke begyndt
    kraev("manifester i basen: 3 af 4" in kald("status"), "status ser ikke de tre manifester")
    kald("ark", kode=1, siger="LISTE_RAEKKEFOELGE")
    ud = kald("forbered", "--skriv", siger="OK forbered")
    kraev("OK forslag: skrevet" in ud and "klausul" not in ud and "persona" not in ud, f"et skrevet manifest er skrevet igen: {ud}")
    uroert("forbered igen", lambda: kald("forbered", "--skriv", siger="alle fire er allerede i basen"))
    print("  forbered: forbindelsen røg efter manifest 2, Ctrl-C efter manifest 3, og resten blev skrevet bagefter")


def kopien() -> dict:
    mappe = fil(f"kopi-{KOPI}")
    proev_base()
    start = aftryk()
    for trin, siger in (("opret", "kør kilde --skriv først"), ("forbered", "LISTE_RAEKKEFOELGE"), ("udgiv", "LISTE_RAEKKEFOELGE"), ("fortryd", "LISTE_RAEKKEFOELGE"), ("efter", "LISTE_RAEKKEFOELGE")):
        uroert(trin, lambda: kald(trin, *(("--skriv",) if trin != "efter" else ()), kode=1, siger=siger))
    kald("proev", "--skriv", kode=1, siger="LISTE_FLAG")
    # Kilden: svaret på COMMIT forsvinder. Scriptet må ikke sige, hvad der skete; kørt igen finder det rækken.
    with brud("^COMMIT", "tab_svar") as (m, _):
        ud = kald("kilde", "--skriv", miljoe=m, kode=3, siger="LISTE_UDFALD_UKENDT")
    kraev("intet er skrevet" not in ud and forskel(start, aftryk()) != [], "kilden blev ikke gemt")
    kraev("begyndt" in kald("status") and "mærket" in kald("status"), "status")
    uroert("kilde uden flag", lambda: kald("kilde", siger="Rullet tilbage"))
    uroert("kilde igen", lambda: kald("kilde", "--skriv", siger="er mærket som sletbar"))
    kraev(psql(f"SELECT slags||'|'||udgave||'|'||(SELECT count(*) FROM private.bogtekst_sletbar b WHERE b.source_id=s.id) FROM public.source s WHERE import_key='{ee.LISTE}'") == "præsensliste|1901|1", "kilderækken")
    gemt = fil("liste.json").read_text()
    fil("liste.json").write_text(json.dumps(OPSAET | {"kilde": OPSAET["kilde"] | {"titel": "En anden titel"}}))
    uroert("en anden titel", lambda: kald("kilde", "--skriv", kode=1, siger="LISTE_KILDE_ANDET_INDHOLD"))
    # En anden slægts liste i samme bind har en anden nøgle og må gerne lægges ind; en række uden nøgle skal et menneske se på.
    fil("liste.json").write_text(json.dumps(OPSAET | {"noegle": "en-anden-noegle"}))
    uroert("en anden nøgle", lambda: kald("kilde", siger="Rullet tilbage"))
    psql(f"SET session_replication_role=replica; UPDATE public.source SET import_key=NULL WHERE import_key='{ee.LISTE}'")
    uroert("en kilde uden nøgle", lambda: kald("kilde", "--skriv", kode=1, siger="LISTE_KILDE_UDEN_NOEGLE"))
    psql(f"SET session_replication_role=replica; UPDATE public.source SET import_key='{ee.LISTE}' WHERE slags='præsensliste' AND udgave='1901' AND import_key IS NULL")
    fil("liste.json").write_text(gemt)
    print("  kilde: svaret forsvandt, og kørt igen blev den genbrugt")
    uroert("opret uden flag", lambda: kald("opret", siger="Rullet tilbage"))
    ctrl_c("opret")
    kraev("»" in kald("status"), "importen er ikke gemt")
    uroert("opret igen", lambda: kald("opret", "--skriv", siger="OK opret"))
    print("  opret: Ctrl-C lige efter skrivningen er ukendt; kørt igen ændrede det intet")
    laest = ee.laes_alle()
    forbered_afbrudt()
    kraev(ee.laes_alle() == laest, "en læser kan se noget, før tillægget er udgivet")
    kald("synlighed", kode=1, siger="LISTE_RAEKKEFOELGE")
    uroert("fortryd uden et ark", lambda: kald("fortryd", "--skriv", kode=1, siger="STOP LISTE_RAEKKEFOELGE: tillægget er kun forberedt"))
    uroert("ark", uden_ord_paa_linjen)
    uroert("fortryd uden svar", lambda: kald("fortryd", "--skriv", kode=1, siger="STOP LISTE_RAEKKEFOELGE: tillægget er kun forberedt"))
    kald("proev", kode=1, siger="SVAR_UDEN_HVEM")
    (mappe / "kernesvar.json").write_text(json.dumps(json.loads((mappe / "skabelon.json").read_text()) | {"hvem": "CL"}))
    kald("proev", kode=1, siger="KORT_UBESVARET")
    proev_synlighed(mappe)
    # Arket er lavet af den ændrede base. Lavet igen er spørgsmålene de samme eller andre; i begge tilfælde må svarene ikke forsvinde.
    kald("ark", siger="OK ark")
    besvar(mappe)
    svar = (mappe / "kernesvar.json").read_bytes()
    kald("ark", siger="dine svar er beholdt")
    kraev((mappe / "kernesvar.json").read_bytes() == svar, "svarene er ændret")
    (mappe / "kernesvar.json").write_text(json.dumps(json.loads(svar) | {"spoergsmaal": {}}))
    kald("ark", siger="dine gamle svar ligger i kernesvar-gammel-")
    kraev(not any(json.loads((mappe / "kernesvar.json").read_text())["svar"].values()), "den nye svarfil er ikke tom")
    (mappe / "kernesvar.json").write_bytes(svar)
    print("  ark: kørt igen med svar, uden svar og med andre spørgsmål")
    proev_plan()
    med_statistik(KOPI, lambda: uroert("synlighed", lambda: kald("synlighed", siger="0 personer skifter synlighed")))
    kald("udgiv", "--skriv", kode=1, siger="LISTE_RAEKKEFOELGE")      # ingen grøn prøve endnu
    ud = [uroert("proev", lambda: kald("proev", siger="OK proev")) for _ in range(2)]
    summer = [re.search(r"pakke ([0-9a-f]{64})", u)[1] for u in ud]
    kraev(summer[0] == summer[1], "samme ark gav to forskellige pakker")
    print("  proev:", ", ".join(re.findall(r"MAAL proev .*", ud[0] + ud[1])))
    # Et andet svar efter prøven er en anden pakke.
    (mappe / "kernesvar.json").write_text(json.dumps(json.loads(svar) | {"hvem": "En anden"}))
    uroert("udgiv med andre svar", lambda: kald("udgiv", "--skriv", kode=1, siger="LISTE_PAKKE_AENDRET"))
    (mappe / "kernesvar.json").write_bytes(svar)
    kald("proev", siger="OK proev")
    return start


# Alt, der er anderledes end før listen, når den er fortrudt. Fortryd sletter ikke det, `forbered` skrev: kernens valg, ikke scriptets.
BLIVER = {"public.source", "public.change_set", "private.bogtekst_sletbar", "private.reimport_writer_profile"} | {f"private.{t}" for t in (
    # listens tekst, personaer og forslag
    "clause_disposition", "extraction_run", "interpretation", "interpretation_observation", "source_mention", "source_observation", "source_persona", "source_persona_mention",
    "source_record", "source_record_anchor_event", "source_record_occurrence", "source_rendition",
    # importens bogføring
    "creation_import", "creation_import_batch", "creation_import_disposition", "creation_import_fortrydelse", "creation_import_fortrydelse_raekke", "creation_import_godkendelse",
    "creation_import_write", "reimport_batch", "reimport_event")}


def udgivelse(mappe: Path) -> None:
    foer, laest, antal = aftryk(), ee.laes_alle(), ee.antal()
    uroert("udgiv uden flag", lambda: kald("udgiv", siger="Rullet tilbage"))
    # Døren smækker ved COMMIT: programmet kan ikke spørge basen, så udfaldet er ukendt. Serveren nåede at gemme.
    # Hver autorisation har sin egen COMMIT, og tillæggets kommer lige efter dem.
    klar = json.loads(max(mappe.glob("pakke-*/pakke.json"), key=lambda f: f.stat().st_mtime).read_text())
    with brud("^COMMIT$", "luk_doeren", nr=len(klar["manifester"]) + 1) as (m, _):
        ud = kald("udgiv", "--skriv", miljoe=m, kode=3, siger="LISTE_UDFALD_UKENDT")
    kraev("intet er skrevet" not in ud, ud)
    kraev("»publiceret«" in kald("status") and "udgiv begyndt" in kald("status"), "status efter et tabt svar")
    uroert("udgiv igen", lambda: kald("udgiv", "--skriv", siger="allerede udgivet med dette ark"))
    ark = json.loads((mappe / "udgivet-ark.json").read_text())
    public = {k: v for k, v in ee.vaekst(antal, ee.antal()).items() if k.startswith("public.")}
    kraev(public == ee.forventet_i_public(ark), f"public voksede {public}")
    print("  udgiv: svaret forsvandt, og basen har det hele:", json.dumps(public))
    ud = uroert("efter", lambda: kald("efter", siger="tools/vielse-tekst-ddl/koer-blok.zsh --optael"))
    kraev(all(f"ANTAL {k}: {v}, arket siger {v}\n" in ud for k, v in public.items()), ud)
    nyt = ee.nye_raekker(laest, ee.laes_alle())
    kraev(all(not t["person"] and t["fact"] for t in nyt.values()), "læserne ser en ny person eller intet nyt")
    for trin in ("forbered", "ark", "synlighed", "proev"):
        uroert(f"{trin} efter udgivelsen", lambda: kald(trin, siger="intet at gøre"))
    # Bogføringen er uændret, men en af rækkerne er slettet siden.
    q = ("FROM private.creation_import_write w JOIN private.creation_import i ON i.id=w.import_id AND i.import_key='" + ee.LISTE + "' WHERE w.op='INSERT' AND w.tabel IN ('citation','public.citation')")
    psql(f"CREATE TABLE public.n50_gemt AS SELECT * FROM public.citation WHERE id=(SELECT min((w.pk->>'id')::bigint) {q})")
    psql("SET session_replication_role=replica; DELETE FROM public.citation WHERE id IN (SELECT id FROM public.n50_gemt)")
    n = public["public.citation"]
    ud = kald("efter", kode=1, siger="STOP LISTE_ANTAL_AFVIGER")
    kraev(f"AFVIGER public.citation: {n - 1} står i basen, {n} er bogført, arket siger {n}\n" in ud, ud)
    psql("SET session_replication_role=replica; INSERT INTO public.citation OVERRIDING SYSTEM VALUE SELECT * FROM public.n50_gemt; DROP TABLE public.n50_gemt")
    kald("efter", siger="OK efter")
    print("  efter: en slettet citation gør den rød")
    # Er en person blevet skjult siden, siger efter det.
    psql(f"SET session_replication_role=replica; UPDATE public.person SET staged=true WHERE id={GERDA}")
    ud = kald("efter", kode=1, siger="LISTE_SYNLIGHED")
    kraev(f"AFVIGER gæst, væk: 1 personer: {GERDA}" in ud, ud)
    psql(f"SET session_replication_role=replica; UPDATE public.person SET staged=false WHERE id={GERDA}")
    # Fortrydelsen: prøve, brudt forbindelse, skrevet, igen.
    med_statistik(KOPI, lambda: uroert("fortryd uden flag", lambda: kald("fortryd", siger="tillægget kan fortrydes")))
    with brud("^COMMIT$", "draeb_foer", nr=3) as (m, _):     # to autorisationer og så skrivningen; serverens proces dør før COMMIT
        midt = aftryk()
        kald("fortryd", "--skriv", miljoe=m, kode=1, siger="TILLAEG_FORBINDELSE_AFBRUDT")
        kraev(forskel(midt, aftryk()) == [], "den afbrudte fortrydelse har skrevet")
    ctrl_c("fortryd")
    kraev("»fortrudt«" in kald("status"), "status efter Ctrl-C i fortryd")
    uroert("fortryd igen", lambda: kald("fortryd", "--skriv", siger="allerede fortrudt"))
    for trin in ("efter", "ark", "proev"):
        kald(trin, kode=1, siger="»fortrudt«")
    rest = forskel(foer, aftryk())
    kraev({t for t in rest if t.startswith("public.")} <= {"public.change_event", "public.change_set"}, f"fortrydelsen efterlader {rest}")
    kraev(ee.laes_alle() == laest, "en læser ser noget andet end før udgivelsen")
    print("  fortryd: alle tabeller i public er som før, bortset fra ændringsloggen; private bogføring:", ", ".join(t for t in rest if t.startswith("private.")))


def anden_liste() -> None:
    """To slægters lister fra samme bind efter hinanden på samme base, den nyeste taget tilbage først."""
    kode = Path(ee.__file__).read_text()
    for fra, til in (("daa:test", "daa:anden"), ('"ee-liste"', '"ee-anden"'), ('TMP / "liste"', 'TMP / "liste-b"'), ("skovrider, g.", "godsejer, g."), ("tømrer.", "murer.")):
        kraev(fra in kode, f"fixturen har ikke »{fra}«")
        kode = kode.replace(fra, til)
    b = types.ModuleType("anden")
    b.__file__ = ee.__file__
    exec(compile(kode, "anden", "exec"), b.__dict__)
    b.liste_til_plan()
    (TMP / "liste-b/liste.json").write_text(json.dumps(OPSAET | {"noegle": "ee-anden", "plan_udgave": "daa:anden"}))

    def koer(hvilken: str, *trin) -> str:
        global fil
        gemt, fil = fil, ee.fil if hvilken == "a" else b.fil
        try:
            for t in trin:
                ud = kald(t, *(("--skriv",) if t in li.SKRIVENDE else ()))
                if t == "ark":
                    besvar(fil(f"kopi-{KOPI}"))
            return ud
        finally:
            fil = gemt
    alle = ("kilde", "opret", "forbered", "ark", "synlighed", "proev", "udgiv", "efter")
    start, laest = aftryk(), ee.laes_alle()
    koer("a", *alle)
    mellem = ee.laes_alle()
    koer("b", *alle)
    kraev(psql("SELECT count(DISTINCT id)||'|'||count(DISTINCT udgave) FROM public.source WHERE slags='præsensliste'") == "2|1", "de to lister har ikke hver sin kilde med samme udgave")
    koer("a", "efter")
    koer("b", "fortryd")
    kraev(ee.laes_alle() == mellem, "efter fortrydelsen af den anden liste ser en læser noget andet end efter den første")
    koer("a", "efter", "fortryd")
    kraev(ee.laes_alle() == laest, "efter begge fortrydelser ser en læser noget andet end før")
    rest = {t for t in forskel(start, aftryk()) if t.startswith("public.")}
    kraev(rest <= {"public.source", "public.change_set", "public.change_event"}, f"i public er {rest} anderledes")
    print("  to lister fra samme bind: begge udgivet efter hinanden og taget tilbage i omvendt orden")


def proev_prod() -> None:
    """Prod-vejens vagter, mod en anden lokal base med de samme personer."""
    tp.BASE = ee.BASE = PROD
    tp.psql.__defaults__ = (PROD,)
    subprocess.run(["createdb", "-T", f"{PRAEFIKS}_grund", PROD], env=E, check=True)
    psql("SELECT setval(pg_get_serial_sequence('public.source','id'),500)")       # en anden base giver andre id'er
    mappe = fil("prod")
    uroert("prod uden flag", lambda: som_prod("kilde", siger="kør igen med --skriv --jeg-mener-det"))
    uroert("prod uden --jeg-mener-det", lambda: som_prod("kilde", "--skriv", kode=1, siger="LISTE_FLAG_MANGLER"))
    uroert("prod uden sikkerhedskopi", lambda: som_prod("kilde", "--skriv", "--jeg-mener-det", kode=1, siger="LISTE_SIKKERHEDSKOPI", kopi_frisk=False))
    ja = ("--skriv", "--jeg-mener-det")
    for trin in ("kilde", "opret", "forbered"):
        som_prod(trin, *ja, siger=f"OK {trin}")
    som_prod("ark", siger="OK ark")
    # Kan svarene fra kopien bruges? Kun, hvis spørgsmålene har de samme id'er i de to baser.
    a, b = (set(json.loads(fil(f"{m}/skabelon.json").read_text())["svar"]) for m in (f"kopi-{KOPI}", "prod"))
    print(f"  spørgsmål med samme id i de to baser: {len(a & b)} af {len(b)}")
    besvar(mappe)
    for trin, siger in (("synlighed", "OK synlighed"), ("proev", "OK proev"), ("fortryd", "tillægget kan fortrydes")):
        med_statistik(PROD, lambda: som_prod(trin, siger=siger), ventet=False)
        med_statistik(PROD, lambda: som_prod(trin, "--jeg-mener-det", siger=siger))
    kopi = fil(f"kopi-{KOPI}/tilstand.json")
    gemt = json.loads(kopi.read_text())
    for hvad, ret in (("ingen prøve", {}), ("en anden plan", {"proev": gemt["trin"]["proev"] | {"plan_sha256": "0" * 64}}), ("en anden liste.json", {"proev": gemt["trin"]["proev"] | {"liste_sha256": "0" * 64}}),
                      ("et andet antal", {"proev": gemt["trin"]["proev"] | {"maalestok": {"personer": 1}}})):
        kopi.write_text(json.dumps(gemt | {"trin": ret}))
        uroert(hvad, lambda: som_prod("udgiv", *ja, kode=1, siger="LISTE_IKKE_PROEVET_PAA_KOPI"))
    kopi.write_text(json.dumps(gemt))
    li.GRAENSE_SEK, foer = 0.0, li.GRAENSE_SEK
    uroert("for langsom", lambda: som_prod("udgiv", *ja, kode=1, siger="LISTE_FOR_LANGSOM"))
    li.GRAENSE_SEK = foer
    uroert("udgiv uden flag", lambda: som_prod("udgiv", siger="kør igen med --skriv --jeg-mener-det"))
    # En import, der kun er forberedt, kan også tages tilbage; prøven rulles tilbage.
    uroert("fortryd af det forberedte", lambda: som_prod("fortryd", siger="tillægget kan fortrydes"))
    ud = som_prod("udgiv", *ja, siger="OK udgiv: tillægget er udgivet")
    kraev("ikke sammenlignet" in ud, ud)
    som_prod("efter", siger="OK efter")
    som_prod("fortryd", *ja, siger="OK fortryd")
    print("  prod-vejen: flag, sikkerhedskopi, kopiprøve og tidsgrænse stopper; ellers udgivet og fortrudt med andre id'er")


def main() -> int:
    # Fixturen har to redaktører; scriptet kræver én, som i prod, og siger fra ellers.
    subprocess.run(["createdb", "-T", f"{PRAEFIKS}_grund", KOPI], env=E, check=True)
    ee.liste_til_plan()
    OPSAET["stamtavle"]["udgave"] = psql(f"SELECT udgave FROM public.source WHERE id={STAMTAVLE}")
    fil("liste.json").write_text(json.dumps(OPSAET))
    t0 = time.monotonic()
    kald("status", kode=1, siger="LISTE_REDAKTOER")
    subprocess.run(["dropdb", KOPI], env=E, check=True)
    psql(f"UPDATE public.profiles SET rolle='medlem' WHERE rolle='redaktion' AND id<>'{tp.AKTOER}'", f"{PRAEFIKS}_grund")
    subprocess.run(["createdb", "-T", f"{PRAEFIKS}_grund", KOPI], env=E, check=True)
    fil(f"kopi-{KOPI}/tilstand.json").unlink()
    start = kopien()
    udgivelse(fil(f"kopi-{KOPI}"))
    rest = set(forskel(start, aftryk()))
    kraev(rest == BLIVER, f"efter fortryd er andet end ventet anderledes end før listen: for meget {sorted(rest - BLIVER)}, for lidt {sorted(BLIVER - rest)}")
    print(f"  efter fortryd er {len(rest)} tabeller stadig anderledes end før listen (kilde, mærke, profiler, listens private tekst og forslag, bogføring)")
    # Samme navn, en anden base: mappen hører ikke til den.
    subprocess.run(["dropdb", KOPI], env=E, check=True)
    subprocess.run(["createdb", "-T", f"{PRAEFIKS}_grund", KOPI], env=E, check=True)
    kald("kilde", "--skriv", kode=1, siger="LISTE_FORKERT_BASE")
    proev_prod()
    tp.BASE = ee.BASE = KOPI
    tp.psql.__defaults__ = (KOPI,)
    fil(f"kopi-{KOPI}").rename(fil("kopi-gammel"))
    anden_liste()
    aabne = [str(f.relative_to(fil(""))) for m in (f"kopi-{KOPI}", "kopi-gammel", "prod") for f in fil(m).rglob("*") if f.stat().st_mode & 0o077]
    kraev(not aabne, f"andre kan læse {aabne}")
    print(f"  tid: {time.monotonic() - t0:.0f} s")
    return 0


if __name__ == "__main__":
    sys.exit(main())
