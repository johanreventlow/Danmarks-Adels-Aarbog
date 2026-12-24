"""Hele vejen med en rigtig Postgres 17: vejledningen gendanner den nyeste kopi i et nyt projekt, og gæsten ser det samme som før.

Alle data er opdigtede. Kommandoerne trækkes ud af docs/runbooks/gendan-fra-sikkerhedskopi.md og køres i zsh, som de står, mod en
efterlignet Supabase-base; filerne lægges op i en attrap. Udpakning, net og sletning efterlignes.
Kører kun lokalt (se tests/ikke-i-ci.txt):  python -m pytest tests/integration/test_gendannelse.py -q -p no:cacheprovider
"""
import hashlib
import json
import re
import subprocess
import sys
import tempfile
import threading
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
SKRIVER = ["gendan luk", "gendan data", "gendan koer-fil {fil}", "gendan regler lagt-paa", "gendan skjul person", "gendan skjul billede", "gendan aabn", "gendan billeder"]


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
    for forkert in ("findes-ikke@example.invalid", "opdigtet", "", "%@example.invalid"):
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
    "nulevende": (regel("person", hvad="levende"), "anon kan se 3 af det skjulte: nulevende"),
    "uden_svar": (regel("person", hvad="levende IS NULL"), "anon kan se 1 af det skjulte: nulevende"),
    "privat": (regel("person", hvad="privat"), "anon kan se 1 af det skjulte: skjulte personer"),
    "staged": (regel("person", hvad="staged"), "anon kan se 1 af det skjulte: skjulte personer"),
    "kun_medlem": (regel("person", "authenticated"), "authenticated kan se 4 af det skjulte: nulevende"),
    "kun_uden_login": (regel("person", hvad="auth.uid() IS NULL"), "anon kan se 4 af det skjulte: nulevende"),
    "fakta": (regel("fact"), "fakta om dem"),
    "forbindelser": (regel("relation"), "forbindelser til dem"),
    "tekster": (regel("narrative"), "tekster"),
    "noter": (regel("note"), "noter"),
    "historier": (regel("story"), "historier"),
    "haendelser": (regel("haendelse"), "hændelser"),
    "billeder": (regel("media"), "billeder"),
    "uden_regler": ("ALTER TABLE public.person DISABLE ROW LEVEL SECURITY;", "1 tabeller uden læseregel"),
    "ny_tabel": ("CREATE TABLE public.hul(x int); GRANT SELECT ON public.hul TO anon;", "1 tabeller uden læseregel"),
    "ny_tabel_en_kolonne": ("CREATE TABLE public.hul(x int, y int); GRANT SELECT (x) ON public.hul TO authenticated;", "1 tabeller uden læseregel"),
    "familiepladser": (regel("family_member"), "familiepladser"),
    "steder_i_bogen": ("DO $x$ BEGIN EXECUTE replace(pg_get_functiondef('public.public_person_source_coordinates()'::regprocedure), "
                       "$a$public.current_rolle()='redaktion'$a$, 'true'); END $x$;", "steder i bogen"),
    "billedkladder": (regel("media", hvad="upload_status <> 'klar'"), "anon kan se 1 af det skjulte: billeder"),
    "privat_tekst_i_haendelse": (regel("haendelse", hvad="id = 3"), "anon kan se 1 af det skjulte: hændelser"),
    "skjult_haendelse": (regel("haendelse", hvad="id = 2"), "anon kan se 1 af det skjulte: hændelser"),
    "medlem_med_profil": (regel("person", "authenticated", "EXISTS (SELECT 1 FROM public.profiles WHERE id = auth.uid())"), "medlem kan se 4 af det skjulte: nulevende"),
    "kun_skriveregel": ("CREATE TABLE public.hul(x int); ALTER TABLE public.hul ENABLE ROW LEVEL SECURITY; GRANT SELECT ON public.hul TO anon;"
                        "CREATE POLICY hul ON public.hul FOR INSERT TO anon WITH CHECK (true);", "1 tabeller uden læseregel"),
    "ingen_ses": ("UPDATE person SET privat = true;", "ser slet ingen personer"),
}


@pytest.mark.parametrize("navn", HULLER)
def test_gaestekontrollen_stopper(pg, hjem, kopi, navn):
    hul, ventet = HULLER[navn]
    pg.sql(kopi, hul, bruger="postgres")
    ud = zsh(pg, hjem, kopi, "gendan gaest")
    assert kode(ud) and "STOP gæstekontrol, kode 3: " in ud and ventet in ud and not ok(ud), ud


def test_gaestekontrollen_siger_til_naar_der_ikke_er_et_medlem(pg, hjem, kopi):
    pg.sql(kopi, "UPDATE public.profiles SET rolle = 'redaktion'")
    ud = zsh(pg, hjem, kopi, "gendan gaest")
    assert ok(ud) == ["gæstekontrol", "anon", "authenticated"] and "BEMÆRK medlem: " in ud


# --- det, der er sket siden kopien ----------------------------------------------------------------------------------------
def test_en_person_og_et_billede_kan_skjules(pg, hjem, kopi):
    assert re.search(r"^4 \| Opdigtet Person 4 \| f", zsh(pg, hjem, kopi, "gendan find person", ind="person 4\n"), re.M)
    assert re.search(r"^6 \| Opdigtet billede \| portraet/6.jpg", zsh(pg, hjem, kopi, "gendan find billede", ind="billede\n"), re.M)
    assert ok(zsh(pg, hjem, kopi, "gendan skjul person", ind="4\n")) == ["skjult"]
    assert ok(zsh(pg, hjem, kopi, "gendan skjul billede", ind="6\n")) == ["skjult"]
    for rolle in ("anon", "authenticated"):
        foer, efter = ses(pg, "ny", rolle)[0], ses(pg, kopi, rolle)[0]
        assert [foer[t].total() - efter[t].total() for t in ("person", "fact", "narrative", "media", "storage.objects")] == [1, 1, 1, 2, 2]
        assert not efter["person"] - foer["person"]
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
        ud = zsh(pg, hjem, kopi, foerst, kommando.format(fil=fil), ind="opdigtet2@example.invalid\n" if "aabn" in kommando else "1\n")
        assert "STOP" in ud and kode(ud) and not ok(ud), (kommando, ud)
        assert ("STOP FORKERT_PROJEKT" in ud) == (fejl == "gammelt_id"), ud
    assert indhold(pg, kopi) == foer


def test_vejledningen_skriver_kun_gennem_gendan():
    """Alt, der rører projektet, går gennem mærket. Nye kommandoer skal med på listen ovenfor."""
    rest = set(re.findall(r"gendan ([a-z-]+(?: (?:person|billede|manglende))?)", " ".join(GENDAN)))
    assert rest == {"udpak", "tael", "forbind", "maerk", "luk", "udvidelser", "data", "koer-fil", "regler", "sammenlign", "roller", "find person", "find billede",
                    "find manglende", "skjul person", "skjul billede", "billeder", "gaest", "konti", "aabn", "net", "ryd"}
    kode_ = "\n".join(blokke("# Gendan siden", "| Projektet slettet, mapper slettet"))
    assert not re.search(r"psql|pg_restore|laeg_op|curl|rm -", kode_)


@pytest.mark.parametrize("vaert, projekt", [("opdigtet.example", "xjnvdhajfyrcytatnzos"), ("db.xjnvdhajfyrcytatnzos.supabase.co", NY_ID), ("opdigtet.example", "kort"), ("", NY_ID)])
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


@pytest.mark.parametrize("sql, ventet", [
    ("INSERT INTO auth.users(id) VALUES (gen_random_uuid())", "STOP MAERKE: projektet er ikke tomt"),
    ("INSERT INTO storage.objects(bucket_id,name) VALUES ('media','x')", "STOP MAERKE: projektet er ikke tomt"),
    ("CREATE TABLE public.person()", "STOP MAERKE: projektet er ikke tomt")])
def test_kun_det_tomme_projekt_maerkes(pg, tomt, sql, ventet):
    pg.sql("tomt", sql)
    ud = zsh(pg, tomt, "tomt", "gendan maerk && gendan luk")
    assert ventet in ud and not ok(ud) and kode(ud) and not (tomt / MAPPE / "projekt.txt").exists()


def test_maerket_kraever_den_rigtige_forbindelse(pg, tomt):
    p = pg.sql("tomt", None, "-v", "projekt=andet", "-v", f"kopi={'a' * 64}", "-f", VAERK / "maerke.sql", bruger=f"postgres.{NY_ID}", tilladt=(3,))
    assert "STOP MAERKE: forbindelsen går til et andet projekt" in p.stdout


@pytest.mark.parametrize("sql, tabel", [
    ("ALTER TABLE auth.users DROP banned_until, ADD banned_until text GENERATED ALWAYS AS (NULL) STORED", "users"),
    ("ALTER TABLE auth.identities DROP user_id", "identities"),
    ("CREATE FUNCTION public.hul() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN NEW.banned_until := NULL; RETURN NEW; END';"
     "CREATE TRIGGER hul BEFORE UPDATE ON auth.users FOR EACH ROW EXECUTE FUNCTION public.hul()", "spærring")])
def test_data_er_alt_eller_intet_og_uden_spaerring_kommer_intet_ind(pg, tomt, sql, tabel):
    pg.sql("tomt", sql)
    ud = zsh(pg, tomt, "tomt", "gendan maerk && gendan luk && gendan data")
    assert ok(ud) == ["mærket", "standardrettigheder"] and "STOP data, kode " in ud and kode(ud)
    assert "opdigtet" not in ud and "example.invalid" not in ud
    assert pg.sql("tomt", "SELECT (SELECT count(*) FROM auth.users), to_regclass('public.person') IS NULL").stdout == "0|t\n"


def test_databasens_egen_fejltekst_vises_ikke(pg, hjem, kopi, tmp_path):
    fil = tmp_path / "fejl.sql"
    fil.write_text("DO $$ BEGIN RAISE EXCEPTION 'hemmeligt navn' USING DETAIL = 'hemmelig detalje'; END $$;")
    ud = zsh(pg, hjem, kopi, f"gendan koer-fil {fil}")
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
    for navn, ventet in (("fact", "STOP KOPI: fact var 999"), ("filer", "STOP KOPI: filer var 999")):
        (u / "indhold.json").write_text(json.dumps(data | {"antal": data["antal"] | {navn: 999}}))
        ud = zsh(pg, tomt, "tomt", "gendan tael", forbind=False)
        assert ventet in ud and not ok(ud) and kode(ud)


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


def test_billeder_faar_mappen_og_projektet_i_den_rigtige_orden(pg, hjem):
    ud = zsh(pg, hjem, "ny", '_g_py() { echo "PY $@" }', "gendan billeder")
    assert f"PY {VAERK}/laeg_op.py {hjem}/{MAPPE} {NY_ID}\n" in ud
    assert "PY" not in zsh(pg, hjem, "ny", '_g_py() { echo "PY $@" }', "_g_rigtigt() { return 1 }", "gendan billeder")


def test_udpak_laver_sin_egen_mappe_og_fjerner_den_igen_ved_fejl(pg, tmp_path):
    ud = zsh(pg, tmp_path, "ny", '_g_sk() { echo "SK $1 $2"; touch "$3/db.dump" }', "gendan udpak daa-kopi-x.tar.age", 'echo "U $GENDAN_U"', forbind=False)
    mappe, = tmp_path.glob("daa-gendan-*")
    assert "SK udpak daa-kopi-x.tar.age" in ud and f"U {mappe}\n" in ud and mappe.stat().st_mode & 0o777 == 0o700
    (mappe / "db.dump").unlink()
    mappe.rmdir()
    ud = zsh(pg, tmp_path, "ny", "_g_sk() { return 1 }", "gendan udpak x", forbind=False)
    assert "STOP UDPAK" in ud and kode(ud) and not list(tmp_path.iterdir())


def test_ryd_sletter_kun_egne_mapper_og_kun_naar_databasen_er_stoppet(pg, tmp_path):
    """rm er en attrap, der flytter mappen, så prøven ikke sletter noget."""
    egen, med_base = tmp_path / MAPPE, tmp_path / "daa-gendan-20260102-000000"
    andre = [tmp_path / n for n in ("daa-udpak", "daa-gendan-noter", "daa-gendan-20260101-000000x", "vaek")]
    for m in (egen, med_base / "klynge", *andre):
        m.mkdir(parents=True)
    (tmp_path / "daa-gendan-20260103-000000").symlink_to(andre[0])
    rm = 'rm() { echo "RM $*"; mv "$3" "$HOME/vaek/" }'
    bin_ = tmp_path / "bin"
    bin_.mkdir()
    (bin_ / "pg_ctl").write_text('#!/bin/sh\ncase "$*" in *status) exit ${KOERER:-3};; esac\nexit 1\n')
    (bin_ / "pg_ctl").chmod(0o755)
    ud = zsh(pg, tmp_path, "ny", rm, f"GENDAN_B={bin_}", "gendan ryd", "k=$?", 'echo "[${PGPASSWORD-}${NY_ID-}${GENDAN_U-}]"', "(exit $k)", KOERER="0")
    assert "STOP DATABASE" in ud and kode(ud) and "OK ryd" not in ud and "[]" in ud
    assert med_base.exists() and not egen.exists() and ud.count("RM ") == 1
    ud = zsh(pg, tmp_path, "ny", rm, f"GENDAN_B={bin_}", "gendan ryd")
    assert ok(ud) == ["slettet", "ryd"] and not med_base.exists() and all(m.exists() for m in andre)
    egen.mkdir()
    ud = zsh(pg, tmp_path, "ny", "rm() { return 1 }", "gendan ryd")
    assert "STOP RESTER" in ud and kode(ud) and "OK ryd" not in ud


def test_ejerens_genveje_kommer_ikke_med(pg, hjem):
    ud = zsh(pg, hjem, "ny", "alias rm='echo genvej'", f"source {VAERK}/gendan.zsh", "which _g_ryd", "[[ -o aliases ]] && echo til", forbind=False)
    assert "rm -rf --" in ud and "genvej" not in ud and "\ntil\n" in ud


def test_alle_kommandoer_i_vejledningen_er_gyldig_zsh():
    for blok in blokke("# Gendan siden", "| Projektet slettet, mapper slettet"):
        assert "#" not in blok  # et # er ikke en kommentar i et interaktivt vindue
        assert subprocess.run(["/bin/zsh", "-f", "-n"], input=blok.replace("<fil>", "fil"), text=True, capture_output=True).returncode == 0, blok
