"""Hele importkæden for en stamtavle i 1929-årbogens form (fortløbende romertal, alle poster må læses): samme kæde som test-ny-udgave-kaede.py, en anden bog.

Bogen har netop de forhold, som Ahlefeldts stamtavle har, og Bardenfleths ikke har; hvert står ved sin post.  Alle personer er opdigtede, og facit er
skrevet i hånden ud fra bogen.

Brug: som test-ny-udgave-kaede.py."""
from __future__ import annotations

import importlib.util
import re
import sys
import tempfile
from pathlib import Path

_spec = importlib.util.spec_from_file_location("kaede", Path(__file__).with_name("test-ny-udgave-kaede.py"))
K = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(K)
import foraeldre_par  # noqa: E402

T, krav, kt, er = K.T, K.krav, K.kt, K.er

BOG = """#pdfside 20
**Prøveslægten.**
Indledning om slægten, som var oprettet til denne Prøve.
#side 1

#pdfside 21
I.
**Hr. Ole Prøve og hans Efterslægt.**
Første Slægtled.
{sp:Ole Prøve}, f. 1750 † 1810; g. 1780 m. Ane Eksempel, f. 1755 † 1812. — Børn:
Andet Slægtled.
1. {sp:Karen}, f. 1782 † 1840.
2. {sp:Per} til Testgaard, f. 1785 † 1850. Gift 1° 1812 m. Else Fiktiv, f. 1790 † 1820; 2° 1822 m. Ida Opdigtet, f. 1800 † 1870. — Børn: Tredje
Slægtled I.
3. **Ib til Prøvegaard.** f. 1788 † 1860. Efterslægt, **II,** S. 4.
4. {sp:Rud}, f. 1790 † 1855. Gift 1816 m. Lone Skrevet, f. 1795 † 1866. — Brøn: Tredje Slægtled II.
5. {sp:Asger}, f. 1792 † 1861. Gift 1° 1818 m. Signe Digt, f. 1797 † 1819; 2° 1821 m. Tora Baronesse von der Vers, f. 1799 † 1875.
6. {sp:Holger}, f. 1794 † 1864; g. 1° 1820 m. Mette Rim, f. 1798 † 1880; (Ægteskabet opløst 1825); 2° 1830 m. Sofie Prinsesse af Rim, f. 1800 † 1881. — Børn:
Tredje Slægtled IV.
#side 2

#pdfside 22
#hoved Prøveslægten.
Tredje Slægtled
I.
**Per Prøves Børn**
{k:af første Ægteskab med Else Fiktiv:}
1. {sp:Anna}, f. 1814 † 1880; g. 1840 m. Bo Prøve, f. 1818 † 1881 (se II).
{k:af andet Ægteskab med Ida Opdiktet:}
2. {sp:Vagn}, f. 1824 † 1890.
II.
**Rud Prøves Børn af Ægteskabet med Lone Skrevet.**
1. {sp:Finn}, f. 1817 † 1870; g. 1845 m. Tove Kvad, f. 1820 † 1890.
III.
**Asger Prøves Søn.**
{sp:Gorm}, f. 1822 † 1899.
IV.
**Holger Prøves Søn.**
{sp:Nils}, f. 1823 † 1888.
#side 3

#pdfside 23
II.
(S. 2.)
**Linjen Prøvegaard.**
Greve {sp:Ib Prøve} til Prøvegaard, f. 1788 † 1860; g. 1816 m. Eva Stub, f. 1794 † 1859. — Børn:
Andet Slægtled.
1. Greve {sp:Bo Prøve}, f. 1818 † 1881; g. 1840 m. Anna Prøve, f. 1814 † 1880 (se I). — Børn: Tredje Slægtled I.
2. {sp:Kaj}, f. 1820 † 1885; g. 1872 m. Tove Kvad, f. 1820 † 1890.
#side 4

#pdfside 24
#hoved Prøveslægten.
Tredje Slægtled.
I.
**Bo Prøves Børn**
{k:af Ægteskabet med Anna Prøve:}
1. {sp:Ejler}, f. 1845 † 1920; g. 1878 m. Lis Tekst. — Søn: Fjerde Slægtled.
Fjerde Slægtled.
{sp:Jens}, f. 1910.
#side 5
"""
RETTELSER = {"foraeldre": {"I.3.II": "I.2.-.4", "I.3.III": "I.2.-.5"}}

OLE, KAREN, PER, IB_KORT, RUD, ASGER, HOLGER = (f"PX-I.{x}" for x in ("1.0-U", "2.0-1", "2.0-2", "2.0-3", "2.0-4", "2.0-5", "2.0-6"))
ANNA, VAGN, FINN, GORM, NILS = (f"PX-I.3.{x}" for x in ("I-1", "I-2", "II-1", "III-U", "IV-U"))
IB, BO, KAJ, EJLER, JENS = (f"PX-II.{x}" for x in ("1.0-U", "2.0-1", "2.0-2", "3.I-1", "4.0-U"))
POSTER = {OLE, KAREN, PER, IB_KORT, RUD, ASGER, HOLGER, ANNA, VAGN, FINN, GORM, NILS, IB, BO, KAJ, EJLER, JENS}

LIV = {OLE: ("Ole Prøve", "f. 1750", "† 1810"), KAREN: ("Karen", "f. 1782", "† 1840"), PER: ("Per", "f. 1785", "† 1850"), IB_KORT: ("Ib", "f. 1788", "† 1860"),
       RUD: ("Rud", "f. 1790", "† 1855"), ASGER: ("Asger", "f. 1792", "† 1861"), HOLGER: ("Holger", "f. 1794", "† 1864"), ANNA: ("Anna", "f. 1814", "† 1880"),
       VAGN: ("Vagn", "f. 1824", "† 1890"), FINN: ("Finn", "f. 1817", "† 1870"), GORM: ("Gorm", "f. 1822", "† 1899"), NILS: ("Nils", "f. 1823", "† 1888"), IB: ("Ib Prøve", "f. 1788", "† 1860"),
       BO: ("Bo Prøve", "f. 1818", "† 1881"), KAJ: ("Kaj", "f. 1820", "† 1885"), EJLER: ("Ejler", "f. 1845", "† 1920")}
VIELSER = {OLE: [("g. 1780 m. Ane Eksempel", "Ane Eksempel")], PER: [("Gift 1° 1812 m. Else Fiktiv", "Else Fiktiv"), ("2° 1822 m. Ida Opdigtet", "Ida Opdigtet")],
           RUD: [("Gift 1816 m. Lone Skrevet", "Lone Skrevet")], ASGER: [("Gift 1° 1818 m. Signe Digt", "Signe Digt"), ("2° 1821 m. Tora Baronesse von der Vers", "Tora Baronesse von der Vers")],
           HOLGER: [("g. 1° 1820 m. Mette Rim", "Mette Rim"), ("2° 1830 m. Sofie Prinsesse af Rim", "Sofie Prinsesse af Rim")],
           ANNA: [("g. 1840 m. Bo Prøve", "Bo Prøve")], FINN: [("g. 1845 m. Tove Kvad", "Tove Kvad")], IB: [("g. 1816 m. Eva Stub", "Eva Stub")],
           BO: [("g. 1840 m. Anna Prøve", "Anna Prøve")], KAJ: [("g. 1872 m. Tove Kvad", "Tove Kvad")], EJLER: [("g. 1878 m. Lis Tekst", "Lis Tekst")]}
SVAR = {k: [("person.name", n), ("person.birth", f), ("person.death", d)] + [x for v, a in VIELSER.get(k, ()) for x in (("event.marriage", v), ("relation.marriage", a))]
        for k, (n, f, d) in LIV.items()}
SVAR[JENS] = [("person.name", "Jens"), ("person.birth", "f. 1910")]
SVAR[PER].append(("person.estate", "Testgaard"))
SVAR["slaegt-tekst:px"] = [("lineage.introduction", "Indledning om slægten, som var oprettet til denne Prøve.")]

K.BOG, K.LED, K.POSTER, K.LIV, K.SVAR, K.JENS = BOG, [], POSTER, LIV, SVAR, JENS
K.KLASSISK, K.FORMVALG, K.ALLE_POSTER = "daa-1929-klassisk-v1", {"form": "fortloebende", "rettelser": RETTELSER}, "2026-01-01"
K.BOGFIL = {**K.BOGFIL, "klausulprofil": K.KLASSISK, "linjer": [["I", "Hovedlinjen"], ["II", "Linjen Prøvegaard"]], "poster_i_haanden": False}
K.AFVIGER = [FINN, GORM]
K.FAR = "Ejler"



class Import(K.Import):
    def l1a(self, *arg, **kw):
        self.sidste = super().l1a(*arg, **kw)
        return self.sidste

    def erklaer_par(self):
        """Ruds henvisning er trykt forkert (»Brøn«), så hans barn får et erklæret par med henvisningens eget sted som belæg.  Asger har ingen henvisning;
        forælderen kan kun gættes af flokkenes rækkefølge, så Gorm får ingen forældre."""
        tekst = next(op["verbatim_text"] for trin in K.laes(self.fase2 / "kaede.json")["steps"] if trin["klasse"] == "source_evidence"
                     for op in K.laes(self.fase2 / trin["manifest"])["operations"] if op["source_record_key"] == RUD)
        profil = next(p for p in K.laes(self.fase2 / "pakke.json")["profiles"] if p["profile_id"] == "px-placering")
        afviger = {a["record_key"]: a for a in self.sidste["krydstjek"]["afviger"]}
        sted = re.search(r"Brøn: Tredje Slægtled II(?=\.$)", tekst).span()
        felles = {"art": "kort", "profile_id": profil["profile_id"]}
        afg = [{**felles, "noegle": {"record_key": FINN, "klasse": "record_placement", "praedikat": kt.ERKLAERET},
                "input_sha256": kt.erklaering_input_sha256(FINN, RUD, er.sha256_text(tekst)),
                "valg": {"foraelder": RUD, "konfidens": "sikker", "klausuler": [list(sted)]}, "begrundelse": "Henvisningen er trykt forkert."}]
        afg += [{**felles, "noegle": {"record_key": k, "klasse": "record_placement"}, "input_sha256": afviger[k]["input_sha256"], "valg": kt.PLACERING_PAR_FORKERT,
                 "begrundelse": "Bogen siger ikke, hvem forælderen er."} for k in (GORM,)]
        sti = K.skriv(self.m / "krydstjek.json", {"schema_version": T.SCHEMA_VERSION, "import_key": K.NOEGLE, "runner_output": [], "profiles": [profil], "afgoerelser": afg})
        self.par_kald = {"krydstjek_afgoerelser": sti, "krydstjek_afgoerelser_sha": K.fil_sha(sti)}


def uden_navn(k, andre):
    """Vielser, hvis ægtefælle importen ikke kan navngive, afgøres før hovedgodkendelsen, med det rigtige script."""
    m = k.m
    for fil, sql, *v in (("v3-foer.json", "relation_v3_rows.sql", "-v", f"actor={K.AKTOER}", "-v", f"source={k.bog.kilde}"),
                         ("vielser.json", "vielsesnoegler.sql", "-v", f"import_id={k.import_id}")):
        r = T.sh("psql", "-XAtq", "-v", "ON_ERROR_STOP=1", *v, "-f", T.SCRIPTS / sql, db=k.db)
        krav(r.returncode == 0, f"{sql}: {r.stderr[-400:]}")
        (m / fil).write_text(r.stdout, encoding="utf-8")
    r = T.sh(sys.executable, T.SCRIPTS / "vielser_uden_navn.py", "--v3-input", m / "v3-foer.json", "--vielser", m / "vielser.json",
             "--erklaeringer", K.skriv(m / "andre.json", andre), "--ud", m / "erklaeringer.json")
    krav(r.returncode == 0, f"vielser_uden_navn: {r.stderr[-400:]}")
    k.uden_navn = K.json.loads(r.stdout)["vielser_uden_navn"]
    return k.uden_navn


def rygrad(k):
    k.runder = []
    K.bv.laes_udelukkede = K.functools.partial(K.bv.laes_udelukkede, leverandoerfil=k.m / "leverandoerer.json")
    k.pak(tom=True)
    r = k.koer(stop_foer="godkendelse")
    print("gate A", r["status"], [(c["persona_key"], c.get("valg")) for c in r.get("aabne_kort", [])])
    n = uden_navn(k, [{"praedikat": "samme_person", "record_key": IB_KORT, "valg": f"post:{IB}", "begrundelse": "Bogens henvisning (S. 4)."}])
    krav(n == 1, f"kun Holgers anden vielse har et navn, importen ikke kan bruge; scriptet fandt {n}")
    k.ark(1)
    for runde in range(2, 12):
        r = k.koer()
        print(runde, r["status"], r.get("stoppet_ved"), r.get("fejl", "")[:300])
        if r["status"].startswith("venter_paa_") and r.get("aabne_kort"):
            k.ark(runde)
        elif "KAEDE_RELATIONSPERSONA_MANGLER" in r.get("fejl", ""):
            k.udtraek()
        else:
            break
    krav(r["status"] == "faerdig" and r["trin"][-1]["status"] == "skrevet", f"rygraden: {K.json.dumps(r, ensure_ascii=False)[-900:]}")
    T.ok("importen er skrevet")


#: Redaktørens svar: (kortets art, postens nøgle uden præfiks og ægtefællens sted) -> valg.  Alt andet skal kæden selv afgøre.
SVARENE = {("identitet", IB_KORT): "ny_person", ("identitet", IB): "ny_person", ("doedsgrundlag", JENS): "kan_leve", ("hovedpost", "slaegt-tekst:px"): "ikke_oprettet",
           # Tove Kvad står i to poster uden selv at have en: to personer, til de samles i Redaktionen.
           ("identitet", FINN + "#"): "ny_person", ("identitet", KAJ + "#"): "ny_person",
           # Anna og Bo har hver sin post.  Børnene står hos Bo, så hans post bærer ægteskabet.
           ("identitet", BO + "#"): f"klynge:px:{ANNA}", ("identitet", ANNA + "#"): "opret_ikke"}


def vaelg(q):
    n = q["noegle"]
    post = re.sub("#.*", "#", str(n.get("persona_key", n.get("record_key"))).removeprefix(K.PREFIX))
    svar = SVARENE.get((q["art"], post))
    if svar not in [v["valg"] for v in q["valg"] if not v.get("spaerret")]:
        krav(False, "ukendt kort: " + " ".join(map(str, (q["art"], K.json.dumps(n, ensure_ascii=False), [(v["valg"], bool(v.get("spaerret"))) for v in q["valg"]], K.json.dumps({x: q[x] for x in q if x not in ("valg", "noegle")}, ensure_ascii=False)[:500]))))
    return svar


K.Import, K.vaelg = Import, vaelg


#: Uden de to poster, der peger på hinanden: Anna og Bo findes én gang hver.  Asgers anden hustru oprettes
#: uden titlen midt i navnet; Holgers har et fyrstenavn, som reglen ikke deler, og oprettes ikke; Tove Kvad er to.
#: Kun fødselsåret: se den anden kæde.  Sofie Prinsesse af Rim har en fyrstetitel og oprettes ikke; Tove Kvad er gift to gange og oprettes begge gange.
AEGTEFAELLERS_AAR = [("Ane Eksempel", "1755", None), ("Else Fiktiv", "1790", None), ("Ida Opdigtet", "1800", None), ("Lone Skrevet", "1795", None), ("Signe Digt", "1797", None),
                     ("Tora von der Vers", "1799", None), ("Mette Rim", "1798", None), ("Tove Kvad", "1820", None), ("Eva Stub", "1794", None), ("Tove Kvad", "1820", None), ("Lis Tekst", None, None)]
AEGTEFAELLER = ["Ane Eksempel", "Else Fiktiv", "Ida Opdigtet", "Lone Skrevet", "Signe Digt", "Tora von der Vers", "Mette Rim", "Eva Stub", "Tove Kvad", "Tove Kvad", "Lis Tekst"]
#: ([forældre], [børn]).  Vagns mor mangler, fordi bogen staver hendes navn på to måder; Gorms forældre siger bogen ikke.
#: Bogen siger heller ikke, hvem af Holgers to hustruer der er mor til Nils; den ene kan ikke oprettes, og så må den anden ikke blive det i stedet.
FAMILIER = [(["Ane Eksempel", OLE], [KAREN, PER, IB_KORT, RUD, ASGER, HOLGER]), (["Else Fiktiv", PER], [ANNA]), (["Ida Opdigtet", PER], []), ([PER], [VAGN]),
            (["Lone Skrevet", RUD], [FINN]), (["Signe Digt", ASGER], []), (["Tora von der Vers", ASGER], []), (["Mette Rim", HOLGER], []), ([HOLGER], [NILS]), (["Tove Kvad", FINN], []),
            (["Eva Stub", IB], [BO, KAJ]), ([ANNA, BO], [EJLER]), (["Tove Kvad", KAJ], []), (["Lis Tekst", EJLER], [JENS])]
#: post: (linje, bogens nummer, slægtled)
PLACERINGER = {OLE: ["I", None, 1], KAREN: ["I", "1", 2], PER: ["I", "2", 2], IB_KORT: ["I", "3", 2], RUD: ["I", "4", 2], ASGER: ["I", "5", 2], HOLGER: ["I", "6", 2],
               ANNA: ["I", "1", 3], VAGN: ["I", "2", 3], FINN: ["I", "1", 3], GORM: ["I", None, 3], NILS: ["I", None, 3],
               IB: ["II", None, 1], BO: ["II", "1", 2], KAJ: ["II", "2", 2], EJLER: ["II", "1", 3], JENS: ["II", None, 4]}


def facit(k):
    f = K.json.loads(K.psql(k.db, K.FACIT))
    aar, ventet_aar = K.aarstal(f, AEGTEFAELLERS_AAR, {IB_KORT})
    fejl = [f"{navn}: fundet, ikke ventet {[x for x in fundet if x not in ventet]}; ventet, ikke fundet {[x for x in ventet if x not in fundet]}; antal {len(fundet)}/{len(ventet)}"
            for navn, fundet, ventet in (("personer", sorted(f["personer"]), sorted([*POSTER, *AEGTEFAELLER])), ("levende", f["levende"] or [], [JENS]),
                                         ("familier", sorted(f["familier"]), sorted([sorted(a), sorted(b)] for a, b in FAMILIER)), ("usikre børn", f["usikre_boern"] or [], []),
                                         ("placeringer", sorted(map(list, f["placeringer"].items())), sorted(map(list, PLACERINGER.items()))),
                                         ("forbindelser", f["samme"] or [], [[IB_KORT, IB]]), ("årstal", aar, ventet_aar)) if fundet != ventet]
    krav(not fejl, "facit\n" + "\n".join(fejl))
    T.ok(f"facit: {len(POSTER) + len(AEGTEFAELLER)} personer, {len(FAMILIER)} familier, {len(PLACERINGER)} placeringer og én forbindelse")


def main() -> None:
    skabelon, praefiks = sys.argv[1:3]
    T.miljoe()
    T.os.environ["DAA_REIMPORT_ACTOR_ID"] = K.AKTOER
    baser = T.Baser(praefiks)
    with tempfile.TemporaryDirectory() as t:
        try:
            db = baser.kopi(skabelon, "l1a")
            K.psql(db, K.ROD / "tests/sql/import-kontrol/e2e-bootstrap.sql")
            m = Path(t).resolve() / "px"
            m.mkdir(mode=0o700)
            k = K.l1a(db, m)
            k.baser = baser
            rygrad(k)
            facit(k)
            K.aktivering(k)
        finally:
            baser.ryd()


if __name__ == "__main__":
    main()
