#!/usr/bin/env python3
"""Kandidatgatens led i afgørelsespakken (trin 7b L1b, Task 5).

``import-gate`` (packages/identity-candidates, ``cli.ts import-gate``) klynger en imports personas og giver pr. klynge et
udfald: ``ny_person``, ``samme_klynge`` eller ``kort``. Dette modul lægger udfaldene i afgørelsespakken og afgør, om
kæden må fortsætte:

* Hver persona får én ``runner_output``-post med klassen ``identity_rule`` og nøglen ``persona_key`` (id-fri, B23).
  ``forslag`` rummer udfaldet, klyngen (``klynge_id`` = sha256 af de sorterede persona_key'er), medlemmerne og
  kandidaterne. ``input_sha256`` binder posten til gate-filens ``input_sha256``, tærsklerne, klyngen og kandidaterne, så
  en ændret eksport eller tærskel gør en gammel afgørelse forældet.
* Et ``kort`` er åbent, indtil pakken har en ``afgoerelse`` (art ``kort``, samme nøgle, samme ``input_sha256``, valg i
  ``VALG``). Et åbent kort stopper kæden med status ``venter_paa_identitet`` (exit 6), på samme måde som
  ``venter_paa_krydstjek`` (exit 5) stopper den i ``run_import_chain.py``.

Klassen ``identity_rule`` står i ``afgoerelsespakke.KLASSER_MED_AFGOERELSE`` (Task 20b); ``run_import_chain.EXIT`` tager
``venter_paa_identitet`` med kædens L1b-trin (Task 20e). Indtil da står exitkoden her (``EXIT_IDENTITET``); ingen eksisterende
kode ændres. Hvilken prod-person eller egen person et ``kort_samme``/``klynge``-valg binder til, hører til Task 8's
afgørelsesrække (B2/B23); her er valget kun ``valg``.

Tillægstrinnet (led B) og dødskortets »nej«: valget ``opret_ikke`` på samme kort tager posten ud, så den hverken oprettes eller
bindes. Det kan også træffes for en persona, gaten selv har afgjort (kortets nøgle og ``input_sha256`` er de samme), og et
``opret_ikke`` med en forældet sha åbner kortet igen i stedet for at blive ignoreret. ``gyldige_valg`` er listen, kortet viser.

Registreringen af prod-kandidater (``red_record_identity_candidates``, egen transaktion uden for importbatchen) ligger
ikke her; gate-filens ``registrering`` er allerede i den formats Candidate pr. persona, og kæden kalder databasen (Task 20).
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path
from typing import Any

HER = Path(__file__).resolve().parent
sys.path.insert(0, str(HER))
sys.path.insert(0, str(HER.parents[3] / "tools" / "afgoerelsespakke"))

import afgoerelsespakke as ap  # noqa: E402
from private_io import PrivateIOError, write_private_replace  # noqa: E402

GATE_KLASSE = "identity_rule"
MODEL = "import-gate-v1"
#: Valget, der tager en post ud: den hverken oprettes eller bindes (også ud af en klynge, gaten selv har dannet).
OPRET_IKKE = "opret_ikke"
#: Menneskets valg på et kort (Task 8's grundlag: klynge, kort_samme, ny_person; og opret_ikke, som ikke giver en identitetsrække).
VALG = ("ny_person", "kort_samme", "klynge", OPRET_IKKE)
#: `kort_samme:<person_id>` (delplan §8, V2): kort_samme med flere prod-kandidater bærer prod-personens id, som skal stå i gatens
#: `prod_kandidater`. Listen indgår i kortets input_sha256, så en ændret kandidatliste gør valget forældet. Uden id kræver kort_samme præcis
#: én kandidat (manifestbyggeren, og her: `valg_gyldigt` regner det ellers ikke for et valg, der lukker kortet).
KORT_SAMME_PERSON_RE = re.compile(r"kort_samme:(-?[1-9][0-9]{0,15})")
#: `klynge:<persona_key>` (kun led B): ægtefællen er samme person som den af importens egne personer, hovedposten hører til. Uden nøgle
#: kræver klynge i led B præcis én egen kandidat.
KLYNGE_POST_RE = re.compile(r"klynge:(.+)")
#: `samme_person:<person_id>` (kun led A, og kun når profilen har valgt en ældre udgaves regler): posten bliver sin egen person og forbindes med
#: prod-kandidaten (samme_som). Gaten kender ikke profilen; byggeren afviser svaret uden valget, og kun arket viser det.
SAMME_PERSON_RE = re.compile(r"samme_person:(-?[1-9][0-9]{0,15})")
UDFALD = ("ny_person", "kort", "samme_klynge")
STATUS_VENTER = "venter_paa_identitet"
STATUS_KLAR = "identitet_klar"
EXIT_IDENTITET = 6
KORT_ART = "kort"


class GateFejl(Exception):
    """Fejl i gate-filen eller pakkens forhold til den; koden står i `kode` og forrest i beskeden."""

    def __init__(self, kode: str, besked: str = ""):
        self.kode = kode
        super().__init__(f"{kode}: {besked}" if besked else kode)


def _krav(betingelse: bool, kode: str, besked: str = "") -> None:
    if not betingelse:
        raise GateFejl(kode, besked)


def kort_samme_person(valg: Any) -> "int | None":
    """Prod-personens id i `kort_samme:<person_id>`, ellers None (også for det id-løse `kort_samme`)."""
    m = KORT_SAMME_PERSON_RE.fullmatch(valg) if isinstance(valg, str) else None
    return int(m.group(1)) if m else None


def samme_person(valg: Any) -> "int | None":
    """Prod-personens id i `samme_person:<person_id>`, ellers None."""
    m = SAMME_PERSON_RE.fullmatch(valg) if isinstance(valg, str) else None
    return int(m.group(1)) if m else None


def klynge_post(valg: Any) -> "str | None":
    """Hovedpostens persona_key i `klynge:<persona_key>` (led B), ellers None (også for det nøgleløse `klynge`)."""
    m = KLYNGE_POST_RE.fullmatch(valg) if isinstance(valg, str) else None
    return m.group(1) if m else None


def valg_gyldigt(valg: Any, klynge: "dict | None" = None, led: str = "A") -> bool:
    """Et gyldigt identitetsvalg. Med `klynge` skal valget kunne bygges: `kort_samme:<person_id>` peger på en prod-kandidat, og
    `kort_samme` uden id kræver præcis én prod-kandidat (M5: ellers ville kortet blive regnet for lukket, og byggeren stoppe). I led B
    peger `klynge` på en af importens egne kandidater på samme måde (`klynge:<persona_key>`, uden nøgle præcis én)."""
    if valg in ("ny_person", OPRET_IKKE):
        return True
    if valg == "klynge":
        return klynge is None or led == "A" or len(klynge["egne_kandidater"]) == 1
    if valg == "kort_samme":
        return klynge is None or len(klynge["prod_kandidater"]) == 1
    post = klynge_post(valg)
    if post is not None:
        return klynge is None or (led == "B" and any(post in c["persona_keys"] for c in klynge["egne_kandidater"]))
    person = kort_samme_person(valg)
    if person is None and led == "A":
        person = samme_person(valg)
    return person is not None and (klynge is None or any(c["person_id"] == person for c in klynge["prod_kandidater"]))


def gatens_valg(klynge: dict, led: str) -> "str | None":
    """Det valg, gaten selv har truffet for klyngens medlemmer; None, når et menneske skal vælge. En klynge af ægtefæller uden en hovedpost
    (led B, `ny_person` med flere medlemmer) kan tillægsgodkendelsen ikke udtrykke (oprettelsesposten skal være en hovedpost), så den bliver
    et kort pr. medlem i stedet for flere personer, ingen har valgt."""
    if klynge["udfald"] == "samme_klynge":
        return "klynge"
    if klynge["udfald"] == "ny_person":
        if len(klynge["medlemmer"]) == 1:
            return "ny_person"
        return "klynge" if led == "A" else None
    return None


def gyldige_valg(klynge: dict, led: str) -> list[str]:
    """De valg, der lukker kortet for et medlem af klyngen, i den form afgørelsens `valg` skal have. For en persona, gaten har afgjort, er
    det gatens eget udfald og `opret_ikke`."""
    egen = gatens_valg(klynge, led)
    if egen is not None:
        return [egen, OPRET_IKKE]
    valg = ["ny_person"]
    prod, egne = klynge["prod_kandidater"], klynge["egne_kandidater"]
    if klynge["udfald"] == "kort":
        valg += ["kort_samme"] if len(prod) == 1 else [f"kort_samme:{c['person_id']}" for c in prod]
        if led == "A":
            valg += ["klynge"] if len(klynge["medlemmer"]) > 1 else []
        else:
            valg += ["klynge"] if len(egne) == 1 else [f"klynge:{c['persona_keys'][0]}" for c in egne]
    return [*valg, OPRET_IKKE]


def afgjort_valg(gate: dict, pakke: dict, persona_key: str, klynge: dict) -> "str | None":
    """Det gældende identitetsvalg for en persona: pakkens afgørelse (art kort, samme nøgle og input_sha256, et valg der kan bygges), ellers
    gatens eget; None betyder et åbent kort. En afgørelse med forældet sha lukker aldrig et kort, og den åbner kortet for en persona, gaten ellers
    selv ville afgøre, uanset valget: redaktørens svar må ikke stille blive erstattet af gatens, fordi klyngen eller kandidaterne har ændret sig."""
    led, sha = gate["led"], persona_input_sha256(gate, klynge)
    egne = [a for a in pakke["afgoerelser"] if a.get("art") == KORT_ART and a.get("noegle") == persona_noegle(persona_key)]
    aktuelle = [a.get("valg") for a in egne if a.get("input_sha256") == sha]
    gatens = gatens_valg(klynge, led)
    for v in aktuelle:
        if (valg_gyldigt(v, klynge, led) if klynge["udfald"] == "kort" else v in gyldige_valg(klynge, led)):
            return v
    return None if egne else gatens


def persona_noegle(persona_key: str) -> dict:
    return {"persona_key": persona_key, "klasse": GATE_KLASSE}


def persona_input_sha256(gate: dict, klynge: dict) -> str:
    """Input-sha for en persona i klyngen. Binder LOKALT (I3): klyngens ``kort_hash`` (medlemmernes og kandidaternes frames og
    scores, tærskler, led, gate-version, udfald) og prod-kandidaternes liste (rangen i `kort_samme:<rang>`), ikke eksportens globale hash; en urelateret ændring i basen gør derfor ikke
    afgørelser forældede."""
    grundlag = {"gate_version": gate["gate_version"], "led": gate["led"], "cfg": gate["cfg"],
                "kort_hash": klynge["kort_hash"], "klynge_id": klynge["klynge_id"], "medlemmer": klynge["medlemmer"],
                "udfald": klynge["udfald"], "prod_kandidater": klynge["prod_kandidater"]}
    return ap.input_sha256(KORT_ART, grundlag)


def _personer(gate: dict) -> list[tuple[str, dict]]:
    """(persona_key, klynge) for hver persona i gate-filen; en persona i to klynger afvises."""
    _krav(isinstance(gate, dict) and isinstance(gate.get("klynger"), list) and isinstance(gate.get("cfg"), dict)
          and gate.get("led") in ("A", "B") and isinstance(gate.get("gate_version"), str)
          , "GATE_UGYLDIG", "gate-filen mangler led, cfg, klynger eller gate_version")
    ud: list[tuple[str, dict]] = []
    set_: set[str] = set()
    for k in gate["klynger"]:
        _krav(isinstance(k, dict) and k.get("udfald") in UDFALD and isinstance(k.get("klynge_id"), str)
              and isinstance(k.get("medlemmer"), list) and k["medlemmer"]
              and isinstance(k.get("prod_kandidater"), list) and isinstance(k.get("egne_kandidater"), list)
              and isinstance(k.get("kort_hash"), str) and k["kort_hash"],
              "GATE_UGYLDIG", "klynge uden udfald, klynge_id, medlemmer, kandidater eller kort_hash")
        for m in k["medlemmer"]:
            _krav(isinstance(m, str) and m, "GATE_UGYLDIG", "persona_key skal være tekst")
            _krav(m not in set_, "GATE_UGYLDIG", f"persona_key i flere klynger: {m}")
            set_.add(m)
            ud.append((m, k))
    return ud


alle_personer = _personer  # offentlig adgang for manifestbyggeren


def _post(gate: dict, persona_key: str, klynge: dict) -> dict:
    return {"noegle": persona_noegle(persona_key), "model": MODEL, "input_sha256": persona_input_sha256(gate, klynge),
            "forslag": {"led": gate["led"], "udfald": klynge["udfald"], "klynge_id": klynge["klynge_id"],
                        "medlemmer": klynge["medlemmer"], "prod_kandidater": klynge["prod_kandidater"],
                        "egne_kandidater": klynge["egne_kandidater"], "aarsag": klynge.get("aarsag", [])}}


def _sortnoegle(post: dict) -> str:
    return ap.afgoerelse_noegle_tekst(KORT_ART, post["noegle"])


def gate_til_pakke(gate: dict, pakke: dict) -> dict:
    """En ny pakke med gatens udfald som ``runner_output``-poster (klasse ``identity_rule``, nøgle ``persona_key``).
    Poster for samme nøgle erstattes (genkørsel giver ingen dubletter); resten af pakken er urørt og input muteres ikke."""
    personer = _personer(gate)
    nye = {_sortnoegle(p): p for p in (_post(gate, m, k) for m, k in personer)}
    behold = [r for r in pakke["runner_output"] if _sortnoegle(r) not in nye]
    ud = {**pakke, "runner_output": sorted([*behold, *nye.values()], key=_sortnoegle)}
    return json.loads(json.dumps(ud))   # dyb kopi: aldrig delte lister med kalderens pakke


def aabne_kort(gate: dict, pakke: dict) -> list[dict]:
    """De kort (udfald ``kort``, og de poster gaten ikke selv kan afgøre, se ``afgjort_valg``), som pakken ikke har en gyldig afgørelse for,
    med de valg der lukker dem (``valg``). Pakken skal bære gatens poster uændret
    (``GATE_PAKKE_AFVIGER``): en ændret eksport, tærskel eller klynge gør posten og dermed afgørelserne forældede."""
    poster = {_sortnoegle(r): r for r in pakke["runner_output"]}
    aabne: list[dict] = []
    for m, k in sorted(_personer(gate), key=lambda x: x[0]):
        forventet = _post(gate, m, k)
        post = poster.get(_sortnoegle(forventet))
        _krav(post is not None and post.get("input_sha256") == forventet["input_sha256"]
              and post.get("forslag") == forventet["forslag"], "GATE_PAKKE_AFVIGER",
              f"pakken bærer ikke gatens post for {m}")
        # I5: kun en afgørelse med art kort, gyldigt valg og SAMME nøgle og sha som kortets nuværende lukker det; en
        # forældet afgørelse lukker aldrig, uanset hvilke andre rækker nøglen har.
        if afgjort_valg(gate, pakke, m, k) is None:
            # M2/V2: kortet bærer det, afgørelsen skal binde (input_sha256), kandidaterne med deres 1-baserede rang som serveren, og valgene.
            aarsag = list(k.get("aarsag", []))
            if k["udfald"] != "kort":
                aarsag.append("aegtefaelleklynge_uden_hovedpost" if gatens_valg(k, gate["led"]) is None else "afgoerelse_foraeldet")
            aabne.append({"persona_key": m, "klynge_id": k["klynge_id"], "aarsag": aarsag,
                          "input_sha256": forventet["input_sha256"], "valg": gyldige_valg(k, gate["led"]),
                          "prod_kandidater": [{"rang": i + 1, "person_id": c["person_id"], "score": c["score"]}
                                              for i, c in enumerate(k["prod_kandidater"])],
                          **({"egne_kandidater": [{"persona_keys": c["persona_keys"], "score": c["score"]} for c in k["egne_kandidater"]]}
                             if gate["led"] == "B" else {})})
    return aabne


def identitet_status(gate: dict, pakke: dict) -> dict:
    """{"status": "venter_paa_identitet" | "identitet_klar", "aabne_kort": [...]}. Åbne kort stopper kæden."""
    aabne = aabne_kort(gate, pakke)
    return {"status": STATUS_VENTER if aabne else STATUS_KLAR, "aabne_kort": aabne}


def main(argv: "list[str] | None" = None) -> int:
    parser = argparse.ArgumentParser(description="Læg kandidatgatens udfald i afgørelsespakken og meld, om kort står åbne.")
    parser.add_argument("--gate", required=True, type=Path, help="JSON fra `import-gate`")
    parser.add_argument("--pakke", required=True, type=Path, help="afgørelsespakken (JSON)")
    parser.add_argument("--out", type=Path, help="skriv den opdaterede pakke hertil (privat, atomisk)")
    args = parser.parse_args(argv)
    try:
        gate = json.loads(args.gate.read_text(encoding="utf-8"))
        pakke = json.loads(args.pakke.read_text(encoding="utf-8"))
        ny = gate_til_pakke(gate, pakke)
        status: Any = identitet_status(gate, ny)   # afgørelser i pakken bevares (gate_til_pakke rører dem ikke)
        if args.out:
            write_private_replace(args.out, json.dumps(ny, ensure_ascii=False, indent=2, sort_keys=True) + "\n")
    except (GateFejl, OSError, ValueError, KeyError, PrivateIOError) as fejl:
        print(json.dumps({"status": "afvist", "fejl": str(fejl)}, ensure_ascii=False, indent=2), file=sys.stderr)
        return 2
    print(json.dumps(status, ensure_ascii=False, indent=2))
    return EXIT_IDENTITET if status["status"] == STATUS_VENTER else 0


if __name__ == "__main__":
    sys.exit(main())
