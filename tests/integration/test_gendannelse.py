"""Hele vejen med en rigtig Postgres 17: vejledningen gendanner den nyeste kopi i et nyt projekt, og gæsten ser det samme som før.

Alle data er opdigtede. Kommandoerne trækkes ud af docs/runbooks/gendan-fra-sikkerhedskopi.md og køres i zsh, som de står, mod en
efterlignet Supabase-base; filerne lægges op i en attrap. Udpakning, net og sletning efterlignes.
Kører kun lokalt (se tests/ikke-i-ci.txt):  python -m pytest tests/integration/test_gendannelse.py -q -p no:cacheprovider
"""
import fcntl
import hashlib
import json
import os
import pty
import re
import select
import struct
import subprocess
import sys
import tempfile
import termios
import threading
import time
from collections import Counter
from http.server import ThreadingHTTPServer
from pathlib import Path

import pytest

ROD = Path(__file__).resolve().parents[2]
VAERK = ROD / "tools/sikkerhedskopi"
sys.path.insert(0, str(VAERK))
import laeg_op  # noqa: E402
from test_laeg_op import Server, klargoer  # noqa: E402
B = Path("/opt/homebrew/opt/postgresql@17/bin")
MILJOE = {"PATH": "/usr/bin:/bin", "LC_ALL": "C", "LANG": "C"}
VEJLEDNING = (ROD / "docs/runbooks/gendan-fra-sikkerhedskopi.md").read_text()
NY_ID = "opdigtetopdigtetopdi"
FILER = {f"portraet/{i}.jpg": f"opdigtet {i}" for i in range(1, 7)}
LUK_STANDARD = "".join(f"ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON {x} FROM anon, authenticated, service_role;"
                       for x in ("TABLES", "SEQUENCES", "FUNCTIONS"))
NYT_PROJEKT = """
GRANT anon, authenticated, service_role TO postgres WITH INHERIT TRUE, SET TRUE;
GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;
GRANT ALL ON SCHEMA public TO postgres;
GRANT USAGE ON SCHEMA extensions, auth, storage TO postgres, anon, authenticated, service_role;
ALTER TABLE auth.users ADD encrypted_password text, ADD banned_until timestamptz;
CREATE TABLE auth.identities(id uuid PRIMARY KEY, user_id uuid REFERENCES auth.users(id) ON DELETE CASCADE);
GRANT ALL ON ALL TABLES IN SCHEMA auth, storage TO postgres WITH GRANT OPTION;
GRANT SELECT ON storage.objects TO anon, authenticated;
GRANT EXECUTE ON FUNCTION auth.uid() TO PUBLIC;
ALTER TABLE storage.objects OWNER TO postgres;
""" + "".join(f"ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON {x} TO postgres, anon, authenticated, service_role;"
              for x in ("TABLES", "SEQUENCES", "FUNCTIONS"))
# 15 er uden svar om nulevende, 16 en kladde, 17 privat, 18-20 nulevende, og 13 er koblet til 18. 1-6 har et billede, 1-10 en tekst.
DATA = """
INSERT INTO auth.users(id,email,encrypted_password) SELECT ('00000000-0000-0000-0000-00000000000'||g)::uuid, 'opdigtet'||g||'@example.invalid', 'x' FROM generate_series(1,4) g;
INSERT INTO auth.identities SELECT gen_random_uuid(), id FROM auth.users;
INSERT INTO public.profiles(id,rolle,email) SELECT id, CASE WHEN email LIKE '%4@%' THEN 'medlem' ELSE 'redaktion' END, email FROM auth.users;
INSERT INTO public.source(id,slags,titel,aar) VALUES (1,'andet','Opdigtet kilde',1900),(2,'DAA-udgave','Opdigtet udgave',1901);
INSERT INTO public.person(id,visning_navn,levende) SELECT g,'Opdigtet Person '||g, g IN (18,19,20) FROM generate_series(1,20) g;
INSERT INTO public.estate(id,navn) VALUES (1,'Opdigtet Gods');
INSERT INTO public.family(id,type) VALUES (1,'vielse'),(2,'vielse');
INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (1,1,'partner'),(1,2,'partner'),(1,3,'barn'),(2,4,'partner'),(2,5,'partner'),(2,19,'barn');
INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) SELECT g,'person',g,'titel' FROM generate_series(1,20) g;
INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) VALUES (21,'estate',1,'navn');
INSERT INTO public.assertion(id,target_type,target_id,vaerdi_tekst) SELECT id,'fact',id,'opdigtet' FROM public.fact;
INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status) SELECT 'fact',target_id,id,'afklaret' FROM public.assertion;
INSERT INTO public.citation(assertion_id,source_id) SELECT id,1 FROM public.assertion;
INSERT INTO public.narrative(id,subjekt_type,subjekt_id,tekst) SELECT g,'person',g,'Opdigtet tekst '||g FROM generate_series(1,10) g;
INSERT INTO public.media(id,slags,titel,storage_path,upload_status,maa_publiceres) SELECT g,'portræt','Opdigtet billede','portraet/'||g||'.jpg','klar',true FROM generate_series(1,6) g;
INSERT INTO public.relation(id,subjekt_type,subjekt_id,rolle,objekt_type,objekt_id) SELECT g,'person',g,'afbildet','media',g FROM generate_series(1,6) g;
INSERT INTO public.media(id,slags,titel,storage_path,upload_status,maa_publiceres) VALUES (7,'portræt','Opdigtet kladde','portraet/7.jpg','kladde',true);
INSERT INTO storage.objects(bucket_id,name) SELECT 'media', storage_path FROM public.media WHERE id < 7;
INSERT INTO public.haendelse(id,subjekt_type,subjekt_id,narrative_id,noegle,klausul,feed_status) SELECT g,'person',g+5,g+5,'n'||g,'Opdigtet','interessant' FROM generate_series(1,3) g;
INSERT INTO public.relation(id,subjekt_type,subjekt_id,rolle,objekt_type,objekt_id) VALUES (7,'person',13,'samme_som','person',18);
UPDATE public.person SET levende=NULL WHERE id=15; UPDATE public.person SET staged=true WHERE id=16; UPDATE public.person SET privat=true WHERE id=17;
UPDATE public.media SET maa_publiceres=false WHERE id=5; UPDATE public.narrative SET privat=true WHERE id=8;
UPDATE public.haendelse SET feed_status='skjult' WHERE id=2;
INSERT INTO public.note(target_type,target_id,indhold,privat) VALUES ('person',1,'Opdigtet note',false),('person',2,'Opdigtet note',true);
INSERT INTO public.story(subjekt_type,subjekt_id,skabt_af,tekst,status) VALUES ('person',1,'00000000-0000-0000-0000-000000000001','Opdigtet','publiceret'),('person',2,'00000000-0000-0000-0000-000000000001','Opdigtet','kladde');
INSERT INTO public.person_external_id(person_id,source_id,linje,nr) VALUES (9,2,'I','4'),(17,2,'I','5');
INSERT INTO public.citation(assertion_id,source_id,side) SELECT id,2,'5' FROM public.assertion;
SET session_replication_role = replica;  -- navnet er ellers en projektion af fakta
UPDATE public.person SET visning_navn='Opdigtet Person '||id;
SET session_replication_role = origin;
SELECT setval(pg_get_serial_sequence('public.'||t,'id'),1000) FROM unnest(ARRAY['person','fact','assertion','relation','family','conclusion','citation','haendelse']) t;
"""


def koer(*arg, ind=None, tilladt=(0,)):
    p = subprocess.run([str(a) for a in arg], input=ind, capture_output=True, text=True, env=MILJOE, timeout=300)
    assert p.returncode in tilladt, p.stderr[-2000:]
    return p


class Klynge:
    def __init__(self, mappe):
        self.mappe = mappe
        self.log = Path(mappe) / "log"
        self.til = ("-h", mappe, "-p", "54391")

    def sql(self, base, tekst, *arg, bruger="supabase_admin", tilladt=(0,)):
        return koer(B / "psql", "-X", "-q", "-At", "-w", *self.til, "-U", bruger, "-d", base, "-v", "ON_ERROR_STOP=1", *arg,
                    ind=tekst, tilladt=tilladt)

    def opret(self, base, skabelon="template0"):
        koer(B / "createdb", *self.til, "-U", "supabase_admin", "-O", "postgres", "-T", skabelon, base)

    def projekt(self, base):
        """Et tomt Supabase-projekt, så godt det kan efterlignes."""
        self.opret(base)
        self.sql(base, (ROD / "tests/sql/evidence-promotion-bootstrap.sql").read_text() + NYT_PROJEKT)


@pytest.fixture(scope="session")
def pg():
    with tempfile.TemporaryDirectory(prefix="daa-t") as mappe:  # socket-stien må højst være 103 tegn
        koer(B / "initdb", "-D", f"{mappe}/k", "-U", "supabase_admin", "-E", "UTF8", "--locale=C", "--auth=trust", "--no-sync")
        server = subprocess.Popen([str(B / "postgres"), "-D", f"{mappe}/k", "-k", mappe, "-p", "54391", "-c", "listen_addresses=", "-c", "fsync=off",
                                   "-c", "max_connections=10"], env=MILJOE, stdout=subprocess.DEVNULL, stderr=open(f"{mappe}/log", "wb"))
        try:
            k = Klynge(mappe)
            koer("/bin/sh", "-c", f"for i in $(seq 100); do {B}/pg_isready -q -h {mappe} -p 54391 && exit 0; sleep 0.2; done; exit 1")
            # Hos Session pooler er brugernavnet postgres.<id>, og rollen er postgres.
            k.sql("postgres", f"""CREATE ROLE postgres LOGIN CREATEDB CREATEROLE BYPASSRLS; CREATE ROLE supabase_auth_admin; CREATE ROLE supabase_storage_admin;
                CREATE ROLE "postgres.{NY_ID}" LOGIN; GRANT postgres TO "postgres.{NY_ID}"; ALTER ROLE "postgres.{NY_ID}" SET role = 'postgres'""")
            k.projekt("prod")
            k.sql("prod", LUK_STANDARD, bruger="postgres")
            k.sql("prod", None, "-f", ROD / "schema.sql", bruger="postgres")
            k.sql("prod", None, "-f", ROD / "db-rls.sql", bruger="postgres")
            k.sql("prod", DATA)
            yield k
        finally:
            server.send_signal(2)
            server.wait(60)


MAPPE = "daa-gendan-20260101-000000"  # som »gendan udpak« kalder den


@pytest.fixture(scope="session")
def hjem(pg, tmp_path_factory):
    """Hjemmemappen med kopien, som udpak efterlader den."""
    hjem = tmp_path_factory.mktemp("hjem")
    u = hjem / MAPPE
    (u / "filer/media").mkdir(parents=True)
    koer(B / "pg_dump", *pg.til, "-U", "supabase_admin", "-Fc", "-f", u / "db.dump", "prod")
    filer = {}
    for nr, (sti, tekst) in enumerate(FILER.items(), 1):
        (u / f"filer/media/{nr}").write_text(tekst)
        filer[str(nr)] = {"boette": "media", "sti": sti, "sha256": hashlib.sha256(tekst.encode()).hexdigest(), "bytes": len(tekst)}
    antal = {n: int(pg.sql("prod", f"SELECT count(*) FROM {t}").stdout) for n, t in (
        ("person", "person"), ("fact", "fact"), ("media", "media"), ("konti", "auth.users"), ("change_set", "change_set"), ("change_event", "change_event"))}
    (u / "indhold.json").write_text(json.dumps({"antal": antal | {"filer": len(filer)}, "filer": filer, "tid": "2999-01-01T03:00:00+00:00", "mangler_i_storage": 2}))
    return hjem


GENDAN = re.findall(r"gendan [^\n`]*", "\n".join(re.findall(r"^```bash\n(.*?)^```$", VEJLEDNING, re.M | re.S)))
SKRIVER = ["gendan luk", "gendan data", "gendan koer-fil", "gendan regler lagt-paa", "gendan skjul person", "gendan skjul billede", "gendan aabn", "gendan billeder", "gendan kode"]


def zsh(pg, hjem, base, *kommandoer, ind="", forbind=True, vaerk=VAERK, **env):
    """I zsh, som ejeren gør, men med lokal socket i stedet for Supabase. ind er det, der tastes."""
    linjer = [f"source {vaerk}/gendan.zsh", f"GENDAN_U=$HOME/{MAPPE}"]
    if forbind:
        linjer += ["gendan forbind", f"export PGHOST={pg.mappe} PGPORT=54391 PGDATABASE={base}; unset PGSSLMODE PGSSLROOTCERT"]
        ind = f"opdigtet.example\n{NY_ID}\nopdigtet-kode\n" + ind
    with tempfile.NamedTemporaryFile("w", suffix=".zsh") as f:
        f.write("\n".join([*linjer, *kommandoer, 'echo "KODE $?"']))
        f.flush()
        p = subprocess.run(["/bin/zsh", "-f", f.name], input=ind, capture_output=True, text=True, cwd=ROD, timeout=300, env=MILJOE | {"HOME": str(hjem)} | env)
    return p.stdout + p.stderr


def ok(ud):
    return [x for x in re.findall(r"^OK ([^\s:]+)", ud, re.M) if x != "forbind"]


def kode(ud):
    return int(re.findall(r"^KODE (\d+)$", ud, re.M)[-1])


@pytest.fixture(scope="session")
def gendannet(pg, hjem):
    """Vejledningen fra »vælg kopi« til gæstekontrollen: det, den skrev, og hvad gæst og medlem kunne se efter hvert trin."""
    pg.projekt("ny")
    ud, set_ = {}, {}
    for trin in ("tael", "maerk", "luk", "udvidelser", "data", "regler", "sammenlign"):
        assert f"gendan {trin}" in " ".join(GENDAN)
        ud[trin] = zsh(pg, hjem, "ny", f"gendan {trin}")
        set_[trin] = {rolle: ses(pg, "ny", rolle)[0] for rolle in ("anon", "authenticated")}
    server = ThreadingHTTPServer(("127.0.0.1", 0), Server)
    klargoer(server)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        laeg_op.laeg_op(hjem / MAPPE, f"http://127.0.0.1:{server.server_port}", "opdigtet-noegle")
    finally:
        server.shutdown()
        server.server_close()
    assert {n: k.decode() for n, (k, _) in server.lagt.items()} == FILER
    for navn in server.lagt:  # Storage skriver selv rækken, når en fil lægges op
        pg.sql("ny", f"INSERT INTO storage.objects(bucket_id,name) VALUES ('media','{navn}')")
    ud["gaest"] = zsh(pg, hjem, "ny", "gendan gaest")
    return ud, set_


@pytest.fixture
def kopi(pg, gendannet, request):
    """En kopi af den gendannede base, som testen må lave om på."""
    base = "k_" + hashlib.sha256(request.node.name.encode()).hexdigest()[:12]
    pg.opret(base, "ny")
    yield base
    pg.sql("postgres", f"DROP DATABASE {base} WITH (FORCE)")  # testens egen base i testens egen klynge


def blokke(fra, til):
    return re.findall(r"^```bash\n(.*?)^```$", VEJLEDNING[VEJLEDNING.index(fra):VEJLEDNING.index(til)], re.M | re.S)


def ses(pg, base, rolle):
    """Alt, rollen kan læse: hver tabel, hvert view og hver funktion uden parametre, med rækkerne som kontrolsummer."""
    kald = pg.sql(base, f"""
        SELECT c.oid::regclass::text, format('SELECT md5(t::text) FROM (SELECT %s FROM %s) t', string_agg(quote_ident(a.attname), ',' ORDER BY a.attname), c.oid::regclass)
          FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
         WHERE n.nspname IN ('public','private','auth','storage') AND c.relkind IN ('r','p','v','m','f')
           AND (n.nspname <> 'storage' OR a.attname IN ('bucket_id','name'))
           AND has_schema_privilege('{rolle}', n.oid, 'USAGE') AND has_column_privilege('{rolle}', c.oid, a.attnum, 'SELECT') GROUP BY c.oid
        UNION ALL SELECT p.oid::regprocedure::text, format('SELECT md5(f::text) FROM %s() f', p.oid::regproc) FROM pg_proc p
         WHERE p.pronamespace = 'public'::regnamespace AND p.prokind = 'f' AND p.pronargs = p.pronargdefaults AND p.provolatile <> 'v'
           AND p.prorettype <> 'trigger'::regtype AND has_function_privilege('{rolle}', p.oid, 'EXECUTE')""").stdout.splitlines()
    sql = f"\\set ON_ERROR_STOP off\n\\set ON_ERROR_ROLLBACK on\nBEGIN;\nSET LOCAL ROLE {rolle};\n"
    if rolle == "authenticated":  # det almindelige medlem i DATA
        sql += "SET LOCAL request.jwt.claim.sub = '00000000-0000-0000-0000-000000000004';\n"
    for linje in kald:
        navn, spoerg = linje.split("|", 1)
        sql += f"\\echo = {navn}\n{spoerg};\n"
    p = pg.sql(base, sql + "ROLLBACK;\n")
    if "= " not in p.stdout:
        return {}, []
    dele = [d.split("\n") for d in p.stdout.split("= ")[1:]]
    return {d[0]: Counter(x for x in d[1:] if x) for d in dele}, sorted(re.findall(r"ERROR: .*", p.stderr))


# --- den nyeste kopi i et nyt projekt ------------------------------------------------------------------------------------
def test_vejledningens_kommandoer_kan_koeres_som_de_staar(gendannet):
    ud, _ = gendannet
    alt = "".join(ud.values())
    assert "STOP" not in alt and "Opdigtet" not in alt and "example.invalid" not in alt, alt
    assert {t: ok(x) for t, x in ud.items()} == {"tael": ["tael"], "maerk": ["mærket"], "luk": ["standardrettigheder"], "udvidelser": ["udvidelser"],
        "data": ["data", "optælling", "antal"], "regler": ["regler"], "sammenlign": ["læst"], "gaest": ["gæstekontrol", "anon", "authenticated", "medlem"]}
    assert "BEMÆRK MANGLER_I_STORAGE: 2 " in ud["tael"] and "kopien er fra 2999-01-01" in ud["tael"]
    assert re.findall(r"^([a-z_]+) \d+$", ud["tael"], re.M) == ["person", "fact", "media", "konti", "change_set", "change_event", "filer"]
    assert "person 20\n" in ud["data"] and "identiteter 4\n" in ud["data"]
    # De eneste forskelle i trin 3 er de to, vejledningen nævner: parenteser sat anderledes.
    assert "Linjer, der er forskellige: 4\n" in ud["sammenlign"]
    fra, til = (sorted(re.sub(r"[()\s]", "", x)[:120] for x in re.findall(rf"^{t} (.*)$", ud["sammenlign"], re.M)) for t in "<>")
    assert fra == til and len(fra) == 2, ud["sammenlign"]


@pytest.mark.parametrize("rolle", ["anon", "authenticated"])
def test_efter_hvert_trin_ses_intet_der_ikke_ogsaa_ses_i_prod(pg, gendannet, rolle):
    prod = ses(pg, "prod", rolle)[0]
    for trin, set_ in gendannet[1].items():
        for navn, raekker in set_[rolle].items():
            assert not raekker - prod.get(navn, Counter()), (trin, navn)
    assert gendannet[1]["data"][rolle]["person"].total() == 13  # og der var noget at se


def test_alle_konti_er_spaerret_og_kun_den_valgte_aabnes(pg, hjem, kopi):
    """Ingen adresse eller adgangskode når databasen, heller ikke i dens log, når den skriver hver eneste sætning ned."""
    aabne = "SELECT string_agg(left(email, 9), ',' ORDER BY email) FROM auth.users WHERE banned_until IS NULL OR banned_until < now()"
    virker = "SELECT string_agg(left(email, 9), ',' ORDER BY email) FROM auth.users WHERE encrypted_password LIKE '$2%' AND encrypted_password = extensions.crypt('gammel kode', encrypted_password)"
    pg.sql(kopi, "UPDATE auth.users SET encrypted_password = extensions.crypt('gammel kode', extensions.gen_salt('bf', 4))")
    assert pg.sql(kopi, aabne).stdout.strip() == "" and pg.sql(kopi, virker).stdout.strip() == "opdigtet1,opdigtet2,opdigtet3,opdigtet4"
    assert "redaktion spærret opdigtet1@example.invalid" in zsh(pg, hjem, kopi, "gendan konti")
    pg.sql("postgres", f"ALTER DATABASE {kopi} SET log_statement = 'all'")
    foer, fra = indhold(pg, kopi), pg.log.stat().st_size
    for forkert in ("findes-ikke@example.invalid", "opdigtet", "%@example.invalid"):
        ud = zsh(pg, hjem, kopi, "gendan aabn", ind=forkert + "\n")
        assert "STOP KONTO" in ud and not ok(ud) and kode(ud) and indhold(pg, kopi) == foer
    ud = zsh(pg, hjem, kopi, "gendan aabn", ind="Opdigtet2@example.invalid\n")
    log = pg.log.read_bytes()[fra:].decode()
    assert ok(ud) == ["åbnet"] and pg.sql(kopi, aabne).stdout.strip() == "opdigtet2"
    assert pg.sql(kopi, virker).stdout.strip() == "opdigtet1,opdigtet3,opdigtet4"  # den åbnede kontos gamle kode virker ikke
    assert "UPDATE auth.users" in log and "example.invalid" not in log and "ERROR" not in log
    assert "redaktion ÅBEN opdigtet2" in zsh(pg, hjem, kopi, "gendan konti")


def test_navne_og_titler_naar_ikke_databasens_log(pg, hjem, kopi):
    pg.sql("postgres", f"ALTER DATABASE {kopi} SET log_statement = 'all'")
    fra = pg.log.stat().st_size
    for hvad in ("person", "billede"):
        assert "findes ikke" in zsh(pg, hjem, kopi, f"gendan find {hvad}", ind="Hemmelig\\\n")
    assert "STOP skjult" in zsh(pg, hjem, kopi, "gendan skjul person", ind="999\n")
    log = pg.log.read_bytes()[fra:].decode()
    assert "SELECT id" in log and "UPDATE public.person" in log and "Hemmelig" not in log and "ERROR" not in log


@pytest.mark.parametrize("rolle", ["anon", "authenticated"])
def test_gaest_og_medlem_ser_det_samme_som_i_basen_kopien_blev_taget_fra(pg, gendannet, rolle):
    prod, ny = ses(pg, "prod", rolle), ses(pg, "ny", rolle)
    assert prod == ny
    for navn in ("person", "fact", "relation", "narrative", "media", "note", "story", "haendelse", "storage.objects", "public_person_source_coordinates()"):
        assert prod[0][navn], navn  # en tom sammenligning beviser intet
    assert prod[0]["person"].total() == 13  # 20 uden 13 og 15-20
    assert prod[0]["storage.objects"].total() == 5
    assert rolle == "anon" or prod[0]["profiles"].total() == 1  # kun sin egen


def test_sammenligningen_opdager_et_projekt_uden_trinene(pg, gendannet, kopi):
    """Uden »luk for det, et nyt projekt giver væk« ville gæster kunne læse mere. Her gives det tilbage."""
    pg.sql(kopi, "GRANT SELECT ON ALL TABLES IN SCHEMA public TO anon", bruger="postgres")
    assert ses(pg, "prod", "anon") != ses(pg, kopi, "anon")


# --- gæstekontrollen stopper ved huller -----------------------------------------------------------------------------------
def regel(tabel, rolle="anon", hvad="true"):
    return f"CREATE POLICY hul ON public.{tabel} FOR SELECT TO {rolle} USING ({hvad});"


HULLER = {
    "nulevende": (regel("person", hvad="levende"), "anon 3 NULEVENDE"),
    "uden_svar": (regel("person", hvad="levende IS NULL"), "anon 1 NULEVENDE"),
    "privat": (regel("person", hvad="privat"), "anon 1 PERSONER"),
    "staged": (regel("person", hvad="staged"), "anon 1 PERSONER"),
    "kun_medlem": (regel("person", "authenticated"), "authenticated 4 NULEVENDE"),
    "kun_uden_login": (regel("person", hvad="auth.uid() IS NULL"), "anon 4 NULEVENDE"),
    "fakta": (regel("fact"), "FAKTA"),
    "forbindelser": (regel("relation"), "FORBINDELSER"),
    "tekster": (regel("narrative"), "TEKSTER"),
    "noter": (regel("note"), "NOTER"),
    "historier": (regel("story"), "HISTORIER"),
    "haendelser": (regel("haendelse"), "HAENDELSER"),
    "billeder": (regel("media"), "BILLEDER"),
    "uden_regler": ("ALTER TABLE public.person DISABLE ROW LEVEL SECURITY;", "GAEST TABELLER 1"),
    "ny_tabel": ("CREATE TABLE public.hul(x int); GRANT SELECT ON public.hul TO anon;", "GAEST TABELLER 1"),
    "ny_tabel_en_kolonne": ("CREATE TABLE public.hul(x int, y int); GRANT SELECT (x) ON public.hul TO authenticated;", "GAEST TABELLER 1"),
    "familiepladser": (regel("family_member"), "FAMILIEPLADSER"),
    "steder_i_bogen": ("DO $x$ BEGIN EXECUTE replace(pg_get_functiondef('public.public_person_source_coordinates()'::regprocedure), "
                       "$a$public.current_rolle()='redaktion'$a$, 'true'); END $x$;", "STEDER"),
    "billedkladder": (regel("media", hvad="upload_status <> 'klar'"), "anon 1 BILLEDER"),
    "privat_tekst_i_haendelse": (regel("haendelse", hvad="id = 3"), "anon 1 HAENDELSER"),
    "skjult_haendelse": (regel("haendelse", hvad="id = 2"), "anon 1 HAENDELSER"),
    "medlem_med_profil": (regel("person", "authenticated", "EXISTS (SELECT 1 FROM public.profiles WHERE id = auth.uid())"), "medlem 4 NULEVENDE"),
    "kun_skriveregel": ("CREATE TABLE public.hul(x int); ALTER TABLE public.hul ENABLE ROW LEVEL SECURITY; GRANT SELECT ON public.hul TO anon;"
                        "CREATE POLICY hul ON public.hul FOR INSERT TO anon WITH CHECK (true);", "GAEST TABELLER 1"),
    "ingen_ses": ("UPDATE person SET privat = true;", "GAEST anon INGEN"),
}


@pytest.mark.parametrize("navn", HULLER)
def test_gaestekontrollen_stopper(pg, hjem, kopi, navn):
    hul, ventet = HULLER[navn]
    pg.sql(kopi, hul, bruger="postgres")
    ud = zsh(pg, hjem, kopi, "gendan gaest")
    assert kode(ud) and "STOP gæstekontrol, kode 3: STOP GAEST " in ud and re.search(re.escape(ventet) + "$", ud, re.M) and not ok(ud), ud


def test_gaestekontrollen_siger_til_naar_der_ikke_er_et_medlem(pg, hjem, kopi):
    pg.sql(kopi, "UPDATE public.profiles SET rolle = 'redaktion'")
    ud = zsh(pg, hjem, kopi, "gendan gaest")
    assert ok(ud) == ["gæstekontrol", "anon", "authenticated"] and "BEMÆRK medlem: " in ud


# --- det, der er sket siden kopien ----------------------------------------------------------------------------------------
def test_en_person_og_et_billede_kan_skjules(pg, hjem, kopi):
    assert re.search(r"^4 \| Opdigtet Person 4 \| f", zsh(pg, hjem, kopi, "gendan find person", ind="person 4\n"), re.M)
    assert re.search(r"^6 \| Opdigtet billede \| portraet/6.jpg", zsh(pg, hjem, kopi, "gendan find billede", ind="billede\n"), re.M)
    foer = {rolle: ses(pg, kopi, rolle)[0] for rolle in ("anon", "authenticated")}
    for hvad, nr, faerre in (("person", 4, [1, 1, 1, 1, 1]), ("billede", 6, [0, 0, 0, 1, 1])):
        assert ok(zsh(pg, hjem, kopi, f"gendan skjul {hvad}", ind=f"{nr}\n")) == ["skjult"]
        for rolle in foer:
            efter = ses(pg, kopi, rolle)[0]
            assert [foer[rolle][t].total() - efter[t].total() for t in ("person", "fact", "narrative", "media", "storage.objects")] == faerre
            assert not {navn: raekker - foer[rolle][navn] for navn, raekker in efter.items()
                        if "(" not in navn and raekker - foer[rolle][navn]}  # nogle funktioner samler alt i én værdi
            foer[rolle] = efter
    assert ok(zsh(pg, hjem, kopi, "gendan gaest")) == ["gæstekontrol", "anon", "authenticated", "medlem"]
    for forkert in ("999", "4 OR true", ""):
        ud = zsh(pg, hjem, kopi, "gendan skjul person", ind=forkert + "\n")
        assert "STOP" in ud and not ok(ud) and kode(ud)
    ud = zsh(pg, hjem, kopi, '_g_en "UPDATE public.person SET privat = true WHERE id < 3"')  # to rækker er heller ikke netop én
    assert "STOP RAEKKER" in ud and kode(ud)
    assert ses(pg, kopi, "anon")[0]["person"].total() == 12


def test_en_tabt_kobling_skjules_ved_at_skjule_posten(pg, hjem, kopi):
    """Efter kopien blev 4 gjort til samme person som den nulevende 19. Koblingen er væk, og 4 kan ses, til den skjules."""
    set_ = lambda: pg.sql(kopi, "SET ROLE anon; SELECT count(*) FROM person WHERE id = 4").stdout.strip()  # noqa: E731
    assert set_() == "1"
    zsh(pg, hjem, kopi, "gendan skjul person", ind="4\n")
    assert set_() == "0"
    assert "samme person" in VEJLEDNING and "sat på et **billede**" in VEJLEDNING and "ind i en **familie**" in VEJLEDNING


def test_manglende_billeder_kan_findes(pg, hjem, kopi):
    pg.sql(kopi, "DELETE FROM storage.objects WHERE name = 'portraet/3.jpg'")
    ud = zsh(pg, hjem, kopi, "gendan find manglende")
    assert re.findall(r"portraet/\d", ud) == ["portraet/3"]
    pg.sql(kopi, "INSERT INTO public.media_variant(media_id,tier,storage_path) VALUES (2,'thumb','thumb/2.jpg'),(1,'thumb','thumb/1.jpg'),(7,'thumb','thumb/7.jpg');"
                 "INSERT INTO storage.objects(bucket_id,name) VALUES ('media','thumb/1.jpg')")
    ud = zsh(pg, hjem, kopi, "gendan find manglende")
    assert re.findall(r"(?:portraet|thumb)/\d", ud) == ["thumb/2", "portraet/3"] and "Hemmelig" not in ud  # 7 er en kladde


# --- det rigtige projekt ----------------------------------------------------------------------------------------------------
def indhold(pg, base):
    # Den sidste linje med tilfældige \restrict-tegn og tidsstempler er ikke indhold.
    return re.sub(r"(?m)^(--|\\(un)?restrict).*$", "", koer(B / "pg_dump", *pg.til, "-U", "supabase_admin", base).stdout)


@pytest.mark.parametrize("fejl", ["umærket", "anden_kopi", "andet_id", "gammelt_id"])
def test_efter_stop_aendrer_ingen_skrivende_kommando_noget(pg, hjem, kopi, tmp_path, fejl):
    foerst = "true"
    if fejl == "umærket":
        pg.sql(kopi, "DROP SCHEMA gendannelse CASCADE")
    elif fejl == "anden_kopi":
        pg.sql(kopi, "UPDATE gendannelse.maerke SET kopi = repeat('a', 64)")
    elif fejl == "andet_id":
        pg.sql(kopi, "UPDATE gendannelse.maerke SET projekt = repeat('a', 20)")
    else:
        foerst = "NY_ID=xjnvdhajfyrcytatnzos PGUSER=postgres.xjnvdhajfyrcytatnzos"
    fil = tmp_path / "aendring.sql"
    fil.write_text("DELETE FROM public.note;")
    foer = indhold(pg, kopi)
    for kommando in ["gendan maerk", *SKRIVER]:
        ud = zsh(pg, hjem, kopi, foerst, kommando, ind=f"{fil}\n" if "koer-fil" in kommando else "opdigtet2@example.invalid\n" if "aabn" in kommando or "kode" in kommando else "1\n")
        assert "STOP" in ud and kode(ud) and not ok(ud), (kommando, ud)
        assert ("STOP FORKERT_PROJEKT" in ud) == (fejl == "gammelt_id"), ud
    assert indhold(pg, kopi) == foer


def test_vejledningen_skriver_kun_gennem_gendan():
    """Alt, der rører projektet, går gennem mærket. Nye kommandoer skal med på listen ovenfor."""
    rest = set(re.findall(r"gendan ([a-z-]+(?: (?:person|billede|manglende))?)", " ".join(GENDAN)))
    assert rest == {"udpak", "tael", "forbind", "maerk", "luk", "udvidelser", "data", "koer-fil", "regler", "sammenlign", "roller", "find person", "find billede",
                    "find manglende", "skjul person", "skjul billede", "billeder", "gaest", "konti", "aabn", "kode", "net", "ryd"}
    kode_ = "\n".join(blokke("# Gendan siden", "| Projektet slettet, mapper slettet"))
    assert not re.search(r"psql|pg_restore|laeg_op|curl|rm -", kode_)


@pytest.mark.parametrize("vaert, projekt", [("opdigtet.example", "xjnvdhajfyrcytatnzos"), ("db.xjnvdhajfyrcytatnzos.supabase.co", NY_ID), ("opdigtet.example", "kort"), ("a b", NY_ID)])
def test_det_gamle_projekt_afvises_foer_forbindelsen(pg, hjem, vaert, projekt):
    ud = zsh(pg, hjem, "ny", "gendan forbind; a=$?", 'echo "[${PGHOST-}${PGPASSWORD-}${NY_ID-}${PGOPTIONS-}]"', "gendan maerk", "(( a )) && gendan luk",
             forbind=False, ind=f"{vaert}\n{projekt}\nkode\n", PGOPTIONS="-c x=y", PGPASSWORD="gammel")
    assert ud.count("STOP FORKERT_PROJEKT") == 3 and "[]" in ud and not ok(ud) and "OK" not in ud


def test_gamle_pg_variabler_ryddes(pg, hjem):
    ud = zsh(pg, hjem, "ny", 'echo "[${PGOPTIONS-}${PGSERVICE-}]"', PGOPTIONS="-c search_path=forkert", PGSERVICE="forkert")
    assert "[]" in ud


# --- mærket og fejl undervejs ---------------------------------------------------------------------------------------------
def test_arbejdet_kan_genoptages_med_den_samme_kopi(pg, hjem, kopi):
    (hjem / MAPPE / "projekt.txt").unlink()
    assert ok(zsh(pg, hjem, kopi, "gendan maerk && gendan luk")) == ["mærket", "standardrettigheder"]
    assert (hjem / MAPPE / "projekt.txt").read_text() == NY_ID + "\n"
    foer = indhold(pg, kopi)
    assert ok(zsh(pg, hjem, kopi, "gendan data")) == ["antal"] and indhold(pg, kopi) == foer
    pg.sql(kopi, "DELETE FROM public.note; DELETE FROM public.haendelse; DELETE FROM public.person_external_id; DELETE FROM public.media WHERE id = 7")
    ud = zsh(pg, hjem, kopi, "gendan data")
    assert "STOP ANTAL: media " in ud and not ok(ud) and kode(ud)


def test_en_aendring_fra_en_fil_aabner_ikke_for_noget(pg, hjem, kopi, tmp_path):
    foer = {rolle: ses(pg, kopi, rolle) for rolle in ("anon", "authenticated")}
    fil = tmp_path / "aendring.sql"
    fil.write_text("CREATE TABLE public.ny_tabel(x int); INSERT INTO public.ny_tabel VALUES (1); CREATE FUNCTION public.ny_f() RETURNS int LANGUAGE sql STABLE AS 'SELECT 1';")
    assert ok(zsh(pg, hjem, kopi, "gendan koer-fil", ind=f"{fil}\n")) == ["ændring"]
    for rolle in foer:
        assert ses(pg, kopi, rolle) == foer[rolle]  # heller ikke den nye tabel eller funktion


@pytest.fixture
def tomt(pg, hjem, tmp_path):
    """Et tomt projekt og en frisk mappe med den samme kopi."""
    u = tmp_path / MAPPE
    u.mkdir()
    for navn in ("db.dump", "indhold.json", "filer"):
        (u / navn).symlink_to(hjem / MAPPE / navn)
    pg.projekt("tomt")
    yield tmp_path
    pg.sql("postgres", "DROP DATABASE tomt WITH (FORCE)")


@pytest.mark.parametrize("sql", ["INSERT INTO auth.users(id) VALUES (gen_random_uuid())", "INSERT INTO storage.objects(bucket_id,name) VALUES ('media','x')",
    "SET ROLE postgres; CREATE TABLE public.andet()", "SET ROLE postgres; CREATE VIEW public.andet AS SELECT 1 AS x", "CREATE TABLE public.person()",
    "SET ROLE postgres; CREATE FUNCTION public.andet() RETURNS int LANGUAGE sql AS 'SELECT 1'"])
def test_kun_det_tomme_projekt_maerkes(pg, tomt, sql):
    pg.sql("tomt", sql)
    ud = zsh(pg, tomt, "tomt", "gendan maerk && gendan luk")
    assert re.search("STOP MAERKE IKKE_TOMT$", ud, re.M) and not ok(ud) and kode(ud) and not (tomt / MAPPE / "projekt.txt").exists()


def test_det_supabase_selv_laegger_i_et_nyt_projekt_er_i_orden(pg, tomt):
    pg.sql("tomt", "CREATE EXTENSION citext SCHEMA public; ALTER FUNCTION public.citext_eq(citext,citext) OWNER TO postgres; CREATE FUNCTION public.supabases_egen() RETURNS int LANGUAGE sql AS 'SELECT 1'")
    assert ok(zsh(pg, tomt, "tomt", "gendan maerk && gendan luk")) == ["mærket", "standardrettigheder"]


@pytest.mark.parametrize("rolle", ["", "anon", "authenticated", "service_role"])
def test_data_venter_til_standardrettighederne_er_fjernet(pg, tomt, rolle):
    """Uden rolle er »luk« fejlet helt; ellers er kun den ene rolles adgang tilbage."""
    ud = zsh(pg, tomt, "tomt", "gendan maerk" + (" && gendan luk" if rolle else ""))
    assert kode(ud) == 0
    if rolle:
        pg.sql("tomt", f"ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT ON TABLES TO {rolle}", bruger="postgres")
    ud = zsh(pg, tomt, "tomt", "gendan data")
    assert "STOP AABENT" in ud and kode(ud) and not ok(ud)
    assert pg.sql("tomt", "SELECT (SELECT count(*) FROM auth.users), to_regclass('public.person') IS NULL").stdout == "0|t\n"


def test_maerket_kraever_den_rigtige_forbindelse(pg, tomt):
    p = pg.sql("tomt", None, "-v", "projekt=andet", "-v", f"kopi={'a' * 64}", "-f", VAERK / "maerke.sql", bruger=f"postgres.{NY_ID}", tilladt=(3,))
    assert "STOP MAERKE ANDET_PROJEKT" in p.stdout


@pytest.mark.parametrize("sql, tabel", [
    ("ALTER TABLE auth.users DROP banned_until, ADD banned_until text GENERATED ALWAYS AS (NULL) STORED", "users"),
    ("ALTER TABLE auth.identities DROP user_id", "identities"),
    ("CREATE FUNCTION auth.hul() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN NEW.banned_until := NULL; RETURN NEW; END';"
     "CREATE TRIGGER hul BEFORE UPDATE ON auth.users FOR EACH ROW EXECUTE FUNCTION auth.hul()", "spærring")])
def test_data_er_alt_eller_intet_og_uden_spaerring_kommer_intet_ind(pg, tomt, sql, tabel):
    pg.sql("tomt", sql)
    ud = zsh(pg, tomt, "tomt", "gendan maerk && gendan luk && gendan data")
    assert ok(ud) == ["mærket", "standardrettigheder"] and "STOP data, kode " in ud and kode(ud)
    assert "opdigtet" not in ud and "example.invalid" not in ud
    assert pg.sql("tomt", "SELECT (SELECT count(*) FROM auth.users), to_regclass('public.person') IS NULL").stdout == "0|t\n"


def test_databasens_egen_fejltekst_vises_ikke(pg, hjem, kopi, tmp_path):
    fil = tmp_path / "fejl.sql"
    fil.write_text("DO $$ BEGIN RAISE EXCEPTION 'hemmeligt navn' USING DETAIL = 'hemmelig detalje'; END $$;")
    ud = zsh(pg, hjem, kopi, "gendan koer-fil", ind=f"{fil}\n")
    assert "STOP ændring, kode 3: ERROR:  P0001" in ud and "hemmelig" not in ud and kode(ud) == 3


# --- databasen er ændret siden kopien ----------------------------------------------------------------------------------------
def test_reglerne_venter_paa_aendringer_efter_kopien(pg, hjem, kopi, tmp_path):
    (tmp_path / MAPPE).mkdir()
    for navn in ("db.dump", "filer"):
        (tmp_path / MAPPE / navn).symlink_to(hjem / MAPPE / navn)
    indhold_ = json.loads((hjem / MAPPE / "indhold.json").read_text())
    (tmp_path / MAPPE / "indhold.json").write_text(json.dumps(indhold_ | {"tid": "2026-12-23T03:00:00+00:00"}))
    foer = indhold(pg, kopi)
    ud = zsh(pg, tmp_path, kopi, "gendan regler")
    assert "STOP AENDRINGER" in ud and kode(ud) and not ok(ud) and indhold(pg, kopi) == foer
    assert "\n113. " in ud and "\n108. " not in ud and "\n112. " in ud  # samme dag tæller med
    assert ok(zsh(pg, tmp_path, kopi, "gendan regler lagt-paa")) == ["regler"]


def test_en_manglende_funktion_siges_hoejt(pg, hjem, kopi):
    """Nogle mangler ses, når reglerne lægges på, andre først, når en gæst læser. Begge dele stopper."""
    pg.sql(kopi, "ALTER FUNCTION public.person_gruppe_skjult RENAME TO vaek")
    ud = zsh(pg, hjem, kopi, "gendan gaest")
    assert "STOP gæstekontrol, kode 3\n" in ud and kode(ud) and not ok(ud)
    pg.sql(kopi, "ALTER FUNCTION public.vaek RENAME TO person_gruppe_skjult; DROP FUNCTION public.red_set_feed_pin CASCADE")
    foer = indhold(pg, kopi)
    ud = zsh(pg, hjem, kopi, "gendan regler")
    assert "STOP AELDRE_DATABASE" in ud and kode(ud) and not ok(ud) and indhold(pg, kopi) == foer


# --- kopien, sammenligningen, nettet og oprydningen -----------------------------------------------------------------------------
def test_en_oedelagt_kopi_kan_ikke_ligne_en_god(pg, tomt):
    u = tomt / MAPPE
    raa = (u / "db.dump").read_bytes()
    (u / "db.dump").unlink()
    (u / "db.dump").write_bytes(raa[:-2000])
    ud = zsh(pg, tomt, "tomt", "gendan tael", forbind=False)
    assert "STOP KOPI" in ud and not ok(ud) and kode(ud)
    (u / "db.dump").write_bytes(raa)
    ud = zsh(pg, tomt, "tomt", "GENDAN_B=/findes/ikke", "gendan tael", forbind=False)
    assert "STOP PROGRAM" in ud and not ok(ud) and kode(ud)
    ud = zsh(pg, tomt, "tomt", "_g_raekker() { return 1 }", "gendan tael", forbind=False)
    assert "STOP TAELLING: person kan ikke tælles" in ud and not ok(ud) and kode(ud)
    data = json.loads((u / "indhold.json").read_text())
    (u / "indhold.json").unlink()
    for navn, ventet in (("fact", "STOP AFVIGER: fact var 999"), ("filer", "STOP AFVIGER: filer var 999")):
        (u / "indhold.json").write_text(json.dumps(data | {"antal": data["antal"] | {navn: 999}}))
        ud = zsh(pg, tomt, "tomt", "gendan tael", forbind=False)
        assert ventet in ud and not ok(ud) and kode(ud)


def test_en_kopi_uden_billeder_er_i_orden(pg, tomt):
    u = tomt / MAPPE
    data = json.loads((u / "indhold.json").read_text())
    (u / "indhold.json").unlink()
    (u / "filer").unlink()
    (u / "indhold.json").write_text(json.dumps(data | {"antal": data["antal"] | {"filer": 0}, "filer": {}}))
    ud = zsh(pg, tomt, "tomt", "gendan tael", forbind=False)
    assert ok(ud) == ["tael"] and "BEMÆRK TOM: filer" in ud
    (u / "indhold.json").write_text(json.dumps(data))
    ud = zsh(pg, tomt, "tomt", "gendan tael", forbind=False)
    assert "STOP AFVIGER: filer" in ud and kode(ud)


@pytest.mark.parametrize("tekst", ["STOP GAEST: Hemmelig Person", "STOP GAEST anon 1 NULEVENDE Hemmelig", "STOP MAERKE Hemmelig", "ERROR:  JENSE", 'ERROR: x for table "hemmelig"',
                                   "STOP RAEKKER: Hemmelig"])
def test_kun_faste_koder_vises(pg, hjem, tekst):
    ud = zsh(pg, hjem, "ny", f"f() {{ print -r -- '{tekst}'; return 1 }}", "_g_koer navn f", forbind=False)
    assert "\nSTOP navn, kode 1\n" in "\n" + ud and "emmelig" not in ud and "JENSE" not in ud


@pytest.mark.parametrize("svar", ["", "\n"])
@pytest.mark.parametrize("kommando", ["udpak", "forbind", "find person", "find billede", "skjul person", "skjul billede", "aabn", "kode", "koer-fil", "net"])
def test_ctrl_d_og_et_tomt_svar_stopper(pg, hjem, kopi, kommando, svar):
    foer = indhold(pg, kopi)
    ud = zsh(pg, hjem, kopi, "_g_sk() { echo KALDT }", "_g_py() { echo KALDT }", "curl() { echo KALDT }", f"gendan {kommando}", ind=svar)
    assert "STOP AFBRUDT" in ud and kode(ud) and not ok(ud) and "KALDT" not in ud and "Opdigtet" not in ud and "example.invalid" not in ud
    assert indhold(pg, kopi) == foer and ("SLÅ DATA API FRA" in ud) == (kommando == "net")


def test_forbind_afbrudt_undervejs_efterlader_intet(pg, hjem):
    for ind in ("opdigtet.example\n", f"opdigtet.example\n{NY_ID}\n"):
        ud = zsh(pg, hjem, "ny", "gendan forbind", 'echo "[${PGHOST-}${PGPASSWORD-}${NY_ID-}]"; (exit 1)', forbind=False, ind=ind)
        assert "STOP AFBRUDT" in ud and "[]" in ud


def test_en_ny_adgangskode_saettes_hos_supabase(pg, hjem, kopi):
    pg.sql("postgres", f"ALTER DATABASE {kopi} SET log_statement = 'all'")
    fra = pg.log.stat().st_size
    py = '_g_py() { echo "PY $@" }'
    ud = zsh(pg, hjem, kopi, py, "gendan kode", ind="Opdigtet2@example.invalid\n")
    assert f"PY {VAERK}/saet_kode.py {hjem}/{MAPPE} {NY_ID} 00000000-0000-0000-0000-000000000002\n" in ud and kode(ud) == 0
    assert "example.invalid" not in pg.log.read_bytes()[fra:].decode()
    ud = zsh(pg, hjem, kopi, py, "gendan kode", ind="findes-ikke@example.invalid\n")
    assert "STOP KONTO" in ud and "PY" not in ud and kode(ud)


@pytest.mark.parametrize("fejl, ventet", [("diff() { return 2 }", "STOP DIFF"), ("awk() { return 1 }", "STOP DIFF"), ("_g_opbygning() { return 1 }", "STOP OPBYGNING")])
def test_en_fejl_i_sammenligningen_ligner_ikke_nul(pg, hjem, kopi, fejl, ventet):
    ud = zsh(pg, hjem, kopi, fejl, "gendan sammenlign")
    assert ventet in ud and kode(ud) and "forskellige:" not in ud


@pytest.mark.parametrize("skjulte, synlige, ventet", [("*/0", "0-0/13", "OK net: 0 skjulte, 13 afdøde"), ("0-0/2", "0-0/13", "skjulte: 2"), ("*/0", "*/0", "afdøde: 0"),
                                                      ("", "0-0/13", "skjulte: intet svar"), ("*/0", "", "afdøde: "), ("*/*", "*/13", "skjulte: intet svar")])
def test_netproeven(pg, hjem, skjulte, synlige, ventet):
    curl = f"""curl() {{ local s="{synlige}"; [[ "$*" == *staged.is.true* ]] && s="{skjulte}"; [[ -z $s ]] && return 22; printf 'HTTP/2 200\\r\\ncontent-range: %s\\r\\n' "$s" }}"""
    ud = zsh(pg, hjem, "ny", curl, "gendan net", ind="offentlig\n")
    assert ventet in ud and (kode(ud) == 0) == ventet.startswith("OK") and ("SLÅ DATA API FRA" in ud) != ventet.startswith("OK")


def test_netproeven_kraever_maerket(pg, hjem, kopi):
    pg.sql(kopi, "DROP SCHEMA gendannelse CASCADE")
    ud = zsh(pg, hjem, kopi, "curl() { echo KALDT }", "gendan net", ind="offentlig\n")
    assert "STOP MAERKE" in ud and "SLÅ DATA API FRA" in ud and kode(ud) and "KALDT" not in ud
    ud = zsh(pg, hjem, kopi, "gendan net", forbind=False)
    assert "STOP FORKERT_PROJEKT" in ud and "SLÅ DATA API FRA" in ud and kode(ud)


def test_billeder_faar_mappen_og_projektet_i_den_rigtige_orden(pg, hjem):
    ud = zsh(pg, hjem, "ny", '_g_py() { echo "PY $@" }', "gendan billeder")
    assert f"PY {VAERK}/laeg_op.py {hjem}/{MAPPE} {NY_ID}\n" in ud
    assert "PY" not in zsh(pg, hjem, "ny", '_g_py() { echo "PY $@" }', "_g_rigtigt() { return 1 }", "gendan billeder")


def test_udpak_laver_sin_egen_mappe_og_fjerner_den_igen_ved_fejl(pg, tmp_path):
    ud = zsh(pg, tmp_path, "ny", '_g_sk() { echo "SK $1 $2"; touch "$3/db.dump" }', "gendan udpak", 'echo "U $GENDAN_U"', forbind=False, ind="daa-kopi-x.tar.age\n")
    mappe, = tmp_path.glob("daa-gendan-*")
    assert "SK udpak daa-kopi-x.tar.age" in ud and f"U {mappe}\n" in ud and mappe.stat().st_mode & 0o777 == 0o700
    (mappe / "db.dump").unlink()
    mappe.rmdir()
    ud = zsh(pg, tmp_path, "ny", "_g_sk() { return 1 }", "gendan udpak", 'echo "[${GENDAN_U-}]"; (exit 1)', forbind=False, ind="x\n")
    assert "STOP UDPAK" in ud and "[]" in ud and not list(tmp_path.iterdir())  # den forrige kopi er ikke længere valgt


RM = 'rm() { echo "RM $*"; mv "$3" "$HOME/vaek/" }'  # en attrap, der flytter mappen, så prøven ikke sletter noget
ANDEN = "daa-gendan-20260102-000000"


@pytest.fixture
def pg_ctl(tmp_path):
    """Et pg_ctl, der siger, at databasen er stoppet, når KOERER ikke er sat."""
    (tmp_path / "bin").mkdir()
    (tmp_path / "bin/pg_ctl").write_text('#!/bin/sh\ncase "$*" in *status) exit ${KOERER:-3};; esac\nexit 1\n')
    (tmp_path / "bin/pg_ctl").chmod(0o755)
    (tmp_path / "vaek").mkdir()
    return f"GENDAN_B={tmp_path}/bin"


def test_ryd_sletter_kun_vinduets_egen_mappe(pg, tmp_path, pg_ctl):
    andre = [tmp_path / n for n in (ANDEN, "daa-gendan-noter", "daa-gendan-20260101-000000x")]
    for m in (tmp_path / MAPPE / "klynge", *andre):
        m.mkdir(parents=True)
    ud = zsh(pg, tmp_path, "ny", RM, pg_ctl, "gendan ryd", "k=$?", 'echo "[${PGPASSWORD-}${NY_ID-}${GENDAN_U-}]"', "(exit $k)")
    assert ud.count("RM ") == 1 and ok(ud) == ["slettet"] and not (tmp_path / MAPPE).exists() and all(m.exists() for m in andre)
    assert "STOP ANDRE" in ud and f"gendan ryd {ANDEN}" in ud and "[]" in ud and kode(ud)
    ud = zsh(pg, tmp_path, "ny", RM, pg_ctl, "unset GENDAN_U", f"gendan ryd {ANDEN}", forbind=False)
    assert ok(ud) == ["slettet", "ryd"] and not andre[0].exists() and andre[1].exists() and andre[2].exists() and kode(ud) == 0


def test_ryd_roerer_ikke_en_mappe_hvis_database_koerer(pg, tmp_path, pg_ctl):
    (tmp_path / MAPPE / "klynge").mkdir(parents=True)
    for kommando in ("gendan ryd", f"gendan ryd {MAPPE}"):
        ud = zsh(pg, tmp_path, "ny", RM, pg_ctl, kommando, KOERER="0")
        assert "STOP DATABASE" in ud and "RM" not in ud and not ok(ud) and kode(ud)
    ud = zsh(pg, tmp_path, "ny", "rm() { return 1 }", pg_ctl, "gendan ryd")
    assert "STOP RESTER" in ud and kode(ud) and not ok(ud)


def test_en_database_fra_et_andet_vindue_stoppes_kun_efter_ordet_stop(pg, tmp_path):
    (tmp_path / "bin").mkdir()
    (tmp_path / "bin/pg_ctl").write_text('#!/bin/sh\ncase "$*" in *status) [ -e "$HOME/koerer" ] || exit 3;; *) echo STOPPER; mv "$HOME/koerer" "$HOME/stoppet";; esac\n')
    (tmp_path / "bin/pg_ctl").chmod(0o755)
    for m in (MAPPE, f"{ANDEN}/klynge", "vaek", "koerer"):
        (tmp_path / m).mkdir(parents=True)
    behold = 'k=$?; echo "[${GENDAN_U:t}|${NY_ID-}]"; (exit $k)'
    for svar in ("", "\n", "stop\n", "ja\n", "STOP nu\n"):
        ud = zsh(pg, tmp_path, "ny", RM, f"GENDAN_B={tmp_path}/bin", f"gendan ryd {ANDEN}", behold, ind=svar)
        assert "RM" not in ud and "STOP " in ud and not ok(ud) and kode(ud) and (tmp_path / "koerer").exists() and f"[{MAPPE}|{NY_ID}]" in ud, (svar, ud)
    ud = zsh(pg, tmp_path, "ny", RM, f"GENDAN_B={tmp_path}/bin", f"gendan ryd {ANDEN}", ind="STOP\n")
    assert ok(ud) == ["slettet"] and (tmp_path / "stoppet").exists() and not (tmp_path / ANDEN).exists() and (tmp_path / MAPPE).exists()


def test_ryd_afviser_andre_navne(pg, tmp_path, pg_ctl):
    (tmp_path / "vigtigt").mkdir()
    (tmp_path / ANDEN).symlink_to(tmp_path / "vigtigt")
    for navn in ("vigtigt", ".", "/", "daa-gendan-*", ANDEN, "../x/" + ANDEN):
        ud = zsh(pg, tmp_path, "ny", RM, pg_ctl, "unset GENDAN_U", f"gendan ryd '{navn}'", forbind=False)
        assert "RM" not in ud and "STOP NAVN" in ud and not ok(ud) and kode(ud), navn


def test_ryd_ser_mappen_fra_den_lokale_gendannelse(pg, tmp_path, pg_ctl):
    (tmp_path / "daa-udpak").mkdir()
    ud = zsh(pg, tmp_path, "ny", RM, pg_ctl, "unset GENDAN_U", "gendan ryd", forbind=False)
    assert "STOP DAA_UDPAK" in ud and "sikkerhedskopi.md" in ud and "RM" not in ud and not ok(ud) and kode(ud)
    lokalt = VEJLEDNING[VEJLEDNING.index("## Én ting er gået galt"):VEJLEDNING.index("## Alt er tabt")]
    assert "gendan udpak" in lokalt and 'U="$GENDAN_U"' in lokalt


def test_ejerens_genveje_kommer_ikke_med(pg, hjem):
    ud = zsh(pg, hjem, "ny", "alias rm='echo genvej'", f"source {VAERK}/gendan.zsh", "which _g_slet", "[[ -o aliases ]] && echo til", forbind=False)
    assert "rm -rf --" in ud and "genvej" not in ud and "\ntil\n" in ud
    genveje = "alias " + " ".join(f"{x}='echo genvej'" for x in ("cut", "awk", "sed", "grep", "shasum", "head", "find", "date"))  # også dem inde i $( )
    ud = zsh(pg, hjem, "ny", genveje, "gendan tael && gendan maerk; k=$?", "[[ -o aliases ]] && echo til", "(exit $k)")
    assert ok(ud) == ["tael", "mærket"] and kode(ud) == 0 and "genvej" not in ud and "\ntil\n" in ud


def test_den_skadede_fil_flyttes_eller_der_siges_fra(pg, tmp_path):
    blok, = [b for b in blokke("# Gendan siden", "### Trin 1:") if "skadet" in b]
    kopier, navn = tmp_path / ".private/sikkerhedskopi/kopier", "daa-kopi-x.tar.age"  # i testens egen hjemmemappe
    kopier.mkdir(parents=True)
    (kopier / navn).write_text("opdigtet")
    for forkert in ("daa-kopi-y.tar.age", "", "../kopier"):
        ud = zsh(pg, tmp_path, "ny", blok, forbind=False, ind=forkert + "\n")
        assert "STOP: filen findes ikke" in ud and "OK" not in ud and [p.name for p in kopier.iterdir()] == [navn]
    ud = zsh(pg, tmp_path, "ny", blok, forbind=False, ind=navn + "\n")
    assert "OK flyttet" in ud and "STOP" not in ud and (kopier.parent / "skadet" / navn).exists() and not list(kopier.iterdir())


def test_den_lokale_gendannelse_beskrives_ens_begge_steder():
    kopien = (ROD / "docs/runbooks/sikkerhedskopi.md").read_text()
    afsnit = kopien[kopien.index("## Gendan i en lokal database"):kopien.index("## Er hele Supabase-projektet tabt")]
    lokalt = VEJLEDNING[VEJLEDNING.index("## Én ting er gået galt"):VEJLEDNING.index("## Alt er tabt")]
    for tekst in (afsnit, lokalt):
        assert "daa-gendan-" in tekst and "`gendan ryd`" in tekst and 'U="$GENDAN_U"' in tekst
    for stop in ("STORAGE_LISTE", "UVENTET"):
        assert f"`{stop}`" in VEJLEDNING


def test_alle_kommandoer_i_vejledningen_er_gyldig_zsh():
    for blok in blokke("# Gendan siden", "| Projektet slettet, mapper slettet"):
        assert "#" not in blok  # et # er ikke en kommentar i et interaktivt vindue
        assert "<" not in blok  # intet skal erstattes, før blokken sættes ind
        assert subprocess.run(["/bin/zsh", "-f", "-n"], input=blok, text=True, capture_output=True).returncode == 0, blok


# --- et rigtigt vindue ----------------------------------------------------------------------------------------------------------
class Vindue:
    """zsh i en rigtig terminal (pty). Linjer sættes ind, som når man kopierer dem fra vejledningen; svar tastes."""
    def __init__(self, hjem):
        self.nr, self.alt = 0, ""
        self.pid, self.fd = pty.fork()
        if not self.pid:
            os.chdir(ROD)
            os.execve("/bin/zsh", ["zsh", "-f", "-i"], MILJOE | {"HOME": str(hjem), "TERM": "xterm-256color", "LC_ALL": "en_US.UTF-8"})
        fcntl.ioctl(self.fd, termios.TIOCSWINSZ, struct.pack("HHHH", 40, 150, 0, 0))
        self.laes("% ")

    def laes(self, til):
        ud, slut = "", time.time() + 60
        while til not in ud:
            assert time.time() < slut and select.select([self.fd], [], [], 60)[0], f"venter på {til!r}: {ud[-800:]}"
            ud += re.sub(r"\x1b\[[0-9;?]*[a-zA-Z]|\x1b[=>]|\r", "", os.read(self.fd, 65536).decode(errors="replace"))
        self.alt += ud
        return ud

    def koer(self, linje, *svar):
        """svar er par: teksten, der spørges med, og det, der tastes."""
        self.nr += 1
        os.write(self.fd, b"\x1b[200~" + linje.encode() + b"\x1b[201~\r")
        ud = ""
        for spoerg, tast in svar:
            ud += self.laes(spoerg)
            os.write(self.fd, tast.encode() if tast == "\x04" else tast.encode() + b"\r")
            time.sleep(0.5)  # getpass smider det væk, der er tastet på forhånd
        os.write(self.fd, f'echo "SLUT""{self.nr}:"\r'.encode())
        return ud + self.laes(f"SLUT{self.nr}:")


def test_hele_forloebet_i_et_rigtigt_vindue(pg, hjem, gendannet, tmp_path):
    pg.projekt("vindue")
    (tmp_path / "vaek").mkdir()
    v = Vindue(tmp_path)
    try:
        v.koer("zsh -f")
        v.koer("source tools/sikkerhedskopi/gendan.zsh")
        v.koer(f'_g_sk() {{ cp -R {hjem}/{MAPPE}/. "$3/" }}; rm() {{ mv "$3" "$HOME/vaek/" }}')
        assert "STOP AFBRUDT" in v.koer("gendan udpak", ("navn: ", "\x04"))
        v.koer("gendan udpak", ("navn: ", "daa-kopi-x.tar.age"))
        assert "OK tael" in v.koer("gendan tael")
        assert "STOP AFBRUDT" in v.koer("gendan forbind", ("Værtsnavn: ", "opdigtet.example"), ("id: ", NY_ID), ("Adgangskode: ", "\x04"))
        assert "OK forbind" in v.koer("gendan forbind", ("Værtsnavn: ", "opdigtet.example"), ("id: ", NY_ID), ("Adgangskode: ", "hemmelig-kode"))
        v.koer(f"export PGHOST={pg.mappe} PGPORT=54391 PGDATABASE=vindue; unset PGSSLMODE PGSSLROOTCERT")
        for kommando, ventet in (("maerk && gendan luk", "OK standardrettigheder"), ("udvidelser", "OK udvidelser"), ("data", "OK antal"), ("regler", "OK regler"),
                                 ("sammenlign", "forskellige: 4"), ("roller", "")):
            ud = v.koer(f"gendan {kommando}")
            assert ventet in ud and "STOP" not in ud, ud
        assert "STOP AFBRUDT" in (ud := v.koer("gendan find person", ("titlen: ", "\x04"))) and "Opdigtet" not in ud
        assert "4 | Opdigtet Person 4" in v.koer("gendan find person", ("titlen: ", "person 4"))
        for hvad, nr in (("person", "4"), ("billede", "6")):
            assert "STOP AFBRUDT" in v.koer(f"gendan skjul {hvad}", ("Nummer: ", "\x04"))
            assert "OK skjult" in v.koer(f"gendan skjul {hvad}", ("Nummer: ", nr))
        assert "OK medlem" in v.koer("gendan gaest")
        pg.sql("vindue", "INSERT INTO auth.users(id,email) SELECT gen_random_uuid(), 'flere'||g||'@example.invalid' FROM generate_series(1,60) g")
        assert "flere60@example.invalid" in v.koer("gendan konti")  # længere end vinduet: ingen fremviser må tage over
        assert "OK åbnet" in (ud := v.koer("gendan aabn", ("mailadresse: ", "opdigtet1@example.invalid"))) and "example.invalid" not in ud
        assert "STOP AFBRUDT" in v.koer("gendan aabn", ("mailadresse: ", "\x04"))
        ud = v.koer("gendan kode", ("mailadresse: ", "opdigtet1@example.invalid"), ("adgangskode: ", "en-hemmelig-kode"), ("igen: ", "en-anden-hemmelig"))
        assert "STOP KODE" in ud and "example.invalid" not in ud
        v.koer("curl() { return 22 }")
        assert "STOP SVAR" in v.koer("gendan net", ("nøgle: ", "hemmelig-noegle"))
        assert "SLÅ DATA API FRA" in v.koer("gendan net", ("nøgle: ", "\x04"))
        ud = v.koer("gendan ryd")
        assert "OK ryd" in ud and not list(tmp_path.glob("daa-gendan-*"))
        assert "STOP FORKERT_PROJEKT" in v.koer("gendan data")
        assert "hemmelig" not in v.alt and "command not found" not in v.alt
    finally:
        os.close(v.fd)
        os.waitpid(v.pid, 0)
