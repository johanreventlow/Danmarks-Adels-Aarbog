#!/usr/bin/env python3
"""Blokken tillaeg-l3 på en base, der allerede bruges (7b L3, opgave 9). Køres af tests/sql/test-tillaeg-l3-opgradering.sh, som bygger baserne af prods SQL.

Tillæggene udgives FØR blokken med de rigtige programmer: L2 på en opdigtet grundbog og et tillæg med nye personer. Så lægges blokken på, og begge skal
stadig kunne fortrydes, genåbnes og udgives igen, og grundbogen skjules og udgives igen. Derefter udgives L3 oven på L2, og det prøves, hvad der så kan
fortrydes, og hvornår blokken selv kan rulles tilbage."""
from __future__ import annotations

import hashlib
import json
import os
import re
import subprocess
import sys

import tillaeg_program as tp   # sætter også stien til programmerne
import tillaeg_l2_ende_til_ende as l2
from tillaeg_l2_ende_til_ende import GRUNDLAG, IMPORT, K, KILDE, laes_json, mappe, ny_base, personer, py, skriv_privat, sql_fil
from tillaeg_program import BASE, E, PRAEFIKS, ROD, S, TMP, aftryk, forskel, fortryd, json_svar, kraev, psql

DDL = ROD / "tools/tillaeg-l3-ddl"
RUNBOOK = ROD / "docs/runbooks/2027-01-02-tillaeg-l3-ddl.md"
LOG = ("public.change_set", "public.change_event")


def fil(sti, *foer: str) -> "tuple[int, str]":
    """En SQL-fil i én transaktion, som kørescriptet gør det."""
    r = subprocess.run(["psql", "-X", "-q", "-At", "-v", "ON_ERROR_STOP=1", "-d", BASE, "-1", *(x for s in foer for x in ("-c", s)), "-f", str(sti)],
                       env=E, capture_output=True, text=True)
    return r.returncode, r.stdout + r.stderr


def luk_fremmed() -> None:
    """Opsætningen har en anden import, der er halvt skrevet. Den ville med rette stoppe før-kontrollen, så den gøres til en fortrudt."""
    psql("SET session_replication_role=replica; UPDATE private.creation_import SET status='fortrudt' WHERE import_key LIKE '%-fremmed' AND status='delvist skrevet'")


def foer_kontrol() -> None:
    kode, ud = fil(DDL / "foer.sql", "SET TRANSACTION READ ONLY")
    kraev(kode == 0 and "OK foer: " in ud, f"før-kontrollen: {ud[-600:]}")


def blok() -> None:
    kode, ud = fil(TMP / "deploy.sql")
    kraev(kode == 0, f"blokken: {ud[-600:]}")
    kode, ud = fil(TMP / "enhed.sql", "SET TRANSACTION READ ONLY")
    kraev(kode == 0 and "OK: tillaeg-l3 — " in ud, f"verify-enheden: {ud[-600:]}")


def rul_tilbage(ventet: "str | None" = None) -> None:
    foer = aftryk()
    kode, ud = fil(DDL / "fortryd.sql")
    if ventet is None:
        kraev(kode == 0, f"tilbagerulningen: {ud[-600:]}")
        rest = [t for t in forskel(foer, aftryk()) if not t.startswith("private.interpretation_promotion_rule")]
        kraev(rest == [], f"tilbagerulningen har ændret {rest}")
    else:
        kraev(kode != 0 and ventet in ud and forskel(foer, aftryk()) == [], f"tilbagerulningen: ventede {ventet}: {ud[-600:]}")


def uaendret(foer: dict, hvad: str) -> None:
    rest = [t for t in forskel(foer, aftryk()) if t.startswith("public.") and t not in LOG]
    kraev(rest == [], f"{hvad}: ændringer i {rest}")


def klar(t, sti, preview: "str | None" = None):
    """Tilladelserne, som runbooken udsteder dem. Summen på skærmen skal være filens."""
    r = subprocess.run([sys.executable, str(DDL / "klar.py"), "--pakke", str(sti), "--forventet-maal", str(t.mappe / "maal.json"), "--jeg-mener-det",
                        *(["--preview-sha256", preview] if preview else [])], env=E | {"PGDATABASE": BASE, "DAA_REIMPORT_ACTOR_ID": tp.AKTOER}, capture_output=True, text=True)
    ud = sti.with_name("klar.json")
    kraev(r.returncode == 0 and hashlib.sha256(ud.read_bytes()).hexdigest() in r.stdout, f"klar.py: {r.stdout}{r.stderr}")
    return ud


def grunde(nr: str) -> dict:
    """Det, der står i vejen for at fortryde grundbogen: {art: antal}."""
    return json.loads(psql(f"SELECT set_config('request.jwt.claim.sub','{tp.AKTOER}',false);SELECT coalesce(jsonb_object_agg(art,n),'{{}}') FROM (SELECT coalesce(a->>'art',a->>'grund') AS art,"
                           f"count(*) AS n FROM jsonb_array_elements(public.red_fortryd_import_preview('{nr}')->'afvigelser') a GROUP BY 1) x").splitlines()[-1])


def runbook_sql(noegleord: str) -> "list[str]":
    """Den SQL i runbooken, der indeholder nøgleordet, kørt ordret mod basen. Svaret er linjerne, sorteret."""
    sql = [s for s in re.findall(r"<<'SQL'\n(.*?)\nSQL\n|```sql\n(.*?)```|<<< \"([^\"\n]*)\"", RUNBOOK.read_text(), re.S) for s in s if noegleord in s]
    kraev(len(sql) == 1, f"runbooken har {len(sql)} stykker SQL med {noegleord}")
    r = subprocess.run(["psql", "-X", "-q", "-At", "-v", "ON_ERROR_STOP=1", "-v", "l3=l3p-l3", "-v", f"l2={IMPORT}", "-v", f"aktoer={tp.AKTOER}", "-d", BASE], input=sql[0],
                       env=E, capture_output=True, text=True)
    kraev(r.returncode == 0, f"runbookens SQL med {noegleord}: {r.stderr[-600:]}")
    return sorted(r.stdout.split("\n")[:-1])


def l3_bindinger() -> int:
    return int(psql("SELECT count(*) FROM private.interpretation_promotion p JOIN private.interpretation_promotion_rule r USING(rule_key,rule_version) WHERE r.rule_mode='structural_relation'"))


def l2_base() -> None:
    ny_base(BASE, f"{PRAEFIKS}_l2")
    luk_fremmed()
    p = personer()
    g, b2, _ = l2.plan_og_binding(p)
    imp, ark, _ = l2.arket(g, b2)
    t = l2.Tillaeg(imp, ark)
    rent, set_rent = aftryk(), l2.billede(p)
    l2.udgiv(t)
    udgivet = l2.billede(p)
    foer = aftryk()
    foer_kontrol()
    blok()
    rest = [x for x in forskel(foer, aftryk()) if not x.startswith("private.interpretation_promotion_rule")]
    kraev(rest == [] and l2.billede(p) == udgivet, f"blokken har ændret {rest}")
    l2.tjek_gaest(p, json.loads(ark))
    print("OK 1 L2 er udgivet før blokken; blokken ændrer ingen data, og gæsten ser det samme", flush=True)

    fortryd(t)
    uaendret(rent, "L2 fortrudt efter blokken")
    kraev(l2.billede(p) == set_rent, "L2 fortrudt: gæsten ser noget andet end før L2")
    tp.redaktoer(f"public.red_genaabn_import('{imp}')")
    l2.udgiv(t)
    kraev(l2.billede(p) == udgivet, "L2 udgivet igen: gæsten ser noget andet")
    grund = psql(f"SELECT id FROM private.creation_import WHERE import_key='{GRUNDLAG}'")
    sql_fil(K / "tillaeg-l2-ende-overgang.sql", import_id=grund, op="hide")
    kraev(not [r for r in l2.gaest(p)["rows"] if r["person_id"] in {p[n] for n in "ABCD"}], "med grundbogen skjult ser gæsten stadig noget")
    sql_fil(K / "tillaeg-l2-ende-overgang.sql", import_id=grund, op="activate")
    kraev(l2.billede(p) == udgivet, "grundbogen udgivet igen: gæsten ser noget andet")
    print("OK 2 L2 kan fortrydes, genåbnes og udgives igen efter blokken, og grundbogen kan skjules og udgives igen", flush=True)

    rul_tilbage()
    kraev(l2.billede(p) == udgivet, "tilbagerulningen: gæsten ser noget andet")
    foer_kontrol()
    blok()
    print("OK 3 blokken kan rulles tilbage og lægges på igen, mens L2 er udgivet", flush=True)

    # L3 oven på L2. Bindingen er lavet før L2 blev skrevet og fornys nu, som runbooken siger.
    m = mappe("L3")
    py("faktatillaeg_binding.py", "--mappe", m, "--leverance", "L3", "--efter-import", IMPORT)
    profiler = sql_fil(DDL / "profil.sql", l2=IMPORT, l3="l3p-l3")
    imp3 = json.loads(sql_fil(ROD / "tools/praesensliste-import/opret.sql", noegle="l3p-l3", kilde=KILDE, aktoer=tp.AKTOER, profiler=profiler, skriv=1))["import_id"]
    rul_tilbage()     # importen er kun oprettet og har intet skrevet; tilbagerulningen er stadig mulig
    blok()
    skriv_privat(m / "forslag.json", sql_fil(S / "tillaeg_forslag.sql", import_id=imp3, maal=json.dumps(laes_json(m / "binding-L3.json")["p_maal"])) + "\n")
    py("faktatillaeg_ark.py", "--godkendt", g, "--mappe", m, "--leverance", "L3")
    # Bindingen er allerede fornyet: er et mål ændret siden, skal arket stoppe (runbookens 2.1). Uændret gik det igennem ovenfor.
    redaktoer = psql(re.search(r'-c "(SELECT id FROM public.profiles [^"]*)"', RUNBOOK.read_text())[1])
    kraev(redaktoer == tp.AKTOER, f"runbookens redaktør er {redaktoer}")
    navn = f"SET session_replication_role=replica; UPDATE public.estate SET navn=%s WHERE id={p['gods']}"
    psql(navn % "navn||' X'")
    r = subprocess.run([sys.executable, str(S / "faktatillaeg_ark.py"), "--godkendt", str(g), "--mappe", str(m), "--leverance", "L3"], env=E | {"PGDATABASE": BASE}, capture_output=True, text=True)
    kraev(r.returncode != 0 and "FAKTATILLAEG_ARK_KOPI_UENIG" in r.stdout + r.stderr, f"arket stopper ikke ved et ændret mål: {r.stdout[-300:]}{r.stderr[-300:]}")
    psql(navn % "left(navn,-2)")
    py("faktatillaeg_ark.py", "--godkendt", g, "--mappe", m, "--leverance", "L3")
    t3 = l2.Tillaeg(imp3, (m / "ark.json").read_text())
    t3.mappe = mappe("p3")     # hver sin mappe; de to tillægs ark skal ikke skrive oven i hinanden
    for navn in ("ark.json", "maal.json"):
        skriv_privat(t3.mappe / navn, (mappe("p") / navn).read_bytes())
    skriv_privat(t.mappe / "ark.json", ark)
    uden_l3, grunde_uden = aftryk(), grunde(grund)
    kode, ud = t3.koer(t3.pakke(), "--dry-run")
    kraev(kode == 0, ud)
    kode, ud = t3.koer(klar(t3, t3.pakke()), "--apply")     # med runbookens egen klar.py
    kraev(kode == 0 and json_svar(ud)["status"] == "publiceret", ud)
    forhold = psql(f"SET ROLE anon; SELECT count(*) FROM public.relation WHERE subjekt_type='person' AND subjekt_id IN ({p['A']},{p['D']}) AND objekt_type='estate' AND objekt_id={p['gods']}")
    kraev(forhold == "2" and l3_bindinger() == 2, f"L3 er ikke udgivet: {forhold} forhold, {l3_bindinger()} bindinger")
    rul_tilbage("L3_FORTRYD_BRUGT: bindinger 2, importer 1, raekker 4")
    svar = {n: runbook_sql(n) for n in ("SELECT status", "red_luk_import_vindue", "samme_navn", "pg_stat_activity", "SELECT source_id", "SELECT id FROM private.creation_import")}
    kraev(svar == {"SELECT status": ["publiceret"], "red_luk_import_vindue": ["false"], "samme_navn": ["bindinger 2", "relation 2", "samme_navn 0"], "pg_stat_activity": [],
                   "SELECT source_id": [str(KILDE)], "SELECT id FROM private.creation_import": [imp3]}, f"runbookens SQL svarer {svar}")
    print("OK 4 L3 udgivet oven på L2 efter blokken, runbookens egen SQL svarer rigtigt, og så nægter tilbagerulningen", flush=True)

    # Grundbogen spærres af L3. Det gør L2 ikke: L3 peger ikke på L2's rækker, så L2 kan fortrydes for sig, og L3 bliver, som det er. Men L2 kan så ikke
    # udgives igen med det gamle ark, for L3's rækker er kommet til i dets mål. L3 skal fortrydes først.
    med = grunde(grund)
    kraev(med["INDGAAENDE_POLYMORF"] == grunde_uden.get("INDGAAENDE_POLYMORF", 0) + 2 and med["TILLAEG_FORTRYD_FOERST"] == 2, f"grundbogen med L3 ovenpå: {med}")
    ny_base(f"{PRAEFIKS}_gem", BASE)
    synligt = l2.billede(p)
    anon_forhold = f"SET ROLE anon; SELECT count(*) FROM public.relation WHERE subjekt_type='person' AND subjekt_id IN ({p['A']},{p['D']})"
    foer = psql(anon_forhold)
    sql_fil(K / "tillaeg-l2-ende-overgang.sql", import_id=grund, op="hide")
    kraev(psql(anon_forhold) == "0", "med grundbogen skjult ser gæsten stadig L3's forhold")
    sql_fil(K / "tillaeg-l2-ende-overgang.sql", import_id=grund, op="activate")
    kraev(psql(anon_forhold) == foer and foer != "0" and l2.billede(p) == synligt, "grundbogen udgivet igen med L3 ovenpå: gæsten ser noget andet")
    fortryd(t)
    kraev(l3_bindinger() == 2 and psql("SELECT count(*) FROM private.interpretation_promotion p JOIN private.interpretation_promotion_rule r USING(rule_key,rule_version) "
                                       "WHERE r.rule_mode='structural_relation' AND private.assertion_binding_current(p.id)") == "2", "L3 er ikke helt, efter at L2 er fortrudt")
    tp.redaktoer(f"public.red_genaabn_import('{imp}')")
    kode, ud = t.koer(t.pakke(), "--dry-run")
    kraev(kode == 1 and "STOP TILLAEG_GRUNDLAG_AENDRET" in ud, f"L2 udgivet igen med L3 ovenpå: {kode} {ud[-500:]}")
    fortryd(t3)
    l2.udgiv(t)
    kraev(l2.billede(p) == udgivet, "L2 udgivet igen, efter at L3 er fortrudt: gæsten ser noget andet")
    ny_base(BASE, f"{PRAEFIKS}_gem")
    subprocess.run(["dropdb", f"{PRAEFIKS}_gem"], env=E, check=True, capture_output=True)
    for x in (t, t3):     # kopien er en ny base med et nyt nummer, og programmet vil kende det
        skriv_privat(x.mappe / "maal.json", sql_fil(S / "maal.sql") + "\n")
    print("OK 5 grundbogen kan skjules og udgives igen med L3 ovenpå, men ikke fortrydes; L2 kan, men kan først udgives igen, når også L3 er fortrudt", flush=True)

    kode, ud = t3.koer(t3.pakke("fortryd"), "--dry-run", "--fortryd")
    kraev(kode == 0, ud)
    kode, ud = t3.koer(klar(t3, t3.pakke("fortryd"), json_svar(ud)["fortryd_preview_sha256"]), "--apply", "--fortryd")
    kraev(kode == 0 and t3.status()["status"] == "fortrudt", ud)
    uaendret(uden_l3, "L3 fortrudt")
    kraev(l3_bindinger() == 0, "fortrydelsen af L3 efterlader bindinger")
    kraev(grunde(grund) == grunde_uden, "efter fortrydelsen af L3 er grundbogen ikke som før")
    rul_tilbage()
    foer_kontrol()
    blok()
    tp.redaktoer(f"public.red_genaabn_import('{imp3}')")
    rul_tilbage()     # genåbnet, men intet skrevet
    blok()
    l2.udgiv(t3)
    kraev(l3_bindinger() == 2, "L3 kan ikke udgives igen efter rundturen")
    print("OK 6 et fortrudt L3 spærrer ikke tilbagerulningen; efter blokken igen kan det samme L3 genåbnes og udgives", flush=True)
    fortryd(t3)
    fortryd(t)
    uaendret(rent, "L3 og derefter L2 fortrudt")
    print("OK 7 L3 og derefter L2 fortrudt giver basen fra før begge", flush=True)


def nye_base() -> None:
    p = tp.Proeve("nye")
    luk_fremmed()
    kode, ud = p.koer(p.pakke(), "--dry-run")
    kraev(kode == 1 and "STOP TILLAEG_VAEKST" in ud, ud)
    tp._maal_virkning(p)
    rent = aftryk()

    def udgiv() -> None:
        kode, ud = p.koer(p.autoriser(p.pakke()), "--apply")
        kraev(kode == 0 and json_svar(ud)["status"] == "publiceret" and p.status()["status"] == "publiceret", ud)
        kraev(psql(tp.AEGTEFAELLER) == tp.RETTE_DATOER, "vielsernes datoer er forkerte")

    def set_nu() -> str:
        """Antallet af nye, som redaktøren ser dem, og hvad gæsten ser i alt."""
        return psql("SELECT (SELECT count(*) FROM public.person)||' '||(SELECT count(*) FROM public.fact)") + psql(
            "SET ROLE anon; SELECT md5(coalesce(string_agg(x,'|' ORDER BY x),'')) FROM (SELECT to_jsonb(q)::text AS x FROM public.person q UNION ALL SELECT (to_jsonb(f)-'id')::text FROM public.fact f "
            "WHERE f.id<0) y")
    udgiv()
    udgivet, foer = set_nu(), aftryk()
    foer_kontrol()
    blok()
    rest = [x for x in forskel(foer, aftryk()) if not x.startswith("private.interpretation_promotion_rule")]
    kraev(rest == [] and set_nu() == udgivet, f"blokken har ændret {rest}")
    fortryd(p)
    uaendret(rent, "nye personer fortrudt efter blokken")
    tp.redaktoer(f"public.red_genaabn_import('{p.imp}')")
    udgiv()
    kraev(set_nu() == udgivet, "udgivet igen er basen en anden")
    rul_tilbage()
    foer_kontrol()
    blok()
    fortryd(p)
    uaendret(rent, "nye personer fortrudt efter rundturen")
    print("OK 8 tillægget med nye personer, udgivet før blokken, kan fortrydes, genåbnes og udgives igen", flush=True)


def main() -> int:
    os.environ.update(PGHOST=tp.VAERT, PGDATABASE=BASE)   # kopiprogrammets egen forbindelse
    l2_base()
    nye_base()
    return 0


if __name__ == "__main__":
    sys.exit(main())
