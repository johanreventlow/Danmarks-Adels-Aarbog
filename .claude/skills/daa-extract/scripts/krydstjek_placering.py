#!/usr/bin/env python3
"""Krydstjek af placeringer (7b L1b): barnets slægtled = forælderens + 1, før familier oprettes.

Én deterministisk regel, delt mellem 5c-1's legacy-tjek (build_header_manifest) og porten i importkæden mellem S3 og S4.
Ingen database, ingen model, ingen I/O udover CLI'ens filer.

``krydstjek(par, placeringer, uparret)``
  par         [{child, parent, ...}]  fra foraeldre_par.udled_par (eller 5c-1's {child, parent})
  placeringer [{record_key, entry_code, generation_local, slaegt_slug?}]
  uparret     udled_par's uparret; kun grundene i KLAUSUL_AFVIGERE (antal_afviger, interval_hul, slaegtled_uenig,
              sektion_uenig) skaber afvigere (alle klausulens børn)
Linjenøgle = (slaegt_slug, entry_code); 5c-1 har én kilde og dermed ingen slaegt_slug (None).
Et par testes kun, når begge placeringer findes, ligger i samme linje og har slægtled. Resten af børnene er ``utestet``
(stopper ikke kæden); placeringer uden slægtled tælles i ``sprunget.uden_slaegtled``.

``krydstjek_port(eksport, placeringer_grundlag, pakke, oevrige_grundlag)`` er kædens port: de testede placeringer er
de verificerede S4-operationers grundlag (det, S4 skriver); parrene udledes desuden af previewets øvrige placeringer
(``oevrige_grundlag``, fx `nej`). Klausuler og S3-navne kommer fra databasen (eksport), og ``pakke`` er afgørelsesfilen
(en afgørelsespakke med de menneskelige valg ``hold_tilbage`` / ``par_forkert``, hver bundet til én afvigelse).
Porten kalder ``krydstjek(..., alle=True)``, så hver afvigelse står for sig.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path

HER = Path(__file__).resolve().parent
sys.path.insert(0, str(HER))
sys.path.insert(0, str(HER.parents[3] / "tools" / "afgoerelsespakke"))

import foraeldre_par  # noqa: E402
from afgoerelsespakke import (  # noqa: E402
    ARTER, PLACERING_HOLD_TILBAGE, PLACERING_PAR_FORKERT, afgoerelse_noegle_tekst, input_sha256, replay)

ANTAL_AFVIGER = "antal_afviger"
#: uparret-grundene, hvor hele klausulen er afvist, og alle dens fundne børn derfor er afvigere.
KLAUSUL_AFVIGERE = (ANTAL_AFVIGER, "interval_hul", "slaegtled_uenig", "sektion_uenig",
                    foraeldre_par.HENVISNING_ULAEST, foraeldre_par.UDEN_FORAELDER, foraeldre_par.TO_FORAELDRE)
PLACERING_KLASSE = "record_placement"


def _linje(p: dict) -> tuple:
    return (p.get("slaegt_slug"), p["entry_code"])


def _kanon(obj) -> "str | None":
    return None if obj is None else json.dumps(obj, sort_keys=True, separators=(",", ":"), ensure_ascii=False)


def klausul_identitet(kilde: dict) -> "list | None":
    """Klausulerne bag et par (``klausuler`` på et klausulpar) eller en afvist klausul (``klausul`` på en uparret),
    sorteret kanonisk; None for et navnepar (og 5c-1's par uden klausul)."""
    if "klausul" in kilde:
        idents = [kilde["klausul"]]
    elif kilde.get("kilde") == "klausul" and kilde.get("klausuler"):
        idents = kilde["klausuler"]
    else:
        return None
    return sorted(idents, key=_kanon)


def krydstjek(par: list[dict], placeringer: list[dict], uparret=(), *, alle: bool = False,
              en_passer: bool = False) -> dict:
    """``alle=False`` (5c-1): hvert barn står højst én gang i ``afviger`` (den første afvigelse). ``alle=True``
    (kædens port): hver afvigelse står for sig, én pr. (barn, forælder, forskel, klausul), så en afgørelse kan bindes
    til netop den ene; ``klausul`` er de klausuler, afvigelsen kommer fra (``klausul_identitet``), eller None for et
    navnepar.

    ``en_passer=True`` (kun build_header_manifest, 5c-1's tjek): er begge forældre født i linjen, er det nok, at barnet
    står ét slægtled under den ene. Bogen sætter børnene under den ene forælder, og den anden kan stå i et andet slægtled
    (V-82..V-92: faren er gift med sin brordatter). Afviste klausuler er stadig afvigere. Importkædens port bruger det
    ikke: dér kunne et forkert navnepar blive dækket af et rigtigt klausulpar."""
    # En placering uden record_key er ikke en record (5c-1's rækker kan mangle den): den ignoreres, som om den ikke fandtes.
    pl = {p["record_key"]: p for p in placeringer if p.get("record_key") is not None}
    afviger: list[dict] = []
    flagget: set[str] = set()
    set_: set = set()
    testet_ok: set[str] = set()
    testet: set[str] = set()

    def afvig(barn: str, foraelder: str, forskel: str, klausul) -> None:
        hvad = (barn, foraelder, forskel, _kanon(klausul)) if alle else barn
        if hvad not in set_:
            set_.add(hvad)
            flagget.add(barn)
            a = {"record_key": barn, "foraelder": foraelder, "forskel": forskel}
            if alle:
                a["klausul"] = klausul
            afviger.append(a)

    testbare = []
    for p in par:
        barn, foraelder = pl.get(p["child"]), pl.get(p["parent"])
        if barn is None or foraelder is None or _linje(barn) != _linje(foraelder) \
                or barn["generation_local"] is None or foraelder["generation_local"] is None:
            continue
        testbare.append((p, barn, foraelder))
    passer = {b["record_key"] for _, b, f in testbare if b["generation_local"] == f["generation_local"] + 1}
    for p, barn, foraelder in testbare:
        testet.add(barn["record_key"])
        if en_passer and barn["record_key"] in passer:
            testet_ok.add(barn["record_key"])
        elif barn["generation_local"] != foraelder["generation_local"] + 1:
            afvig(barn["record_key"], foraelder["record_key"],
                  str(barn["generation_local"] - foraelder["generation_local"]), klausul_identitet(p))
        else:
            testet_ok.add(barn["record_key"])
    for u in uparret:
        if u.get("grund") not in KLAUSUL_AFVIGERE:
            continue
        for barn in u["noegle"].get("boern", []):
            if barn in pl:
                testet.add(barn)
                afvig(barn, u["noegle"]["record_key"], u["grund"], klausul_identitet(u))
    return {
        "ok": len(testet_ok - flagget),
        "afviger": afviger,
        "utestet": sorted(k for k, p in pl.items() if k not in testet and p["generation_local"] is not None),
        "sprunget": {"uden_slaegtled": sum(1 for p in pl.values() if p["generation_local"] is None)},
    }


# --- porten ----------------------------------------------------------------------------------------------------------

def _kanonisk_sha(obj) -> str:
    """Samme kanonisering som afgørelsespakken (sorterede nøgler, kompakt, UTF-8)."""
    return hashlib.sha256(json.dumps(obj, sort_keys=True, separators=(",", ":"), ensure_ascii=False)
                          .encode("utf-8")).hexdigest()


def afvigelse_input_sha256(afvigelse: dict, placering: dict) -> str:
    """Input-sha for en krydstjekafgørelse: den konkrete afvigelse (barnets S4-placering, forælderen, forskellen,
    parrets kilde og, for en klausulafledt afvigelse, klausulens identitet: forekomst, spænd og reference). En afgørelse
    om parret A-B passer derfor ikke til afvigelsen C-B, og en afgørelse om én klausul fra A ikke til en anden."""
    obj = {"placering": placering, "foraelder": afvigelse.get("foraelder"), "forskel": afvigelse["forskel"],
           "par_kilde": afvigelse.get("par_kilde")}
    if afvigelse.get("klausul") is not None:
        obj["klausul"] = afvigelse["klausul"]
    return _kanonisk_sha(obj)


def _med_kilde(afviger: list[dict], par: list[dict], grundlag: dict) -> list[dict]:
    """Afvigerne med parrets kilde (``klausul`` for klausulafvigere) og afgørelsens input_sha256."""
    kilde = {(p["child"], p["parent"]): p.get("kilde") for p in par}
    ud = []
    for a in afviger:
        par_kilde = "klausul" if a["forskel"] in KLAUSUL_AFVIGERE else kilde.get((a["record_key"], a["foraelder"]))
        a = {**a, "par_kilde": par_kilde}
        a["input_sha256"] = afvigelse_input_sha256(a, grundlag[a["record_key"]])
        ud.append(a)
    return ud


def _udfald(udledt: dict, placeringer: list[dict], holdt: set, forkert: set) -> dict:
    """krydstjek (alle afvigelser) over udledningen med menneskets valg anvendt. De tilbageholdte er ikke aktive.
    ``forkert`` er de afgjorte afvigelser {(barn, forælder, forskel, kanonisk klausulidentitet)}: en parafvigelse
    fjerner kun parret (barn, forælder) fra netop de klausuler (eller navnet); en klausulafvigelse fjerner kun barnet
    fra netop den klausul (samme forekomst, spænd, reference og grund). Barnets øvrige par og klausuler testes stadig."""
    aktive = [p for p in placeringer if p["record_key"] not in holdt]
    forkerte_par = {(b, f, k) for b, f, forskel, k in forkert if forskel not in KLAUSUL_AFVIGERE}
    par = [p for p in udledt["par"]
           if (p["child"], p["parent"], _kanon(klausul_identitet(p))) not in forkerte_par]
    uparret = []
    for u in udledt["uparret"]:
        if u["grund"] in KLAUSUL_AFVIGERE:
            f, k = u["noegle"]["record_key"], _kanon(klausul_identitet(u))
            u = {**u, "noegle": {**u["noegle"], "boern": [
                b for b in u["noegle"].get("boern", []) if b not in holdt and (b, f, u["grund"], k) not in forkert]}}
        uparret.append(u)
    return krydstjek(par, aktive, uparret, alle=True)


def krydstjek_port(eksport: dict, placeringer_grundlag: list[dict], pakke: dict, oevrige_grundlag=()) -> dict:
    return _port(eksport, placeringer_grundlag, pakke, oevrige_grundlag)[0]


def _port(eksport: dict, placeringer_grundlag: list[dict], pakke: dict, oevrige_grundlag=()) -> tuple:
    """Porten mellem S3 og S4 (``krydstjek_port``; her også udledningen, de afgjorte records og afgjorte afvigelser, som B14-eksporten
    bruger). Returnerer (resultat, udledt, holdt, forkert). ``afviger`` er det, menneskets afgørelser ikke har afgjort: hver afvigelse for sig,
    én pr. (barn, forælder, forskel, klausul). ``klausul`` er klausulens identitet (forekomst, spænd og reference, som
    eksporten gav dem) for en klausulafledt afvigelse og None for et navnepar; den indgår i ``input_sha256``.

    ``placeringer_grundlag`` er de placeringer, S4 skriver: grundlaget i de verificerede S4-operationer. Kun de testes
    (ok, afviger eller utestet). ``oevrige_grundlag`` er manifestets/previewets øvrige placeringer (fx et element, fase
    1 sagde `nej` til, og som derfor ikke har en operation): de skrives ikke og testes ikke, men parrene og
    klausultjekkene udledes af ALLE placeringer, for det er dem, klausulen taler om. ``pakke`` er afgørelsesfilen (kun
    record_placement med hold_tilbage / par_forkert). En afgørelse gælder kun den konkrete afvigelse, den blev truffet om
    (``afvigelse_input_sha256``): afvigelserne beregnes først uden afgørelser, hver afgørelse afspilles mod sin records
    afvigelser, og krydstjekket køres igen med de gyldige valg. hold_tilbage: placeringen tages ud af S4 (og dermed af
    testen); par_forkert: kun den afgjorte afvigelse lukkes (parret med forælderen fra netop de klausuler eller det
    navn, eller barnets plads i netop den klausul); barnets andre afvigelser, også fra en anden klausul fra samme
    forælder, står stadig. En afgørelse uden en aktuel afvigelse at passe til er forældet og
    står i ``forældede_afgoerelser`` (den stille forsvinder ikke; de tilbageholdte også i ``forældede_hold_tilbage``). Hver afviger har ``par_kilde`` og den
    ``input_sha256``, en afgørelse skal bære. Resultatet har desuden ``hold_tilbage`` og ``par_forkert`` (afgjorte
    records) og ``uparret``-tællinger.
    """
    placeringer = [foraeldre_par.placering_fra_grundlag(g) for g in placeringer_grundlag]
    grundlag = {g["source_record_key"]: g for g in placeringer_grundlag}
    oevrige = [foraeldre_par.placering_fra_grundlag(g) for g in oevrige_grundlag
               if g.get("source_record_key") not in grundlag]
    # Parrene udledes af ALLE placeringer: en tilbageholdt eller fravalgt (`nej`) post ændrer ikke, hvad klausulen
    # siger (antal, interval); kun de skrevne (``placeringer`` minus de tilbageholdte) testes.
    udledt = foraeldre_par.udled_par({**eksport, "placeringer": placeringer + oevrige})
    uafgjort = _med_kilde(_udfald(udledt, placeringer, set(), set())["afviger"], udledt["par"], grundlag)
    pr_record: dict[str, dict] = {}
    for a in uafgjort:
        pr_record.setdefault(a["record_key"], {})[a["input_sha256"]] = a
    profiler = {p["profile_id"]: p["profile_sha256"] for p in pakke["profiles"]}
    gyldige, forældede, forældede_hold = [], [], set()
    # Hver afgørelse afspilles for sig mod sin records afvigelser: aktuel er den afvigelse, den passer til (ellers en
    # anden af recordens, eller ingen), så replay afgør gyldig/forældet på input og profil som for andre afgørelser.
    for afg in pakke["afgoerelser"]:
        rk = afg["noegle"].get("record_key")
        shaer = pr_record.get(rk, {})
        aktuel = afg["input_sha256"] if afg["input_sha256"] in shaer else next(iter(sorted(shaer)), None)
        aktuelle = {} if aktuel is None else {afgoerelse_noegle_tekst(afg["art"], afg["noegle"]): aktuel}
        afspilning = replay({**pakke, "afgoerelser": [afg]}, aktuelle, profiler)
        gyldige += [(a, shaer[a["input_sha256"]]) for a in afspilning.gyldige
                    if a["noegle"].get("klasse") == PLACERING_KLASSE]
        forældede += afspilning.forældede
        if afspilning.forældede and afg["valg"] == PLACERING_HOLD_TILBAGE:
            forældede_hold.add(rk)
    i_s4 = set(grundlag)
    holdt = {a["noegle"]["record_key"] for a, _ in gyldige
             if a["valg"] == PLACERING_HOLD_TILBAGE and a["noegle"]["record_key"] in i_s4}
    forkert = {(d["record_key"], d["foraelder"], d["forskel"], _kanon(d.get("klausul")))
               for a, d in gyldige if a["valg"] == PLACERING_PAR_FORKERT}
    res = _udfald(udledt, placeringer, holdt, forkert)
    res["afviger"] = _med_kilde(res["afviger"], udledt["par"], grundlag)
    res["hold_tilbage"] = sorted(holdt)
    res["par_forkert"] = sorted({b for b, _, _, _ in forkert} & i_s4)
    res["forældede_afgoerelser"] = sorted({a["noegle"]["record_key"] for a in forældede})
    res["forældede_hold_tilbage"] = sorted(forældede_hold)
    res["uparret"] = _tael(udledt["uparret"])
    return res, udledt, holdt, forkert


class ParEksportFejl(Exception):
    """B14-eksporten kan ikke bygges (fx en klausuls forekomst uden occurrence_key)."""


#: Et erklæret par (kun flokformen): redaktørens svar på, hvem en posts forælder er, når bogens henvisning ikke siger det. Afgørelsens nøgle er
#: {record_key: barnet, klasse: record_placement, praedikat: ERKLAERET}, og valget er {foraelder, konfidens, klausuler: [[fra, til], ...]},
#: hvor klausulerne er tegnspænd i forælderens egen tekst.
ERKLAERET = "foraelder"
PAR_KONFIDENS = ("sikker", "sandsynlig", "formodet")
MAKS_KLAUSULER = 20   #: som private.foraeldre_par_vaerdi_ok


def er_erklaering(afgoerelse: dict) -> bool:
    return afgoerelse["noegle"].get("praedikat") == ERKLAERET


def erklaering_input_sha256(barn: str, foraelder: str, tekst_sha256: str) -> str:
    """Svaret er bundet til parret og til forælderens tekst: ændres den, passer spændene måske ikke længere."""
    return input_sha256("kort", {"art": ERKLAERET, "barn": barn, "foraelder": foraelder, "tekst_sha256": tekst_sha256})


def _erklaeret(afgoerelse: dict, records: dict) -> dict:
    def krav(ok, hvorfor: str) -> None:
        if not ok:
            raise ParEksportFejl(f"ERKLAERET_PAR_UGYLDIG: {hvorfor}")
    barn, valg = afgoerelse["noegle"].get("record_key"), afgoerelse["valg"]
    krav(afgoerelse["art"] == "kort" and set(afgoerelse["noegle"]) == {"record_key", "klasse", "praedikat"}, "nøglen")
    krav(isinstance(valg, dict) and set(valg) == {"foraelder", "konfidens", "klausuler"}, "valgets felter")
    f = valg["foraelder"]
    krav(barn in records and isinstance(f, str) and f in records and f != barn, "barnet eller forælderen er ikke en post i importen")
    krav(valg["konfidens"] in PAR_KONFIDENS, "konfidens")
    tekst, spaend = records[f], valg["klausuler"]
    krav(isinstance(spaend, list) and 1 <= len(spaend) <= MAKS_KLAUSULER, f"1-{MAKS_KLAUSULER} klausuler")
    krav(all(isinstance(s, list) and len(s) == 2 and all(type(x) is int for x in s) and 0 <= s[0] < s[1] <= tekst["laengde"] for s in spaend)
         and len({tuple(s) for s in spaend}) == len(spaend), "klausulens tegnspænd")
    if afgoerelse["input_sha256"] != erklaering_input_sha256(barn, f, tekst["tekst_sha256"]):
        raise ParEksportFejl("ERKLAERET_PAR_FORAELDET: svaret gælder et andet par eller en anden tekst")
    ref = {"form": foraeldre_par.FLOK, "count": None, "sex": None, "uncertain": valg["konfidens"] == "formodet", "gen_local": None,
           "gen_through": None, "section": None, "nr_from": None, "nr_to": None}
    return {"foraelder": f, "konfidens": valg["konfidens"], "klausuler": [
        {"occurrence_id": tekst["occurrence_id"], "char_from": a, "char_to": b, "ref": ref} for a, b in sorted(spaend)]}


def krydstjek_data(eksport: dict, pakke: dict) -> "tuple[dict, dict]":
    """(det, parrene udledes af, afgørelsesfilen uden de erklærede par). Uden flokformen er begge som før."""
    data = {"klausuler": eksport["klausuler"], "s3_navne": eksport["s3_navne"]}
    if eksport.get("form") != foraeldre_par.FLOK:
        return data, pakke
    records = {r["record_key"]: r for r in eksport["records"]}
    erklaerede = {a["noegle"]["record_key"]: _erklaeret(a, records) for a in pakke["afgoerelser"] if er_erklaering(a)}
    return ({**data, "form": foraeldre_par.FLOK, "erklaerede": erklaerede},
            {**pakke, "afgoerelser": [a for a in pakke["afgoerelser"] if not er_erklaering(a)]})


def foraeldre_par_dispositioner(eksport: dict, placeringer_grundlag: list[dict], pakke: dict, *, occurrence_noegler: dict,
                                oevrige_grundlag=()) -> list[dict]:
    """B14/B37j: de godkendte forældre-barn-par som dispositionsrækker (`art='foraeldre_par'`) til afgørelsespakken, bundet i
    import_godkendelse. Kun klausulafledte par, der er krydstjekket uden åben afvigelse, kommer med:
      - par afgjort `par_forkert` (og par, hvis klausul er afgjort) og alle par med en tilbageholdt record (barn eller forælder)
        giver 0 familieled;
      - et par med en åben afvigelse (barnet mod forælderen, eller barnet i en afvist klausul) er ikke godkendt (fail-closed);
      - et navnepar (uden klausul) bærer ingen barneklausul og eksporteres ikke i 12a.
    Nøgle `<barn record_key>:<forælder record_key>`; værdi `{klausuler:[{occurrence_key,char_from,char_to,ref}], input_sha256,
    konfidens, kuld}` (ingen id-nøgler: ``occurrence_noegler`` mapper eksportens occurrence_id til occurrence_key). Et par med flere
    klausuler giver én række med alle. Sorteret efter nøglen."""
    res, udledt, holdt, forkert = _port(eksport, placeringer_grundlag, pakke, oevrige_grundlag)
    forkerte_par = {(b, f, k) for b, f, forskel, k in forkert if forskel not in KLAUSUL_AFVIGERE}
    aabne = {(a["record_key"], a["foraelder"]) for a in res["afviger"]}
    aabne_boern = {a["record_key"] for a in res["afviger"] if a["forskel"] in KLAUSUL_AFVIGERE}
    ud = []
    for p in udledt["par"]:
        klausuler = klausul_identitet(p)
        if not klausuler:
            continue
        b, f = p["child"], p["parent"]
        if b in holdt or f in holdt or (b, f) in aabne or b in aabne_boern \
                or (b, f, _kanon(klausuler)) in forkerte_par:
            continue
        rækker = []
        for k in klausuler:
            noegle = occurrence_noegler.get(k.get("occurrence_id"))
            if not noegle:
                raise ParEksportFejl(f"klausulens occurrence_id {k.get('occurrence_id')!r} har ingen occurrence_key")
            rækker.append({"occurrence_key": noegle, "char_from": k["char_from"], "char_to": k["char_to"], "ref": k["ref"]})
        vaerdi = {"klausuler": rækker, "konfidens": p["konfidens"], "kuld": p.get("kuld")}
        vaerdi["input_sha256"] = _kanonisk_sha({"child": b, "parent": f, **vaerdi})
        ud.append({"art": "foraeldre_par", "noegle": f"{b}:{f}", "vaerdi": {k: vaerdi[k] for k in ("klausuler", "input_sha256", "konfidens", "kuld")}})
    return sorted(ud, key=lambda r: r["noegle"])


def foraeldre_navnepar(eksport: dict, placeringer_grundlag: list[dict], pakke: dict, *, oevrige_grundlag=()) -> list[dict]:
    """Navneparrene (B37r): de forældre-barn-par, der kun har et par af S3-navne (ingen børneklausul), som `[{barn, foraelder}]` (record_keys),
    sorteret. Samme udelukkelser som `foraeldre_par_dispositioner`: et par med en tilbageholdt record (barn eller forælder), en åben afvigelse
    eller afgjort `par_forkert` er ikke godkendt og kommer ikke med. De er ingen dispositionsrækker (serveren kender ingen navnepar):
    kæden bruger dem kun til at give familiebyggeren `kun_navnepar` for børn, hvis eneste par er et navnepar (kortet `navnepar`)."""
    res, udledt, holdt, forkert = _port(eksport, placeringer_grundlag, pakke, oevrige_grundlag)
    forkerte_par = {(b, f, k) for b, f, forskel, k in forkert if forskel not in KLAUSUL_AFVIGERE}
    aabne = {(a["record_key"], a["foraelder"]) for a in res["afviger"]}
    med_klausul = {(p["child"], p["parent"]) for p in udledt["par"] if klausul_identitet(p)}
    ud = {(p["child"], p["parent"]) for p in udledt["par"]
          if not klausul_identitet(p) and (p["child"], p["parent"]) not in med_klausul
          and p["child"] not in holdt and p["parent"] not in holdt and (p["child"], p["parent"]) not in aabne
          and (p["child"], p["parent"], None) not in forkerte_par}
    return [{"barn": b, "foraelder": f} for b, f in sorted(ud)]


def _tael(uparret: list[dict]) -> dict:
    ud: dict[str, int] = {}
    for u in uparret:
        ud[u["grund"]] = ud.get(u["grund"], 0) + 1
    return dict(sorted(ud.items()))


# --- Reventlow (5c-1's format) ---------------------------------------------------------------------------------------

def fra_5c1(legacy: dict) -> tuple[list[dict], list[dict]]:
    """5c-1's eksport (fix_150_eksport.sql: rows, parents) som (par, placeringer) til ``krydstjek``."""
    placeringer = [{"record_key": r["record_key"], "slaegt_slug": None, "entry_code": r["linje"],
                    "printed_number": None if r["nr"] is None else str(r["nr"]), "generation_local": r["slaegtled_lokal"],
                    "generation_global": r.get("slaegtled_gennem"), "kuld_label": r.get("kuld")}
                   for r in legacy["rows"]]
    par = [{"child": p["child"], "parent": p["parent"]} for p in legacy["parents"]]
    return par, placeringer


def overlap(gamle: list[dict], nye: dict) -> dict:
    """Parkildens par mod en kendt facitliste ({child, parent}). Kun tal.

    genfundet: nyt par findes i facitlisten; forkert: barnet har et andet gammelt par; nye: barnet står ikke i
    facitlisten; tvetydig: uparret pga. flere match eller flere forældre."""
    gammel_forældre: dict[str, set[str]] = {}
    for p in gamle:
        gammel_forældre.setdefault(p["child"], set()).add(p["parent"])
    genfundet = forkert = ny = 0
    for p in nye["par"]:
        kendte = gammel_forældre.get(p["child"])
        if kendte is None:
            ny += 1
        elif p["parent"] in kendte:
            genfundet += 1
        else:
            forkert += 1
    tvetydig = sum(1 for u in nye["uparret"] if u["grund"] in ("flere_match", "flere_foraeldre"))
    return {"genfundet": genfundet, "forkert": forkert, "tvetydig": tvetydig, "nye": ny, "gamle": len(gamle)}


def afviger_fordeling(afviger: list[dict], placerede) -> dict:
    """Hvor mange afvigere der står blandt de placerede / de uplacerede records (kun tal)."""
    placerede = set(placerede)
    blandt = sum(1 for a in afviger if a["record_key"] in placerede)
    return {"afviger_blandt_placerede": blandt, "afviger_blandt_uplacerede": len(afviger) - blandt}


def afvigersaet_sammenlign(afviger: list[dict], rows: list[dict], placerede) -> dict:
    """Er afvigerne præcis de 5c-1-records, der ikke har en placering? Sammenlignes privat; kun bool og tal ud."""
    uplacerede = {r["record_key"] for r in rows if r.get("record_key") is not None} - set(placerede)
    return {"afvigersaet_lig_uplacerede": {a["record_key"] for a in afviger} == uplacerede,
            "uplacerede": len(uplacerede)}


def _reventlow(args: argparse.Namespace) -> dict:
    legacy = json.loads(Path(args.legacy).read_text(encoding="utf-8"))
    par, pl = fra_5c1(legacy)
    res = krydstjek(par, pl)
    ud = {"placerede": len(pl), "par": len(par), "ok": res["ok"], "afviger": len(res["afviger"]),
          "utestet": len(res["utestet"]), "sprunget": res["sprunget"]}
    if args.placerede:
        placerede = json.loads(Path(args.placerede).read_text(encoding="utf-8"))
        ud["placerede_population"] = len(set(placerede))
        ud.update(afviger_fordeling(res["afviger"], placerede))
        ud.update(afvigersaet_sammenlign(res["afviger"], legacy["rows"], placerede))
    if args.eksport:
        eksport = json.loads(Path(args.eksport).read_text(encoding="utf-8"))
        nye = foraeldre_par.udled_par({"klausuler": eksport.get("klausuler", []),
                                       "s3_navne": eksport.get("s3_navne", []), "placeringer": pl})
        ud["parkilde"] = {**overlap(par, nye), "uparret": _tael(nye["uparret"])}
    return ud


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest="kommando", required=True)
    rev = sub.add_parser("reventlow", help="krydstjek 5c-1's legacy-eksport; kun tal på stdout")
    rev.add_argument("--legacy", required=True, help="fix_150_eksport.sql's JSON")
    rev.add_argument("--placerede", help="JSON-liste af record_keys, der har en placering i databasen (facit for 0 af N)")
    rev.add_argument("--eksport", help="foraeldre_par_eksport.sql's JSON (klausuler og S3-navne) til overlapsmåling")
    args = parser.parse_args(argv)
    print(json.dumps(_reventlow(args), sort_keys=True))
    return 0


if __name__ == "__main__":
    sys.exit(main())
