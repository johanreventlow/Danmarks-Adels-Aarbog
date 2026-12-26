#!/usr/bin/env python3
"""Et lokalt indtastningsark til de poster, der ikke må sendes til en model.

  haandark.py byg  --s1 s1.json --s2 s2.json --kildetekst k.txt --positivliste liste.json --persona-prefix 1948: --ud ark.html
  haandark.py laes …samme fire filer… --svar svar.json --forslagsprofil p.json --restore-identity X
                   --ud-input i.json --ud-manifest m.json --ud-output o.json

`byg` laver én HTML-fil med de udelukkede poster.  Den henter intet og gemmer intet af sig selv; knappen laver en svarfil.
`laes` gør svarene til de samme tre filer som en modelkørsel, så resten af importen behandler dem ens.

Arket viser personer, der kan leve i dag.  Åbn det i Safari — ikke i en browser, en agent kan læse (Claude-appens
browserpanel eller Chrome med Claude-udvidelsen).  Konsollen viser kun antal og koder.
"""
from __future__ import annotations

import argparse
import html
import json
import os
import stat
import sys
from pathlib import Path

import build_claude_manifest as bcm
import evidence_runner
from build_43b_manifest import manifest_sha256, valgregel_binding
from evidence_runner import canonical_clause_set, canonical_record_input, normalize_ws, sha256_text
from private_io import write_private_replace
from reimport_profile import OMSKRIV_STAVEVARIANTER, laes_afvisningsregel
from run_evidence_43b import KOERSLER, VALGREGEL, runner_output_post

MODEL, VERSION = "haandindtastning-v1", "haandark-1.0"
#: Kun det, importen skal bruge om en mulig nulevende (invariant 8).  Køn afgøres på kortet, som for alle andre.
FELTER = (("person.name", "Navn, som bogen skriver det (uden titel)"), ("person.title", "Titel"), ("person.birth", "Fødsel, fx »f. 3 Maj 1910«"),
          ("event.marriage", "Vielse, fx »Gift 4 Maj 1935 m. Eva Digt«"), ("relation.marriage", "Ægtefællens navn"))
_OBJEKT = ("event.", "relation.")

_STIL = """body{font:16px/1.5 Georgia,serif;max-width:46rem;margin:2rem auto;padding:0 1rem;color:#222}
.advarsel{border:2px solid #a33;padding:.6rem 1rem}section{border-top:1px solid #bbb;margin-top:2rem;padding-top:1rem}
blockquote{background:#f6f3ec;margin:0 0 1rem;padding:.8rem 1rem}label{display:block;margin:.6rem 0}
input{font:inherit;width:100%;box-sizing:border-box;padding:.3rem}input.fejl{border:2px solid #a33}
button{font:inherit;padding:.5rem 1.2rem;margin:2rem 0}#status{color:#a33}"""
_SCRIPT = """const ren=s=>s.normalize('NFC').replace(/\\s+/g,' ').trim();
const poster=[...document.querySelectorAll('section')];
const tjek=()=>{let fejl=0;for(const p of poster){const t=ren(p.querySelector('blockquote').textContent);
for(const f of p.querySelectorAll('input')){const v=ren(f.value);const ok=v?t.includes(v):f.name!=='person.name';
f.classList.toggle('fejl',!ok);if(!ok)fejl++}}return fejl};
document.addEventListener('input',tjek);
document.querySelector('button').addEventListener('click',()=>{const n=tjek();const s=document.querySelector('#status');
if(n){s.textContent=n+' felter mangler eller står ikke ordret i teksten.';return}
const svar={};for(const p of poster){svar[p.dataset.noegle]={};for(const f of p.querySelectorAll('input'))
if(ren(f.value))svar[p.dataset.noegle][f.name]=ren(f.value)}
const a=document.createElement('a');a.download='haandark-svar.json';a.href=URL.createObjectURL(new Blob([JSON.stringify(
{schema_version:'haand-svar-1.0',ark_sha256:document.body.dataset.ark,svar})],{type:'application/json'}));a.click();
s.textContent='Svarfilen er gemt i Overførsler. Flyt den til bogens private mappe.'});tjek();"""


class HaandFejl(ValueError):
    """Beskeden er kun en kode."""


def ark_sha256(runner_input: dict) -> str:
    """Binder svarene til det, mennesket så: postnøgler, tekst og felter.  Kildens og personernes id er ikke med, for arket kan være
    udfyldt, før kilden er oprettet i databasen.  Det rigtige input er bundet i manifestet, og hvert svar prøves igen mod klausulerne."""
    tekster = {k: r["post_verbatim_text"] for k, r in runner_input["records"].items()}
    return sha256_text(json.dumps([VERSION, [p for p, _ in FELTER], tekster], ensure_ascii=False, sort_keys=True))


def byg_ark(runner_input: dict) -> str:
    dele = []
    for noegle, rec in runner_input["records"].items():
        felter = "".join(f'<label>{html.escape(navn)}<input name="{p}" autocomplete="off"></label>' for p, navn in FELTER)
        dele.append(f'<section data-noegle="{html.escape(noegle)}"><h2>{html.escape(noegle)}</h2>'
                    f'<blockquote>{html.escape(rec["post_verbatim_text"])}</blockquote>{felter}</section>')
    return ('<!doctype html><html lang="da"><head><meta charset="utf-8"><title>Indtastning</title>'
            "<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'\">"
            f'<style>{_STIL}</style></head><body data-ark="{ark_sha256(runner_input)}"><h1>Poster, der ikke må sendes til en model</h1>'
            '<p class="advarsel">Arket viser personer, der kan leve i dag. Åbn det i Safari, ikke i Claude-appens browser eller i Chrome med '
            "Claude-udvidelsen. Skriv kun det, der står i teksten, bogstav for bogstav. Tomme felter er i orden, undtagen navnet.</p>"
            f'{"".join(dele)}<button type="button">Gem svarfil</button><p id="status"></p><script>{_SCRIPT}</script></body></html>')


def laes_svarfil(sti: Path) -> dict:
    """Svarfilen, hvis kun ejeren kan læse den.  En browser gemmer den åbent i Overførsler."""
    st = os.lstat(sti)
    if not stat.S_ISREG(st.st_mode) or stat.S_IMODE(st.st_mode) != 0o600:
        raise HaandFejl("HAAND_SVARFIL_IKKE_PRIVAT")
    return json.loads(sti.read_text(encoding="utf-8"))


def _claims(rec: dict, felter: dict) -> list[dict]:
    if not isinstance(felter, dict) or not felter.keys() <= {p for p, _ in FELTER} or not all(isinstance(v, str) for v in felter.values()):
        raise HaandFejl("HAAND_FELT_UKENDT")
    if not normalize_ws(felter.get("person.name", "")):
        raise HaandFejl("HAAND_NAVN_MANGLER")
    ud = []
    for praedikat, _ in FELTER:
        v = normalize_ws(felter.get(praedikat, ""))
        if not v:
            continue
        steder = [k["ordinal"] for k in rec["clauses"] if v in normalize_ws(k["verbatim_text"])]
        if not steder:
            raise HaandFejl("HAAND_VAERDI_IKKE_I_KLAUSUL")
        objekt = praedikat.startswith(_OBJEKT)
        ud.append({"clause_ordinals": steder[:1], "predicate": praedikat, "value": {"raw": v, "normalized": None} if objekt else v,
                   "confidence": 0.5 if "?" in v else 1.0, "source_persona_id": None if objekt else rec["persona_id"]})
    if evidence_runner.partition_record_claims(ud, rec)[1]:
        raise HaandFejl("HAAND_SVAR_UGYLDIGT")
    return ud


def laes_svar(svar: dict, runner_input: dict, *, forslagsprofil: dict, restore_identity: str) -> tuple[dict, dict]:
    """(manifest, output) i modelkørslens form."""
    records, sha = runner_input["records"], bcm.input_sha256(runner_input)
    if svar.get("schema_version") != "haand-svar-1.0" or svar.get("ark_sha256") != ark_sha256(runner_input):
        raise HaandFejl("HAAND_SVAR_FRA_ANDET_ARK")
    if set(svar["svar"]) != set(records):
        raise HaandFejl("HAAND_SVAR_DAEKNING")
    if forslagsprofil["source_id"] != runner_input["source_id"]:
        raise HaandFejl("HAAND_KILDE_AFVIGER")
    tilstand, _ = laes_afvisningsregel(forslagsprofil)
    noegler = sorted(records)
    m = {"schema_version": bcm.SCHEMA, "status": "pending", "leverandoer": "menneske", "source_id": runner_input["source_id"],
         "restore_identity": restore_identity, "records": noegler, "bundter": {bcm.BUNDT: noegler},
         "record_input_sha256": {k: canonical_record_input(records[k]) for k in noegler}, "runner_input_sha256": sha,
         "profile_id": MODEL, "profile_version": "1.0.0", "prompt_sha256": sha256_text(VERSION), "model": MODEL,
         "runner_contract_version": evidence_runner.RUNNER_CONTRACT_VERSION, "adapter_version": VERSION,
         "valgregel": valgregel_binding(VALGREGEL, {"model_id": MODEL, "escalation_model_id": MODEL}, forslagsprofil)}
    m["manifest_sha256"] = manifest_sha256(m)
    taellinger = {"antal_ukendte_praedikater": 0, **({"antal_omskrevne_praedikater": 0} if tilstand == OMSKRIV_STAVEVARIANTER else {})}
    ud = []
    for noegle in noegler:
        rec, claims = records[noegle], _claims(records[noegle], svar["svar"][noegle])
        ident = {"record_input_sha256": canonical_record_input(rec), "clause_set_sha256": canonical_clause_set(rec),
                 "prompt_sha256": m["prompt_sha256"], "profile_id": MODEL, "profile_version": m["profile_version"]}
        svar_sha = {**dict.fromkeys(KOERSLER), "terra-1": sha256_text(json.dumps(claims, ensure_ascii=False, sort_keys=True))}
        ud.append(runner_output_post(rec, ident, {
            "model": MODEL, "valg": "foerste", "svar_sha256": svar_sha, "taellinger": taellinger,
            "udfald": evidence_runner.RecordOutcome(noegle, "green", claims=tuple(claims))}))
    return m, {"valgregel": VALGREGEL, "manifest_sha256": m["manifest_sha256"], "runner_output": ud}


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    under = ap.add_subparsers(dest="handling", required=True)
    for handling, filer in (("byg", ("ud",)), ("laes", ("svar", "forslagsprofil", "ud-input", "ud-manifest", "ud-output"))):
        p = under.add_parser(handling)
        for navn in ("s1", "s2", "kildetekst", "positivliste", *filer):
            p.add_argument(f"--{navn}", type=Path, required=True)
        p.add_argument("--persona-prefix", required=True)
        if handling == "laes":
            p.add_argument("--restore-identity", required=True)
    a = ap.parse_args(argv)
    laes = lambda sti: json.loads(sti.read_text(encoding="utf-8"))  # noqa: E731
    skriv = lambda sti, x: write_private_replace(sti, json.dumps(x, ensure_ascii=False, indent=1))  # noqa: E731
    try:
        s1 = laes(a.s1)
        ri = bcm.udskaer(s1, laes(a.s2), a.kildetekst.read_bytes().decode("utf-8"), laes(a.positivliste), source_id=s1["source"]["id"],
                         persona_key_prefix=a.persona_prefix, udelukkede=True)
        if a.handling == "byg":
            write_private_replace(a.ud, byg_ark(ri))
        else:
            m, ud = laes_svar(laes_svarfil(a.svar), ri, forslagsprofil=laes(a.forslagsprofil), restore_identity=a.restore_identity)
            for sti, x in ((a.ud_input, ri), (a.ud_manifest, m), (a.ud_output, ud)):
                skriv(sti, x)
    except (ValueError, KeyError, TypeError, OSError, AttributeError) as fejl:
        kode = bcm.fejlkode(fejl)
        print(kode, file=sys.stderr)
        if kode == "HAAND_SVARFIL_IKKE_PRIVAT":
            print("Flyt filen fra Overførsler til bogens private mappe, og kør: chmod 600 <filen>", file=sys.stderr)
        return 1
    print(json.dumps({"poster": len(ri["records"]), "ark" if a.handling == "byg" else "svar": "skrevet"}))
    return 0


if __name__ == "__main__":
    sys.exit(main())
