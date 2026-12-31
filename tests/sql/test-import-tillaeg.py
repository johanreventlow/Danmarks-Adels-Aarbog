"""7b L1b, tillægstrinnet: hele rygradskæden mod en RIGTIG database, gennem den rigtige driver (run_import_chain.koer_rygrad med dens egen
psql- og gate-kalder), den rigtige import-gate (node), den rigtige runner (apply_reimport.R -> execute_reimport) og de rigtige writere.
Intet er faket undtagen L1a (fixturen tillaeg-opsaet.sql skriver det, S1-S4 ville skrive) og autorisationerne, som e2e_autoriser.R udsteder med
runnerens egen gateway. Relationspersonaerne laves af det rigtige udtræk (relation_persona_extract_v3) og den rigtige manifestbygger.

Brug (fra repo-roden; kun en lokal PostgreSQL, PG*-miljø som test-import-ende-til-ende.sh):
  python3 tests/sql/test-import-tillaeg.py <skabelonbase> <præfiks> [<navn på ét forløb> ...]
Skabelonbasen er en frisk base med evidence-promotion-bootstrap.sql, schema.sql og db-rls.sql. Scriptet læser den kun (createdb -T) og sletter kun de
baser, det selv har oprettet (<præfiks>_...).
Vagterne for den første import i prod (run_import_chain.py) åbnes som på en rigtig kopi: over en unix-socket (PGHOST tom eller en mappe) kører kæden med
`lokal_kopi=True`, og konstanterne røres ikke. CI's server svarer over TCP, hvor flaget med vilje ikke virker; dér slår testen selv konstanterne til.
Kræver Rscript (DBI, RPostgres, jsonlite, digest) og npm med workspacet identity-candidates; Python-delen er kun stdlib."""
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROD = Path(__file__).resolve().parents[2]
SCRIPTS = ROD / ".claude" / "skills" / "daa-extract" / "scripts"
KONTROL = ROD / "tests" / "sql" / "import-kontrol"
PROFILER = SCRIPTS.parent / "references" / "reimport-profiles"
sys.path[:0] = [str(SCRIPTS), str(ROD / "tools" / "afgoerelsespakke")]
import build_import_manifest as bim  # noqa: E402
import byg_relationspersona_manifest as brm  # noqa: E402
import kandidatgate as kg  # noqa: E402
import run_import_chain as rc  # noqa: E402
from afgoerelsespakke import SCHEMA_VERSION, input_sha256, package_sha256  # noqa: E402
from reimport_profile import load_profile  # noqa: E402

ACTOR = "11000000-0000-0000-0000-00000000ca03"
KILDE = "1"   #: fixturernes -990061 skrives om til et positivt kilde-id (reimport_profile: source_id > 0)
RYGRAD_ID, RELATION_ID = "tillaeg-rygrad-v1", "tillaeg-relation-persona-v1"
#: Ægtefællernes fødselsår. Udtrækkets v3-profil læser ikke årstal (birth_raw er altid null), men writeren tager imod dem; de sættes her for at
#: få både dem, dødsreglen dækker, og dem, der kræver et dødskort.
FOEDT = {"va": "1702", "rb": "1704", "dc": "1706", "ed": "1850", "il": "1712", "al": "1718", "nb": "1720", "pp": "1724"}
LOKAL = False   #: kør gennem --lokal-kopi (sættes af miljoe())


def krav(ok, hvad):
    if not ok:
        raise SystemExit(f"TILLAEG_TEST_FEJL: {hvad}")


def miljoe():
    """Kun en lokal server, som lokal-forbindelse.sh (IMPORT_MILJOE_IKKE_LOKAL)."""
    for v in ("PGSERVICE", "PGSERVICEFILE", "PGHOSTADDR"):
        krav(not os.environ.get(v), f"IMPORT_MILJOE_IKKE_LOKAL: {v} er sat")
    host = os.environ.get("PGHOST", "")
    krav(host == "" or (host.startswith("/") and "," not in host) or host in ("localhost", "127.0.0.1"), f"IMPORT_MILJOE_IKKE_LOKAL: PGHOST={host}")
    for v in ("PGOPTIONS", "PGDATABASE", "DATABASE_URL"):
        os.environ.pop(v, None)
    os.environ["DAA_REIMPORT_ACTOR_ID"] = ACTOR
    global LOKAL
    if host == "":
        host = next((m for m in ("/tmp", "/var/run/postgresql") if Path(m, f".s.PGSQL.{os.environ.get('PGPORT') or '5432'}").exists()), "")
        if host:
            os.environ["PGHOST"] = host
    LOKAL = host.startswith("/")
    krav(not rc.TILLAEG_UNDERSTOETTET and not rc.GATE_REGISTRERING_UNDERSTOETTET, "vagterne for prod skal stå False i koden")
    if not LOKAL:
        rc.TILLAEG_UNDERSTOETTET = rc.GATE_REGISTRERING_UNDERSTOETTET = True
    print("vagterne åbnes af", "--lokal-kopi" if LOKAL else "testen selv (TCP)", flush=True)


def sh(*argv, db=None, **kw):
    r = subprocess.run([str(a) for a in argv], capture_output=True, text=True, env={**os.environ, **({"PGDATABASE": db} if db else {})}, **kw)
    return r


def psql(db, sql, *args):
    r = sh("psql", "-X", "-q", "-A", "-t", "-v", "ON_ERROR_STOP=1", "-d", db, *args, *(["-f", sql] if str(sql).endswith(".sql") else ["-c", sql]))
    krav(r.returncode == 0, f"psql {str(sql)[:80]}: {r.stderr.strip()[-800:]}")
    return r.stdout.strip()


def tal(db, sql):
    return int(psql(db, sql))


# --- baserne ----------------------------------------------------------------------------------------------------------

class Baser:
    """Egne baser: oprettes af skabelonen og slettes til sidst (kun navne, denne kørsel selv har oprettet)."""

    def __init__(self, praefiks):
        krav(re.fullmatch(r"[a-z][a-z0-9_]*", praefiks), "præfikset er ikke et rent basenavn")
        self.praefiks, self.egne = praefiks, []

    def kopi(self, af, navn):
        ny = f"{self.praefiks}_{navn}"
        r = sh("createdb", "-T", af, ny)
        krav(r.returncode == 0, f"createdb {ny}: {r.stderr.strip()}")
        self.egne.append(ny)
        return ny

    def ryd(self):
        for b in self.egne:
            sh("dropdb", b)


def profiler(mappe):
    """Rygrads- og relationsprofilen: repoets profiler med fixturens persona-præfiks og dødsgrænse. Giver {navn: writer_config}."""
    ud = {}
    for fil, navn, pid, over in (("daa-2018-20-r2-rygrad-v1.json", "rygrad", RYGRAD_ID, {"persona_key_prefix": "rygrad:", "doedsgraense": 1800}),
                                 ("daa-2018-20-r2-relation-persona-v1.json", "relationspersona", RELATION_ID, {})):
        p = json.loads((PROFILER / fil).read_text(encoding="utf-8"))
        p["source_id"], p["profile_id"] = int(KILDE), pid
        p["writer_config"].update(over)
        (mappe / "profiler").mkdir(parents=True, exist_ok=True)
        (mappe / "profiler" / f"{navn}.json").write_text(json.dumps(p), encoding="utf-8")
        ud[navn] = p["writer_config"]
    return ud


def opsaet(db, mappe):
    """Fixturen i `db` (COMMITtet). SQL-filerne læses fra en kopi med kildens positive id."""
    for d in ("tests/sql", "tests/sql/import-kontrol", "tests/sql/fixtures"):
        (mappe / d).mkdir(parents=True, exist_ok=True)
        for f in (ROD / d).glob("*.sql"):
            (mappe / d / f.name).write_text(f.read_text(encoding="utf-8").replace("-990061", KILDE), encoding="utf-8")
    c = profiler(mappe)
    psql(db, mappe / "tests/sql/import-kontrol/tillaeg-opsaet.sql", "-v", f"rygrad_profil={RYGRAD_ID}", "-v", f"relation_profil={RELATION_ID}",
         "-v", "rygrad_config=" + json.dumps(c["rygrad"]), "-v", "relation_config=" + json.dumps(c["relationspersona"]))


# --- kæden ------------------------------------------------------------------------------------------------------------

class Kaede:
    """Én imports L1b-kæde i en base: kædemappen, afgørelsespakken og driverkaldene."""

    def __init__(self, db, mappe, navn="fuld"):
        self.db, self.mappe, self.navn = db, mappe, navn
        s = json.loads(psql(db, f"SELECT scenarie FROM public.tillaeg_test WHERE navn = '{navn}'"))
        self.import_id, self.s3_pakke, self.poster = s["import"], s["pakke"], s["records"]
        mappe.mkdir(parents=True)
        profiler(mappe)
        self.kp = bim.kaedeprofil(load_profile(mappe / "profiler" / "rygrad.json"))
        self.rp = load_profile(mappe / "profiler" / "relationspersona.json")
        self.skriv("kaede.json", {"schema_version": rc.SCHEMA_VERSION, "import_id": self.import_id, "pakke": "l1a-pakke.json", "steps": [
            {"navn": k, "klasse": k, "profil": f"{k}.json", "manifest": f"{k}-m.json"} for k in rc.KAEDE_KLASSER]})
        rc._bind_krydstjek(mappe, None)
        (mappe / "s3.json").write_text(s["s3"]["manifest_text"], encoding="utf-8")
        self.afg: list = []
        self.par: list = []
        self.relation = None
        self.renviron = None

    def kopi(self, db, mappe):
        """Samme kæde i en kopi af basen og af mappen (autorisationerne gælder kun den base, de er udstedt i). Kæden afviser den kopierede mappe
        (KAEDE_FROSSEN_AFVIGER); testen binder den om, fordi basen er en nøjagtig kopi af den, tilstanden er lavet i."""
        shutil.copytree(self.mappe, mappe)
        oid = psql(db, "SELECT oid::text FROM pg_database WHERE datname = current_database()")
        for sti in mappe.glob(f"{rc.RYGRAD_MAPPE}/k[0-9]*/{rc.MAAL}"):
            sti.write_text(json.dumps({**json.loads(sti.read_text(encoding="utf-8")), "base": db, "base_oid": oid}), encoding="utf-8")
        ny = object.__new__(Kaede)
        ny.__dict__.update(self.__dict__, db=db, mappe=mappe, afg=list(self.afg))
        (mappe / rc.RYGRAD_AUTORISATIONER).unlink(missing_ok=True)
        return ny

    def skriv(self, navn, data):
        sti = self.mappe / navn
        sti.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
        return sti, hashlib.sha256(sti.read_bytes()).hexdigest()

    def persona(self, post, aegtefaelle=False):
        if not aegtefaelle:
            return self.poster[post]["persona_key"]
        pk = self.poster[post]["key"]   # relationspersonaens nøgle er <record_key>#rel-marriage-..., uden rygradens præfiks
        return psql(self.db, "SELECT persona_key FROM private.source_persona WHERE source_id = %s AND left(persona_key, %d) = '%s#'"
                    % (KILDE, len(pk) + 1, pk))

    def svar(self, kort, valg):
        """Redaktørens svar på et kort: samme nøgle og input_sha256."""
        noegle = kort.get("noegle") or kg.persona_noegle(kort["persona_key"])
        self.afg = [a for a in self.afg if a["noegle"] != noegle]
        self.afg.append({"noegle": noegle, "art": "kort", "valg": valg, "input_sha256": kort["input_sha256"], "profile_id": RYGRAD_ID,
                         "begrundelse": "opdigtet"})

    def fjern(self, praedikat):
        self.afg = [a for a in self.afg if a["noegle"].get("praedikat") != praedikat]

    def disponer(self, praedikat, noegle, valg):
        self.afg.append({"noegle": {"record_key": noegle, "praedikat": praedikat, "klasse": "disposition"}, "art": "kort", "valg": valg,
                         "input_sha256": input_sha256("kort", {"art": praedikat, "noegle": noegle}), "profile_id": RYGRAD_ID, "begrundelse": "opdigtet"})

    def driver(self, modus="apply"):
        pakke = {"schema_version": SCHEMA_VERSION, "import_key": "tillaeg", "runner_output": [], "afgoerelser": self.afg, "profiles": [
            {"profile_id": p["profile_id"], "profile_sha256": p["profile_sha256"]} for p in (self.kp, self.rp)]}
        pakke = rc.forsegl_svarpakke(pakke, proeve=False, svarfiler=[])   # uden for en lokal kopi (CI) tager kæden kun svar fra en forseglet pakke
        afg, afg_sha = self.skriv("l1b-pakke.json", pakke)
        inp, inp_sha = self.skriv("godkendelse-input.json", {"disposition": rc.dispositioner_fra_afgoerelser(pakke, self.kp, None), "par": self.par,
                                                             "navnepar": [], "grundlag": {"import_id": self.import_id, "krydstjek_afgoerelser_sha256": None}})
        os.environ["PGDATABASE"] = self.db
        try:
            return rc.koer_rygrad(self.mappe / "kaede.json", modus=modus, runner=self.runner, psql=rc.standard_psql, gate=rc.standard_gate,
                                  s3_pakke_sha=self.s3_pakke, afgoerelser=afg, afgoerelser_sha=afg_sha, s3_manifester=[self.mappe / "s3.json"],
                                  godkendelse_input=inp, godkendelse_input_sha=inp_sha, lokal_kopi=LOKAL,
                                  **({} if self.relation is None else {"relationspersona_manifest": self.relation[0],
                                                                       "relationspersona_manifest_sha": self.relation[1]}))
        finally:
            del os.environ["PGDATABASE"]

    def runner(self, argv):
        """Som rc.standard_runner, men uden ~/.Renviron (som kan pege på prod)."""
        if self.renviron:   # en opdigtet fil i stedet for ~/.Renviron, som rc.standard_runner ellers læser
            os.environ["R_ENVIRON_USER"] = str(self.renviron)
            try:
                return rc.standard_runner(argv)
            finally:
                del os.environ["R_ENVIRON_USER"]
        r = sh("Rscript", "--no-environ", rc.RUNNER, *argv, db=self.db)
        return r.returncode, r.stdout, r.stderr

    def autoriser(self, manifest):
        """En autorisation til manifestet, udstedt af runnerens egen gateway (e2e_autoriser.R)."""
        m = json.loads(manifest.read_text(encoding="utf-8"))
        ud = self.mappe / "autorisation.json"
        r = sh("Rscript", "--no-environ", KONTROL / "e2e_autoriser.R", "--manifest", manifest, "--preview-sha256",
               m["provenance"]["database_preview_sha256"], "--ud", ud, db=self.db)
        krav(r.returncode == 0, f"autorisation til {manifest.name}: {r.stderr.strip()[-600:]}")
        return json.loads(ud.read_text(encoding="utf-8"))

    def koersel(self):
        return tal(self.db, f"SELECT koersel FROM private.creation_import WHERE id = '{self.import_id}'")

    def frossen(self, navn):
        return next((self.mappe / "rygrad" / f"k{self.koersel()}").glob(f"[0-9][0-9]-{navn}.json"))

    def koer(self, stop_foer=None):
        """apply, til driveren stopper af en anden grund end en manglende autorisation (eller før trinnet `stop_foer` autoriseres)."""
        for _ in range(40):
            res = self.driver()
            UDDATA.append(res)
            if res["status"] != "venter_paa_autorisation" or res["stoppet_ved"] == stop_foer:
                return res
            sti = self.mappe / rc.RYGRAD_AUTORISATIONER
            a = json.loads(sti.read_text(encoding="utf-8")) if sti.exists() else {}
            manifest = self.frossen(res["stoppet_ved"])
            a[res["stoppet_ved"]] = {"manifest_sha256": hashlib.sha256(manifest.read_bytes()).hexdigest(), "authorization": self.autoriser(manifest)}
            self.skriv(rc.RYGRAD_AUTORISATIONER, a)
        krav(False, "kæden stopper ikke")

    def direkte(self, manifest):
        """Runneren alene med en ny autorisation: (exit, status eller serverens fejllinje)."""
        m = json.loads(manifest.read_text(encoding="utf-8"))
        a = self.autoriser(manifest)
        kode, ud, fejl = self.runner(["--manifest", str(manifest), "--manifest-sha256", hashlib.sha256(manifest.read_bytes()).hexdigest(),
                                      "--preview-sha256", m["provenance"]["database_preview_sha256"], "--apply", "--authorization", json.dumps(a)])
        return kode, rc._runner_status(ud) if kode == 0 else " ".join(fejl.split())

    def udtraek(self):
        """Relationspersonaernes manifest: serverens input -> det rigtige udtræk (v3) -> den rigtige manifestbygger."""
        m = self.mappe
        r = sh("psql", "-X", "-v", f"actor={ACTOR}", "-v", f"source_id={KILDE}", "-f", SCRIPTS / "relation_persona_input.sql", db=self.db)
        krav(r.returncode == 0, f"v1-input: {r.stderr[-400:]}")
        (m / "v1.json").write_text(r.stdout, encoding="utf-8")
        r = sh("psql", "-XAtq", "-v", f"actor={ACTOR}", "-v", f"source={KILDE}", "-f", SCRIPTS / "relation_v3_rows.sql", db=self.db)
        krav(r.returncode == 0, f"v3-input: {r.stderr[-400:]}")
        (m / "v3.json").write_text(r.stdout, encoding="utf-8")
        r = sh(sys.executable, SCRIPTS / "relation_persona_extract_v3.py", "--input", m / "v1.json", "--v3-input", m / "v3.json", "--out", m / "udtraek.json")
        krav(r.returncode == 0, f"udtræk: {r.stderr[-400:]}")
        print("  ", r.stdout.splitlines()[0])
        udtraek = json.loads((m / "udtraek.json").read_text(encoding="utf-8"))
        v1 = json.loads((m / "v1.json").read_text(encoding="utf-8"))
        post = {x["interpretation_key"]: x["record_key"].split("/")[0] for x in v1["input"]}
        for e in udtraek["authorized_elements"].values():
            e["birth_raw"] = FOEDT.get(post[e["interpretation_key"]])
        preview = {"schema_version": bim.PREVIEW_SCHEMA_VERSION, "elementer": [
            {"dependency_class": "record_persona_create", "art": "kort", "noegle": {"record_key": p["key"], "klasse": "record_persona_create"},
             "grundlag": {"source_record_key": p["key"]}}
            for p in self.poster.values() if p["persona_key"]]}   # en slægtstekst har ingen persona
        l1a = {"schema_version": SCHEMA_VERSION, "import_key": "tillaeg-l1a", "runner_output": [], "afgoerelser": [],
               "profiles": [{"profile_id": self.rp["profile_id"], "profile_sha256": self.rp["profile_sha256"]}]}
        manifest = brm.byg_manifest(udtraek, self.rp, l1a, preview, v1, import_id=self.import_id,
                                    udtraek_sha256=hashlib.sha256((m / "udtraek.json").read_bytes()).hexdigest(),
                                    v1_input_sha256=hashlib.sha256((m / "v1.json").read_bytes()).hexdigest())
        sti = m / "relationspersona.json"
        sti.write_text(bim._kanonisk(manifest) + "\n", encoding="utf-8")
        self.relation = (sti, hashlib.sha256(sti.read_bytes()).hexdigest())
        return manifest

    # --- hjælpere til de negative prøver --------------------------------------------------------------------------------

    def aendret(self, manifest, fn, navn):
        """En ændret kopi af et manifest med ny indholds-sha (som en forkert bygger ville have lavet den)."""
        m = json.loads(manifest.read_text(encoding="utf-8"))
        del m["manifest_content_sha256"]
        fn(m)
        m["manifest_content_sha256"] = bim._sha(m)
        sti = self.mappe / navn
        sti.write_text(bim._kanonisk(m) + "\n", encoding="utf-8")
        return sti


# --- forløbene --------------------------------------------------------------------------------------------------------

KK2_TEKST = "Kai Kornblomst, f. 1708, † 1850."   #: posten kk2 i tillaeg-opsaet.sql: hovedpostens dødskort viser den (ikke overskriftens forekomst)
UDDATA: list = []   #: alt, driveren har svaret; bogens tekst må ikke stå i det
AUDIT = ("SELECT (SELECT count(*) FROM person)||'/'||(SELECT count(*) FROM family)||'/'||(SELECT count(*) FROM family_member)||'/'||"
         "(SELECT count(*) FROM private.creation_import_disposition)||'/'||(SELECT count(*) FROM private.reimport_event)")


def koer(k, venter, ved=None, stop_foer=None):
    r = k.koer(stop_foer=stop_foer)
    krav(r["status"] == venter and (ved is None or r.get("stoppet_ved") == ved),
         f"ventede {venter} ved {ved}, fik {r['status']} ved {r.get('stoppet_ved')}: {r.get('fejl', '')[:400]}")
    return r


def kort(r, *ventede):
    """De åbne kort pr. postnøgle; netop de ventede."""
    ud = {(c.get("noegle") or c).get("persona_key", (c.get("noegle") or c).get("record_key")): c for c in r["aabne_kort"]}
    ud = {n.removeprefix("rygrad:").split("/")[0]: c for n, c in ud.items()}
    krav(set(ud) == set(ventede), f"kort {sorted(ud)}, ventede {sorted(ventede)}")
    return ud


def ok(hvad):
    print(f"  ok: {hvad}", flush=True)


def person(k, post, aegtefaelle=False):
    v = psql(k.db, "SELECT coalesce((SELECT i.canonical_person_id::text FROM private.source_persona p JOIN private.source_persona_identity i ON "
                   f"i.source_persona_id=p.id AND i.decision_status='accepted' WHERE p.source_id={KILDE} AND p.persona_key='{k.persona(post, aegtefaelle)}'),'')")
    return int(v) if v else None


def dispositioner(k, art):
    return {n: json.loads(v) for n, v in (x.split("|", 1) for x in psql(k.db, "SELECT noegle||'|'||vaerdi::text FROM private.creation_import_disposition "
            f"WHERE import_id='{k.import_id}' AND koersel={k.koersel()} AND art='{art}'").splitlines())}


def til_gate_b(k):
    """Hovedgodkendelsen til og med gate B: klyngemedlemmet med »nej« tages ud, og vielserne med uafgjort ægtefælle overlades til tillægget."""
    k.disponer("aegteskab", k.poster["nn"]["vielse"], "nn")
    k.disponer("aegteskab", k.poster["va"]["vielse"], "familie")   # et »ja« i pakken hører til tillægget, ikke til hovedgodkendelsen
    if k.relation is None:
        c = kort(koer(k, "venter_paa_doedsgrundlag", "godkendelse"), "kk2")["kk2"]
        fil = k.mappe / c["fil"]
        krav(fil.stat().st_mode & 0o777 == 0o600 and [x["tekster"] for x in json.loads(fil.read_text(encoding="utf-8"))] == [[KK2_TEKST]],
             "hovedpostens dødskort viser ikke bogens tekst i en privat fil")
        k.svar(c, "nej")
        c = kort(koer(k, "venter_paa_identitet", "godkendelse"), "kk2")["kk2"]
        krav(c["valg"] == ["opret_ikke"], "udtagningskortet viser ikke valget")
        k.svar(c, "opret_ikke")
        ok("led A: »nej« i en gate-dannet klynge åbner kortet med valget opret_ikke")
        r = koer(k, "stoppet", "relationspersona")
        krav("KAEDE_RELATIONSPERSONA_MANGLER" in r["fejl"], r["fejl"])
        overladt = {t["vielser_til_tillaeg"] for u in UDDATA for t in u["trin"] if "vielser_til_tillaeg" in t}
        krav(overladt == {1}, f"vielser overladt til tillægget: {overladt}")
        krav(list(dispositioner(k, "aegteskab").values()) == [{"valg": "disposition", "grund": "nn"}], "hovedgodkendelsen har en række for en uafgjort vielse")
        krav(dispositioner(k, "hovedpost") == {k.poster["kk2"]["key"]: {"grund": "ikke_oprettet"}}, "den udtagne post er ikke disponeret")
        krav(person(k, "kk2") is None and person(k, "kk1") is not None, "kk2 må ikke have en person, og kk1 skal")
        s5_genafspilles(k)
        k.udtraek()
    r = koer(k, "venter_paa_identitet", "klynge-b")
    krav(next(t for t in r["trin"] if t["navn"] == "relationspersona")["status"] == "already_applied", "relationspersona er ikke anvendt")
    return kort(r, "cg", "il", "rb")


def s5_genafspilles(k):
    """Codex' slutreview, fund 10: serverens genafspilning af S5 giver et tomt person_id_map. Intet i kæden læser det: driveren bruger kun status, og de
    senere trins udvælgere finder personerne i databasen. Hvert kald af driveren genafspiller S5, så efterproev() efter hele kæden er beviset for,
    at en genkørsel når det samme resultat; her vises udgangspunktet."""
    m = k.frossen("s5")
    foer = psql(k.db, AUDIT)
    kode, ud, fejl = k.runner(["--manifest", str(m), "--manifest-sha256", hashlib.sha256(m.read_bytes()).hexdigest(), "--preview-sha256",
                               json.loads(m.read_text(encoding="utf-8"))["provenance"]["database_preview_sha256"], "--dry-run"])
    krav(kode == 0, fejl[-300:])
    svar = json.loads(ud)
    krav(svar["status"] == "already_applied" and not svar["person_id_map"] and rc._runner_status(ud) == "already_applied", f"S5 genafspillet: {svar}")
    krav(psql(k.db, AUDIT) == foer and person(k, "kk1") is not None, "genafspilningen ændrede noget")
    ok("S5 genafspilles uden personmapping, og personerne findes i databasen")


def hovedgodkendelsen(k):
    """Codex' slutreview, fund 2 og 3: en frossen hovedgodkendelse skrives ikke på et ændret grundlag, og et ændret svar efter den stopper før S5."""
    k.disponer("aegteskab", k.poster["nn"]["vielse"], "nn")
    k.svar(kort(koer(k, "venter_paa_doedsgrundlag", "godkendelse"), "kk2")["kk2"], "nej")
    k.svar(kort(koer(k, "venter_paa_identitet", "godkendelse"), "kk2")["kk2"], "opret_ikke")
    koer(k, "venter_paa_autorisation", "godkendelse", stop_foer="godkendelse")
    fortolkning(k, "va", "f. 1850", aegtefaelle=False, uafklaret=True)   # gaten ser ikke en uafklaret fortolkning; dødsgrundlaget gør
    r = koer(k, "stoppet", "godkendelse")
    krav(r["fejl"].startswith("KAEDE_GODKENDELSE_GRUNDLAG_AENDRET"), r["fejl"])
    k.frossen("godkendelse").unlink()
    va = kort(koer(k, "venter_paa_doedsgrundlag", "godkendelse"), "va")["va"]
    k.svar(va, "afdoed")
    koer(k, "venter_paa_autorisation", "s5", stop_foer="s5")
    krav(list(dispositioner(k, "doedsgrundlag")) == [k.poster["va"]["key"]], "dødskortets række")
    k.svar(va, "nej")
    r = koer(k, "stoppet", "godkendelse")
    krav(r["fejl"].startswith("KAEDE_GODKENDELSE_AENDRET") and person(k, "va") is None, r["fejl"])
    k.svar(va, "afdoed")
    koer(k, "stoppet", "relationspersona")
    krav(person(k, "va") is not None, "S5 oprettede ikke personen, da svaret var sat tilbage")
    ok("hovedgodkendelsen følger databasen, til den er skrevet, og ethvert ændret svar stopper før S5")


def til_tillaeg(k):
    """Alle kort besvaret; kæden venter på autorisationen til tillægget."""
    c = til_gate_b(k)
    krav(c["rb"]["valg"] == ["ny_person", "kort_samme", "opret_ikke"] and "opret_ikke" in c["il"]["valg"] and "klynge" in c["cg"]["valg"], "kortenes valg")
    k.svar(c["rb"], "kort_samme")
    k.svar(c["il"], "opret_ikke")
    k.svar(c["cg"], "klynge")
    c = kort(koer(k, "venter_paa_doedsgrundlag", "tillaeg"), "cg", "ed", "gh")
    fil = k.mappe / c["ed"]["fil"]
    krav(fil.stat().st_mode & 0o777 == 0o600, "kortfilen er ikke privat")
    vist = {x["noegle"]["persona_key"]: x["klausuler"] for x in json.loads(fil.read_text(encoding="utf-8"))}
    krav(vist == {k.persona(p, True): [k.poster[p]["klausul"]] for p in ("cg", "ed", "gh")}, "dødskortene viser ikke bogens tekst")
    ok("led B: dødskortene viser klausulteksten i en privat fil")
    k.svar(c["cg"], "afdoed")
    k.svar(c["ed"], "afdoed")
    k.svar(c["gh"], "nej")
    c = kort(koer(k, "venter_paa_identitet", "tillaeg"), "cg", "dc")   # samme par i to vielser (begge har egen post), regnet på det, der ville blive skrevet
    k.svar(c["cg"], "opret_ikke")
    koer(k, "venter_paa_autorisation", "tillaeg", stop_foer="tillaeg")
    krav((k.frossen("tillaeg").parent / rc.TILLAEG_GRUNDLAG).stat().st_mode & 0o777 == 0o600, "tillæggets grundlag er ikke privat")


def koordinater(k):
    """De gemte slægtled og bognumre (#622) er bygget om ved importens commits: intet mærke står tilbage, rækkerne er præcis dem, beregningen giver, og
    ingen af dem er på importens skriveliste. Giver (rækkernes sha, antal rækker for personer, importen har oprettet)."""
    krav(psql(k.db, "SELECT (SELECT count(*) FROM private.koordinat_foraeldet)||'/'||(SELECT count(*) FROM private.koordinat_tilstand WHERE version=private.koordinat_version())||'/'||"
                    "(SELECT count(*) FROM (SELECT * FROM private.person_kilde_koordinat EXCEPT SELECT * FROM private.person_kilde_koordinat_beregn()) x)||'/'||"
                    "(SELECT count(*) FROM (SELECT * FROM private.person_kilde_koordinat_beregn() EXCEPT SELECT * FROM private.person_kilde_koordinat) x)||'/'||"
                    "(SELECT count(*) FROM private.creation_import_write WHERE tabel LIKE '%koordinat%')") == "0/1/0/0/0", "de gemte koordinater følger ikke importen")
    return (psql(k.db, "SELECT coalesce(md5(string_agg(x::text,'|' ORDER BY x.person_id,x.source_id)),'tom') FROM private.person_kilde_koordinat x"),
            tal(k.db, "SELECT count(*) FROM private.person_kilde_koordinat x JOIN private.creation_import_write w ON w.tabel='person' AND w.op='INSERT' "
                      f"AND w.pk=jsonb_build_object('id',x.person_id) WHERE w.import_id='{k.import_id}'"))


def efterproev(k):
    """Resultatet af hele kæden: hvem der er oprettet, bundet og disponeret, og at dækningen er fuld."""
    krav(psql(k.db, f"SELECT status FROM private.creation_import WHERE id='{k.import_id}'") == "skrevet", "importen er ikke skrevet")
    p = {x: person(k, x) for x in k.poster}
    a = {x: person(k, x, True) for x in ("va", "rb", "dc", "cg", "ed", "gh", "il", "nn")}
    krav([x for x in p if p[x] is None] == ["kk2"], f"hovedposter uden person: {p}")
    krav(a["rb"] == 990101 and a["dc"] == p["cg"], f"kort_samme eller klynge er bundet forkert: {a}")
    krav(a["va"] and a["ed"] and len({a["va"], a["ed"], *p.values()}) == len(p) + 2, "ny_person er ikke en egen person")
    krav([a[x] for x in ("cg", "gh", "il", "nn")] == [None] * 4, f"en udeladt ægtefælle er bundet: {a}")
    nye = tal(k.db, f"SELECT count(*) FROM private.creation_import_write w JOIN public.person p ON w.pk=jsonb_build_object('id',p.id) WHERE w.import_id="
                    f"'{k.import_id}' AND w.tabel='person' AND w.op='INSERT'")
    krav(nye == 11, f"{nye} personer oprettet, ventede 9 hovedposter og 2 ægtefæller (ingen dublet af klyngen)")
    aeg = dispositioner(k, "aegteskab")
    krav({x: aeg[k.poster[x]["vielse"]] for x in a} == {
        **{x: {"valg": "familie"} for x in ("va", "rb", "dc", "ed")}, "nn": {"valg": "disposition", "grund": "nn"},
        **{x: {"valg": "disposition", "grund": "ikke_oprettet"} for x in ("cg", "gh", "il")}}, f"vielsernes rækker: {aeg}")
    krav(tal(k.db, f"SELECT count(*) FROM private.import_daekning('{k.import_id}') WHERE hul>0") == 0, "dækningen har huller")
    for x in ("va", "dc", "ed"):
        krav(tal(k.db, f"SELECT count(*) FROM family_member x JOIN family_member y USING (family_id) WHERE x.person_id={p[x]} AND y.person_id={a[x]} "
                       "AND x.rolle='partner' AND y.rolle='partner'") == 1, f"{x}: parret har ikke præcis én familie")
    krav(tal(k.db, f"SELECT count(*) FROM private.creation_import_udskudt WHERE import_id='{k.import_id}' AND person_id=990101 AND status='forberedt'") == 1,
         "den offentlige ægtefælle er ikke lagt i kø til aktiveringen")


def forloeb_fuld(b, t0, tmp):
    print("fuld kæde", flush=True)
    hovedgodkendelsen(Kaede(b.kopi(t0, "hg"), tmp / "hg"))
    k = Kaede(b.kopi(t0, "a"), tmp / "a")
    koor_foer = koordinater(k)
    til_tillaeg(k)
    foraeldet(k.kopi(b.kopi(k.db, "for"), tmp / "for"))
    forkert(k.kopi(b.kopi(k.db, "fk"), tmp / "fk"))
    k = k.kopi(b.kopi(k.db, "b"), tmp / "b")
    s6 = k.kopi(k.db, tmp / "s6")   # til prøven af et dødskort, der forældes mellem tillægget og S6
    koer(k, "venter_paa_autorisation", "s6", stop_foer="s6")
    s6 = k.kopi(b.kopi(k.db, "s6"), tmp / "s6b")
    drift(s6)          # mens importen skrives: en skrevet import afvises allerede på sin status
    foraeldet_s6(s6)
    koer(k, "faerdig")
    efterproev(k)
    ok("kæden er skrevet: ny_person, kort_samme, klynge uden dublet, nej, opret_ikke og samme par")
    foer = psql(k.db, AUDIT)
    r = koer(k, "faerdig")
    krav(all(t["status"] in ("already_applied", "allerede_skrevet", "trin_tomt", "gate_klar", "daekket", None) for t in r["trin"] if "status" in t), f"genkørslen: {r['trin']}")
    krav(psql(k.db, AUDIT) == foer, "genkørslen skrev noget")
    ok("genkørslen skriver intet")
    koersel2(k.kopi(b.kopi(k.db, "k2"), tmp / "k2"), koor_foer)


def fortolkning(k, post, raw, aegtefaelle=True, uafklaret=False):
    """En senere fortolkning af en fødsel (en redaktør eller et nyt udtræk): dødsgrundlaget ændrer sig."""
    status = f"'unresolved','fixture',p.created_run_id,'{ACTOR}','fixture',now(),'{{\"grund\":\"opdigtet\"}}'::jsonb" if uafklaret else \
        "'proposed','fixture',p.created_run_id,NULL,NULL,NULL,'{}'::jsonb"
    psql(k.db, "WITH ny AS (INSERT INTO private.interpretation(interpretation_key,version,source_id,source_persona_id,interpretation_kind,predicate,value,schema_version,"
               f"derivation_kind,confidence,status,method,extraction_run_id,decided_by,decided_by_name,decided_at,decision_evidence) SELECT gen_random_uuid(),1,{KILDE},p.id,'property','person.birth',"
               f"jsonb_build_object('raw','{raw}'),'fixture','model_inference',0.9,{status} FROM private.source_persona p "
               f"WHERE p.source_id={KILDE} AND p.persona_key='{k.persona(post, aegtefaelle)}' RETURNING id) "
               "INSERT INTO private.interpretation_observation(interpretation_id,observation_id,evidence_role,ordinal) SELECT ny.id,o.observation_id,'supporting',1 FROM ny,"
               f" private.interpretation c JOIN private.interpretation_observation o ON o.interpretation_id=c.id AND o.ordinal=1 "
               f"WHERE private.import_vielse_noegle(c.id)='{k.poster[post]['vielse']}' LIMIT 1")


def foraeldet(k):
    """Dødskortet er forældet, når grundlaget eller bogens tekst ændres, før tillægget er anvendt."""
    fortolkning(k, "ed", "f. 1851")
    r = koer(k, "stoppet", "tillaeg", stop_foer="tillaeg")
    krav("KAEDE_TILLAEG_GRUNDLAG_AENDRET" in r["fejl"], r["fejl"])
    for f in ("tillaeg.json", rc.TILLAEG_GRUNDLAG):
        next(k.frossen("godkendelse").parent.glob(f"*{f}")).unlink()
    kort(koer(k, "venter_paa_doedsgrundlag", "tillaeg", stop_foer="tillaeg"), "ed")
    ok("forældet dødskort: det frosne tillæg afvises, og kortet åbner igen")


def foraeldet_s6(k):
    """Dødsgrundlaget ændres efter tillægget: S6 må ikke oprette personen på det gamle svar."""
    fortolkning(k, "ed", "f. 1851")
    r = k.koer()
    krav(r["status"] != "faerdig" and person(k, "ed", True) is None, f"S6 oprettede på et forældet dødskort: {r['status']}")
    ok(f"dødskort forældet efter tillægget: {r['stoppet_ved']} stopper ({r.get('fejl', r['status'])[:90]})")


def forkert(k):
    """Tillæggets manifest til en anden kørsel, og et tillæg til en anden hovedgodkendelse, afvises af serveren."""
    m = k.frossen("tillaeg")
    foer = psql(k.db, AUDIT)
    for hvad, fn, kode in (
            ("forkert kørsel", lambda x: x.update(koersel=2), "KOERSEL"),
            ("forkert hovedgodkendelse", lambda x: x["operations"][0].update(tillaeg_til="a" * 64), "IMPORT_GODKENDELSE_TILLAEG_GRUNDLAG"),
            ("identitet sammen med nej", lambda x: x["operations"][0]["dispositioner"].append(
                {"art": "identitet", "noegle": k.persona("gh", True), "vaerdi": {"grundlag": "ny_person"}}), "IMPORT_GODKENDELSE_TILLAEG_UDELUKKER")):
        exit_, svar = k.direkte(k.aendret(m, fn, "forkert.json"))
        krav(exit_ != 0 and kode in str(svar), f"{hvad}: {exit_} {str(svar)[-300:]}")
        ok(f"{hvad} afvises ({kode})")
    krav(psql(k.db, AUDIT) == foer, "et afvist tillæg skrev noget")


def drift(k):
    def vend(x):
        r = next(d for d in x["operations"][0]["dispositioner"] if d["noegle"] == k.poster["il"]["vielse"])
        r["vaerdi"] = {"valg": "familie"}
    foer = psql(k.db, AUDIT)
    exit_, svar = k.direkte(k.aendret(k.frossen("tillaeg"), vend, "drift.json"))
    krav(exit_ != 0 and "IMPORT_GODKENDELSE_DRIFT" in str(svar) and psql(k.db, AUDIT) == foer, f"drift: {exit_} {str(svar)[-300:]}")
    ok("en ændret række i et anvendt tillæg afvises (IMPORT_GODKENDELSE_DRIFT)")


def koersel2(k, koor_foer):
    """Kørsel 1 -> fortryd -> genåbn -> kørsel 2, med de samme svar."""
    antal = koordinater(k)[1]
    # #783: en tekst i importens egne logposter er renset (sat direkte: red_rens_navn_i_log afviser en importeret tekst, så længe den har publiceringshistorik)
    renset = ("SELECT count(*)||'/'||count(*) FILTER (WHERE ce.efter->>'tekst' = '[tekst fjernet]' AND ce.foer IS NULL AND cs.renset_at IS NOT NULL) "
              "FROM change_event ce JOIN change_set cs ON cs.id = ce.change_set_id WHERE ce.tabel = 'narrative'")
    poster = tal(k.db, "SELECT count(*) FROM change_event WHERE tabel = 'narrative'")
    krav(poster > 0, "importen har ingen logførte tekster at rense")
    psql(k.db, "BEGIN; ALTER TABLE change_event DISABLE TRIGGER USER; UPDATE change_event SET efter = jsonb_set(efter, '{tekst}', '\"[tekst fjernet]\"') - 'fts' "
               "WHERE tabel = 'narrative'; ALTER TABLE change_event ENABLE TRIGGER USER; UPDATE change_set SET renset_at = now() WHERE id IN "
               "(SELECT change_set_id FROM change_event WHERE tabel = 'narrative'); COMMIT")
    psql(k.db, KONTROL / "tillaeg-genaabn.sql", "-v", f"import_id={k.import_id}")
    krav(psql(k.db, renset) == f"{poster}/{poster}", "fortrydelsen skrev en renset tekst tilbage i ændringsloggen")
    krav(k.koersel() == 2 and person(k, "ed", True) is None and person(k, "va") is None, "fortrydelsen eller genåbningen")
    krav(koordinater(k) == koor_foer, "de gemte koordinater er ikke som før importen efter fortrydelsen")
    koer(k, "faerdig")
    efterproev(k)
    krav(koordinater(k)[1] == antal > 0, "kørsel 2 giver ikke de samme gemte koordinater")
    krav(tal(k.db, f"SELECT count(DISTINCT koersel) FROM private.creation_import_disposition WHERE import_id='{k.import_id}'") == 2, "kørsel 2 har ikke egne rækker")
    ok("kørsel 1, fortryd, genåbn og kørsel 2 giver det samme resultat, og en renset tekst i importens log kommer ikke igen med fortrydelsen")


def familier(k, post):
    """Personens familier som partner: [(antal partnere, antal børn)], sorteret."""
    return sorted(tuple(map(int, x.split("|"))) for x in psql(k.db, "SELECT count(*) FILTER (WHERE m.rolle='partner')||'|'||count(*) FILTER (WHERE m.rolle='barn') "
        f"FROM family_member p JOIN family_member m USING (family_id) WHERE p.person_id={person(k, post)} AND p.rolle='partner' GROUP BY family_id").splitlines())


def forloeb_huller(b, t0, tmp):
    """»Gift med NN« uden forslag, en slægtstekst uden persona og to alternative ægtefæller på én markør."""
    print("dækningshuller før hovedgodkendelsen", flush=True)
    k = Kaede(b.kopi(t0, "hul"), tmp / "hul", "huller")
    for barn, foraelder in (("gb", "gn"), ("ab", "al")):   # børnene af »En datter« i postens klausul »En datter.«; spændet er målt i postens tekst (som eksporten)
        fra, til = psql(k.db, f"SELECT post_char_from||' '||post_char_to-1 FROM private.source_observation WHERE id='{k.poster[foraelder]['clauses'][2]}'").split()
        k.par.append({"art": "foraeldre_par", "noegle": f"{k.poster[barn]['key']}:{k.poster[foraelder]['key']}", "vaerdi": {
            "input_sha256": "a" * 64, "konfidens": "sikker", "kuld": None, "klausuler": [{"occurrence_key": k.poster[foraelder]["occurrence_key"], "char_from": int(fra),
                "char_to": int(til), "ref": {"count": 1, "gen_local": None, "gen_through": None, "nr_from": None, "nr_to": None, "section": None, "sex": "kvinde",
                                             "uncertain": False}}]}})
    r = koer(k, "venter_paa_daekning", "godkendelse")
    aabne = {(x["record_key"].split("/")[0], x["art"]): x for x in r["aabne_kort"]}
    krav(set(aabne) == {("gn", "aegteskab"), ("st", "hovedpost"), ("st", "aegteskab")} and dispositioner(k, "hovedpost") == {}, f"huller: {sorted(aabne)}")
    fil = k.mappe / aabne[("gn", "aegteskab")]["fil"]
    krav(fil.stat().st_mode & 0o777 == 0o600 and [x["klausuler"] for x in json.loads(fil.read_text(encoding="utf-8")) if x["record_key"].startswith("gn/")]
         == [["Gift med NN."]], "hullets klausul står ikke i en privat fil")
    s = aabne[("gn", "aegteskab")]["svar"][0]
    k.disponer(s["praedikat"], s["noegle"], s["valg"][0])
    s = aabne[("st", "hovedpost")]["svar"][0]
    k.disponer(s["praedikat"], s["noegle"], s["valg"][0])
    ok("hullerne vises, før hovedgodkendelsen fryses: »Gift med NN« uden forslag og slægtsteksten")
    en = k.kopi(b.kopi(k.db, "en"), tmp / "en")   # samme import, hvor redaktøren vælger det ene alternativ fra i hovedgodkendelsen
    en.disponer("aegteskab", en.poster["al"]["alle_vielser"][1], "ikke_oprettet")
    nej = k.kopi(b.kopi(k.db, "nej"), tmp / "nej")   # samme import, hvor ingen af alternativerne har et årstal: begge får et dødskort i tillægget
    for x, partnere, fam in ((k, 2, [(1, 1), (2, 0), (2, 0)]), (en, 1, [(1, 1), (2, 0)]), (nej, 1, [(1, 1), (2, 0)])):
        koer(x, "stoppet", "relationspersona")
        aar = FOEDT.pop("al") if x is nej else None
        x.udtraek()
        if x is nej:
            FOEDT["al"] = aar
            c = koer(x, "venter_paa_doedsgrundlag", "tillaeg")["aabne_kort"]
            krav(len(c) == 2 and all(y["noegle"]["persona_key"].startswith("al/") for y in c), f"alternativernes dødskort: {[y['noegle'] for y in c]}")
            x.svar(c[0], "afdoed")
            x.svar(c[1], "nej")
        koer(x, "faerdig")
        krav(tal(x.db, f"SELECT count(*) FROM private.import_daekning('{x.import_id}') WHERE hul>0") == 0
             and psql(x.db, f"SELECT status FROM private.creation_import WHERE id='{x.import_id}'") == "skrevet", "dækningen eller status")
        krav(familier(x, "gn") == [(1, 1)], f"»Gift med NN«: barnet er ikke i en familie med den kendte forælder: {familier(x, 'gn')}")
        krav(familier(x, "al") == fam, f"alternativerne: {familier(x, 'al')}, ventede {fam}")
        bundet = tal(x.db, f"SELECT count(*) FROM private.source_persona p JOIN private.source_persona_identity i ON i.source_persona_id=p.id AND i.decision_status="
                           f"'accepted' WHERE p.source_id={KILDE} AND left(p.persona_key,5)='{x.poster['al']['key']}#'")
        krav(bundet == partnere, f"{bundet} ægtefæller oprettet, ventede {partnere}")
    ok("»Gift med NN« er dækket, og barnet står i en familie med den kendte forælder")
    ok("to alternativer på én markør: uden svar bliver begge til ægteskaber; er det ene disponeret, eller får det »nej« på dødskortet, kun det andet. Barnet står i alle tilfælde kun hos posten selv")
    d = Kaede(b.kopi(t0, "du"), tmp / "du", "dublet")
    en = d.kopi(b.kopi(d.db, "de"), tmp / "de")
    koer(d, "stoppet", "relationspersona")
    d.udtraek()
    r = koer(d, "venter_paa_daekning", "daekning")
    krav([(x["art"], x["hul"]) for x in r["aabne_kort"]] == [("aegteskab", 1)], f"dubletten: {r['aabne_kort']}")
    en.disponer("aegteskab", en.poster["ad"]["alle_vielser"][0], "ikke_oprettet")
    koer(en, "stoppet", "relationspersona")
    en.udtraek()
    koer(en, "faerdig")
    ok("to forslag med samme citat parkeres af udtrækket: hullet ses først ved dækningen, og én disposition i hovedgodkendelsen lukker det")


def forloeb_nej(b, t0, tmp):
    """Uafhængigt review af e83fb713, fund 1: »nej« på dødskortet for en hovedpost, der er sin egen person, afgøres, før hovedgodkendelsen fryses, og
    kæden når til en skrevet import i kørsel 1, uden at personen eller hendes ægtefælle bliver oprettet."""
    print("»nej« på en hovedpost, der er sin egen person", flush=True)
    k = Kaede(b.kopi(t0, "nej1"), tmp / "nej1", "nej")
    foer = tal(k.db, "SELECT count(*) FROM person")
    k.svar(kort(koer(k, "venter_paa_doedsgrundlag", "godkendelse"), "nb")["nb"], "nej")
    c = kort(koer(k, "venter_paa_identitet", "godkendelse"), "nb")["nb"]
    krav(c["valg"] == ["opret_ikke"] and dispositioner(k, "hovedpost") == {} and not list((k.mappe / "rygrad" / "k1").glob("*godkendelse*")),
         f"»nej« er ikke afgjort før frysningen: {c['valg']}")
    k.svar(c, "opret_ikke")
    # Slægtskortet stilles efter identitetskortene (review af 80200407, fund E): kun for poster, der stadig oprettes selv.
    k.svar(kort(koer(k, "venter_paa_disposition", "godkendelse"), "up")["up"], "tillaeg-5")
    koer(k, "stoppet", "relationspersona")
    krav(dispositioner(k, "hovedpost") == {k.poster["nb"]["key"]: {"grund": "ikke_oprettet"}} and dispositioner(k, "doedsgrundlag") == {}
         and set(dispositioner(k, "identitet")) == {k.persona("oa"), k.persona("up")}, "hovedgodkendelsens rækker")
    k.udtraek()
    r = koer(k, "faerdig")
    krav(next(t for t in r["trin"] if t["navn"] == "tillaeg")["status"] == "trin_tomt", "den udtagne posts ægtefælle er nået til tillægget")
    krav(k.koersel() == 1 and psql(k.db, f"SELECT status FROM private.creation_import WHERE id='{k.import_id}'") == "skrevet", "importen er ikke skrevet i kørsel 1")
    krav(tal(k.db, f"SELECT count(*) FROM private.import_daekning('{k.import_id}') WHERE hul>0") == 0, "dækningen har huller")
    krav(person(k, "nb") is None and person(k, "nb", True) is None and person(k, "oa") and person(k, "up")
         and tal(k.db, "SELECT count(*) FROM person") == foer + 2, "der er oprettet andre end de to almindelige poster")
    ok("»nej« på en hovedpost uden klynge: afgjort før frysningen, dækningen er fuld i kørsel 1, og hverken hun eller ægtefællen er oprettet")


def forloeb_svar(b, t0, tmp):
    """Review af 80200407, fund A-E: et svar, et senere trin ikke læser, stopper, før hovedgodkendelsen fryses. Før blev personen oprettet en gang til
    (`prod_person` med ny_person) og ægtefællen oprettet (`ikke_oprettet` med en forældet vielsesnøgle), og dækningen var grøn begge gange."""
    print("svar, der modsiger hinanden eller peger forbi importen", flush=True)
    k = Kaede(b.kopi(t0, "svar"), tmp / "svar", "svar")
    foer, rigtig = tal(k.db, "SELECT count(*) FROM person"), k.poster["pp"]["vielse"]
    ikke_frosset = lambda: krav(dispositioner(k, "hovedpost") == {} and not list((k.mappe / "rygrad" / "k1").glob("*godkendelse*")), "hovedgodkendelsen er frosset")  # noqa: E731
    c = kort(koer(k, "venter_paa_identitet", "klynge-a"), "bp", "ju")
    k.svar(c["bp"], "ny_person")
    k.svar(c["ju"], "kort_samme:990102")
    k.disponer("hovedpost", k.poster["bp"]["key"], "prod_person")
    foraeldet = rigtig.split("#")[0] + "#" + "0" * 64
    k.disponer("aegteskab", foraeldet, "ikke_oprettet")
    r = koer(k, "stoppet", "godkendelse")
    krav(r["fejl"].startswith("KAEDE_SVAR_UKENDT_NOEGLE") and foraeldet in r["fejl"] and rigtig in r["fejl"], r["fejl"])
    ikke_frosset()
    k.fjern("aegteskab")
    k.disponer("klausul", k.poster["pp"]["occurrence_key"], "ikke_aegteskab-1")   # vielsen har et forslag, så forekomsten har ingen fri markør
    r = koer(k, "stoppet", "godkendelse")
    krav(r["fejl"].startswith("KAEDE_SVAR_FOR_MANGE_MARKOERER") and rigtig in r["fejl"], r["fejl"])
    ikke_frosset()
    k.fjern("klausul")
    k.disponer("aegteskab", rigtig, "ikke_oprettet")
    ok("en forældet vielsesnøgle og et klausulsvar uden fri markør stopper med nøglen, før hovedgodkendelsen fryses")
    c = kort(koer(k, "venter_paa_identitet", "godkendelse"), "bp")["bp"]
    krav(c["valg"] == ["kort_samme", "opret_ikke"], f"kortet for prod_person: {c}")
    ikke_frosset()
    ude = k.kopi(b.kopi(k.db, "svar_ude"), tmp / "svar_ude")   # begge kortets svar fører til en skrevet import
    for x, valg in ((k, "kort_samme"), (ude, "opret_ikke")):
        x.svar(c, valg)
        koer(x, "stoppet", "relationspersona")   # intet slægtskort for ju: posten bindes til en person, der findes i forvejen
        krav(dispositioner(x, "slaegt") == {} and dispositioner(x, "hovedpost") == {x.poster["bp"]["key"]: {"grund": "prod_person"}}, "hovedgodkendelsens rækker")
        x.udtraek()
        koer(x, "faerdig")
        krav(tal(x.db, f"SELECT count(*) FROM private.import_daekning('{x.import_id}') WHERE hul>0") == 0
             and psql(x.db, f"SELECT status FROM private.creation_import WHERE id='{x.import_id}'") == "skrevet", "dækningen eller status")
        krav(person(x, "bp") == (990101 if valg == "kort_samme" else None) and person(x, "ju") == 990102, "posterne er ikke bundet til de personer, der findes i forvejen")
        krav(person(x, "pp") is not None and person(x, "pp", True) is None and tal(x.db, "SELECT count(*) FROM person") == foer + 1,
             "der er oprettet andre end Palle: en dublet eller hans ægtefælle")
    ok("»prod_person« kræver kort_samme eller opret_ikke: ingen dublet, og ægtefællen i den disponerede vielse er ikke oprettet")
    findes_i_forvejen(b, t0, tmp)
    to_poster_til_samme_person(b, t0, tmp)
    aegtefaellen_findes_i_forvejen(b, t0, tmp)


def prod_person(db, pid, navn, aar, privat=False):
    """En opdigtet afdød, der står i databasen før importen, med navn og fødselsår som fixturens egne (tillaeg-opsaet.sql)."""
    psql(db, f"SELECT set_config('request.jwt.claim.sub','{ACTOR}',false); INSERT INTO public.person(id,staged,levende,privat) VALUES ({pid},false,false,{str(privat).lower()}); "
             f"SELECT public.red_upsert_fakta('person',{pid},'navn','{navn}',NULL,NULL,NULL,NULL,'Opdigtet'); "
             f"SELECT public.red_upsert_fakta('person',{pid},'fødsel',NULL,'{aar}-01-01','{aar}-12-31',NULL,'{aar}','Opdigtet')")


def staar_paa(db, *personer):
    """Alt, der står på personerne: rækken selv, deres fakta og deres familieforbindelser."""
    ids = ",".join(map(str, personer))
    return psql(db, f"SELECT row(p.*)::text FROM public.person p WHERE id IN ({ids}) UNION ALL SELECT row(f.*)::text FROM public.fact f WHERE subjekt_type='person' AND "
                    f"subjekt_id IN ({ids}) UNION ALL SELECT row(m.*)::text FROM public.family_member m WHERE person_id IN ({ids}) ORDER BY 1")


def par(k, barn, foraelder, klausul=2):
    """Et godkendt forældrepar af »En datter« i forælderens klausul »En datter.«, som krydstjekket ville give det; spændet er målt i postens tekst (#864)."""
    fra, til = psql(k.db, f"SELECT post_char_from||' '||post_char_to-1 FROM private.source_observation WHERE id='{k.poster[foraelder]['clauses'][klausul]}'").split()
    return {"art": "foraeldre_par", "noegle": f"{k.poster[barn]['key']}:{k.poster[foraelder]['key']}", "vaerdi": {
        "input_sha256": "a" * 64, "konfidens": "sikker", "kuld": None, "klausuler": [{"occurrence_key": k.poster[foraelder]["occurrence_key"], "char_from": int(fra),
            "char_to": int(til), "ref": {"count": 1, "gen_local": None, "gen_through": None, "nr_from": None, "nr_to": None, "section": None, "sex": "kvinde",
                                         "uncertain": False}}]}}


def skrevet_med_opgaver(k, opgaver, hvad):
    krav(psql(k.db, f"SELECT status FROM private.creation_import WHERE id='{k.import_id}'") == "skrevet"
         and tal(k.db, f"SELECT count(*) FROM private.import_daekning('{k.import_id}') WHERE hul>0") == 0, f"{hvad}: importen er ikke skrevet med fuld dækning")
    igen = k.driver()
    krav(igen["allerede_skrevet"] is True and igen["opgaver"] == opgaver, f"{hvad}: genkørslen viser {igen.get('opgaver')}, ventede {opgaver}")


def findes_i_forvejen(b, t0, tmp):
    """Klik-arkets review 23/12, fund 1: »samme person« på en forælder (gn) og på et barn (ab) i et godkendt par stoppede S8 (prod_person), efter at
    hovedgodkendelsen var låst. Nu udelades leddene, søskende (gb under al) skrives, og leddene står som opgaver, før godkendelsen fryses."""
    print("forælder og barn, der findes i databasen i forvejen", flush=True)
    k = Kaede(b.kopi(t0, "findes"), tmp / "findes", "huller")
    prod_person(k.db, 990111, "Gorm Nøddebo", 1714, privat=True)
    prod_person(k.db, 990112, "Aase Lindeskov", 1743)
    # #909: hun er registreret som død i år, så gæster ser hende ikke endnu. Importen må stadig knytte posten til hende.
    psql(k.db, f"SELECT set_config('request.jwt.claim.sub','{ACTOR}',false); SELECT public.red_upsert_fakta('person',990112,'død',NULL,current_date,current_date,NULL,'i år','Opdigtet')")
    k.par += [par(k, "gb", "gn"), par(k, "ab", "al"), par(k, "gb", "al")]
    c = kort(koer(k, "venter_paa_identitet", "klynge-a"), "gn", "ab")
    k.svar(c["gn"], "kort_samme:990111")
    k.svar(c["ab"], "kort_samme:990112")
    # Serveren binder heller ikke en hovedpost til en person, der er skjult for læserne (person_offentlig)
    synlig = lambda ja: psql(k.db, f"UPDATE public.person SET privat={'false' if ja else 'true'} WHERE id=990111")  # noqa: E731
    r = koer(k, "stoppet", "godkendelse")
    krav(r["fejl"].startswith("KAEDE_MAALPERSON_SKJULT") and "990111" in r["fejl"] and dispositioner(k, "identitet") == {}
         and not list((k.mappe / "rygrad" / "k1").glob("*godkendelse*")), r["fejl"])
    synlig(True)
    r = koer(k, "venter_paa_daekning", "godkendelse")
    rk = {x: k.poster[x]["key"] for x in k.poster}
    opgaver = [{"art": "foraelder_mangler", "barn": rk["ab"], "foraelder": rk["al"], "findes": [rk["ab"]]},
               {"art": "foraelder_mangler", "barn": rk["gb"], "foraelder": rk["gn"], "findes": [rk["gn"]]}]
    krav(r["opgaver"] == opgaver and dispositioner(k, "identitet") == {}, f"opgaverne før frysningen: {r.get('opgaver')}")
    for x in r["aabne_kort"]:
        s = x["svar"][0]
        if not any(a["noegle"].get("record_key") == s["noegle"] and a["noegle"].get("praedikat") == s["praedikat"] for a in k.afg):
            k.disponer(s["praedikat"], s["noegle"], s["valg"][0])
    foer = staar_paa(k.db, 990111, 990112)
    # Skjules hun, efter at hovedgodkendelsen er låst, kan kun serveren sige det; intet er tabt: kæden går videre, når hun er synlig igen
    koer(k, "venter_paa_autorisation", "identitetsregel", stop_foer="identitetsregel")
    synlig(False)
    r = koer(k, "stoppet", "identitetsregel")
    krav("IMPORT_REGEL_ORIGIN_INVALID" in r["fejl"] and person(k, "gn") is None, r["fejl"])
    synlig(True)
    koer(k, "stoppet", "relationspersona")
    k.udtraek()
    r = koer(k, "faerdig")
    krav(r["opgaver"] == opgaver, r.get("opgaver"))
    krav(person(k, "gn") == 990111 and person(k, "ab") == 990112, "posterne er ikke bundet til de personer, der findes i forvejen")
    krav(psql(k.db, "SELECT public.person_offentlig(990112)").strip() == "f", "den nyligt døde er ikke skjult for gæster")
    krav(familier(k, "al") == [(1, 1), (2, 0), (2, 0)], f"familierne hos al: {familier(k, 'al')} (søskende skal skrives)")
    krav(tal(k.db, f"SELECT count(*) FROM family_member WHERE person_id={person(k, 'gb')} AND rolle='barn'") == 1, "gb står ikke som barn i al's familie")
    krav(staar_paa(k.db, 990111, 990112) == foer, "importen har skrevet på en person, der fandtes i forvejen")
    skrevet_med_opgaver(k, opgaver, "forælder og barn")
    ok("en skjult person på en hovedpost stopper, før hovedgodkendelsen fryses; skjules hun senere, går kæden videre, når hun er synlig igen")
    ok("»samme person« på en forælder og et barn: importen bliver skrevet, søskende står i familien, og leddene er opgaver, før godkendelsen låses")


def to_poster_til_samme_person(b, t0, tmp):
    """Klik-arket lader projektejeren bekræfte, at to af bogens poster er den samme person i databasen: serveren skal så også tage imod dem begge."""
    print("to poster bundet til den samme person, der findes i forvejen", flush=True)
    k = Kaede(b.kopi(t0, "to"), tmp / "to")
    prod_person(k.db, 990115, "Kai Kornblomst", 1708)
    for x in k.poster.values():
        if x.get("vielse"):
            k.disponer("aegteskab", x["vielse"], "ikke_oprettet")
    c = kort(koer(k, "venter_paa_identitet", "klynge-a"), "kk1", "kk2")
    k.svar(c["kk1"], "kort_samme:990115")
    k.svar(c["kk2"], "kort_samme:990115")
    k.svar(kort(koer(k, "venter_paa_doedsgrundlag", "godkendelse"), "kk2")["kk2"], "afdoed")
    foer = staar_paa(k.db, 990115)
    koer(k, "stoppet", "relationspersona")
    k.udtraek()
    koer(k, "faerdig")
    krav(person(k, "kk1") == person(k, "kk2") == 990115 and staar_paa(k.db, 990115) == foer, "begge poster skal være bundet til personen, og intet må stå nyt på hende")
    krav(psql(k.db, f"SELECT status FROM private.creation_import WHERE id='{k.import_id}'") == "skrevet"
         and tal(k.db, f"SELECT count(*) FROM private.import_daekning('{k.import_id}') WHERE hul>0") == 0, "importen er ikke skrevet med fuld dækning")
    ok("to poster bundet til den samme person: begge bindinger står, og importen bliver skrevet")


def aegtefaellen_findes_i_forvejen(b, t0, tmp):
    """Fund 1 og 2: hovedpersonen (pp) og ægtefællen findes begge i forvejen; og en skjult ægtefælle hos en hovedperson, importen selv opretter."""
    print("ægtefællen findes i databasen i forvejen", flush=True)
    for navn, pp_findes, skjult in (("beg", True, False), ("skj", False, True)):
        k = Kaede(b.kopi(t0, "aegt_" + navn), tmp / ("aegt_" + navn), "svar")
        prod_person(k.db, 990114, "Sofie Strandlund", 1724, privat=skjult)
        if pp_findes:
            prod_person(k.db, 990113, "Palle Pilehave", 1723)
        c = kort(koer(k, "venter_paa_identitet", "klynge-a"), "bp", "ju", *(["pp"] if pp_findes else []))
        k.svar(c["bp"], "kort_samme:990101")
        k.svar(c["ju"], "kort_samme:990102")
        if pp_findes:
            k.svar(c["pp"], "kort_samme:990113")
        koer(k, "stoppet", "relationspersona")
        k.udtraek()
        k.svar(kort(koer(k, "venter_paa_identitet", "klynge-b"), "pp")["pp"], "kort_samme:990114")
        if skjult:
            r = koer(k, "stoppet", "tillaeg")
            krav(r["fejl"].startswith("KAEDE_MAALPERSON_SKJULT") and "990114" in r["fejl"] and not list((k.mappe / "rygrad" / "k1").glob("*-tillaeg.json")), r["fejl"])
            psql(k.db, "UPDATE public.person SET privat=false WHERE id=990114")   # gjort synlig i Redaktionen
        r = koer(k, "faerdig")
        opgaver = [{"art": "aegteskab_mangler", "post": k.poster["pp"]["key"], "antal": 1}] if pp_findes else None
        krav(r.get("opgaver") == opgaver, f"{navn}: {r.get('opgaver')}")
        krav(person(k, "pp", True) == 990114 and tal(k.db, "SELECT count(*) FROM family_member WHERE person_id IN (990113,990114)") == 0, f"{navn}: bindingen eller familien")
        krav(tal(k.db, f"SELECT count(*) FROM private.creation_import_udskudt WHERE import_id='{k.import_id}' AND person_id=990114 AND status='forberedt'") == int(not pp_findes),
             f"{navn}: køen til aktiveringen")
        if pp_findes:
            skrevet_med_opgaver(k, opgaver, navn)
    ok("hovedperson og ægtefælle findes begge i forvejen: importen bliver skrevet, og ægteskabet er en opgave")
    ok("en skjult ægtefælle stopper, før tillægget fryses, og kommer med, når personen er gjort synlig")


def tilstand_er_bundet(k, b):
    """Kædemappen må ikke bruges mod en anden base (heller ikke en nøjagtig kopi i samme klynge) eller i en anden kørselsform."""
    global LOKAL
    sql = "SELECT (SELECT count(*) FROM person)||'/'||(SELECT count(*) FROM private.reimport_event)||'/'||(SELECT count(*) FROM private.source_persona_identity_candidate_run)"
    base, lokal = k.db, LOKAL
    foer = {f: f.read_bytes() for f in (k.mappe / "rygrad").rglob("*.json")}

    def afvist(hvad, felt):
        audit = psql(k.db, sql)
        try:
            r = k.driver()
        except rc.KaedeFejl as f:
            krav(f.kode == "KAEDE_FROSSEN_AFVIGER" and felt in str(f), f"{hvad}: {f}")
        else:
            krav(False, f"{hvad} blev godtaget: {r['status']} ved {r.get('stoppet_ved')}")
        krav(psql(k.db, sql) == audit and {f: f.read_bytes() for f in (k.mappe / "rygrad").rglob("*.json")} == foer, f"{hvad} ændrede noget")
    try:
        k.db = b.kopi(base, "tom_anden")
        afvist("samme mappe mod en kopi af basen", "base, base_oid")
        k.db, LOKAL = base, not lokal
        if lokal:   # over TCP (CI) kan flaget ikke slås til
            afvist("øvelsens mappe uden --lokal-kopi", "lokal_kopi")
    finally:
        k.db, LOKAL = base, lokal
    ok("den frosne tilstand kan kun bruges mod den base og i den kørselsform, den er lavet med")


def runneren_kan_ikke_flyttes(b, t0, tmp):
    """Uafhængigt review af e83fb713, fund 2: uden --lokal-kopi læser Rscript ~/.Renviron. Peger den på en anden base med den samme import, ville
    prøven og skrivningen gå derhen, mens psql og gaten læste den rigtige."""
    global LOKAL
    lokal, vagter = LOKAL, (rc.TILLAEG_UNDERSTOETTET, rc.GATE_REGISTRERING_UNDERSTOETTET)
    k, lokke = Kaede(b.kopi(t0, "tom_ret"), tmp / "ret", "tom"), b.kopi(t0, "tom_lokke")
    k.renviron = k.mappe / "renviron"
    foer = psql(lokke, AUDIT)
    try:
        LOKAL, rc.TILLAEG_UNDERSTOETTET, rc.GATE_REGISTRERING_UNDERSTOETTET = False, True, True
        k.renviron.write_text(f"PGDATABASE={lokke}\n", encoding="utf-8")
        r = koer(k, "stoppet", "godkendelse")
        krav("KAEDE_MAAL_AFVIGER" in r["fejl"] and lokke not in r["fejl"], r["fejl"])
        krav(psql(lokke, AUDIT) == psql(k.db, AUDIT) == foer, "runneren skrev i en af baserne")
        k.renviron.write_text(f"PGDATABASE={k.db}\n", encoding="utf-8")   # den samme base: ~/.Renviron må gerne give forbindelsen
        koer(k, "venter_paa_autorisation", "godkendelse", stop_foer="godkendelse")
    finally:
        LOKAL, (rc.TILLAEG_UNDERSTOETTET, rc.GATE_REGISTRERING_UNDERSTOETTET) = lokal, vagter
    ok("runneren stopper, når ~/.Renviron peger på en anden base end psql, også en base med den samme import")


def forloeb_tom(b, t0, tmp):
    print("tomt tillæg", flush=True)
    runneren_kan_ikke_flyttes(b, t0, tmp)
    k = Kaede(b.kopi(t0, "tom"), tmp / "tom", "tom")
    koer(k, "stoppet", "relationspersona")
    tilstand_er_bundet(k, b)
    k.udtraek()
    r = koer(k, "faerdig")   # genkørslen mod den samme base bruger den samme mappe
    st = {t["navn"]: t["status"] for t in r["trin"] if "status" in t}
    krav(st["tillaeg"] == st["identitetsregel-aegtefaelle"] == "trin_tomt", f"et tomt tillæg skal være trin_tomt: {st}")
    krav(psql(k.db, f"SELECT status FROM private.creation_import WHERE id='{k.import_id}'") == "skrevet", "importen er ikke skrevet")
    ok("en import uden ægtefæller: tillægget er trin_tomt, og importen bliver skrevet")


def main():
    krav(len(sys.argv) >= 3, "brug: test-import-tillaeg.py <skabelonbase> <præfiks> [forløb ...]")
    miljoe()
    alle = {"tom": forloeb_tom, "nej": forloeb_nej, "huller": forloeb_huller, "svar": forloeb_svar, "fuld": forloeb_fuld}
    b = Baser(sys.argv[2])
    tmp = Path(tempfile.mkdtemp(prefix="tillaeg-"))
    try:
        t0 = b.kopi(sys.argv[1], "t0")
        opsaet(t0, tmp / "fx")
        for navn in sys.argv[3:] or alle:
            alle[navn](b, t0, tmp)
        svar = json.dumps(UDDATA, ensure_ascii=False)
        krav(not re.search(r"Fyrreskov|Pilegaard|Birkemose|Havnegaard|Alfadal|Kornblomst|Malurth|Nøddebo|Lindeskov|Betasen|Julkilde|Pilehave|Strandlund|opdigtet frue|Gift med|† 1850|g\. m\.", svar), "bogens tekst står i driverens uddata")
        ok("bogens tekst står ikke i driverens uddata")
    finally:
        if os.environ.get("TILLAEG_BEHOLD"):
            print("beholdt:", tmp, *b.egne)
        else:
            b.ryd()
            shutil.rmtree(tmp, ignore_errors=True)
    print("TILLAEG_TEST_OK")


if __name__ == "__main__":
    main()
