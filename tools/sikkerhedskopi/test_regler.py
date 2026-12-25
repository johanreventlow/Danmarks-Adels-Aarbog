"""Tests for regler.py (opdigtede kopier; ingen database og ingen server)."""
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from regler import Kopi, afstem, for_mange_uden_fil, for_stort_fald, fra_kvittering, vaelg_sletning  # noqa: E402

UTC = timezone.utc
NU = datetime(2026, 12, 23, 22, 0, tzinfo=UTC)  # en onsdag


def kopi(dato, god=True):
    """En opdigtet kopi taget kl. 22 UTC; navnet er datoen."""
    tid = datetime.fromisoformat(dato).replace(hour=22, tzinfo=UTC)
    return Kopi(navn=dato, tid=tid, god=god)


def ugenummer(dato):
    return datetime.fromisoformat(dato).strftime("%G-%V")


def uger(navne):
    return {ugenummer(n[:10]) for n in navne}


def seneste_uger(nu, antal):
    return {(nu - timedelta(weeks=i)).strftime("%G-%V") for i in range(antal)}


def seneste_maaneder(nu, antal):
    aar, maaned, ud = nu.year, nu.month, []
    for _ in range(antal):
        ud.append(f"{aar:04d}-{maaned:02d}")
        aar, maaned = (aar, maaned - 1) if maaned > 1 else (aar - 1, 12)
    return ud


def foerste_i_hver_maaned(kopier, nu, antal):
    return {min(k.navn for k in kopier if k.navn.startswith(m)) for m in seneste_maaneder(nu, antal)}


def ugentlige(antal_uger):
    return [kopi((NU - timedelta(weeks=i)).date().isoformat()) for i in range(antal_uger)]


def tilbage_efter(kopier, nu=NU):
    return {k.navn for k in kopier} - vaelg_sletning(kopier, nu)


def test_beholder_uger_og_maaneder():
    aar = ugentlige(53)
    tilbage = tilbage_efter(aar)
    assert len(uger(tilbage) & seneste_uger(NU, 8)) == 8
    assert foerste_i_hver_maaned(aar, NU, 3) <= tilbage
    # og intet derudover
    ugens = {k.navn for k in aar if ugenummer(k.navn) in seneste_uger(NU, 8)}
    assert tilbage == ugens | foerste_i_hver_maaned(aar, NU, 3)


def test_ingen_kopi_bliver_over_90_dage_med_en_kopi_om_ugen():
    # Løftet i #783: et slettet navn er væk fra kopierne efter 90 dage. Der slettes kun lige efter en ny kopi.
    tilbage = []
    for i in range(60):
        nu = NU + timedelta(weeks=i)
        assert all(nu - k.tid <= timedelta(days=90) for k in tilbage)  # lige før ugens sletning
        tilbage.append(Kopi(f"uge{i:02d}", nu, True))
        vaek = vaelg_sletning(tilbage, nu)
        tilbage = [k for k in tilbage if k.navn not in vaek]


def test_travl_uge_skubber_ikke_andre_uger_ud():
    travl = [Kopi(f"2026-11-16-{t:02d}", datetime(2026, 11, 16, t, tzinfo=UTC), True) for t in range(12)]
    andre = [k for k in ugentlige(8) if ugenummer(k.navn) != ugenummer("2026-11-16")]
    tilbage = tilbage_efter(travl + andre)
    assert seneste_uger(NU, 8) <= uger(tilbage)
    assert {n for n in tilbage if n.startswith("2026-11-16")} == {"2026-11-16-11"}  # ugens nyeste


def test_aarsskifte():
    assert len(uger({"2026-12-30", "2027-01-02"})) == 1  # 2026-W53
    kopier = [kopi("2026-12-02"), kopi("2026-12-30"), kopi("2027-01-02")]
    assert vaelg_sletning(kopier, datetime(2027, 2, 10, 12, tzinfo=UTC)) == {"2026-12-30"}


def test_alle_gode_beholdes_i_30_dage():
    # Ellers ville kopien fra lige før en prod-ændring forsvinde ved næste kopi i samme uge.
    foerste = kopi("2026-11-02")  # månedens første
    graense = Kopi("paa-graensen", NU - timedelta(days=30), True)
    over = Kopi("over", NU - timedelta(days=30, seconds=1), True)
    nyere = Kopi("nyere", NU - timedelta(days=28), True)  # samme uge: uden 30-dages-reglen vandt den over grænsen
    samme_dag = [Kopi(f"t{t}", NU - timedelta(hours=t), True) for t in range(5)]
    assert vaelg_sletning([foerste, over, graense, nyere, *samme_dag], NU) == {"over"}


def test_uger_taeller_den_igangvaerende_med():
    # Uge 45 (4/11) er den ottende; uge 44 (28/10) er ikke, og ingen af dem er månedens første.
    kopier = [kopi("2026-10-07"), kopi("2026-10-28"), kopi("2026-11-02"), kopi("2026-11-04"),
              kopi("2026-12-23")]
    assert vaelg_sletning(kopier, NU) == {"2026-10-28"}


def test_faa_kopier_slettes_ikke():
    tre = [kopi("2026-12-09"), kopi("2026-12-16"), kopi("2026-12-23")]
    assert vaelg_sletning(tre, NU) == set()


def test_nyeste_gode_slettes_aldrig():
    gammel_god = Kopi("gammel", NU - timedelta(days=300), True)
    ny_ikke_god = Kopi("ny", NU - timedelta(days=1), False)
    aeldre_ikke_god = Kopi("aeldre", NU - timedelta(days=400), False)
    # Ingen god kopi under 83 dage: intet slettes, heller ikke de gamle.
    assert vaelg_sletning([gammel_god, ny_ikke_god, aeldre_ikke_god], NU) == set()


def test_nyeste_gode_beholdes_selv_om_hverken_uge_eller_maaned_raekker():
    # 19/10 er uden for de 8 uger og ikke månedens første; kun reglen om den nyeste gode redder den.
    kopier = [kopi("2026-10-05"), kopi("2026-10-12"), kopi("2026-10-19")]
    assert vaelg_sletning(kopier, NU) == {"2026-10-12"}


def test_83_dage_gaar_forud_for_maanedens_foerste():
    # 1/10 er 83 dage og 1 time gammel den 23/12 kl. 23; så bliver 8/10 oktobers kopi.
    kopier = [kopi("2026-10-01"), kopi("2026-10-08"), kopi("2026-12-16")]
    assert vaelg_sletning(kopier, datetime(2026, 12, 23, 23, tzinfo=UTC)) == {"2026-10-01"}


def test_ikke_god_kopi_taeller_ikke_som_ugens():
    kopier = [kopi("2026-12-01"), kopi("2026-12-08"), kopi("2026-12-10", god=False), kopi("2026-12-23")]
    assert vaelg_sletning(kopier, NU) == set()


def test_ikke_god_kopi_slettes_foerst_efter_83_dage():
    graense = Kopi("paa-graensen", NU - timedelta(days=83), False)
    over = Kopi("over", NU - timedelta(days=83, seconds=1), False)
    god = kopi("2026-12-23")
    assert vaelg_sletning([graense, over, god], NU) == {"over"}


def test_tom_liste():
    assert vaelg_sletning([], NU) == set()


def kvittering(**aendringer):
    k = {"navn": "daa-kopi-20261223T220000Z.tar.age", "tid": "2026-12-23T22:00:00Z", "bytes": 100, "sha256": "ab" * 32,
         "rimelig": True, "godkendt": False, "format": 1}
    k.update(aendringer)
    return k


def test_god():
    k = fra_kvittering(kvittering(), 100)
    assert k == Kopi("daa-kopi-20261223T220000Z.tar.age", datetime(2026, 12, 23, 22, tzinfo=UTC), True)
    assert not fra_kvittering(kvittering(), 99).god
    assert not fra_kvittering(kvittering(), None).god
    assert fra_kvittering(kvittering(rimelig=False, godkendt=True), 100).god
    assert not fra_kvittering(kvittering(rimelig=False), 100).god


@pytest.mark.parametrize("aendring", [
    {"navn": None}, {"navn": ""}, {"tid": None}, {"tid": "i går"}, {"tid": "2026-12-23T22:00:00"},
    {"tid": "2026-12-23T22:00:00+01:00"}, {"bytes": "100"}, {"bytes": True}, {"rimelig": "false"},
    {"rimelig": 1}, {"godkendt": "false"}, {"godkendt": None}, {"format": 2},
    {"bytes": 0}, {"bytes": -1}, {"sha256": ""}, {"sha256": None}, {"sha256": "a" * 63}, {"sha256": "g" * 64},
    {"sha256": "a" * 64 + "\n"},
])
def test_ugyldig_kvittering_giver_fejl(aendring):
    with pytest.raises(ValueError):
        fra_kvittering(kvittering(**aendring), 100)


@pytest.mark.parametrize("felt", ["navn", "tid", "bytes", "sha256", "rimelig", "godkendt", "format"])
def test_kvittering_uden_felt_giver_fejl(felt):
    k = kvittering()
    del k[felt]
    with pytest.raises(ValueError):
        fra_kvittering(k, 100)


def test_kvittering_der_ikke_er_et_objekt_giver_fejl():
    with pytest.raises(ValueError):
        fra_kvittering([], 100)


def test_fil_der_ikke_findes_i_storage_blokerer_ikke():
    a = afstem([("media", "a", None)], set(), {})
    assert a.mangler_i_storage == 1 and a.godkendt


def test_listet_men_ikke_hentet_blokerer():
    a = afstem([("media", "a", None)], {("media", "a")}, {})
    assert a.ikke_hentet == 1 and not a.godkendt


def test_listet_uden_medie_men_ikke_hentet_blokerer():
    a = afstem([], {("media", "x")}, {})
    assert a.uden_medie == 1 and not a.godkendt


def test_forkert_kontrolsum_blokerer():
    a = afstem([("media", "a", "f" * 64)], {("media", "a")}, {("media", "a"): "0" * 64})
    assert a.forkert_sum == 1 and not a.godkendt


def test_alt_stemmer():
    a = afstem([("media", "a", "A" * 64), ("media", "b", None)], {("media", "a"), ("media", "b")},
               {("media", "a"): "a" * 64, ("media", "b"): "b" * 64})
    assert (a.mangler_i_storage, a.ikke_hentet, a.forkert_sum, a.uden_medie) == (0, 0, 0, 0)
    assert a.godkendt


def test_samme_sti_i_to_boetter_og_to_medier_paa_samme_fil():
    krav = [("media", "a", None), ("media", "a", None), ("andet", "a", None)]
    a = afstem(krav, {("media", "a")}, {("media", "a"): "0" * 64})
    assert a.mangler_i_storage == 1 and a.godkendt


@pytest.mark.parametrize("foer, nu, stop", [
    ((2, 11), (2, 10), False),  # samme antal; andelen steg kun, fordi et andet medie er væk
    ((2, 11), (3, 11), True), ((2, 10), (3, 20), False), ((2, 10), (3, 15), False), ((0, 11), (2, 11), True)])
def test_et_godkendt_antal_uden_fil(foer, nu, stop):
    assert for_mange_uden_fil(*nu, {"medier_uden_fil": foer[0], "klare_medier": foer[1]}) is stop


def test_fald():
    assert for_stort_fald({"person": 1000}, {"person": 900}) == []
    assert for_stort_fald({"person": 1000}, {"person": 899}) == ["person"]
    assert for_stort_fald({"media": 5}, {"media": 0}) == ["media"]


def test_fald_ser_kun_paa_de_fire_tal():
    foer = {"person": 10, "fact": 10, "media": 0, "filer": 10, "change_event": 100}
    nu = {"person": 5, "fact": 12, "media": 0, "filer": 5, "change_event": 1}
    assert for_stort_fald(foer, nu) == ["person", "filer"]


def test_fremtidig_kopi_fortraenger_ikke_de_rigtige():
    # Skævt ur: en kopi dateret efter nu tæller ikke som god og slettes aldrig.
    kopier = [Kopi("i-gaar", NU - timedelta(days=1), True), Kopi("nu", NU, True),
              Kopi("om-to-dage", NU + timedelta(days=2), True)]
    assert vaelg_sletning(kopier, NU) == set()


def test_fremtidig_kopi_et_aar_frem_goer_ikke_de_gamle_overfloedige():
    kopier = [Kopi("gammel", NU - timedelta(days=300), True), Kopi("frem", NU + timedelta(days=365), True),
              Kopi("frem-ikke-god", NU + timedelta(days=365), False)]
    assert vaelg_sletning(kopier, NU) == set()


def test_maaneden_regnes_i_utc():
    # 1/11 00.30 dansk tid er 31/10 i UTC, så kopien er oktobers anden og ikke novembers første.
    natten = Kopi("natten", datetime(2026, 11, 1, 0, 30, tzinfo=timezone(timedelta(hours=1))), True)
    assert vaelg_sletning([kopi("2026-10-05"), natten, kopi("2026-12-23")], NU) == {"natten"}
