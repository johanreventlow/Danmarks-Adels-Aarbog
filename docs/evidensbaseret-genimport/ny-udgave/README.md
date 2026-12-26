# Databaseudkast til ældre udgaver

Udkast til de databaseændringer, som import af en ældre, klassisk opstillet stamtavle kræver
(spec: `docs/superpowers/specs/2026-12-24-ny-udgave-bardenfleth-design.md`, plan B samme dato).

**Intet her er indført.** Udkastet køres kun i en engangsklynge, som prøveprogrammet selv opretter og sletter:

```bash
python3 tools/ny-udgave/proev_udkast.py
```

Med `--fuld` køres også CI's importtests, `db-verify.sql`, udvælgerne og hele kæden gennem driveren, både før og efter udkastet
(kræver npm og R). `--pinliste` skriver tabellen nedenfor.

- `udkast-klassisk.sql`: ændringerne. En bestående funktion rettes kun, hvis den gamle tekst findes præcis én gang.
- `tools/ny-udgave/opret-kilde.sql`: opretter en ny udgave som selvstændig kilde.
- `tools/ny-udgave/opret-relationsprofil.sql`: siger, hvordan kildens ægteskaber læses (efter kilderækken og databaseændringerne).
- `tools/ny-udgave/foelger-med.json`: de linjer i `db-rls.sql`, `db-migrations.sql`, `db-verify.sql` og tests, der skal følge med ved indførelsen.
  Uden linjerne i `db-rls.sql` mister redaktøren adgangen til den nye skriver, næste gang filen køres.
- `tools/ny-udgave/lav-kopi.zsh`: laver den lokale kopi af den nyeste sikkerhedskopi. Kun projektejeren kører den; den forbinder ikke til prod og viser kun antal.
- `tools/ny-udgave/proeveimport.py`: kører hele importen af en bog i en **lokal kopi** af databasen. Den kan ikke pege på prod. Den kontrollerer først pinlisten nedenfor og udkastets nye funktioner,
  lægger udkastet i kopien og stopper, når et menneske skal svare; samme kommando fortsætter. Den bygger på 7b's `importstart.py`, som ikke er ændret.
  `opret-import.sql` registrerer profilerne og opretter importen.
- `tools/ny-udgave/udelukkede-navne.sql` og `udelukkede-synlighed.sql`: persondatatjekkene før og efter aktivering (spec afsnit 7). De viser kun antal og navne på tabeller og funktioner.
  Synlighedstjekket finder selv tabellerne i kataloget og stopper, hvis der er kommet en ny læserfunktion til. Navnetjekkets `skal_ses` er tekster, hvor
  fornavnet også er personens eget; dem skal et menneske se på.
- `tests/sql/test-ny-udgave-proeveimport.py`: samme bog gennem `proeveimport.py`, med stop og genoptagelse. Køres med `--fuld`.
- `tests/sql/test-ny-udgave-kaede.py`: en opdigtet bog fra korrekturlæst tekst til skrevet import gennem den rigtige driver, derefter
  aktivering, skjul og fortrydelse. Køres med `--fuld`.
- `tests/sql/test-ny-udgave-kaede-1929.py`: samme kæde med en bog i 1929-årbogens form (fortløbende romertal, alle poster må læses, en vielse uden læsbart navn).
- `tests/sql/test-ny-udgave-klassisk.sql`: egne tests med opdigtede data. Uden de nye profilvalg skal alt være uændret.

## Pinliste

Bestående funktioner, som udkastet ændrer. Ved indførelsen skal deres md5 skiftes i `db-verify.sql` og i de tests, der pinner dem.

| Funktion | Før | Efter |
|---|---|---|
| `private.check_import_regel(uuid,bigint,integer,text,jsonb)` | `fe181d22617cf67c9cc5521dfeec1573` | `dc7c309b043d9fe65b2617631399e154` |
| `private.creation_import_capture()` | `a75f44ecfcb5aa4d7a2238474596e4bd` | `64f68dfe5039906ce45656e7bf130bd9` |
| `private.creation_import_tabelklasse()` | `a216bf13ab6125ee1c4c9fcbf82bb0bb` | `570523429cb37d0edf2a47318b2c3fea` |
| `private.family_create_payload_ok(text,jsonb,bigint)` | `e19816713488ae8e9b5053846b48eb8d` | `0812dc87783290361ecbfe6fcbfcaebe` |
| `private.foraeldre_par_vaerdi_ok(jsonb)` | `3f13d57da839c8084258b837c4b4b3f5` | `afea33e620ebe2e1e82b7e97a0a13786` |
| `private.import_daekning(uuid)` | `7514b82217c79678dad288b9d39697d9` | `a03ab134916a74c563f5525078868bb0` |
| `private.import_godkendelse_tillaeg(uuid,text,jsonb,uuid,uuid)` | `7a60cecd69af9ad5307990051126f5fc` | `aaf728dc7277a16a10853b8b5018ae68` |
| `private.validate_interpretation_promotion_items(jsonb,boolean)` | `60275fc1a511fc618fc59a64816b5948` | `40f19d5cd7ae0ad051c53119bd17e51b` |
| `private.validate_reimport_authorization_payload(jsonb,jsonb)` | `3bcffd7e69bc2510c8d6e361f4e88911` | `7f6196d2408bed8154775d874f8e1e3d` |
| `private.validate_reimport_writer_config(jsonb)` | `3f55d47412a203c076812c7048a5ef9a` | `122b5b62576067716f6458488722f115` |
| `private.write_interpretation_proposal(uuid,text,jsonb)` | `98c6f9b3dea1582e5ddf23a6709affe4` | `38f45a9b673c54258c6d3960d9c2418c` |
| `private.write_relation_persona(uuid,text,jsonb)` | `82afd3f0a72ac255bf85c5132bd9cb01` | `c70cf95c60b0c5d8a6127e51622bc621` |
| `public.red_apply_reimport_family_create(uuid,text,jsonb)` | `01d36253acc3f4f196f947643c7ab231` | `681c707992709741b1b29c62d7dea54b` |
| `public.red_apply_reimport_family_marriage(uuid,text,jsonb)` | `1800f86342d04a5961f14fe2e325f09f` | `47207c41f5834841b8a207897e7b4fdb` |
| `public.red_apply_reimport_import_activate(uuid,text,jsonb)` | `68cbe5549b42517b61b0e7582a76a5fe` | `e9cb09bc56947da83b7fd81ea78a37ea` |
| `public.red_apply_reimport_import_godkendelse(uuid,text,jsonb)` | `d0556f09e636792b61c706f3c0cb1fab` | `3f98a9580fe40e98b880c85bf96f835b` |
| `public.red_apply_reimport_person_from_persona(uuid,text,jsonb)` | `e4e405b0deb57a8f21a3e8ff03ae1e22` | `7fc1367df089a75633cfd10484f590f2` |
| `public.red_apply_reimport_spouse_create(uuid,text,jsonb)` | `b6adb3424dc0e4ed922c4a39c2d21d86` | `9e1b96cd202b863c1d9f627ed632f248` |
| `public.red_apply_reimport_spouse_name(uuid,text,jsonb)` | `9d3f00a98c7953820bd5d60608a2cf11` | `7e5bdac9be550bcbb3d2af779c4ce1f3` |
| `public.red_finalize_reimport(uuid)` | `4a677d8797f8a6a9bdabd3eb3508bcd5` | `417296b902c85e63b4e817f484033843` |
| `public.red_reimport_batch_result(uuid,uuid)` | `91151b17c2ea2f4678c231af7ddeec13` | `03db9a8d263e33a0ca7a2cce10d5868c` |
