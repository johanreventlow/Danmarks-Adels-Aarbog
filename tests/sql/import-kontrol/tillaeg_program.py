#!/usr/bin/env python3
"""Prøverne til tests/sql/test-tillaeg-program.sh (#883 opgave 11a). Hver prøve får en frisk kopi af en base med et opdigtet tillæg og kører det rigtige
program, som projektejeren gør det: tillaeg_forslag.sql → build_import_manifest.py --tillaeg → apply_reimport.R --tillaeg. Kun lokale, disponible baser."""
from __future__ import annotations

import collections
import hashlib
import json
import os
import re
import signal
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

ROD = Path(__file__).resolve().parents[3]
S = ROD / ".claude/skills/daa-extract/scripts"
sys.path[:0] = [str(S), str(Path(__file__).resolve().parent)]
import build_import_manifest as bim  # noqa: E402
import tillaeg_pakke  # noqa: E402
from tillaeg_proxy import Proxy  # noqa: E402

PRAEFIKS, TMP = sys.argv[1], Path(sys.argv[2])
VAERT, PORT = os.environ.get("PGHOST", ""), os.environ.get("PGPORT", "") or "5432"
if not VAERT:
    VAERT = subprocess.run(["psql", "-X", "-At", "-d", "postgres", "-c", "SELECT split_part(current_setting('unix_socket_directories'),',',1)"], capture_output=True, text=True, check=True).stdout.strip()
SOCKET = VAERT.startswith("/")
AKTOER = "11000000-0000-0000-0000-00000000ca03"
NAVN = "Ottilia Opdigtsen"
BASE = f"{PRAEFIKS}_p"
# Navne og titler fra tillægget med nye personer.
NYES_ORD = ("tjalfine|kvasthøj|snorrebald|pilfinger|vimmeline|grumbert|bjarkolf|mosegærde|tangmose|oldenvæld|skumringsfoged|fyrpasser|strandvang"
            "|marts 1953|juli 1983|oktober 1986|februar 2019|august 1981|juni 2014|maj 2017|1953-03-17|1983-07-21|1986-10-09|2019-02-28|1981-08-23|2014-06-11|2017-05-05")
E = os.environ | {"PGHOST": VAERT, "PGPORT": PORT}
if E.get("TILLAEG_FEJLFORM"):   # serverens fejl i RPostgres 1.5.0's form, se filen
    E["R_PROFILE_USER"] = str(ROD / "tests/sql/import-kontrol/rpostgres-150.R")


def kraev(ok, tekst):
    if not ok:
        raise AssertionError(tekst)


def psql(sql, base=BASE, **valg):
    r = subprocess.run(["psql", "-X", "-q", "-At", "-v", "ON_ERROR_STOP=1", "-d", base, "-c", sql], env=E, capture_output=True, text=True, **valg)
    kraev(r.returncode == 0, f"psql: {r.stderr[-400:]}")
    return r.stdout.strip()


def uden_id(ud):
    """Udskriften uden de tilfældige navne: prøvens egen mappe, uuid'er og summer. De kan rumme hvilke cifre som helst, også dem, der ledes efter."""
    return re.sub(rf"{re.escape(str(TMP))}/\S*|[0-9a-f]{{8}}(-[0-9a-f]{{4}}){{3}}-[0-9a-f]{{12}}|[0-9a-f]{{64}}", "<id>", ud)


class Proeve:
    """Én base med ét tillæg og de filer, programmet får."""

    def __init__(self, slags="lille"):
        subprocess.run(["dropdb", "--if-exists", BASE], env=E, check=True, capture_output=True)
        subprocess.run(["createdb", "-T", f"{PRAEFIKS}_{slags}", BASE], env=E, check=True)
        self.mappe = Path(tempfile.mkdtemp(prefix="p", dir=TMP))
        self.imp, ark = psql("SELECT import_id||' '||ark::text FROM public.program_proeve").split(" ", 1)
        self.ark = json.loads(ark)
        (self.mappe / "ark.json").write_text(ark)
        (self.mappe / "maal.json").write_text(subprocess.run(["psql", "-X", "-At", "-d", BASE, "-f", str(S / "maal.sql")], env=E, capture_output=True, text=True, check=True).stdout)
        self.nr = 0

    def pakke(self, formaal="udgiv", ret=None, virkning=None):
        """Pakkens sti. `ret` ændrer pakken og dens manifester, før de får deres summer igen."""
        self.nr += 1
        forslag = subprocess.run(["psql", "-X", "-q", "-At", "-v", "ON_ERROR_STOP=1", "-v", f"import_id={self.imp}", "-v", "maal=" + json.dumps(self.ark["maal"]),
                                  "-d", BASE, "-f", str(S / "tillaeg_forslag.sql")], env=E, capture_output=True, text=True, check=True).stdout
        (self.mappe / f"forslag-{self.nr}.json").write_text(forslag)
        ud = self.mappe / f"pakke-{self.nr}"
        # Et ark med godser og embeder (7b L3) kræver sin sum.
        ark_sum = ["--ark-sha256", hashlib.sha256((self.mappe / "ark.json").read_bytes()).hexdigest()] if self.ark.get("forhold") else []
        r = subprocess.run([sys.executable, str(S / "build_import_manifest.py"), *ark_sum, "--tillaeg", str(self.mappe / "ark.json"), "--forslag", str(self.mappe / f"forslag-{self.nr}.json"),
                            "--ud-mappe", str(ud), *(["--fortryd"] if formaal == "fortryd" else []),
                            *(["--virkning", str(virkning)] if virkning else [])], capture_output=True, text=True)
        kraev(r.returncode == 0, f"build_import_manifest.py: {r.stdout}{r.stderr}")
        sti = ud / "pakke.json"
        if ret:
            pakke = json.loads(sti.read_text())
            manifester = [json.loads((ud / m["sti"]).read_text()) for m in pakke["manifester"]]
            ret(pakke, manifester)
            for m, r in zip(manifester, pakke["manifester"]):
                m.pop("manifest_content_sha256")
                m["manifest_content_sha256"] = bim._sha(m)
                (ud / r["sti"]).write_text(bim.artifact_tekst(m))
                r["sha256"] = hashlib.sha256((ud / r["sti"]).read_bytes()).hexdigest()
            sti.write_text(json.dumps(pakke))
        return sti

    def autoriser(self, sti, preview=None, miljoe=None):
        """Den endelige pakke: hver autorisation udstedes i sin egen transaktion, før tillægget begynder."""
        pakke = json.loads(sti.read_text())
        args = [x for m in pakke["manifester"] for x in (str(sti.parent / m["sti"]), m["preview_sha256"] or preview)]
        r = subprocess.run(["Rscript", "--no-environ", str(ROD / "tests/sql/import-kontrol/tillaeg_autoriser.R"), *args], capture_output=True, text=True,
                           env=E | {"PGDATABASE": BASE, "DAA_REIMPORT_ACTOR_ID": AKTOER} | (miljoe or {}))
        kraev(r.returncode == 0, f"tillaeg_autoriser.R: {r.stderr[-400:]}")
        klar = sti.with_name("klar.json")
        klar.write_text(bim.artifact_tekst(tillaeg_pakke.med_autorisationer(pakke, json.loads(r.stdout), preview)))
        return klar

    def start(self, sti, *flag, vaert=None, miljoe=None, lokal=SOCKET, maal=None, stderr=subprocess.STDOUT):
        sha = hashlib.sha256(sti.read_bytes()).hexdigest()
        return subprocess.Popen(["Rscript", "--no-environ", str(S / "apply_reimport.R"), "--tillaeg", str(sti), "--pakke-sha256", sha, "--forventet-maal", str(maal or self.mappe / "maal.json"),
                                 *(["--lokal-kopi"] if lokal else []), *flag], stdout=subprocess.PIPE, stderr=stderr, text=True,
                                env=E | {"PGDATABASE": BASE, "PGHOST": vaert or VAERT, "DAA_REIMPORT_ACTOR_ID": AKTOER} | (miljoe or {}))

    def koer(self, sti, *flag, **valg):
        p = self.start(sti, *flag, **valg)
        ud = p.communicate(timeout=400)[0]
        kraev(not re.search("ottilia|opdigtsen|penselpasser|1712|" + NYES_ORD, uden_id(ud), re.I), f"udskriften rummer navne eller bogens ord: {ud}")
        kraev(not re.search(r"^(Error|Fejl|Warning|WARNING|NOTICE|Execution halted|Calls:)", ud, re.M), f"R eller serveren skriver selv: {ud}")
        return p.returncode, ud

    def proxy(self, regler=(), forsinkelse=0.0):
        mappe = tempfile.mkdtemp(prefix="s", dir=os.environ.get("TILLAEG_SOCKET_MAPPE", "/tmp"))
        return Proxy(Path(mappe), VAERT, PORT, BASE, forsinkelse=forsinkelse, regler=list(regler))

    def status(self):
        return json.loads(psql(f"SELECT set_config('request.jwt.claim.sub','{AKTOER}',false) \\g /dev/null\nSELECT public.red_tillaeg_status('{self.imp}')".replace("\\g /dev/null\n", ";")).splitlines()[-1])


def redaktoer(kald):
    """Ét kald som redaktøren, ad den vej, som siden selv bruger."""
    return psql(f"SELECT set_config('request.jwt.claim.sub','{AKTOER}',false);SET ROLE authenticated;SELECT {kald}").splitlines()[-1]


def fortryd(p):
    """Hele fortrydelsen: prøvekørsel, sum, udstedte autorisationer og skrivning."""
    kode, ud = p.koer(p.pakke("fortryd"), "--dry-run", "--fortryd")
    kraev(kode == 0, ud)
    kode, ud = p.koer(p.autoriser(p.pakke("fortryd"), json_svar(ud)["fortryd_preview_sha256"]), "--apply", "--fortryd")
    kraev(kode == 0 and p.status()["status"] == "fortrudt", ud)


def aftryk() -> dict:
    """Alle rækker i alle tabeller som ét tal pr. tabel. Autorisationerne holdes for sig: de udstedes i deres egne transaktioner."""
    tabeller = psql("SELECT n.nspname||'.'||quote_ident(c.relname) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname IN ('public','private') AND c.relkind='r' ORDER BY 1").splitlines()
    svar = psql(" UNION ALL ".join(f"SELECT '{t}|'||count(*)||'|'||coalesce(sum(hashtextextended(x::text,0)),0) FROM {t} x" for t in tabeller if "reimport_authorization" not in t))
    return dict(l.split("|", 1) for l in svar.splitlines())


def taellere() -> dict:
    return dict(l.split("|") for l in psql("SELECT schemaname||'.'||sequencename||'|'||coalesce(last_value,0) FROM pg_sequences").splitlines())


def forskel(a, b):
    return sorted(k for k in a.keys() | b.keys() if a.get(k) != b.get(k))


def json_svar(ud):
    return json.loads(ud[ud.index("{"):])


# --- prøverne ---------------------------------------------------------------------------------------------------------

def proeve_hele_turen():
    """Prøvekørsel (intet gemt), udgivelse, samme pakke igen, fortrydelsens prøvekørsel og fortrydelse; til sidst er alle læsernes rækker som før."""
    p = Proeve()
    foer, tael, udstedt = aftryk(), taellere(), psql("SELECT count(*) FROM private.reimport_authorization")
    kode, ud = p.koer(p.pakke(), "--dry-run")
    kraev(kode == 0 and json_svar(ud)["status"] == "prøvet", ud)
    kraev(forskel(foer, aftryk()) == [], f"prøvekørslen har skrevet: {forskel(foer, aftryk())}")
    kraev(psql("SELECT count(*) FROM private.reimport_authorization") == udstedt, "prøvekørslen har efterladt en autorisation")
    print("  prøvekørslen har kun brugt løbenumre i:", ", ".join(forskel(tael, taellere())))
    klar = p.autoriser(p.pakke())
    kode, ud = p.koer(klar, "--apply")
    svar = json_svar(ud)
    kraev(kode == 0 and svar["status"] == "publiceret" and svar["taelling"]["anon"]["nulevende"] == {} and svar["taelling"]["medlem"]["andre"]["fakta"] == 7, ud)
    s = p.status()
    kraev(s["status"] == "publiceret" and s["ark_sha256"] == json.loads(klar.read_text())["ark_sha256"], s)
    kode, ud = p.koer(klar, "--apply")
    kraev(kode == 1 and "STOP TILLAEG_ALLEREDE_SKREVET" in ud and "FORSØG 2" not in ud, ud)
    midt = aftryk()
    kode, ud = p.koer(p.pakke("fortryd"), "--dry-run", "--fortryd")
    kraev(kode == 0 and forskel(midt, aftryk()) == [], ud)
    klar = p.autoriser(p.pakke("fortryd"), json_svar(ud)["fortryd_preview_sha256"])
    kode, ud = p.koer(klar, "--apply", "--fortryd")
    kraev(kode == 0 and json_svar(ud)["status"] == "fortrudt", ud)
    kraev(p.status()["status"] == "fortrudt", p.status())
    rest = [t for t in forskel(foer, aftryk()) if t.startswith("public.") and t not in ("public.change_set", "public.change_event")]
    kraev(rest == [], f"fortrydelsen efterlader ændringer i {rest}")


def proeve_som_authenticated():
    """Hele turen som rollen authenticated, der ikke er superbruger og er underlagt læsereglerne; programmets rolle kommer tilbage efter hver tælling.
    Autorisationer kan kun basens ejer udstede, så de og fortrydelsens prøvekørsel, der udsteder sine egne, kører som før."""
    p, m = Proeve(), {"PGOPTIONS": "-c role=authenticated"}
    klar = p.autoriser(p.pakke())
    with p.proxy() as x:
        kode, ud = p.koer(klar, "--apply", vaert=str(x.mappe), miljoe=m, lokal=False)
        kraev(kode == 0 and json_svar(ud)["status"] == "publiceret", ud)
        tilbage = [s for s in x.saetninger() if re.match(r"SELECT set_config\('role'", s)]
        kraev([re.match(r"SELECT set_config\('role','(\w+)'", s).group(1) for s in tilbage] == ["anon", "authenticated", "authenticated", "authenticated"] * 2, tilbage)
    kode, ud = p.koer(p.pakke("fortryd"), "--dry-run", "--fortryd")
    kraev(kode == 0, ud)
    klar = p.autoriser(p.pakke("fortryd"), json_svar(ud)["fortryd_preview_sha256"])
    kode, ud = p.koer(klar, "--apply", "--fortryd", miljoe=m, lokal=False)
    kraev(kode == 0 and p.status()["status"] == "fortrudt", ud)


def proeve_nyligt_doed():
    """#909: en person, der er død for nylig, er skjult for gæster uden at være nulevende. Tillægget skal kunne udgives, og hun må ikke tælle med i det, de
    ser mere af. Gør tillæggets egen dødsdato derimod en skjult person synlig, skal det stoppe: det har ingen sagt ja til."""
    def dato(p, person, art, fra, til):
        psql(f"SELECT set_config('request.jwt.claim.sub','{AKTOER}',false);"
             f"SELECT public.red_upsert_fakta('person',{person},'{art}',NULL,(now()-interval '{fra} years')::date,(now()-interval '{til} years')::date,NULL,'for nylig','Opdigtet')")
        psql("UPDATE public.program_proeve SET ark=ark||jsonb_build_object('tilstand',private.tillaeg_tilstand(ark->'maal',import_id))")
        p.ark = json.loads(psql("SELECT ark FROM public.program_proeve"))
        (p.mappe / "ark.json").write_text(json.dumps(p.ark))
    p = Proeve()
    # Begravet for tre år siden: P1, der får sine egne oplysninger, en vielse og en skilsmisse, og P5, der kun får en vielse.
    dato(p, -98001, "begravelse", 3, 3)
    dato(p, -98005, "begravelse", 3, 3)
    ses = "SET ROLE anon; SELECT (SELECT count(*) FROM person WHERE id IN (-98001,-98005))||','||(SELECT count(*) FROM fact WHERE (subjekt_type='person' AND subjekt_id IN (-98001,-98005)) OR (subjekt_type='family' AND subjekt_id IN (-98021,-98023)))"
    kraev(psql(ses) == "0,0", "de nyligt døde er ikke skjult i forvejen")
    kode, ud = p.koer(p.autoriser(p.pakke()), "--apply")
    svar = json_svar(ud) if kode == 0 else {}
    kraev(kode == 0 and svar["status"] == "publiceret" and all(svar["taelling"][l]["nulevende"] == {} and svar["taelling"][l]["andre"]["fakta"] == 1 for l in ("anon", "medlem")), ud)
    kraev(psql(ses) == "0,0", "gæsten ser noget om en nyligt død")
    kraev(psql("SELECT count(*) FROM public.fact WHERE subjekt_type='person' AND subjekt_id=-98001 AND faktatype='titel'") == "1", "titlen er ikke skrevet")
    fortryd(p)
    kraev(psql(ses) == "0,0", "gæsten ser noget om en nyligt død efter fortrydelsen")
    # Født for 90 år siden uden kendt dødsår: skjult. Listens gamle dødsår ville gøre personen synlig.
    p = Proeve()
    dato(p, -98001, "fødsel", 90, 90)
    foer = aftryk()
    kraev(psql("SET ROLE anon; SELECT count(*) FROM person WHERE id=-98001") == "0", "personen er ikke skjult i forvejen")
    kode, ud = p.koer(p.pakke(), "--dry-run")
    kraev(kode == 1 and "STOP TILLAEG_VAEKST" in ud and "anon person bliver synlig: -98001" in ud and "medlem person bliver synlig: -98001" in ud, ud)
    kraev(forskel(foer, aftryk()) == [], f"stoppet har skrevet: {forskel(foer, aftryk())}")


def proeve_forbindelse_afbrudt():
    """Serverens proces dræbes før U1, mellem U1 og U2 og før COMMIT; efter COMMIT forsvinder svaret. Status læses rigtigt i alle tilfælde,
    også når serveren først får COMMIT, efter at programmet har mistet forbindelsen: så skal opslaget vente på den gamle transaktion."""
    for sted, regel, udfald in (
            ("før U1", {"naar": "red_apply_reimport_tillaeg", "handling": "draeb_foer"}, "intet"),
            ("mellem U1 og U2", {"naar": "red_import_skrevet", "handling": "draeb_foer"}, "intet"),
            ("før COMMIT", {"naar": "^COMMIT$", "handling": "draeb_foer"}, "intet"),
            ("efter COMMIT", {"naar": "^COMMIT$", "handling": "tab_svar"}, "udført"),
            ("COMMIT når sent frem", {"naar": "^COMMIT$", "handling": "sent", "sek": 6}, "udført"),
            ("i låsekaldet", {"naar": "red_tillaeg_laas", "handling": "tab_svar"}, "intet")):
        p = Proeve()
        klar, foer = p.autoriser(p.pakke()), aftryk()
        with p.proxy([regel]) as x:
            kode, ud = p.koer(klar, "--apply", vaert=str(x.mappe))
            kraev(x.forbindelser == 2 and "red_tillaeg_status" in x.saetninger()[-1], f"{sted}: {x.saetninger()[-3:]}")
            sidste = max(l["forbindelse"] for l in x.log if "red_tillaeg_laas" in l["sql"])
            kraev(sidste == 1, f"{sted}: nyt forsøg efter et brud")
        if udfald == "udført":
            kraev(kode == 0 and "AFBRUDT: forbindelsen røg, men basen har gemt alt" in ud and json_svar(ud)["status"] == "publiceret" and p.status()["status"] == "publiceret", f"{sted}: {ud}")
        else:
            kraev(kode == 1 and "STOP TILLAEG_FORBINDELSE_AFBRUDT: intet er skrevet" in ud, f"{sted}: {ud}")
            kraev(forskel(foer, aftryk()) == [], f"{sted}: {forskel(foer, aftryk())}")
            kode, ud = p.koer(klar, "--apply")
            kraev(kode == 0 and p.status()["status"] == "publiceret", f"{sted}, samme pakke igen: {ud}")
        print(f"  {sted}: {udfald}")
    p = Proeve()
    klar = p.autoriser(p.pakke())
    with p.proxy([{"naar": "^COMMIT$", "handling": "luk_doeren"}]) as x:
        kode, ud = p.koer(klar, "--apply", vaert=str(x.mappe))
    kraev(kode == 1 and "STOP TILLAEG_STATUS_UKENDT" in ud and "intet er skrevet" not in ud, ud)
    # Fortrydelsen: brydes den før COMMIT, er importen stadig udgivet, og det beviser, at intet blev skrevet. Forsvinder kun svaret, er den fortrudt.
    p = Proeve()
    kode, ud = p.koer(p.autoriser(p.pakke()), "--apply")
    kraev(kode == 0, ud)
    kode, ud = p.koer(p.pakke("fortryd"), "--dry-run", "--fortryd")
    klar, foer = p.autoriser(p.pakke("fortryd"), json_svar(ud)["fortryd_preview_sha256"]), aftryk()
    for handling, svar in (("draeb_foer", (1, "publiceret")), ("tab_svar", (0, "fortrudt"))):
        with p.proxy([{"naar": "^COMMIT$", "handling": handling}]) as x:
            kode, ud = p.koer(klar, "--apply", "--fortryd", vaert=str(x.mappe))
        kraev((kode, p.status()["status"]) == svar, f"{handling}: {ud}")
        if kode:
            kraev("STOP TILLAEG_FORBINDELSE_AFBRUDT: intet er skrevet" in ud and forskel(foer, aftryk()) == [], ud)
        print(f"  fortrydelse, {handling}: {svar[1]}")


def proeve_tidsgraense():
    """Programmet sover mellem to kald ud over en kort grænse: serveren afbryder, låsene er væk, mens programmet stadig sover, og intet er skrevet."""
    p = Proeve()
    klar, foer = p.autoriser(p.pakke()), aftryk()
    regler = [{"naar": "transaction_timeout", "handling": "ret", "fra": "transaction_timeout=360000", "til": "transaction_timeout=3000"},
              {"naar": "red_import_skrevet", "handling": "sov", "sek": 12}]
    with p.proxy(regler) as x:
        prog = p.start(klar, "--apply", vaert=str(x.mappe))
        frist = time.monotonic() + 60
        while not any("red_import_skrevet" in s for s in x.saetninger()):
            kraev(time.monotonic() < frist and prog.poll() is None, "programmet nåede aldrig til trin »skrevet«")
            time.sleep(0.05)
        # Programmet sover nu. Serveren skal selv slippe alt.
        while psql("SELECT count(*) FROM pg_locks WHERE locktype='advisory' AND database=(SELECT oid FROM pg_database WHERE datname=current_database())") != "0":
            kraev(time.monotonic() < x.log[-1]["tid"] + 8, "låsene er der stadig efter grænsen")
            time.sleep(0.1)
        kraev(prog.poll() is None, "programmet var færdigt, før låsene var væk")
        ud = prog.communicate(timeout=120)[0]
    kraev(prog.returncode == 1 and "STOP TILLAEG_TIDSGRAENSE: intet er skrevet: SQLSTATE 25P04" in ud, ud)
    kraev(forskel(foer, aftryk()) == [], forskel(foer, aftryk()))


def proeve_koordinater():
    """Skrivningen mærker de gemte koordinater som forældede, og så regner læserne dem forfra i hvert kald. Programmet lader basen bygge dem om, før det tæller
    anden gang. Mærket ses kun inde fra transaktionen, så kontrollen sættes ind i det første kald efter tællingen, som selv kun læser."""
    kontrol = "DO $k$ BEGIN PERFORM 1/(CASE WHEN EXISTS (SELECT 1 FROM private.koordinat_foraeldet) THEN 0 ELSE 1 END); END $k$; "
    kald = "SELECT public.red_tillaeg_afslut("
    se = {"naar": r"red_tillaeg_afslut\(", "handling": "ret", "fra": kald, "til": kontrol + kald}
    byg = "SET CONSTRAINTS private.koordinat_ved_commit IMMEDIATE;"
    ens = ("SELECT (SELECT count(*) FROM private.koordinat_foraeldet)||'|'||(SELECT count(*) FROM private.person_kilde_koordinat)||'|'||(SELECT count(*) FROM ("
           "(SELECT to_jsonb(k) FROM private.person_kilde_koordinat k EXCEPT ALL SELECT to_jsonb(b) FROM private.person_kilde_koordinat_beregn() b) UNION ALL "
           "(SELECT to_jsonb(b) FROM private.person_kilde_koordinat_beregn() b EXCEPT ALL SELECT to_jsonb(k) FROM private.person_kilde_koordinat k)) f)")
    p = Proeve()
    klar, foer = p.autoriser(p.pakke()), aftryk()
    # Uden ombygningen står mærket der endnu; ellers viste den næste kørsel ingenting.
    with p.proxy([{"naar": "koordinat_ved_commit", "handling": "ret", "fra": byg, "til": ""}, se]) as x:
        kode, ud = p.koer(klar, "--apply", vaert=str(x.mappe))
    kraev(kode == 1 and "SQLSTATE 22012" in ud and forskel(foer, aftryk()) == [], ud)
    with p.proxy([dict(se)]) as x:
        kode, ud = p.koer(klar, "--apply", vaert=str(x.mappe))
        s = x.saetninger()
    kraev(kode == 0 and p.status()["status"] == "publiceret", ud)
    i = next(i for i, q in enumerate(s) if "koordinat_ved_commit" in q)
    kraev([sum(bool(re.match(r"SELECT set_config\('role','(anon|authenticated)'", q)) for q in d) for d in (s[:i], s[i:])] == [2, 2], "ombygningen ligger ikke mellem de to tællinger")
    maerker, gemte, forskellige = psql(ens).split("|")
    kraev((maerker, forskellige) == ("0", "0") and int(gemte) > 0, f"efter COMMIT: {maerker} mærker, {gemte} gemte koordinater, {forskellige} forskellige")
    print(f"  {gemte} gemte koordinater er dem, der regnes forfra")
    fortryd(p)
    kraev(psql(ens).split("|")[::2] == ["0", "0"], "koordinaterne efter fortrydelsen")


class Holder:
    """En anden forbindelse, der holder en lås, til den slippes."""

    def __init__(self, sql):
        self.p = subprocess.Popen(["psql", "-X", "-q", "-At", "-v", "ON_ERROR_STOP=1", "-d", BASE], env=E, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        self.p.stdin.write(f"BEGIN;\n{sql};\nSELECT 'holder';\n")
        self.p.stdin.flush()
        while self.p.stdout.readline().strip() != "holder":
            kraev(self.p.poll() is None, "holderen fik ikke sin lås")

    def slip(self):
        if self.p.poll() is None:
            self.p.communicate("ROLLBACK;\n", timeout=20)

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.slip()


def proeve_laas_nye_forsoeg():
    """change_set holdes i to forsøg, og det tredje lykkes med præcis ét tillæg. Holdes den hele vejen, stopper programmet uden at have skrevet."""
    p = Proeve()
    klar, foer = p.autoriser(p.pakke()), aftryk()
    with p.proxy() as x, Holder("LOCK TABLE public.change_set IN ROW EXCLUSIVE MODE") as h:
        kode, ud = p.koer(klar, "--apply", vaert=str(x.mappe))
        kraev(kode == 1 and "STOP TILLAEG_LAAS_OPTAGET: P7" in ud and ud.count("OPTAGET P7: intet er skrevet") == 3 and "FORSØG 4" not in ud, ud)
        laas = [l for l in x.log if "red_tillaeg_laas" in l["sql"]]
        kraev(len(laas) == 3 and all(a["svar"] - a["tid"] < 1 for a in laas) and all(5 <= b["tid"] - a["tid"] < 9 for a, b in zip(laas, laas[1:])), laas)
        kraev(sum("transaction_timeout=360000" in s for s in x.saetninger()) == 3, "tidsgrænsen sættes ikke i hvert forsøg")
        kraev(forskel(foer, aftryk()) == [], forskel(foer, aftryk()))
        with p.proxy() as y:
            prog = p.start(klar, "--apply", vaert=str(y.mappe))
            while sum("red_tillaeg_laas" in l["sql"] and bool(l["svar"]) for l in y.log) < 2:
                kraev(prog.poll() is None, "programmet stoppede før andet forsøg")
                time.sleep(0.02)
            h.slip()
            ud = prog.communicate(timeout=120)[0]
    kraev(prog.returncode == 0 and "FORSØG 3 af 3" in ud and json_svar(ud)["forsoeg"] == 3, ud)
    kraev(p.status()["status"] == "publiceret" and psql(f"SELECT count(*) FROM private.creation_import_godkendelse WHERE import_id='{p.imp}'") == "1", p.status())


def proeve_grundlag_aendret():
    """Ændres et faktum i målet, siden arket blev lavet, stopper låsekaldet med navnet på delen, og der prøves ikke igen."""
    p = Proeve()
    klar = p.autoriser(p.pakke())
    psql("SET session_replication_role=replica; UPDATE public.assertion SET vaerdi_tekst='Kvastfletter' WHERE target_type='fact' AND target_id=-98011")
    kode, ud = p.koer(klar, "--apply")
    kraev(kode == 1 and re.search(r"STOP TILLAEG_GRUNDLAG_AENDRET: assertion", ud) and "FORSØG 2" not in ud and "OPTAGET" not in ud, ud)


def proeve_profiler_foerst():
    """To manifester med hver sin profil. Holder en anden den andens importlås (P0) eller skrivelås (P4), stopper programmet straks. Før låsekaldet tager
    det ingen lås: hverken i sin egen log eller i serverens."""
    p = Proeve()
    # Trinene faktum og vielse kører på importens anden profil.
    p.ark["profiler"] = {"standard": "pp-lille-a", "faktum": "pp-lille-b", "vielse": "pp-lille-b"}
    (p.mappe / "ark.json").write_text(json.dumps(p.ark))
    klar = p.autoriser(p.pakke())
    kraev(sorted({json.loads((klar.parent / m["sti"]).read_text())["source"]["profile_id"] for m in json.loads(klar.read_text())["manifester"]}) == ["pp-lille-a", "pp-lille-b"], "pakken har kun én profil")
    foer = aftryk()
    for noegle, detalje in (("daa-reimport", "P0"), ("daa-reimport-writer", "P4")):
        regel = {"naar": "red_tillaeg_laas", "handling": "sql", "sql": "SELECT coalesce(string_agg(DISTINCT locktype||':'||mode,','),'') FROM pg_locks WHERE pid={pid} AND locktype<>'virtualxid'"}
        with p.proxy([regel]) as x, Holder(f"SELECT pg_advisory_xact_lock(hashtextextended('{noegle}:990061:pp-lille-b',0))"):
            prog = p.start(klar, "--apply", vaert=str(x.mappe))
            while not any("red_tillaeg_laas" in l["sql"] and l["svar"] for l in x.log):
                kraev(prog.poll() is None, prog.stdout.read() if prog.poll() is not None else "")
                time.sleep(0.02)
            l = next(l for l in x.log if "red_tillaeg_laas" in l["sql"])
            # P0 må vente kort på en anden import; fra P1 og frem stopper låsekaldet med det samme.
            kraev(l["svar"] - l["tid"] < (8 if detalje == "P0" else 1), f"{detalje}: låsekaldet ventede {l['svar'] - l['tid']:.1f} s")
            kraev(x.svar == [""], f"{detalje}: programmet holdt låse før låsekaldet: {x.svar} {x.fejl}")
            prog.terminate()
            prog.wait()
            time.sleep(0.3)
            foerste = [s for l in x.log for s in [l["sql"]] if l["forbindelse"] == 1]
            foerste = foerste[:next(i for i, s in enumerate(foerste) if "red_tillaeg_laas" in s)]
            kraev(not any(re.search(r"red_|advisory|LOCK|FOR (UPDATE|SHARE)|INSERT|UPDATE", s) for s in foerste), foerste)
        with Holder(f"SELECT pg_advisory_xact_lock(hashtextextended('{noegle}:990061:pp-lille-b',0))"):
            kode, ud = p.koer(klar, "--apply")
            kraev(kode == 1 and f"STOP TILLAEG_LAAS_OPTAGET: {detalje}: SQLSTATE 55P03" in ud, ud)
    kraev(forskel(foer, aftryk()) == [], forskel(foer, aftryk()))
    kode, ud = p.koer(klar, "--apply")
    kraev(kode == 0 and p.status()["status"] == "publiceret", ud)


def proeve_vaekst_nulevende():
    """En læseregel eller en læser, der ved en fejl viser noget om nulevende til gæsten eller medlemmet: programmet stopper, før det gemmer. Af tillæggets nye
    rækker handler to fakta om nulevende, men fire henvisninger: en henvisning kræver hele familien, og et barn, ingen ved, om lever, tæller som nulevende."""
    laes = "CREATE POLICY proeve_laek ON public.{} FOR SELECT TO {} USING (true)"
    # Læseren giver en række pr. vielse, også for familier, den burde tie om: de to, hvor et barn lever eller måske gør, og den, hvor en partner lever.
    kilder = """CREATE OR REPLACE FUNCTION public.public_family_sources(p_family_ids bigint[]) RETURNS TABLE(family_id bigint,slags text,counterpart_person_id bigint,
        source_record_ref uuid,source_label text,record_label text,citation_label text) LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
        SELECT f.subjekt_id,'aegteskab',NULL::bigint,NULL::uuid,'','','' FROM public.fact f WHERE f.subjekt_type='family' AND f.faktatype='vielse' AND f.subjekt_id=ANY(p_family_ids) $$"""
    for laeser, sql, fund in (("anon", laes.format("fact", "anon"), "fakta: 2"), ("medlem", laes.format("fact", "authenticated"), "fakta: 2"),
                              ("anon", laes.format("citation", "anon"), "citationer: 4"), ("anon", kilder, "familie_kilder: 3")):
        p = Proeve()
        klar, foer = p.autoriser(p.pakke()), aftryk()
        psql(sql)
        kode, ud = p.koer(klar, "--apply")
        kraev(kode == 1 and re.search(rf"STOP TILLAEG_VAEKST: .*{laeser} nulevende {fund}, ventet 0", ud), ud)
        kraev("arket" in ud and "forslag" in ud, f"udskriften siger ikke, hvad man gør: {ud}")
        kraev(forskel(foer, aftryk()) == [], forskel(foer, aftryk()))


def proeve_familiebinding():
    """Vielse og skilsmisse på en familie, grundlaget selv har skrevet, med grundlagets egen binding som bevis: prøvekørsel, udgivelse og fortrydelse. Forslagene er
    grundlagets (`grund`) eller tillæggets egne af en ny bogtekst (`grundny`)."""
    for slags, fakta in (("grund", 3), ("grundny", 2)):
        p = Proeve(slags)
        bevis = [v["bevis"] for v in p.ark["vielser"]]
        kraev(len(bevis) == 2 and all(set(b) == {"art", "promotion_id", "persona_id"} and b["art"] == "familiebinding" for b in bevis), bevis)
        foer = aftryk()
        kode, ud = p.koer(p.pakke(), "--dry-run")
        kraev(kode == 0 and forskel(foer, aftryk()) == [], f"{slags}: {ud}")
        # Den anden part er grundlagets og koblet i forvejen: hun er med i godkendelsen og får intet persontrin.
        sti = p.pakke()
        trin = [o["element_id"].split(":")[1] for m in json.loads(sti.read_text())["manifester"] for o in json.loads((sti.parent / m["sti"]).read_text())["operations"]
                if o["element_id"].startswith("tillaeg:")]
        kraev(trin.count("vielse") == 2 and "person" not in trin and len(p.ark["personer"]) == 1, trin)
        klar = p.autoriser(sti)
        kode, ud = p.koer(klar, "--apply")
        kraev(kode == 0 and json_svar(ud)["taelling"]["anon"]["andre"]["fakta"] == fakta and p.status()["status"] == "publiceret", f"{slags}: {ud}")
        familie = p.ark["vielser"][0]["family_id"]
        nye = psql(f"SELECT string_agg(faktatype,',' ORDER BY faktatype) FROM public.fact WHERE subjekt_type='family' AND subjekt_id={familie}")
        kraev(nye == "skilsmisse,vielse", nye)
        # Fortrydelsen skal bygges af det ark, importen er udgivet med, byte for byte.
        ark = p.mappe / "ark.json"
        rigtigt = ark.read_text()
        ark.write_text(rigtigt + "\n")
        try:
            p.pakke("fortryd")
        except AssertionError as fejl:
            kraev("TILLAEG_ARK_FREMMED" in str(fejl), fejl)
        else:
            raise AssertionError("en fortrydelse af et andet ark blev til en pakke")
        ark.write_text(rigtigt)
        kode, ud = p.koer(p.pakke("fortryd"), "--dry-run", "--fortryd")
        kraev(kode == 0, f"{slags}: {ud}")
        kode, ud = p.koer(p.autoriser(p.pakke("fortryd"), json_svar(ud)["fortryd_preview_sha256"]), "--apply", "--fortryd")
        kraev(kode == 0 and p.status()["status"] == "fortrudt", f"{slags}: {ud}")
        rest = [t for t in forskel(foer, aftryk()) if t.startswith("public.") and t not in ("public.change_set", "public.change_event")]
        kraev(rest == [], f"{slags}: fortrydelsen efterlader ændringer i {rest}")
        print(f"  {slags}: prøvet, udgivet og fortrudt")


def proeve_binding_ugyldig():
    """Redaktøren sætter ægteskabet til omstridt, så grundlagets binding ikke længere gælder. En udgivelse, der bruger bindingen, afvises; en fortrydelse går igennem."""
    for efter in (False, True):
        p = Proeve("grund")
        familie, person = p.ark["vielser"][0]["family_id"], p.ark["personer"][0]["person_id"]
        foer, status = aftryk(), p.status()["status"]
        if efter:
            kode, ud = p.koer(p.autoriser(p.pakke()), "--apply")
            kraev(kode == 0, ud)
        gammel = None if efter else p.autoriser(p.pakke())
        redaktoer(f"public.red_set_familie_konfidens({familie},{person},'partner','omstridt')")
        if efter:
            fortryd(p)
            rest = [t for t in forskel(foer, aftryk()) if t.startswith("public.") and t not in ("public.change_set", "public.change_event")]
            kraev(rest == ["public.family_member"], f"fortrydelsen efterlader ændringer i {rest}")
            print("  omstridt efter udgivelsen: fortrudt")
            continue
        try:
            p.pakke()
        except AssertionError as fejl:
            kraev("TILLAEG_VIELSE_FAMILIE" in str(fejl), fejl)
        else:
            raise AssertionError("en vielse med en ugyldig binding blev til en pakke")
        # Basen siger selv nej, også til en pakke, der blev bygget, mens bindingen gjaldt.
        kode, ud = p.koer(gammel, "--apply")
        kraev(kode == 1 and "STOP TILLAEG_GRUNDLAG_AENDRET" in ud and p.status()["status"] == status, ud)
        print("  omstridt før udgivelsen: afvist af pakkebyggeren og af basen")


def proeve_vaekst_familie():
    """Læserne ser en vielse og en skilsmisse, når parret ELLER hele familien må ses. Familien ændres før udgivelsen eller mellem den og fortrydelsen
    (uændret: se `familiebinding`). Programmet stopper selv, hvis læserne ser flere eller færre rækker end ventet, eller noget om nulevende."""
    lever, privat = ("UPDATE public.person SET " + s + "=true WHERE id=" for s in ("levende", "privat"))
    slags = ("fakta", "paastande", "konklusioner", "citationer", "kreds", "slaegt_familier")

    def fjern(f, *parter):
        for x in parter:
            redaktoer(f"public.red_slet_familie_link({f},{x},'partner')")

    # Parret, hele familien, og hvor mange rækker læserne ser om vielsen og skilsmissen tilsammen. Uden parter fører ingen af målets personer til familien.
    barn = ("et barn lever", lambda f, p, b: psql(lever + b[0]), True, False, (2, 2, 2, 0, 3, 3))
    en = ("den ene part er fjernet", lambda f, p, b: fjern(f, p[1]), False, True, (2, 2, 2, 2, 3, 3))
    ingen = (0, 0, 0, 0, 0, 0)
    for foer, (navn, aendr, par, hele, tal) in (
            (True, barn), (True, ("en part er privat", lambda f, p, b: psql(privat + p[1]), False, False, ingen)), (True, en),
            (False, barn), (False, ("en part lever", lambda f, p, b: psql(lever + p[1]), False, False, ingen)), (False, en),
            (False, ("begge parter er fjernet", lambda f, p, b: fjern(f, *p), False, True, (2, 2, 2, 2, 0, 3)))):
        # Uden en familiebinding som bevis når pakken helt til serveren.
        afvises = foer and hele and not par
        p = Proeve("lille" if afvises else "grund")
        familie = -98021 if afvises else p.ark["vielser"][0]["family_id"]
        parter, boern = (psql(f"SELECT person_id FROM public.family_member WHERE family_id={familie} AND rolle='{r}' ORDER BY 1").splitlines() for r in ("partner", "barn"))
        navn += " før udgivelsen" if foer else " efter udgivelsen"
        if not foer:
            kode, ud = p.koer(p.autoriser(p.pakke()), "--apply")
            kraev(kode == 0, f"{navn}: {ud}")
        aendr(familie, parter, boern)
        if foer:   # arket laves af basen, som den er nu
            p.ark["tilstand"] = json.loads(psql(f"SELECT private.tillaeg_tilstand('{json.dumps(p.ark['maal'])}',NULL)"))
            (p.mappe / "ark.json").write_text(json.dumps(p.ark))
        kraev(psql(f"SELECT ARRAY[private.family_par_offentligt({familie}),public.entitet_offentlig('family',{familie})]") == f"{{{'ft'[par]},{'ft'[hele]}}}", navn)
        if afvises:   # serveren kræver begge parter i familien, så en udgivelse når aldrig hertil
            kode, ud = p.koer(p.pakke(), "--dry-run")
            kraev(kode == 1 and "STOP TILLAEG_VIELSE_FAMILIE" in ud, f"{navn}: {ud}")
            print(f"  {navn}: afvist af serveren")
            continue
        for formaal in ("udgiv", "fortryd") if foer else ("fortryd",):
            sti = p.pakke(formaal)
            egne = dict.fromkeys(slags, 0)
            for f in p.ark["fakta"]:
                if psql(f"SELECT public.person_offentlig({f['person_id']})") == "t":
                    for k in slags[:4] if f["udfald"] == "nyt" else ("paastande", "citationer"):
                        egne[k] += 1
            for laeser, v in json.loads(sti.read_text())["forventet_vaekst"].items():
                venter = {k: (1 if formaal == "udgiv" else -1) * (n + egne[k]) for k, n in zip(slags, tal)}
                kraev({k: v["andre"][k] for k in slags} == venter and not any(v["nulevende"].values()), f"{navn}, {formaal}, {laeser}: {v}, ventet {venter}")
            if formaal == "fortryd":
                fortryd(p)
            else:
                kode, ud = p.koer(p.autoriser(sti), "--apply")
                kraev(kode == 0, f"{navn}: {ud}")
        print(f"  {navn}: {'udgivet og ' if foer else ''}fortrudt")


def proeve_tastatur():
    """En afbrydelse fra tastaturet giver altid én linje med en kode. Er basens svar ukendt, må programmet ikke sige, at intet er skrevet."""
    def afbryd(prog, klar_til):
        frist = time.monotonic() + 60
        while not klar_til():
            kraev(time.monotonic() < frist and prog.poll() is None, "programmet nåede aldrig dertil")
            time.sleep(0.05)
        time.sleep(0.5)
        prog.send_signal(signal.SIGINT)
        ud = prog.communicate(timeout=60)[0]
        kraev(prog.returncode == 1 and len(re.findall("^STOP ", ud, re.M)) == 1 and not re.search("Execution halted|^Error|traceback", ud, re.M | re.I), ud)
        return ud
    # Under opslaget efter et brud: COMMIT er gået igennem, men programmet nåede ikke at få det at vide.
    p = Proeve()
    klar = p.autoriser(p.pakke())
    with p.proxy([{"naar": "^COMMIT$", "handling": "tab_svar"}, {"naar": "red_tillaeg_status", "handling": "sov", "sek": 4}]) as x:
        ud = afbryd(p.start(klar, "--apply", vaert=str(x.mappe)), lambda: any("red_tillaeg_status" in s for s in x.saetninger()))
    kraev("STOP TILLAEG_STATUS_UKENDT" in ud and "red_tillaeg_status" in ud and "intet er skrevet" not in ud and p.status()["status"] == "publiceret", ud)
    # I pausen mellem to forsøg er alt rullet tilbage.
    p = Proeve()
    klar, foer = p.autoriser(p.pakke()), aftryk()
    with p.proxy() as x, Holder("LOCK TABLE public.change_set IN ROW EXCLUSIVE MODE"):
        ud = afbryd(p.start(klar, "--apply", vaert=str(x.mappe)), lambda: any("red_tillaeg_laas" in l["sql"] and l["svar"] for l in x.log))
    kraev("STOP TILLAEG_AFBRUDT" in ud and "intet er skrevet" in ud and forskel(foer, aftryk()) == [], ud)


def proeve_samlede_kald():
    """Kaldene følger antallet af manifester og ikke elementerne; 800 oplysninger på 137 personer, uden og med 30 ms pr. tur. En fejl midt i listen melder
    elementets navn, og intet er skrevet."""
    ture = {}
    for slags in ("lille", "stor"):
        p = Proeve(slags)
        sti = p.pakke()
        pakke = json.loads(sti.read_text())
        u1 = len(pakke["manifester"]) - 1
        elementer = sum(len(json.loads((sti.parent / m["sti"]).read_text())["operations"]) for m in pakke["manifester"][:-1])
        for ms in (0, 30) if slags == "stor" else (0,):
            klar = p.autoriser(sti)
            with p.proxy(forsinkelse=ms / 1000) as x:
                kode, ud = p.koer(klar, "--apply" if ms or slags == "lille" else "--dry-run", vaert=str(x.mappe))
            kraev(kode == 0, ud)
            i = next(i for i, l in enumerate(x.log) if "red_tillaeg_laas" in l["sql"])
            sek = x.log[-1]["svar"] - x.log[i]["tid"]
            samlet = sum("red_apply_reimport_tillaeg" in s for s in x.saetninger())
            kraev(samlet == u1, f"{samlet} skrivekald til {u1} manifester")
            ture[slags] = (x.ture, u1)
            pr = collections.Counter()
            for l in x.log[i:]:
                navn = re.search(r"red_\w+", l["sql"])
                pr["tælling" if l["sql"].startswith("WITH") else navn.group(0) if navn else "andet"] += l["svar"] - l["tid"]
            print(f"  VARIGHED {slags}: {elementer} elementer i {u1} + 1 manifester, {ms} ms pr. tur: {sek:.1f} s fra låsekald til {'COMMIT' if ms or slags == 'lille' else 'ROLLBACK'}, "
                  f"{len(x.log)} sætninger, {x.ture} ture; belastning {os.getloadavg()[0]:.1f}")
            print("   ", ", ".join(f"{k} {v:.1f}" for k, v in pr.most_common(5)))
            if ms and os.environ.get("TILLAEG_KRAEV_TID"):
                kraev(sek <= 20, f"{sek:.1f} s er over 20 s")
    # Hvert manifest mere koster det samme, uanset hvor mange elementer det har.
    (a, m), (b, n) = ture["lille"], ture["stor"]
    kraev(n > m and (b - a) % (n - m) == 0 and (b - a) // (n - m) <= 12, f"{ture}")
    kraev(p.status()["status"] == "publiceret", p.status())
    # Serveren skal få elementerne i manifestets orden: godkendelsen før personerne og dem før forslagene. PostgreSQL giver tilfældigvis listen i orden, også
    # uden ORDER BY, så ordet prøves for sig, og en omvendt liste skal standse.
    kraev(all(s.rstrip().endswith("ORDER BY x.nr") for s in x.saetninger() if "red_apply_reimport_tillaeg" in s), "skrivekaldet beder ikke om manifestets orden")
    kraev(u1 == 5, f"1738 elementer står i {u1} manifester og ikke i 5; et manifest må højst have 400")
    p = Proeve()
    klar, foer = p.autoriser(p.pakke()), aftryk()
    with p.proxy([{"naar": "red_apply_reimport_tillaeg", "handling": "ret", "fra": "ORDER BY x.nr", "til": "ORDER BY x.nr DESC"}]) as x:
        kode, ud = p.koer(klar, "--apply", vaert=str(x.mappe))
    kraev(kode == 1 and "STOP " in ud and forskel(foer, aftryk()) == [], ud)
    p = Proeve("stor")
    foer = aftryk()

    def ret(pakke, manifester):
        fakta = next(m for m in manifester if m["operations"][0]["element_id"].startswith("tillaeg:faktum:"))["operations"]
        ret.element = fakta[len(fakta) // 2]["element_id"]
        fakta[len(fakta) // 2]["person_id"] = -981150
    kode, ud = p.koer(p.pakke(ret=ret), "--dry-run")
    kraev(kode == 1 and re.search(rf"STOP TILLAEG_\w+: element={re.escape(ret.element)}\b", ud), f"{ret.element}: {ud}")
    kraev(forskel(foer, aftryk()) == [], forskel(foer, aftryk()))


def proeve_udskrift():
    """En fejl og en advarsel fra basen, hvis tekst og CONTEXT rummer et opdigtet navn, når aldrig udskriften. Teksten står kun i en 0600-fil."""
    p = Proeve()
    psql(f"""CREATE FUNCTION public.proeve_laek() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
           RAISE WARNING 'advarsel om {NAVN}';
           IF TG_ARGV[0]='fejl' THEN EXECUTE format('SELECT 1/0 AS %I','{NAVN}'); END IF; RETURN NEW; END $$""")
    psql("CREATE TRIGGER proeve_laek BEFORE INSERT ON private.reimport_batch FOR EACH ROW EXECUTE FUNCTION public.proeve_laek('advarsel')")
    kode, ud = p.koer(p.pakke(), "--dry-run")
    kraev(kode == 0, ud)
    for tabel in ("private.reimport_batch", "public.fact"):
        psql("DROP TRIGGER IF EXISTS proeve_laek ON private.reimport_batch")
        psql(f"CREATE TRIGGER proeve_laek BEFORE INSERT ON {tabel} FOR EACH ROW EXECUTE FUNCTION public.proeve_laek('fejl')")
        sti = p.pakke()
        kode, ud = p.koer(sti, "--dry-run")
        filer = list(sti.parent.glob("tillaeg-fejl-*"))
        kraev(kode == 1 and re.search(r"^STOP \w+: .*SQLSTATE 22012", ud, re.M), ud)
        if tabel == "private.reimport_batch":
            kraev(len(filer) == 1 and str(filer[0]) in ud and (filer[0].stat().st_mode & 0o777) == 0o600, ud)
            # RPostgres skriver »CONTEXT:« til og med 1.4 og »Context:« fra 1.5.0.
            kraev(NAVN in filer[0].read_text() and re.search(r"context: .*SELECT 1/0", filer[0].read_text(), re.I), filer[0].read_text())
        else:
            # Inde i et trin har serveren selv fjernet teksten: elementet og SQLSTATE er alt, programmet får, så der er intet at gemme i en fil.
            kraev(re.search(r"element=tillaeg:faktum:\S+.*SQLSTATE 22012", ud) and not filer, f"{ud} {[f.read_text() for f in filer]}")


def proeve_svar_tabt():
    """Lukker modtageren udskriften (`| head -1`), siger programmet alligevel, om basen har gemt, på stderr og med sin exitkode."""
    for navn, flag, linjer, stderr, ventet in (
            ("lukket efter første linje", "--apply", 1, subprocess.PIPE, (3, "publiceret", "TILLAEG_GEMT_UDEN_SVAR")),
            ("lukket fra start", "--apply", 0, subprocess.PIPE, (3, "publiceret", "TILLAEG_GEMT_UDEN_SVAR")),
            ("både stdout og stderr lukket", "--apply", 1, subprocess.STDOUT, (3, "publiceret", None)),
            ("prøvekørsel", "--dry-run", 1, subprocess.PIPE, (4, "delvist skrevet", "TILLAEG_PROEVET_UDEN_SVAR"))):
        p = Proeve()
        r = p.start(p.autoriser(p.pakke()), flag, stderr=stderr)
        for _ in range(linjer):
            r.stdout.readline()
        r.stdout.close()
        fejl = r.stderr.read() if r.stderr else ""
        kode = r.wait(timeout=400)
        kraev((kode, p.status()["status"]) == ventet[:2] and (ventet[2] is None or re.fullmatch(f"STOP {ventet[2]}: .*\n", fejl)), f"{navn}: {kode} {p.status()} {fejl}")
        print(f"  {navn}: exitkode {kode}")


def proeve_maalet():
    """Programmet skriver kun i den base, der er nævnt, og --lokal-kopi kræver en socket og en kopi, ikke basen postgres."""
    p = Proeve()
    sti, foer = p.pakke(), aftryk()
    andet = p.mappe / "andet.json"
    andet.write_text(json.dumps(json.loads((p.mappe / "maal.json").read_text()) | {"base": "en_anden"}))
    kode, ud = p.koer(sti, "--dry-run", maal=andet, lokal=False)
    kraev(kode == 1 and "STOP KAEDE_MAAL_AFVIGER: base: " in ud, ud)
    kode, ud = p.koer(sti, "--dry-run", lokal=False)
    kraev(kode == 0, ud)
    for vaert in ("localhost", "db.eksempel.invalid", ""):
        kode, ud = p.koer(sti, "--dry-run", miljoe={"PGHOST": vaert}, lokal=True)
        kraev(kode == 1 and "STOP TILLAEG_LOKAL_KOPI_KRAEVER_SOCKET" in ud and "FORSØG" not in ud, ud)
    if SOCKET:
        kode, ud = p.koer(sti, "--dry-run", miljoe={"PGDATABASE": "postgres"}, lokal=True)
        kraev(kode == 1 and "STOP KAEDE_LOKAL_KOPI_AFVIST" in ud, ud)
    else:
        # En socket, der er en tunnel til en server over TCP, ligner en lokal kopi, men serveren svarer selv.
        with p.proxy() as x:
            kode, ud = p.koer(sti, "--dry-run", vaert=str(x.mappe), lokal=True)
        kraev(kode == 1 and "STOP KAEDE_LOKAL_KOPI_AFVIST" in ud, ud)
        print("  SPRUNGET: --lokal-kopi over en rigtig socket (serveren svarer over TCP)")
    kraev(forskel(foer, aftryk()) == [], forskel(foer, aftryk()))


# --- nye personer (opgave 11) ------------------------------------------------------------------------------------------

def _maal_virkning(p):
    """Målingen, som projektejeren gør det: intet gemmes, og tallene skrives ind i arket."""
    foer = aftryk()
    kode, ud = p.koer(p.pakke(), "--maal-virkning")
    svar = json_svar(ud)
    kraev(kode == 0 and svar["status"] == "målt", ud)
    kraev(forskel(foer, aftryk()) == [], f"målingen har skrevet: {forskel(foer, aftryk())}")
    p.ark["virkning"] = svar["virkning"]
    (p.mappe / "ark.json").write_text(json.dumps(p.ark))
    return svar["virkning"]


def nye_taelling(fandtes, rolle, sub, maalpersoner=(-97301, -97302, -97303, -97304, -97305), maalfamilier=(-97313, -97312)):
    """Programmets egen tælling af de nye efter udgivelsen, kørt som en bestemt læser: {vej: antal}."""
    dele = re.split(r"^-- del: (\w+)\n", (S / "tillaeg_nye_synlige.sql").read_text(), flags=re.M)
    dele = dict(zip(dele[1::2], dele[2::2]))

    def sql(tekst, navn, vaerdi):
        return tekst.replace(f":'{navn}'", "'" + vaerdi.replace("'", "''") + "'", 1)

    def koer(tekst, foer=""):
        r = subprocess.run(["psql", "-X", "-q", "-At", "-v", "ON_ERROR_STOP=1", "-d", BASE], input=foer + tekst + ";", env=E, capture_output=True, text=True)
        kraev(r.returncode == 0, r.stderr[-600:])
        return r.stdout.strip().splitlines()[-1]

    ids = lambda s: json.loads(psql(f"SELECT coalesce(json_agg(id),'[]') FROM {s}"))
    maal = {"personer": ids(f"public.person WHERE id NOT IN ({fandtes})"),
            "familier": ids(f"public.family f WHERE EXISTS (SELECT 1 FROM public.family_member m WHERE m.family_id=f.id AND m.person_id NOT IN ({fandtes})) "
                            "AND NOT EXISTS (SELECT 1 FROM public.fact x WHERE x.id IN (-97322,-97323) AND x.subjekt_id=f.id)"),
            "maalpersoner": list(maalpersoner), "maalfamilier": list(maalfamilier)}
    grundlag = koer(sql(dele["grundlag"], "maal", json.dumps(maal)))
    svar = koer(sql(dele["taelling"], "grundlag", grundlag), f"SELECT set_config('request.jwt.claim.sub','{sub}',false) \\g /dev/null\nSET ROLE {rolle};\n")
    return json.loads(svar)["led"]


# Alt, en gæst eller et medlem kan læse i public: enten vejen i tillaeg_nye_synlige.sql, der prøver det, eller grunden til, at det ikke prøves.
INGEN_PERSON = "siger intet om en person"
SKRIVES_IKKE = "et tillæg skriver ikke her; serveren stopper en skrivning, der ikke er ventet (TILLAEG_SKRIVNING_UVENTET)"
EGNE = "kun læserens egne rækker"
REDAKTION = "kræver rollen redaktion"
SVARER_JA_NEJ = "svarer kun ja eller nej; reglen bag prøves gennem de tabeller, den styrer"
LAESEVEJE = {
    "person": ("person",), "family_member": ("medlemsraekker",), "fact": ("fakta",), "relation": ("forhold",), "assertion": ("paastande",),
    "conclusion": ("konklusioner",), "citation": ("citationer",), "fact_steddetalje": ("steddetaljer",), "person_source_coordinate_legacy": ("gamle_koordinater",),
    "red_konflikt": ("konflikter",), "person_offentlig": ("person_offentlig",), "public_person_facts": ("person_fakta",), "public_person_koordinater_for": ("koordinater_for",),
    "public_person_source_coordinates": ("kildekoordinater",), "public_person_source_coordinates_samlet": ("kildekoordinater_samlet",),
    "public_person_bio_source_versions": ("bio_udgaver",), "public_person_bio_source_versions_v2": ("bio_udgaver_v2",),
    "public_slaegtsmedlemmer_uden_linje": ("uden_linje",), "public_family_sources": ("familie_kilder",), "public_slaegt_personer": ("slaegt_personer",),
    "public_slaegt_familier": ("slaegt_familier",), "public_person_kreds": ("kreds",),
    "public_slaegt_udsnit": ("slaegt_udsnit",), "public_slaegt_udsnit_grundlag": ("slaegt_udsnit_grundlag",), "public_ane_kreds": ("ane_kreds",), "public_navneliste": ("navneliste",),
    "public_besiddelse_slaegter": INGEN_PERSON,
    "public_haendelse_feed": ("feed",), "public_personvaaben": ("personvaaben",),
    "family": "en ny families id og art må ses", "bookmark": EGNE, "profiles": EGNE, "suggestion": EGNE, "import_korrektion": REDAKTION,
    "hist_events": REDAKTION, "hist_for_subjekt": REDAKTION, "hist_for_subjekter": REDAKTION,
    "coat_of_arms": INGEN_PERSON, "estate": INGEN_PERSON, "historical_event": INGEN_PERSON, "lineage": INGEN_PERSON, "lineage_scheme": INGEN_PERSON,
    "lineage_scheme_entry": INGEN_PERSON, "lineage_scheme_entry_lineage": INGEN_PERSON, "organisation": INGEN_PERSON, "place": INGEN_PERSON, "repository": INGEN_PERSON,
    "slaegt": INGEN_PERSON, "source": INGEN_PERSON, "vocab": INGEN_PERSON, "current_rolle": INGEN_PERSON, "source_trykt_side": INGEN_PERSON, "side_trykt": INGEN_PERSON,
    "lineage_ancestors": INGEN_PERSON, "lineage_descendants": INGEN_PERSON, "lineage_effective_slaegtsnavn": INGEN_PERSON, "slaegtsnavn_normaliser": INGEN_PERSON,
    "slaegtsnavn_suffiks_match": INGEN_PERSON, "narrative_record_contract_version": INGEN_PERSON,
    "entity_description": SKRIVES_IKKE, "fact_stedform": SKRIVES_IKKE, "place_navneform": SKRIVES_IKKE, "feed_pin": SKRIVES_IKKE, "haendelse": SKRIVES_IKKE,
    "media": SKRIVES_IKKE, "media_variant": SKRIVES_IKKE, "narrative": SKRIVES_IKKE, "note": SKRIVES_IKKE, "person_external_id": SKRIVES_IKKE, "story": SKRIVES_IKKE,
    "story_kilde": SKRIVES_IKKE, "text_mention": SKRIVES_IKKE,
    "entitet_offentlig": SVARER_JA_NEJ, "media_synlig_anon": SVARER_JA_NEJ, "media_object_synlig_anon": SVARER_JA_NEJ, "person_daa_narrative_publication_allowed": SVARER_JA_NEJ,
}
# Supabase' standard giver i prod læserne adgang til to visninger mere (set 31/12-2026). De viser kun det, læseren selv må se i tabellerne; prøven kræver, at det bliver sådan.
KUN_I_PROD = {"red_doede_links", "red_foraeldre_konflikt"}
# Rettighederne i basen: tabeller, visninger og funktioner, som en af de to læsere kan bruge. red_-funktionerne kræver redaktion og har deres egen vagt i db-verify.sql.
LAESBART = """SELECT DISTINCT n.nspname||'.'||x.navn FROM (
    SELECT c.relnamespace AS skema,c.relname::text AS navn FROM pg_class c WHERE c.relkind IN ('r','v','m','p','f')
      AND (has_any_column_privilege('anon',c.oid,'SELECT') OR has_any_column_privilege('authenticated',c.oid,'SELECT'))
    UNION ALL SELECT p.pronamespace,p.proname::text FROM pg_proc p WHERE (has_function_privilege('anon',p.oid,'EXECUTE') OR p.proname !~ '^red_' AND has_function_privilege('authenticated',p.oid,'EXECUTE'))
      AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.classid='pg_proc'::regclass AND d.objid=p.oid AND d.deptype='e')) x
  JOIN pg_namespace n ON n.oid=x.skema
WHERE n.nspname<>'information_schema' AND n.nspname !~ '^pg_' AND (has_schema_privilege('anon',n.oid,'USAGE') OR has_schema_privilege('authenticated',n.oid,'USAGE')) ORDER BY 1"""
# En læk i hver vej: alle rækker i tabellerne, og funktionerne og visningerne svarer med alle personer og fakta. {0} er en funktions eller visnings egne kolonner.
LAEK_KOLONNER = """SELECT string_agg(CASE WHEN navn IN ('person_id','counterpart_person_id') THEN 'p.id' WHEN navn='fact_id' THEN '(SELECT f.id FROM public.fact f WHERE f.subjekt_type=''person'' AND f.subjekt_id=p.id LIMIT 1)'
    ELSE 'NULL::'||type END||' AS '||quote_ident(navn),',' ORDER BY nr) FROM ({0}) k(navn,type,nr)"""


def _laek_alle_veje():
    psql(";".join(f"DROP POLICY IF EXISTS proeve_laek ON public.{t}; CREATE POLICY proeve_laek ON public.{t} FOR SELECT TO anon USING (true)"
                  for t in ("person", "family_member", "fact", "relation", "assertion", "conclusion", "citation")))
    navn = psql("SELECT pg_get_function_arguments('public.person_offentlig(bigint)'::regprocedure)")
    psql(f"CREATE OR REPLACE FUNCTION public.person_offentlig({navn}) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$ SELECT true $$")
    for f in ("public_person_facts", "public_person_koordinater_for", "public_person_source_coordinates", "public_person_bio_source_versions", "public_person_bio_source_versions_v2",
              "public_slaegtsmedlemmer_uden_linje", "public_family_sources"):
        kol = psql(LAEK_KOLONNER.format(f"SELECT a.navn,a.type::regtype::text,a.nr FROM pg_proc p,unnest(p.proargnames,p.proallargtypes,p.proargmodes) WITH ORDINALITY a(navn,type,art,nr) "
                                        f"WHERE p.pronamespace='public'::regnamespace AND p.proname='{f}' AND a.art='t'"))
        hoved = psql(f"SELECT '('||pg_get_function_arguments(oid)||') RETURNS '||pg_get_function_result(oid) FROM pg_proc WHERE pronamespace='public'::regnamespace AND proname='{f}'")
        psql(f"CREATE OR REPLACE FUNCTION public.{f}{hoved} LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$ SELECT {kol} FROM public.person p $$")
    for v in ("fact_steddetalje", "person_source_coordinate_legacy", "red_konflikt"):
        kol = psql(LAEK_KOLONNER.format(f"SELECT attname,format_type(atttypid,atttypmod),attnum FROM pg_attribute WHERE attrelid='public.{v}'::regclass AND attnum>0"))
        psql(f"CREATE OR REPLACE VIEW public.{v} WITH (security_invoker=false) AS SELECT {kol} FROM public.person p")
    psql("CREATE OR REPLACE FUNCTION public.public_haendelse_feed(p_fortsaet text DEFAULT NULL::text,p_max_narrativer integer DEFAULT 150,p_max_raekker integer DEFAULT 1000) RETURNS jsonb "
         "LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$ SELECT jsonb_build_object('rows',jsonb_agg(jsonb_build_object('subjekt_id',id))) FROM public.person $$")


def proeve_nye_laeseveje():
    """Kontrollen af de nye kender hver vej, en gæst eller et medlem kan læse ad, og hver vej finder de nye, når den lækker. En ny vej uden stillingtagen er rød."""
    Proeve("nye")
    fandtes = psql("SELECT string_agg(id::text,',') FROM public.person")
    laesbart = psql(LAESBART).splitlines()
    fremmede = [x for x in laesbart if not x.startswith("public.")]
    kraev(fremmede == [], f"læserne kan bruge noget uden for public: {fremmede}")
    navne = {x.split(".", 1)[1] for x in laesbart} - KUN_I_PROD
    egne = psql("SELECT c.relname FROM pg_class c WHERE c.relnamespace='public'::regnamespace AND c.relkind='v' AND NOT coalesce(c.reloptions,'{}') @> '{security_invoker=true}'")
    kraev(egne == "", f"visningen viser andet, end læseren selv må se (security_invoker mangler): {egne}")
    kraev(navne - set(LAESEVEJE) == set(), f"ukendt læsevej: {sorted(navne - set(LAESEVEJE))}. Kan den vise en person, så føj den til tillaeg_nye_synlige.sql; ellers skriv grunden i LAESEVEJE")
    kraev(set(LAESEVEJE) - navne == set(), f"læsevejen findes ikke mere: {sorted(set(LAESEVEJE) - navne)}")
    veje = {v for x in LAESEVEJE.values() if isinstance(x, tuple) for v in x}
    # Én skjult person med navn, bånd og et forhold, skrevet uden om programmet, så prøven også kan køre i CI over TCP.
    psql("""SET session_replication_role=replica;
WITH p AS (INSERT INTO public.person(koen,levende,privat,visning_navn) VALUES ('ukendt',true,true,'Tjalfine Kvasthøj') RETURNING id),
m AS (INSERT INTO public.family_member(family_id,person_id,rolle) SELECT -97313,id,'barn' FROM p),
f AS (INSERT INTO public.fact(subjekt_type,subjekt_id,faktatype) SELECT 'person',id,'navn' FROM p RETURNING id),
a AS (INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst) SELECT 'fact',id,'Tjalfine Kvasthøj' FROM f RETURNING id,target_id),
c AS (INSERT INTO public.citation(assertion_id,source_id) SELECT a.id,(SELECT min(id) FROM public.source) FROM a),
k AS (INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id) SELECT 'fact',target_id,id FROM a),
v AS (INSERT INTO public.coat_of_arms(blasonering) VALUES ('Et opdigtet skjold') RETURNING id),
w AS (INSERT INTO public.relation(subjekt_type,subjekt_id,rolle,objekt_type,objekt_id) SELECT 'person',p.id,'vaaben','coat_of_arms',v.id FROM p,v)
INSERT INTO public.relation(subjekt_type,subjekt_id,rolle,objekt_type,objekt_id) SELECT 'person',id,'ven','person',-97301 FROM p""")
    for rolle in ("anon", "authenticated"):
        uden = nye_taelling(fandtes, rolle, "")
        kraev(set(uden) == veje, f"vejene i tillaeg_nye_synlige.sql passer ikke med LAESEVEJE: {sorted(set(uden) ^ veje)}")
        kraev(sum(uden.values()) == 0, f"{rolle} ser noget om den skjulte: {uden}")
    _laek_alle_veje()
    set_ = nye_taelling(fandtes, "anon", "")
    print("  gæsten ser ved en læk:", json.dumps(set_))
    kraev(all(set_.values()), f"en vej finder intet, selv om den lækker: {sorted(v for v, n in set_.items() if not n)}")


# Vielsens dato slået op på den ægtefælle, hver familie har ved siden af den person, der har to ægteskaber.
AEGTEFAELLER = """WITH navn AS (SELECT f.subjekt_id AS id,a.vaerdi_tekst AS navn FROM public.fact f JOIN public.assertion a ON a.target_type='fact' AND a.target_id=f.id
    WHERE f.subjekt_type='person' AND f.faktatype='navn')
SELECT m.navn||'|'||coalesce(a.date_min::text,a.vaerdi_tekst,'') FROM public.family_member x JOIN navn v ON v.id=x.person_id
  JOIN public.family_member y ON y.family_id=x.family_id AND y.rolle='partner' AND y.person_id<>x.person_id JOIN navn m ON m.id=y.person_id
  JOIN public.fact f ON f.subjekt_type='family' AND f.subjekt_id=x.family_id AND f.faktatype='vielse' JOIN public.assertion a ON a.target_type='fact' AND a.target_id=f.id
WHERE v.navn='Vimmeline Pilfinger' AND x.rolle='partner' ORDER BY 1"""
RETTE_DATOER = "Bjarkolf Tangmose|2014-06-11\nKvistbert Mosegærde|2017-05-05"


def proeve_nye_hele_turen(far_lever=False):
    """Uden de målte tal stopper udgivelsen; de måles, skrives i arket, og så udgives og fortrydes tillægget med nye personer."""
    if not SOCKET:
        print("SPRUNGET nye_hele_turen: --lokal-kopi kræver en socket")
        return
    p = Proeve("nye")
    if far_lever:
        psql("SET session_replication_role=replica; UPDATE public.person SET levende=true WHERE id=-97301")
        p.ark["tilstand"] = json.loads(psql(f"SELECT private.tillaeg_tilstand('{json.dumps(p.ark['maal'])}'::jsonb,'{p.imp}')"))
        (p.mappe / "ark.json").write_text(json.dumps(p.ark))
    foer = aftryk()
    kode, ud = p.koer(p.pakke(), "--dry-run")
    kraev(kode == 1 and "STOP TILLAEG_VAEKST" in ud, ud)
    virkning = _maal_virkning(p)
    print("  målt:", json.dumps(virkning))
    kode, ud = p.koer(p.pakke(), "--dry-run")
    kraev(kode == 0 and json_svar(ud)["status"] == "prøvet", ud)
    fandtes = psql("SELECT string_agg(id::text,',') FROM public.person")
    kode, ud = p.koer(p.autoriser(p.pakke()), "--apply")
    kraev(kode == 0 and json_svar(ud)["status"] == "publiceret" and p.status()["status"] == "publiceret", ud)
    kraev(psql(f"SELECT count(*) FROM public.person WHERE id NOT IN ({fandtes})") == "6", "der er ikke oprettet seks nye")
    # Positiv kontrol: redaktøren må se de nye, og så skal hver vej, der har noget, finde det. En vej, der altid giver nul, beskytter ikke.
    set_ = nye_taelling(fandtes, "authenticated", AKTOER)
    print("  redaktøren ser om de nye:", json.dumps(set_))
    for vej in ("person", "medlemsraekker", "fakta", "paastande", "konklusioner", "citationer", "person_fakta", "slaegt_personer", "slaegt_familier", "kreds"):
        kraev(set_[vej] > 0, f"vejen {vej} finder intet, selv for redaktøren: {set_}")
    for rolle in ("anon", "authenticated"):
        uden = nye_taelling(fandtes, rolle, "")
        kraev(sum(uden.values()) == 0, f"{rolle} ser noget om de nye: {uden}")
    datoer = psql(AEGTEFAELLER)
    kraev(datoer == RETTE_DATOER, f"datoerne står hos de forkerte ægtefæller: {datoer}")
    # Ingen af de nye kan ses af en gæst eller et medlem, heller ikke den døde.
    for rolle in ("anon", "authenticated"):
        set_ = psql(f"SET ROLE {rolle};SELECT count(*) FROM public.person WHERE id NOT IN ({fandtes})")
        kraev(set_ == "0", f"{rolle} ser {set_} nye personer")
    # Fortrydelsens egne tal kan også måles for sig og gives til pakkebyggeren: samme række familier med modsat fortegn.
    midt = aftryk()
    kode, ud = p.koer(p.pakke("fortryd"), "--maal-virkning", "--fortryd")
    kraev(kode == 0 and json_svar(ud)["status"] == "målt" and forskel(midt, aftryk()) == [], ud)
    maalt = p.mappe / "fortryd-virkning.json"
    maalt.write_text(json.dumps(json_svar(ud)["virkning"]))
    print("  målt ved fortrydelsen:", maalt.read_text())
    kode, ud = p.koer(p.pakke("fortryd", virkning=maalt), "--dry-run", "--fortryd")
    kraev(kode == 0, ud)
    # Kendte forældre får deres årsspænd igen, når den nye i familien fortrydes; serveren venter det, og kvitteringen siger hvem.
    print("  fortrydelsens kvittering:", json.dumps({k: v for k, v in json_svar(ud).items() if k in ("afslutning",)}.get("afslutning", {}).get("visning_aendret")))
    kraev({"person_id": -97302, "felt": "visning_floruit"} in json_svar(ud)["afslutning"]["visning_aendret"], ud)
    fortryd(p)
    rest = [t for t in forskel(foer, aftryk()) if t.startswith("public.") and t not in ("public.change_set", "public.change_event")]
    kraev(rest == [], f"fortrydelsen efterlader ændringer i {rest}")


def proeve_nye_hele_turen_levende():
    """En præsensliste handler om nulevende: den nye hustru gifter sig med en kendt, der lever. Den nye familie skal tælles ens ved udgivelse og fortrydelse."""
    proeve_nye_hele_turen(far_lever=True)


def proeve_nye_byttede_beviser():
    """Byttes de to vielsers beviser i pakken, står datoerne hos de forkerte: opslaget på navnet skal se det."""
    if not SOCKET:
        print("SPRUNGET nye_byttede_beviser: --lokal-kopi kræver en socket")
        return
    p = Proeve("nye")
    _maal_virkning(p)

    def byt(pakke, manifester):
        ops = [o for m in manifester for o in m["operations"] if o["element_id"].startswith("tillaeg:vielse:")]
        a, b = [o for o in ops if o["dato"]["date_min"][:4] in ("2014", "2017")]
        a["bevis"], b["bevis"] = b["bevis"], a["bevis"]

    kode, ud = p.koer(p.autoriser(p.pakke(ret=byt)), "--apply")
    kraev(kode == 0, ud)
    datoer = psql(AEGTEFAELLER)
    kraev(datoer != RETTE_DATOER and "2014-06-11" in datoer and "2017-05-05" in datoer, f"prøven ser ikke byttet: {datoer}")


def proeve_nye_maaling_afbrudt():
    """Målingen gemmer aldrig: hverken når forbindelsen ryger undervejs eller ved det sidste kald, eller når der trykkes Ctrl-C."""
    if not SOCKET:
        print("SPRUNGET nye_maaling_afbrudt: --lokal-kopi kræver en socket")
        return
    for navn, regel in (("brud før U1", {"naar": "red_apply_reimport_tillaeg", "handling": "draeb_foer"}),
                        ("brud før ROLLBACK", {"naar": "^ROLLBACK$", "handling": "draeb_foer"})):
        p = Proeve("nye")
        sti, foer = p.pakke(), aftryk()
        with p.proxy([regel]) as x:
            kode, ud = p.koer(sti, "--maal-virkning", vaert=str(x.mappe))
            kraev(not any(re.match("COMMIT", l["sql"]) for l in x.log), f"{navn}: målingen sendte COMMIT")
        kraev(kode != 0 and "gemt alt" not in ud and forskel(foer, aftryk()) == [], f"{navn}: {kode} {ud}")
        print(f"  {navn}: {ud.strip().splitlines()[-1][:90]}")
    p = Proeve("nye")
    sti, foer = p.pakke(), aftryk()
    with p.proxy([{"naar": "red_import_skrevet", "handling": "sov", "sek": 4}]) as x:
        prog = p.start(sti, "--maal-virkning", vaert=str(x.mappe))
        frist = time.monotonic() + 60
        while not any("red_import_skrevet" in s for s in x.saetninger()):
            kraev(time.monotonic() < frist and prog.poll() is None, "programmet nåede aldrig til trin »skrevet«")
            time.sleep(0.05)
        prog.send_signal(signal.SIGINT)
        ud = prog.communicate(timeout=120)[0]
        kraev(not any(re.match("COMMIT", l["sql"]) for l in x.log), "Ctrl-C: målingen sendte COMMIT")
    kraev(prog.returncode != 0 and "gemt alt" not in ud, f"Ctrl-C: {prog.returncode} {ud}")
    time.sleep(1)
    kraev(forskel(foer, aftryk()) == [], forskel(foer, aftryk()))
    print("  Ctrl-C:", ud.strip().splitlines()[-1][:90])


def proeve_nye_som_authenticated():
    """Udgivelsen med nye personer virker som rollen authenticated (redaktøren). Fortrydelsen kræver en rolle, der kan læse skrivelisten i private (i prod
    databasens ejer): uden den stopper den uden at gemme."""
    if not SOCKET:
        print("SPRUNGET nye_som_authenticated: --lokal-kopi kræver en socket")
        return
    p, m = Proeve("nye"), {"PGOPTIONS": "-c role=authenticated"}
    _maal_virkning(p)
    kode, ud = p.koer(p.autoriser(p.pakke()), "--apply", miljoe=m, lokal=False)
    kraev(kode == 0 and json_svar(ud)["status"] == "publiceret", ud)
    kode, ud = p.koer(p.pakke("fortryd"), "--dry-run", "--fortryd")
    kraev(kode == 0, ud)
    klar, foer = p.autoriser(p.pakke("fortryd"), json_svar(ud)["fortryd_preview_sha256"]), aftryk()
    kode, ud = p.koer(klar, "--apply", "--fortryd", miljoe=m, lokal=False)
    kraev(kode == 1 and "SQLSTATE 42501" in ud and forskel(foer, aftryk()) == [] and p.status()["status"] == "publiceret", ud)
    kode, ud = p.koer(klar, "--apply", "--fortryd")
    kraev(kode == 0 and p.status()["status"] == "fortrudt", ud)


def proeve_nye_synlige_og_tal():
    """Et ændret tal i arket stopper. En læseregel, der ved en fejl viser en ny person, stopper også, når pakken netop venter den vækst, og målingen nægter."""
    if not SOCKET:
        print("SPRUNGET nye_synlige_og_tal: --lokal-kopi kræver en socket")
        return
    p = Proeve("nye")
    virkning = _maal_virkning(p)
    virkning[0]["anon"]["andre"]["citationer"] = virkning[0]["anon"]["andre"].get("citationer", 0) - 1
    (p.mappe / "ark.json").write_text(json.dumps(p.ark))
    foer = aftryk()
    kode, ud = p.koer(p.autoriser(p.pakke()), "--apply")
    kraev(kode == 1 and "STOP TILLAEG_VAEKST" in ud, ud)
    kraev(forskel(foer, aftryk()) == [] and p.status()["status"] != "publiceret", forskel(foer, aftryk()))
    # Kun den nye mor (det første id, sekvensen giver her, kendes ikke; reglen viser derfor enhver person, der er staged).
    for laeser in ("anon", "authenticated"):
        p = Proeve("nye")
        klar, foer = p.autoriser(p.pakke()), aftryk()
        psql(f"CREATE POLICY proeve_laek ON public.person FOR SELECT TO {laeser} USING (true)")

        def ventet(pakke, manifester, laeser=laeser):
            pakke["forventet_vaekst"]["anon" if laeser == "anon" else "medlem"]["andre"]["personer"] = 6

        for sti, flag in ((klar, "--apply"), (p.autoriser(p.pakke(ret=ventet)), "--apply"), (p.pakke(), "--maal-virkning")):
            kode, ud = p.koer(sti, flag)
            kraev(kode == 1 and "STOP TILLAEG_NY_SYNLIG" in ud, f"{laeser} {flag}: {ud}")
        kraev(forskel(foer, aftryk()) == [], forskel(foer, aftryk()))
    for laek in ("CREATE POLICY proeve_laek ON public.fact FOR SELECT TO anon USING (true)",
                 "CREATE POLICY proeve_laek ON public.citation FOR SELECT TO authenticated USING (true)",
                 "CREATE OR REPLACE FUNCTION public.public_slaegt_personer() RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS "
                 "$$ SELECT jsonb_build_object('personer',(SELECT jsonb_agg(jsonb_build_object('id',id)) FROM public.person)) $$"):
        p = Proeve("nye")
        klar, foer = p.autoriser(p.pakke()), aftryk()
        psql(laek)
        kode, ud = p.koer(klar, "--apply")
        kraev(kode == 1 and re.search("STOP TILLAEG_(NY_SYNLIG|VAEKST)", ud) and forskel(foer, aftryk()) == [], f"{laek[:40]}: {ud}")
        # Uden den almindelige tællings hjælp: den faste nul fanger lækken alene.
        kraev("TILLAEG_NY_SYNLIG" in ud, f"{laek[:40]}: {ud}")
    kode, ud = p.koer(p.pakke(), "--maal-virkning", lokal=False)
    kraev(kode == 1 and "STOP TILLAEG_VIRKNING_KRAEVER_KOPI" in ud, ud)


def main():
    valgt = sys.argv[3:]
    proever = {n[7:]: f for n, f in globals().items() if n.startswith("proeve_") and callable(f)}
    kraev(set(valgt) <= set(proever), f"ukendt prøve; vælg en af {', '.join(proever)}")
    roede = []
    for navn, f in proever.items():
        if not valgt or navn in valgt:
            start = time.monotonic()
            try:
                f()
                print(f"OK {navn} ({time.monotonic() - start:.0f} s)", flush=True)
            except Exception as e:
                roede.append(navn)
                print(f"RØD {navn}: {type(e).__name__}: {str(e)[:3000]}", flush=True)
    print(f"PROGRAMPRØVER: {len(valgt) or len(proever)} kørt, {len(roede)} røde")
    return bool(roede)


if __name__ == "__main__":
    sys.exit(main())
