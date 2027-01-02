#!/usr/bin/env python3
"""Pakken med godser og embeder mod en rigtig base (7b L3, opgave 6). Køres af tests/sql/test-tillaeg-l3-pakke.sh.

Alt laves af de rigtige programmer: udtræk, plan, binding, import, forslag, arket med et udpeget citat, pakken, prøvekørslen og udgivelsen. Derefter
ændres basen eller arket, så hver konflikt opstår, og forhåndens svar holdes op mod det, serveren siger til den samme pakke."""
from __future__ import annotations

import copy
import hashlib
import json
import os
import re
import sys

import tillaeg_program as tp   # sætter også stien til programmerne
import faktatillaeg_binding as fb  # noqa: E402
import faktatillaeg_forhold as ff  # noqa: E402
import tillaeg_l2_ende_til_ende as l2
from tillaeg_l2_ende_til_ende import GRUNDLAG, K, KILDE, laes_json, mappe, ny_base, personer, py, skriv_privat, sql_fil
from tillaeg_program import BASE, PRAEFIKS, S, VAERT, aftryk, forskel, fortryd, json_svar, kraev, psql

#: Bogens og basens ord. De må aldrig stå i et programs udskrift.
l2.ORD = re.compile(r"pilegaard|opdigtsgaard|bakkegaard|dalsgaard|vrimlegaard|testby|testø|kvastegaard|prøve amt|amtm[aæ]nd|kammerjunker|oberst|grev|holm", re.I)


def dele(t: str, **ord_) -> dict:
    return {k: [t.index(v), t.index(v) + len(v)] for k, v in ord_.items()}


DELT, LAEST, NAEVNT = "Bakkegaard 1700-10 og Dalsgaard 1711", "de opdigtede Amtmænd over Testø Amt", "nævnes 1702 som Kammerjunker"
KOEB, AFSKED = "ejede Kvastegaard sammen med Grev Holm til 1720", "afsked som Oberst 1730"
UDSNIT = {
    DELT: {"flere": [{"dele": dele(DELT, navn="Bakkegaard", periode="1700-10")}, {"dele": dele(DELT, navn="Dalsgaard", periode="1711")}]},
    LAEST: {"dele": dele(LAEST, navn="Testø Amt"), "laest": {"rolle": "Amtmand", "periode": "1725-1730"}},
    NAEVNT: {"dele": dele(NAEVNT, rolle="Kammerjunker", periode="1702"), "form": "naevnt"},
    KOEB: {"dele": dele(KOEB, navn="Kvastegaard", periode="1720"), "ejerform": "medejer"},
    AFSKED: {"grund": "bliver_i_biografien"}}
#: Det, en gæst skal kunne læse: (person, mål, rolle, periode, periodens slags, citat).
VENTET = {("A", "Pilegaard", "ejer", "1701-1710", None, "Pilegaard 1701-1710"), ("A", "Prøve Amt", "Amtmand", "1712-31", None, "Amtmand i Prøve Amt 1712-31"),
          ("B", "Opdigtsgaard", "ejer", None, None, "Opdigtsgaard"), ("B", "Bakkegaard", "ejer", "1700-10", None, "Bakkegaard 1700-10"),
          ("B", "Dalsgaard", "ejer", "1711", None, "Dalsgaard 1711"), ("B", "Vrimlegaard", "ejer", "1740", None, "Vrimlegaard i Testby Sogn 1740"),
          ("C", "Testø Amt", "Amtmand", "1725-1730", None, "Testø Amt"), ("C", "Kammerjunker", "Kammerjunker", "1702", "floruit", "1702 som Kammerjunker"),
          ("D", "Kvastegaard", "medejer", "1720", None, "ejede Kvastegaard")}


def arket() -> "tuple[str, str]":
    """(importens id, arkets tekst)."""
    g, m = mappe("godkendt"), mappe("L3")
    for d in (g, m):
        py("faktatillaeg.py", "udtraek", "--mappe", d, "--import-key", GRUNDLAG)
        svar = {f["noegle"]: {"version": f["version"], "hvorfor": "opdigtet læsning", **UDSNIT[f["tekst"]]} for f in laes_json(d / "udtraek.json")["forslag"] if f["tekst"] in UDSNIT}
        kraev(len(svar) == len(UDSNIT), f"udtrækket mangler en tekst: {len(svar)}")
        skriv_privat(d / "udsnit.json", json.dumps(svar, ensure_ascii=False))
        py("faktatillaeg.py", "plan", "--mappe", d)
    sha = lambda n: hashlib.sha256((g / n).read_bytes()).hexdigest()
    skriv_privat(g / "ark.html", "<!doctype html><title>Opdigtet ark</title>\n")
    skriv_privat(g / "godkendelse.json", json.dumps({"ark_sha256": sha("ark.html"), "plan_sha256": sha("plan.json"), "grundlag": laes_json(g / "plan.json")["grundlag"],
                                                     "svar": fb.SVAR_I_ORDEN}))
    py("faktatillaeg_binding.py", "--mappe", m, "--godkendt", g, "--leverance", "L3")
    imp = sql_fil(K / "tillaeg-l3-pakke-import.sql", grundlag=GRUNDLAG, kilde=KILDE).splitlines()[-1]
    skriv_privat(m / "forslag.json", sql_fil(S / "tillaeg_forslag.sql", import_id=imp, maal=json.dumps(laes_json(m / "binding-L3.json")["p_maal"])) + "\n")
    valg = ("--godkendt", g, "--mappe", m, "--leverance", "L3")
    py("faktatillaeg_ark.py", *valg, fejl="FAKTATILLAEG_ARK_KORT")
    (k,) = laes_json(m / "kort.json")
    kraev(k["tekst"] == KOEB and k["ord"] == ["Grev", "Holm"] and not (m / "ark.json").exists(), f"kortet: {k}")
    skriv_privat(m / "afgoerelser.json", json.dumps({
        "format": "faktatillaeg-afgoerelser-v1", "ark_sha256": sha("ark.html"), "godkendt_plan_sha256": sha("plan.json"), "besluttet_af": "Prøveredaktør", "grund": "opdigtet svar",
        "citater": [{**{a: b for a, b in k.items() if a != "kort"}, "svar": {"char_from": 0, "char_to": KOEB.index(" sammen")}}]}, ensure_ascii=False))
    py("faktatillaeg_ark.py", *valg)
    kraev(laes_json(m / "konflikter.json") == [] and len(laes_json(m / "forhold.json")) == len(VENTET), "forhånden melder noget på et rent ark")
    kraev([(x["navn"], x["sted"]) for x in laes_json(m / "nye-godser-sted.json")] == [("Vrimlegaard", "Testby Sogn")], "listen over nye godser med sted")
    return imp, (m / "ark.json").read_text()


def gaest(p: dict) -> set:
    """De forhold, en gæst læser for A-D, med den valgte påstand og bogens citat."""
    navn = {p[n]: n for n in "ABCD"}
    r = json.loads(psql(
        "SET ROLE anon; SELECT coalesce(jsonb_agg(jsonb_build_array(r.subjekt_id,coalesce(e.navn,o.navn),a.vaerdi_tekst,a.date_raw,r.period_type,c.citat_tekst,"
        "r.rolle=a.vaerdi_tekst AND r.periode_raw IS NOT DISTINCT FROM a.date_raw)),'[]') FROM public.relation r "
        "JOIN public.conclusion k ON k.target_type='relation' AND k.target_id=r.id JOIN public.assertion a ON a.id=k.valgt_assertion_id "
        f"JOIN public.citation c ON c.assertion_id=a.id AND c.source_id={KILDE} LEFT JOIN public.estate e ON r.objekt_type='estate' AND e.id=r.objekt_id "
        "LEFT JOIN public.organisation o ON r.objekt_type='organisation' AND o.id=r.objekt_id "
        f"WHERE r.subjekt_type='person' AND r.objekt_type IN ('estate','organisation') AND r.subjekt_id IN ({','.join(map(str, navn))})").splitlines()[-1])
    kraev(all(x[6] for x in r), "forholdet og dets påstand siger ikke det samme")
    return {(navn[x[0]], *x[1:6]) for x in r}


def udgiv(t: "Tillaeg", p: dict) -> None:
    l2.udgiv(t)
    kraev(gaest(p) == VENTET, f"gæsten ser noget andet: mangler {VENTET - gaest(p)}, ekstra {gaest(p) - VENTET}")
    kraev(psql(f"SELECT count(*) FROM private.interpretation_promotion b WHERE b.target_type='assertion' AND b.rule_key LIKE 'person-%' AND private.assertion_binding_current(b.id) "
               "AND b.evidence->>'operation'='tillaeg'") == str(len(VENTET) - 2), "bindingerne")


class Tillaeg(l2.Tillaeg):
    """Hver sin nummerserie, så pakkernes mapper ikke falder over hinanden."""
    antal = 0

    def __init__(self, imp: str, ark: str):
        super().__init__(imp, ark)
        Tillaeg.antal += 1
        self.nr = 100 * Tillaeg.antal


# --- konflikterne -------------------------------------------------------------------------------------------------------

def forhaand(ark: dict, forslag: dict) -> set:
    """Koderne fra faktatillaeg_konflikter.sql for arket, som det står, på basen, som den er."""
    pr = {f["noegle"]: f for f in forslag["forslag"]}
    nye = [{"noegle": ff.maal_noegle(m["art"], m["navn"]), **m} for m in ark["nye_maal"]]
    oplysninger = [{**r, "praedikat": pr[r["noegle"]]["praedikat"]} for r in ark["forhold"]]
    data = {"import": forslag["import"], "forholdsregler": forslag["forholdsregler"]}
    return {k["konflikt"] for k in ff.find_konflikter(fb._lokal_kopi(), mappe("L3"), data, {"p_maal": ark["maal"], "tilstand": ark["tilstand"]}, nye, oplysninger)[0]}


def konflikter(imp: str, ark_tekst: str, p: dict) -> None:
    forslag = laes_json(mappe("L3") / "forslag.json")
    tekst = {f["noegle"]: f["value"]["raw"] if isinstance(f["value"], dict) else f["value"] for f in forslag["forslag"]}
    a = p["A"]

    def forhold(ark, t):
        return next(r for r in ark["forhold"] if tekst[r["noegle"]] == t)["forhold"]
    rel = lambda pid, rolle, periode, i="-97901": (f"INSERT INTO public.relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw) VALUES ({i},'person',{pid},'estate',-97031,"
                                                   f"'{rolle}',{periode});")
    ingen = lambda ark: None
    gods, embede = "til Pilegaard 1701-1710", "Amtmand i Prøve Amt 1712-31"

    def samme(ark):
        forhold(ark, "til Vrimlegaard i Testby Sogn 1740")[0].update(maal=forhold(ark, "til Opdigtsgaard")[0]["maal"], periode=None)
        ark["nye_maal"] = [m for m in ark["nye_maal"] if m["navn"] != "Vrimlegaard"]
    # »Lagt sammen« sættes uden om vagten, som ellers kræver godsets andre forhold flyttet først.
    sager = [
        ("samme forhold, perioden skrevet anderledes", rel(a, "Ejer", "'1701–10'"), ingen, {"FORHOLD_FINDES"}, "TILLAEG_FORHOLD_FINDES"),
        ("kun påstanden siger det samme", rel(a, "forpagter", "NULL") + "INSERT INTO public.assertion(target_type,target_id,vaerdi_tekst,date_raw) VALUES ('relation',-97901,'ejer','1701-1710');",
         ingen, {"FORHOLD_FINDES"}, "TILLAEG_FORHOLD_FINDES"),
        ("et alias har forholdet", f"INSERT INTO public.person(id,levende,privat,staged) VALUES (-97902,false,false,false);INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) "
         f"VALUES ('person',-97902,'person',{a},'samme_som');" + rel(-97902, "ejer", "'1701-1710'"), ingen, {"FORHOLD_FINDES"}, "TILLAEG_FORHOLD_FINDES"),
        ("en anden periode er et andet forhold", rel(a, "ejer", "'1650'"), ingen, set(), None),
        ("en anden rolle er et andet forhold", rel(a, "forpagter", "'1701-1710'"), ingen, set(), None),
        ("det nye navn findes som ikke et gods", "INSERT INTO public.estate(id,navn,slags) VALUES (-97903,'OPDIGTSGAARD','ikke_gods');", ingen, {"NYT_MAAL_FINDES"}, "TILLAEG_MAAL_FINDES"),
        ("den nye organisation findes", "INSERT INTO public.organisation(id,navn) VALUES (-97904,'testø amt');", ingen, {"NYT_MAAL_FINDES"}, "TILLAEG_MAAL_FINDES"),
        ("målet er ikke et gods", "UPDATE public.estate SET slags='ikke_gods' WHERE id=-97031;", ingen, {"MAAL_IKKE_GODS"}, "TILLAEG_MAAL_IKKE_RENT"),
        ("målet er lagt sammen", "SET session_replication_role=replica;INSERT INTO public.estate(id,navn) VALUES (-97905,'Samlegaard');INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) "
         "VALUES ('estate',-97031,'estate',-97905,'sammenlagt_i');", ingen, {"MAAL_SAMMENLAGT"}, "TILLAEG_MAAL_IKKE_RENT"),
        ("to ens forhold i arket", "", lambda ark: forhold(ark, gods).append(copy.deepcopy(forhold(ark, gods)[0])), {"FORHOLD_DOBBELT"}, "TILLAEG_FORHOLD_FINDES"),
        ("to rækker i arket bliver det samme forhold", "", samme, {"FORHOLD_DOBBELT"}, "TILLAEG_FORHOLD_FINDES"),
        ("personen lever", f"UPDATE public.person SET levende=true WHERE id={a};", ingen, {"PERSON_IKKE_AFDOED"}, "TILLAEG_"),
        ("personen er blevet et alias", "INSERT INTO public.person(id,levende,privat,staged) VALUES (-97902,false,false,false);INSERT INTO public.relation(subjekt_type,subjekt_id,objekt_type,"
         f"objekt_id,rolle) VALUES ('person',{a},'person',-97902,'samme_som');", ingen, {"PERSON_ALIAS"}, "TILLAEG_"),
        ("en anden import har oprettet målet", "INSERT INTO private.creation_import_write(import_id,batch_id,seq,tabel,pk,op,klasse,egen) SELECT w.import_id,w.batch_id,999999,'estate',"
         f"'{{\"id\":-97031}}','INSERT',w.klasse,w.egen FROM private.creation_import_write w JOIN private.creation_import i ON i.id=w.import_id WHERE i.import_key='{GRUNDLAG}-fremmed' "
         "LIMIT 1;", ingen, {"MAAL_I_ANDEN_IMPORT"}, "TILLAEG_MAAL_I_ANDEN_IMPORT"),
        ("målet findes ikke", "", lambda ark: forhold(ark, gods)[0].update(maal={"id": -1}), {"MAAL_UKENDT"}, ""),
        ("læst ord står i teksten", "", lambda ark: forhold(ark, LAEST)[0].update(rolle={"tekst": "amtMÆND"}), {"FELT_ROLLE"}, "TILLAEG_LAEST_STAAR_I_TEKSTEN"),
        ("udsnit midt i et ord", "", lambda ark: forhold(ark, embede)[0]["citat"].update(char_from=1), {"FELT_CITAT"}, "TILLAEG_UDSNIT_UGYLDIG"),
        ("perioden er ikke en tid", "", lambda ark: forhold(ark, LAEST)[0].update(periode={"tekst": "engang"}), {"PERIODE_UGYLDIG"}, "TILLAEG_FORHOLD_PERIODE"),
        ("rollen er systemets eget ord", "", lambda ark: forhold(ark, LAEST)[0].update(rolle={"tekst": "Afbildet"}), {"ROLLE_UGYLDIG"}, "TILLAEG_FORHOLD_ROLLE"),
        ("nyt mål uden forhold", "", lambda ark: ark["nye_maal"].append({"art": "gods", "navn": "Tomgaard"}), {"NYT_MAAL_UDEN_FORHOLD"}, ""),
        ("to nye med samme navneform", "", lambda ark: ark["nye_maal"].append({"art": "gods", "navn": "DALSGAARD"}), {"NYE_MAAL_SAMME_NAVN"}, ""),
        ("navn med usynligt tegn", "", lambda ark: ark["nye_maal"].append({"art": "gods", "navn": "Tom\u200bgaard"}), {"NYT_MAAL_NAVN_UGYLDIGT", "NYT_MAAL_UDEN_FORHOLD"}, ""),
        ("to konflikter nævnes samlet", rel(a, "ejer", "'1701-1710'") + "INSERT INTO public.estate(id,navn) VALUES (-97906,'dalsgaard');", ingen, {"FORHOLD_FINDES", "NYT_MAAL_FINDES"}, "TILLAEG_MAAL_FINDES"),
    ]
    for hvad, sql, ret, ventet, server in sager:
        print(f"  {hvad}", flush=True)
        ny_base(BASE, f"{PRAEFIKS}_klar")
        ark = json.loads(ark_tekst)
        if sql:
            psql(sql)
        ret(ark)
        # Arket bindes til basen, som den er nu, så det er trinnet og ikke låsen, der svarer.
        ark["tilstand"] = json.loads(psql(f"SELECT private.tillaeg_tilstand('{json.dumps(ark['maal'])}'::jsonb,'{imp}')"))
        fandt = forhaand(ark, forslag)
        kraev(fandt == ventet, f"{hvad}: forhånden melder {fandt}, ventede {ventet}")
        if server == "":   # her stopper pakken, før serveren spørges; se test_faktatillaeg_forhold.py
            continue
        t = Tillaeg(imp, json.dumps(ark, ensure_ascii=False))
        kode, ud = t.koer(t.pakke(), "--dry-run")
        kraev((kode == 0) if server is None else (kode != 0 and server in ud), f"{hvad}: serveren: {kode} {ud[-500:]}")
    # En kopi, der ikke er den, bindingen er taget på, svarer ikke.
    ark = json.loads(ark_tekst)
    try:
        forhaand(ark | {"tilstand": {"samlet": "0" * 64}}, forslag)
    except ff.PlanFejl as e:
        kraev("FAKTATILLAEG_ARK_KOPI_UENIG" in str(e), str(e))
    else:
        raise AssertionError("en anden tilstand blev taget imod")
    print(f"OK 4 {len(sager)} konflikter og ikke-konflikter: forhånden og serveren er enige")


def main() -> int:
    os.environ.update(PGHOST=VAERT, PGDATABASE=BASE)   # kopiprogrammets egen forbindelse
    ny_base(BASE, f"{PRAEFIKS}_grund")
    p = personer()
    imp, ark = arket()
    ny_base(f"{PRAEFIKS}_klar", BASE)
    t = Tillaeg(imp, ark)
    foer = aftryk()
    udgiv(t, p)
    print("OK 1 udtræk, plan, binding, import, ark med udpeget citat, pakke, prøvekørsel og udgivelse; gæsten ser præcis de ventede forhold")
    for _ in range(2):
        fortryd(t)
        rest = [x for x in forskel(foer, aftryk()) if x.startswith("public.") and x not in ("public.change_set", "public.change_event")]
        kraev(rest == [] and gaest(p) == set(), f"fortrydelsen efterlader ændringer i {rest}")
        tp.redaktoer(f"public.red_genaabn_import('{imp}')")
        udgiv(t, p)
    print("OK 2 fortrydelsen fjerner forhold og nye mål helt, og ny udgivelse giver det samme, to gange")

    ny_base(BASE, f"{PRAEFIKS}_klar")
    t = Tillaeg(imp, ark)
    kode, ud = t.koer(t.pakke(ret=lambda pakke, _: pakke["skrevne_raekker"].update({"private.interpretation_promotion": 99})), "--dry-run")
    kraev(kode != 0 and "TILLAEG_VAEKST" in ud, f"et forkert antal bindinger gik igennem: {ud}")
    kode, ud = t.koer(t.pakke(ret=lambda pakke, _: pakke["forventet_vaekst"]["anon"]["andre"].update(godser=1)), "--dry-run")
    kraev(kode != 0 and "TILLAEG_VAEKST" in ud, f"et forkert antal godser gik igennem: {ud}")
    print("OK 3 et forkert antal bindinger eller godser stopper, før noget gemmes")
    konflikter(imp, ark, p)
    return 0


if __name__ == "__main__":
    sys.exit(main())
