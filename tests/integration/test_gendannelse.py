"""Hele vejen med en rigtig Postgres 17: vejledningen gendanner den nyeste kopi i et nyt projekt, og gæsten ser det samme som før.

Alle data er opdigtede. Kommandoerne trækkes ud af docs/runbooks/gendan-fra-sikkerhedskopi.md og køres i zsh, som de står, mod en
efterlignet Supabase-base; filerne lægges op i en attrap. Den rigtige udpakning, oprydningen og trin 7 køres ikke.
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
from test_laeg_op import PRIVAT, Server  # noqa: E402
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
INSERT INTO public.family_member(family_id,person_id,rolle) VALUES (1,1,'partner'),(1,2,'partner'),(1,3,'barn'),(2,4,'partner'),(2,5,'partner');
INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) SELECT g,'person',g,'titel' FROM generate_series(1,20) g;
INSERT INTO public.fact(id,subjekt_type,subjekt_id,faktatype) VALUES (21,'estate',1,'navn');
INSERT INTO public.assertion(id,target_type,target_id,vaerdi_tekst) SELECT id,'fact',id,'opdigtet' FROM public.fact;
INSERT INTO public.conclusion(target_type,target_id,valgt_assertion_id,status) SELECT 'fact',target_id,id,'afklaret' FROM public.assertion;
INSERT INTO public.citation(assertion_id,source_id) SELECT id,1 FROM public.assertion;
INSERT INTO public.narrative(id,subjekt_type,subjekt_id,tekst) SELECT g,'person',g,'Opdigtet tekst '||g FROM generate_series(1,10) g;
INSERT INTO public.media(id,slags,titel,storage_path,upload_status,maa_publiceres) SELECT g,'portræt','Opdigtet billede','portraet/'||g||'.jpg','klar',true FROM generate_series(1,6) g;
INSERT INTO public.relation(id,subjekt_type,subjekt_id,rolle,objekt_type,objekt_id) SELECT g,'person',g,'afbildet','media',g FROM generate_series(1,6) g;
INSERT INTO storage.objects(bucket_id,name) SELECT 'media', storage_path FROM public.media;
INSERT INTO public.haendelse(id,subjekt_type,subjekt_id,narrative_id,noegle,klausul,feed_status) SELECT g,'person',g+5,g+5,'n'||g,'Opdigtet','interessant' FROM generate_series(1,3) g;
INSERT INTO public.relation(id,subjekt_type,subjekt_id,rolle,objekt_type,objekt_id) VALUES (7,'person',13,'samme_som','person',18);
UPDATE public.person SET levende=NULL WHERE id=15; UPDATE public.person SET staged=true WHERE id=16; UPDATE public.person SET privat=true WHERE id=17;
UPDATE public.media SET maa_publiceres=false WHERE id=5; UPDATE public.narrative SET privat=true WHERE id=8;
UPDATE public.haendelse SET feed_status='skjult' WHERE id=2;
INSERT INTO public.note(target_type,target_id,indhold,privat) VALUES ('person',1,'Opdigtet note',false),('person',2,'Opdigtet note',true);
INSERT INTO public.story(subjekt_type,subjekt_id,skabt_af,tekst,status) VALUES ('person',1,'00000000-0000-0000-0000-000000000001','Opdigtet','publiceret'),('person',2,'00000000-0000-0000-0000-000000000001','Opdigtet','kladde');
INSERT INTO public.person_external_id(person_id,source_id,linje,nr) VALUES (9,2,'I','4');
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
                                   "-c", "max_connections=10"], env=MILJOE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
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


@pytest.fixture(scope="session")
def hjem(pg, tmp_path_factory):
    """Hjemmemappen med kopien, som udpak efterlader den."""
    hjem = tmp_path_factory.mktemp("hjem")
    u = hjem / "daa-udpak"
    (u / "filer/media").mkdir(parents=True)
    koer(B / "pg_dump", *pg.til, "-U", "supabase_admin", "-Fc", "-f", u / "db.dump", "prod")
    filer = {}
    for nr, (sti, tekst) in enumerate(FILER.items(), 1):
        (u / f"filer/media/{nr}").write_text(tekst)
        filer[str(nr)] = {"boette": "media", "sti": sti, "sha256": hashlib.sha256(tekst.encode()).hexdigest(), "bytes": len(tekst)}
    antal = {n: int(pg.sql("prod", f"SELECT count(*) FROM {t}").stdout) for n, t in (
        ("person", "person"), ("fact", "fact"), ("media", "media"), ("konti", "auth.users"), ("change_set", "change_set"), ("change_event", "change_event"))}
    (u / "indhold.json").write_text(json.dumps({"antal": antal | {"filer": len(filer)}, "filer": filer}))
    return hjem


def blokke(fra, til):
    return re.findall(r"^```bash\n(.*?)^```$", VEJLEDNING[VEJLEDNING.index(fra):VEJLEDNING.index(til)], re.M | re.S)


OPSAET, MAERK, LUK_FOERST = blokke("### Trin 1:", "### Trin 2:")
FOER = [b for b in blokke("### Før du går i gang", "### Trin 4:") if "sikkerhedskopi.zsh" not in b]
EFTER = [b for b in blokke("### Trin 4:", "### Trin 7:") if "laeg_op.py" not in b]
FIND, SKJUL, FIND_BILLEDE, SKJUL_BILLEDE = [b for b in EFTER if "ILIKE" in b or "skjul " in b]


def zsh(pg, hjem, base, *kommandoer, **env):
    """I zsh, som ejeren gør, men med lokal socket i stedet for Supabase; det, der skal indtastes, kommer i env."""
    tekst = re.sub(r"^read .*\n", "", "\n".join(kommandoer), flags=re.M).replace("export PGSSLMODE=verify-full ", "export ")
    tekst = tekst.replace("-p 5432", "-p 54391").replace("-d postgres)", f"-d {base})")
    p = subprocess.run(["/bin/zsh", "-f"], input=tekst, capture_output=True, text=True, cwd=ROD, timeout=300,
                       env=MILJOE | {"HOME": str(hjem), "NY_ID": NY_ID, "NY_HOST": pg.mappe} | env)
    return p.stdout + p.stderr


def ok(ud):
    return re.findall(r"^OK ([^\s:]+)", ud, re.M)


@pytest.fixture(scope="session")
def gendannet(pg, hjem):
    """Vejledningen fra »vælg kopi« til gæstekontrollen, og det, den skrev."""
    pg.projekt("ny")
    ud = zsh(pg, hjem, "ny", *FOER)
    server = ThreadingHTTPServer(("127.0.0.1", 0), Server)
    server.boetter, server.lagt, server.andre, server.fejl = PRIVAT, {}, [], None
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        laeg_op.laeg_op(hjem / "daa-udpak", f"http://127.0.0.1:{server.server_port}", "opdigtet-noegle")
    finally:
        server.shutdown()
        server.server_close()
    assert {n: k.decode() for n, (k, _) in server.lagt.items()} == FILER
    for navn in server.lagt:  # Storage skriver selv rækken, når en fil lægges op
        pg.sql("ny", f"INSERT INTO storage.objects(bucket_id,name) VALUES ('media','{navn}')")
    return ud, zsh(pg, hjem, "ny", OPSAET, *(b for b in EFTER if b not in (FIND, SKJUL, FIND_BILLEDE, SKJUL_BILLEDE)))


@pytest.fixture
def kopi(pg, gendannet, request):
    """En kopi af den gendannede base, som testen må lave om på."""
    base = "k_" + hashlib.sha256(request.node.name.encode()).hexdigest()[:12]
    pg.opret(base, "ny")
    yield base
    pg.sql("postgres", f"DROP DATABASE {base} WITH (FORCE)")  # testens egen base i testens egen klynge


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
    dele = [d.split("\n") for d in p.stdout.split("= ")[1:]]
    return {d[0]: Counter(x for x in d[1:] if x) for d in dele}, sorted(re.findall(r"ERROR: .*", p.stderr))


# --- den nyeste kopi i et nyt projekt ------------------------------------------------------------------------------------
def test_vejledningens_kommandoer_kan_koeres_som_de_staar(gendannet):
    foer, efter = gendannet
    assert "STOP" not in foer + efter and "Opdigtet" not in foer + efter and "example.invalid" not in foer + efter
    assert ok(foer) == ["mærket", "standardrettigheder", "konti", "identiteter", "vores", "optælling", "regler", "læst"], foer
    assert ok(efter) == ["gæstekontrol", "anon", "authenticated"], efter
    tal = re.findall(r"^(\w+): +(\d+), da kopien blev taget: +(\d+)$", foer, re.M)
    assert [n for n, _, _ in tal] == ["person", "fact", "media", "konti", "change_set", "change_event", "filer"] and all(a == b for _, a, b in tal)
    assert "Linjer, der er forskellige: 4\n" in foer
    # De eneste forskelle i trin 3 er de to, vejledningen nævner: parenteser sat anderledes.
    fra, til = (sorted(re.sub(r"[()\s]", "", x)[:120] for x in re.findall(rf"^{t} (.*)$", foer, re.M)) for t in "<>")
    assert fra == til and len(fra) == 2, foer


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
    "ingen_ses": ("UPDATE person SET privat = true;", "ser slet ingen personer"),
}


@pytest.mark.parametrize("navn", HULLER)
def test_gaestekontrollen_stopper(pg, hjem, kopi, navn):
    hul, ventet = HULLER[navn]
    pg.sql(kopi, hul, bruger="postgres")
    ud = zsh(pg, hjem, kopi, OPSAET, EFTER[-1])
    assert "STOP gæstekontrol, kode 3: " in ud and ventet in ud and not ok(ud), ud


# --- det, der er sket siden kopien ----------------------------------------------------------------------------------------
def test_en_person_og_et_billede_kan_skjules(pg, hjem, kopi):
    assert "4|Opdigtet Person 4|f|" in zsh(pg, hjem, kopi, OPSAET, "NY+=(-At)", FIND, NAVN="person 4")
    assert "6|Opdigtet billede|portraet/6.jpg" in zsh(pg, hjem, kopi, OPSAET, "NY+=(-At)", FIND_BILLEDE, TITEL="billede")
    assert ok(zsh(pg, hjem, kopi, OPSAET, SKJUL, NR="4")) == ["skjult"]
    assert ok(zsh(pg, hjem, kopi, OPSAET, SKJUL.split("\n")[0], SKJUL_BILLEDE, NR="6")) == ["skjult"]
    foer, efter = ses(pg, "ny", "anon")[0], ses(pg, kopi, "anon")[0]
    assert [foer[t].total() - efter[t].total() for t in ("person", "fact", "narrative", "media", "storage.objects")] == [1, 1, 1, 2, 2]
    assert ok(zsh(pg, hjem, kopi, OPSAET, EFTER[-1])) == ["gæstekontrol", "anon", "authenticated"]
    ud = zsh(pg, hjem, kopi, OPSAET, SKJUL, NR="999")
    assert "STOP skjult" in ud and not ok(ud)


# --- mærket og fejl undervejs ---------------------------------------------------------------------------------------------
def test_arbejdet_kan_genoptages_med_den_samme_kopi(pg, hjem, kopi):
    (hjem / "daa-udpak/projekt.txt").unlink()
    assert ok(zsh(pg, hjem, kopi, OPSAET, MAERK, LUK_FOERST)) == ["mærket", "standardrettigheder"]
    assert (hjem / "daa-udpak/projekt.txt").read_text() == NY_ID + "\n"
    pg.sql(kopi, "UPDATE gendannelse.maerke SET kopi = repeat('a', 64)", bruger="postgres")
    ud = zsh(pg, hjem, kopi, OPSAET, MAERK)
    assert "STOP MAERKE: projektet er mærket med en anden kopi" in ud and not ok(ud)


@pytest.fixture
def tomt(pg, hjem, tmp_path):
    """Et tomt projekt og en frisk mappe med den samme kopi."""
    u = tmp_path / "daa-udpak"
    u.mkdir()
    for navn in ("db.dump", "indhold.json", "filer"):
        (u / navn).symlink_to(hjem / "daa-udpak" / navn)
    pg.projekt("tomt")
    yield tmp_path
    pg.sql("postgres", "DROP DATABASE tomt WITH (FORCE)")


@pytest.mark.parametrize("env, sql, ventet", [
    ({"NY_ID": "xjnvdhajfyrcytatnzos"}, "", "STOP: det er det gamle projekt"),
    ({}, "INSERT INTO auth.users(id) VALUES (gen_random_uuid())", "STOP MAERKE: projektet er ikke tomt"),
    ({}, "INSERT INTO storage.objects(bucket_id,name) VALUES ('media','x')", "STOP MAERKE: projektet er ikke tomt"),
    ({}, "CREATE TABLE public.person()", "STOP MAERKE: projektet er ikke tomt")])
def test_kun_det_rigtige_og_tomme_projekt_maerkes(pg, tomt, env, sql, ventet):
    pg.sql("tomt", sql)
    ud = zsh(pg, tomt, "tomt", OPSAET, MAERK, **env)
    assert ventet in ud and not ok(ud) and not (tomt / "daa-udpak/projekt.txt").exists()


def test_maerket_kraever_den_rigtige_forbindelse(pg, tomt):
    ud = zsh(pg, tomt, "tomt", OPSAET, MAERK.replace('-v projekt="$NY_ID"', "-v projekt=andet"))
    assert "STOP MAERKE: forbindelsen går til et andet projekt" in ud and not (tomt / "daa-udpak/projekt.txt").exists()


def test_en_blok_stopper_ved_foerste_fejl(pg, tomt):
    """Resten af blokken kører ikke, og intet siger OK for det, der gik galt."""
    data = next(b for b in FOER if 'trin "konti"' in b)
    ud = zsh(pg, tomt, "tomt", OPSAET, MAERK, LUK_FOERST, data.replace("-t identities", "-t findes_ikke -d findes_ikke"))
    assert ok(ud) == ["mærket", "standardrettigheder", "konti"] and "STOP identiteter, kode 1" in ud
    sammenlign = next(b for b in FOER if "opbygning()" in b)
    ud = zsh(pg, tomt, "tomt", OPSAET, sammenlign.replace('opbygning "$U/db.dump"', 'opbygning "$U/findes-ikke"'))
    assert "STOP opbygning" in ud and ok(ud) == ["læst"] and "forskellige" not in ud


def test_en_oedelagt_kopi_kan_ikke_ligne_en_god(pg, tomt):
    dump = tomt / "daa-udpak/db.dump"
    raa = dump.read_bytes()
    dump.unlink()
    dump.write_bytes(raa[:-2000])
    assert "da kopien blev taget" not in zsh(pg, tomt, "tomt", FOER[0])
    dump.write_bytes(raa)
    fejl = FOER[0].replace("tal fact public fact", "tal fact public fact --findes-ikke").replace('-t "$3"', '-t "$3" ${4-}')
    ud = zsh(pg, tomt, "tomt", fejl)
    assert "STOP fact" in ud
    assert "person: " in ud and "media: " not in ud


def test_alle_kommandoer_i_vejledningen_er_gyldig_zsh():
    for blok in blokke("# Gendan siden", "| Projektet slettet, mapper slettet"):
        assert "#" not in blok  # et # er ikke en kommentar i et interaktivt vindue
        assert subprocess.run(["/bin/zsh", "-f", "-n"], input=blok, text=True, capture_output=True).returncode == 0, blok
