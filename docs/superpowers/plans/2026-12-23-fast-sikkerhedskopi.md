# Fast sikkerhedskopi: plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Hver uge tager projektejerens Mac én komplet, krypteret og kontrolleret kopi af database og billeder, lægger den to steder og siger til, når det ikke lykkes.

**Architecture:** Et lille zsh-script er indgangen; arbejdet ligger i Python-moduler uden eksterne pakker, så reglerne kan testes i CI. `pg_dump`, `pg_restore`, `age` og `sftp` kaldes som programmer. `launchd` kører en installeret kopi af mappen uden for repoet.

**Tech Stack:** Python 3.11+ (kun standardbiblioteket), zsh, PostgreSQL 17-klient, `age`, `sftp`, `launchd`, pytest.

**Spec:** `docs/superpowers/specs/2026-12-23-fast-sikkerhedskopi-design.md`

> **Ændret 24/12:** alle gode kopier gemmes i 30 dage, og den længste frist er 90 dage (83 i koden), ikke 183. Designet gælder, hvor planen siger andet.

## Global Constraints

- **Prod læses kun.** Ingen DDL og ingen skrivning. Storage kaldes kun med `GET` og list-kaldet (`POST object/list-v2/…`).
- **Implementører rører aldrig prod, projektejerens server, `~/.private` (ikke engang `ls`), `~/.Renviron`, `.env*` eller `tmp/`.** Trin mærket **Projektejeren** køres kun af projektejeren.
- Hemmeligheder må ikke stå i kommandolinjer, `launchd`-filer, logge eller fejltekster. Databasens adgangskode gives i miljøet, Storage-nøglen kun i en HTTP-header i processen.
- Udskrift og log: kun tal, tidspunkter, kopiens navn, hashes og koder. Aldrig personnavne, titler, filstier i Storage, id'er eller rå fejltekst fra databasen (den skrives til en 0600-fil i arbejdsmappen og slettes med den).
- Mapper 700, filer 600 (`umask 077`). Ukrypterede data findes kun i arbejdsmappen og i en mappe, `udpak` har skrevet. Begge undtages fra Time Machine (`tmutil addexclusion`), **før** der skrives; bekræfter `tmutil isexcluded` det ikke, stoppes der med `TIME_MACHINE`.
- Intet slettes, før en nyere kopi er kontrolleret og rimelig. Kun filer med scriptets eget navn **og** en gyldig kvittering slettes. Den nyeste gode kopi slettes aldrig.
- Opdigtede data i alle tests; repoet er offentligt. Tests må ikke bruge `skip`: `SKIP_LOFT=45` er allerede nået.
- Commits på dansk (`type(scope): …`) uden Claude-linjer. PR'er som kladde.

## Fastlagte valg, som designet lod stå åbne

| Emne | Valg |
|---|---|
| Rod | `~/.private/sikkerhedskopi/` med `kopier/`, `arbejde/<kørsel>/`, `log/`, `app/` og låsefilen `laas`. På serveren: undermappen `sikkerhedskopi/` i den mappe, serverfilen angiver |
| Navne (UTC) | kopi `daa-kopi-ÅÅÅÅMMDDTHHMMSSZ.tar.age`, kvittering samme navn med `.json`, midlertidig `.daa-kopi-….del` |
| Rækkefølge ved færdiggørelse | kvitteringen omdøbes først, kopien sidst. En kopi med rigtigt navn har altid en kvittering |
| Pakkens indhold | `db.dump`, `filer/<bøtte>/<løbenummer>`, `indhold.json` (løbenummer → sti og sha256, antal, commit) |
| Kvittering | `navn, tid, bytes, sha256, antal{person,fact,media,konti,filer,change_set,change_event}, mangler_i_storage, rimelig, godkendt, commit, format:1` |
| God kopi | kvittering findes, filens størrelse passer, og `rimelig` eller `godkendt` er sand |
| Forrige kopi | den nyeste gode, fundet lokalt **og** på serveren. En tom lokal mappe (ny Mac) gør altså ikke en halvtom base til »første kopi« |
| Første kopi | ingen god kopi nogen af stederne: `rimelig=true`, og projektejeren sammenligner selv tallene med prod |
| Fald over 10 % | `rimelig=false`; kommandoen `godkend <navn>` sætter `godkendt=true` begge steder, når projektejeren har set på det. Indtil da sammenlignes nye kopier med den seneste **gode** |
| Uger og måneder | ISO-ugeår (`%G-%V`) i UTC; de 8 seneste uger og 6 seneste måneder tæller den igangværende med |
| Lås | `fcntl.flock` på `laas` i roden; den slipper af sig selv ved `kill -9`. Filen slettes aldrig, ellers kan to kørsler tage hver sin lås |
| Kopiens alder | måles på den nyeste kopi, der er god **begge** steder. Kan serveren ikke nås, bruges sidste kendte svar fra `log/`, og det meldes, når svaret er over 8 dage |
| Rester | én undermappe pr. kørsel. `kopi` og `tjek` fjerner andre undermapper og egne `.del` over 2 dage, når de har låsen, **før** noget nyt skrives |
| Dialog | vises først, når en forsinket kopi er forsøgt, og lukker efter 3,5 time, så den ikke spærrer for næste tjek. Næste tjek viser den igen |

Tre kommandoer kommer til de fire i designet: `godkend <navn>`, `udpak <navn> <mappe>` (låser en kopi op til gendannelse og generalprøve) og `kraev-frisk` (bruges af prod-scripts).

## Filer

| Fil i `tools/sikkerhedskopi/` | Ansvar |
|---|---|
| `sikkerhedskopi.zsh` | Indgang: `/opt/homebrew/bin/python3` med kontrol af version 3.11+ (macOS' egen er 3.9), `umask 077`, sender argumenter videre |
| `regler.py` | Rene beslutninger: hvad slettes, passer filerne, er faldet for stort. Ingen filer, intet net |
| `dumplaeser.py` | Læser rækker ud af `pg_restore`'s tekst |
| `miljoe.py` | Rod, testtilstand, hemmeligheder, projektkontrol, lås |
| `storage.py` | Lister og henter billeder |
| `fjernlager.py` | SFTP |
| `kopi.py` | Kører en kopi fra start til slut |
| `cli.py` | Kommandoerne |
| `planlaeg.py` | `launchd`, beskeder, installation |
| `test_*.py` | Kører i CI |
| `proev-lokalt.sh` | Hele forløbet lokalt med rigtige programmer; kører ikke i CI |

## Review Focus

1. **Mac'en går i vågeblus eller mister nettet midt i en upload:** kopien fejler med besked, intet gammelt slettes, og næste kørsel starter forfra (opgave 3).
2. **Serveren er fuld:** som ovenfor. De gamle kopier bliver liggende (opgave 3).
3. **Billedstier med mellemrum, æøå eller mange sider i listen:** alle filer kommer med (opgave 2).
4. **Kopi under en prod-ændring:** `pg_dump` venter højst 60 s på låse og fejler så pænt; kopien må ikke hænge (opgave 3).
5. **Årsskifte og de første uger, hvor der er færre end 8 kopier:** intet slettes for tidligt (opgave 1).

---

## PR 1: kopien (lukker hullet med billederne)

### Task 1: Reglerne

**Files:** Create `regler.py`, `dumplaeser.py`, `test_regler.py`, `test_dumplaeser.py`. Modify `.github/workflows/ci.yml` (pytest-linjen: tilføj `tools/sikkerhedskopi`), `.claude/skills/daa-extract/scripts/test_ci_python_coverage.py` (ny test efter mønstret `test_dato_409_tests_er_med`).

**Interfaces (produces):**
- `regler.Kopi(navn: str, tid: datetime, god: bool)` (frozen dataclass) og `regler.fra_kvittering(k: dict, bytes_fundet: int|None) -> Kopi`, det eneste sted, der afgør »god«
- `regler.vaelg_sletning(kopier: list[Kopi], nu: datetime) -> set[str]`
- `regler.afstem(krav: list[tuple[str, str, str|None]], listet: set[tuple[str,str]], hentet: dict[tuple[str,str], str]) -> Afstemning` hvor krav er `(bøtte, sti, sha256)`, og `Afstemning(mangler_i_storage: int, ikke_hentet: int, forkert_sum: int, uden_medie: int)`; `.godkendt` er `ikke_hentet == 0 and forkert_sum == 0`
- `regler.for_stort_fald(foer: dict[str,int], nu: dict[str,int]) -> list[str]` for nøglerne `person, fact, media, filer`; mere end 10 %
- `dumplaeser.raekker(linjer: Iterable[str]) -> Iterator[tuple[str, dict[str, str|None]]]` (tabel som `public.media`, række)

- [ ] **Step 1: Skriv testene**

```python
def test_beholder_uger_og_maaneder():           # et år med en kopi hver onsdag, alle gode
    slettes = vaelg_sletning(aar, NU); tilbage = {k.navn for k in aar} - slettes
    assert len(uger(tilbage) & seneste_uger(NU, 8)) == 8
    assert all(NU - k.tid <= timedelta(days=183) for k in aar if k.navn in tilbage)
    assert foerste_i_hver_maaned(aar, NU, 6) <= tilbage
def test_travl_uge_skubber_ikke_andre_uger_ud(): # 12 kopier i samme uge + 7 tidligere uger
    assert seneste_uger(NU, 8) <= uger(tilbage)
def test_aarsskifte():                           # 30/12 2026 og 2/1 2027 er samme uge, 2026-W53
    assert len(uger({"2026-12-30", "2027-01-02"})) == 1
def test_faa_kopier_slettes_ikke():              # 3 kopier fra tre uger
    assert vaelg_sletning(tre, NU) == set()
def test_nyeste_gode_slettes_aldrig():           # eneste gode er 300 dage; en nyere er ikke god
    assert vaelg_sletning([gammel_god, ny_ikke_god], NU) == set()
def test_ikke_god_kopi_taeller_ikke_som_ugens():
    assert ugens_gode.navn not in vaelg_sletning([ugens_gode, nyere_ikke_god], NU)

def test_fil_der_ikke_findes_i_storage_blokerer_ikke():
    a = afstem([("media","a",None)], set(), {}); assert a.mangler_i_storage == 1 and a.godkendt
def test_listet_men_ikke_hentet_blokerer():
    assert not afstem([("media","a",None)], {("media","a")}, {}).godkendt
def test_listet_uden_medie_men_ikke_hentet_blokerer():
    assert not afstem([], {("media","x")}, {}).godkendt
def test_forkert_kontrolsum_blokerer():
    assert afstem([("media","a","f"*64)], {("media","a")}, {("media","a"):"0"*64}).forkert_sum == 1

def test_fald():
    assert for_stort_fald({"person":1000}, {"person":900}) == []
    assert for_stort_fald({"person":1000}, {"person":899}) == ["person"]
    assert for_stort_fald({"media":5}, {"media":0}) == ["media"]

def test_copy_med_specialtegn():                 # \N, \\, \t og \n i værdier; "\." slutter blokken
    assert raekke == {"id":"1","titel":"a\tb\nc\\d","sha256":None}
def test_u2028_i_tekst_deler_ikke_raekken()     # læs linjer fra strømmen, aldrig splitlines()
def test_god():                                 # forkert filstørrelse: ikke god; rimelig=False og godkendt=True: god
```

- [ ] **Step 2:** Kør `python3 -m pytest tools/sikkerhedskopi -q`. Forventet: fejl, modulerne findes ikke.
- [ ] **Step 3:** Skriv modulerne. Beholdes: nyeste gode pr. uge, første gode pr. måned og den nyeste gode. Ikke-gode kopier yngre end 183 dage røres ikke. Er der ingen god kopi yngre end 183 dage, slettes intet.
- [ ] **Step 4:** Kør testene igen, samt `python3 -m pytest .claude/skills/daa-extract/scripts/test_ci_python_coverage.py -q`. Forventet: grønne, 0 skippede.
- [ ] **Step 5:** Commit: `feat(backup): regler for sletning og kontrol af kopier`.

### Task 2: Miljø og billeder

**Files:** Create `miljoe.py`, `storage.py`, `test_miljoe.py`, `test_storage.py`.

**Interfaces (produces):**
- `miljoe.Fejl(kode: str, tekst: str)` (exception; alle stop i værktøjet bruger den)
- `miljoe.laes(environ: Mapping[str,str]) -> Miljoe` med `rod: Path, test: bool, pg: dict[str,str], storage_url: str, storage_noegle: str, sftp: Sftp, age_noeglefil: Path`; `repr` viser ingen hemmeligheder
- `miljoe.laas(m: Miljoe) -> ContextManager[None]`; optaget giver `Fejl("LAAST", …)`
- `storage.boetter(m) -> list[str]`, `storage.list_filer(m, boette) -> list[str]`, `storage.hent(m, boette, sti, maal: Path) -> str` (sha256); findes filen ikke, `storage.FindesIkke`

**Regler:** Prods projekt-id er konstanten `PROD_ID` fra `koer-blok.zsh`. `~/.Renviron` læses som dér, kun navngivne `SUPABASE_*`-linjer. Databasens bruger eller vært skal nævne `PROD_ID`, porten skal være 5432, og `SUPABASE_URL` skal være `https://<PROD_ID>.supabase.co` (mangler den, bruges den adresse). Testtilstand: `SIKKERHEDSKOPI_TEST=1` **og** `SIKKERHEDSKOPI_ROD`; så skal databasen være en lokal socket, Storage `http://127.0.0.1`, og ingen værdi må nævne `PROD_ID`. Kun ét af de to flag er en fejl. `sslmode` er altid `verify-full` mod prod med Supabases offentlige rodcertifikat i `supabase-ca.crt` (bundet til sin sha256; udløber 26/4 2031), uanset `SUPABASE_SSLMODE`, og arvede `PG*`-variabler ryddes. `~/.Renviron` findes ud fra `environ["HOME"]`. Alle tests giver `laes` deres eget `environ`; CI-jobbets `PGHOST=localhost` må ikke smitte af.

- [ ] **Step 1: Skriv testene.** `test_storage.py` starter en `http.server` på 127.0.0.1, der svarer som Storage (`bucket`, `object/list-v2/<bøtte>` med `hasNext`/`nextCursor`, `object/<bøtte>/<sti>`).

```python
def test_flere_sider_og_specialtegn():       # 3 sider; "a b.jpg", "æøå/1.jpg", "100%.jpg"
    assert sorted(list_filer(m, "media")) == sorted(ALLE); assert hent(m,"media","æøå/1.jpg",p) == sha(INDHOLD)
def test_gentaget_cursor_stopper():          # Fejl STORAGE_LISTE, ingen uendelig løkke
def test_404_er_findes_ikke():               # også Storages 400 med "statusCode":"404"
def test_500_proeves_tre_gange_og_fejler():  # Fejl STORAGE_HENT; stien står ikke i teksten
def test_foelger_ikke_omdirigering():        # nøglen må ikke sendes til en anden vært
def test_afkortet_svar():                    # Content-Length 100000, 5000 bytes sendt: Fejl STORAGE_HENT
def test_byte_size_afviger():                # størrelsen i databasen afviger fra det hentede: tælles og meldes
def test_kun_laesekald():                    # serverens log: kun GET og POST object/list-v2
def test_testflag_alene_afvises(); def test_prod_id_afvises_i_test(); def test_forkert_projekt_afvises()
def test_sslmode_kan_ikke_svaekkes(); def test_arvede_pg_variabler_ryddes()
def test_port_6543_afvises(); def test_repr_uden_hemmeligheder()
def test_laas_slipper_ved_kill_9():          # underproces tager låsen, SIGKILL, låsen kan tages igen
```

- [ ] **Step 2:** Kør dem; de fejler.
- [ ] **Step 3:** Skriv modulerne med `urllib.request`, 60 s timeout og tre forsøg med stigende pause. `hent` sammenligner altid antal bytes med `Content-Length`; `shutil.copyfileobj` opdager ikke selv et afkortet svar.
- [ ] **Step 4:** Kør dem; grønne, 0 skippede.
- [ ] **Step 5:** Commit: `feat(backup): hent billeder fra Storage`.

### Task 3: En kopi fra start til slut

**Files:** Create `fjernlager.py`, `kopi.py`, `test_kopi.py`, `test_fjernlager.py`.

**Interfaces:**
- Consumes: alt fra Task 1 og 2.
- Produces: `fjernlager.Fjernlager(m)` med `.klar()`, `.send(lokal, navn)`, `.hent(navn, lokal)`, `.omdoeb(fra, til)`, `.liste() -> dict[str,int]`, `.slet(navn)`; `kopi.koer(m, nu: datetime) -> dict` (kvitteringen); `kopi.lokale(m) -> list[dict]` og `kopi.fjerne(m) -> list[dict]` (kvitteringer; oversættes til `Kopi` med `regler.fra_kvittering`); `kopi.PROGRAMMER: dict[str, list[str]]` med fulde stier til alle programmer (`pg_dump`, `pg_restore`, `psql`, `age`, `age-keygen`, `sftp`, `caffeinate`, `tmutil`, `launchctl`, `osascript`), som tests kan erstatte

- [ ] **Step 0:** `miljoe.Sftp` læser `SFTP_HOST`, `SFTP_USER`, `SFTP_PORT`, `SFTP_DIR` og `SFTP_KEY` fra `~/.private/sftp-dump.env` (navnene er oplyst af projektejeren 23/12; værdierne kendes ikke her). Linjer kan begynde med `export`, og `~` i `SFTP_KEY` foldes ud. Mangler et navn: `Fejl("SFTP_OPSAETNING", …)` med navnet, aldrig en værdi.
  **Projektejeren** afklarer, om nøglen har en adgangskode. Har den det, laves en særskilt nøgle uden, som kun må bruge SFTP-mappen; det sker, før opgave 6 begynder.
- [ ] **Step 1: Skriv testene.** Programmerne i `PROGRAMMER` erstattes af små Python-programmer i en midlertidig mappe, så testene kører ens i CI. Hver test, der ender i en `Fejl`, slutter med den fælles kontrol `intet_tabt()`: ingen filer i `arbejde/`, og alle tidligere kopier ligger der stadig, begge steder.

```python
def test_hel_kopi():                    # filen findes begge steder, sha ens, kvittering med alle felter, arbejdsmappen tom
def test_fil_mangler_i_storage():       # godkendt; "BEMÆRK MANGLER_I_STORAGE: 1" i udskriften, og besked, når tallet er steget siden sidst
def test_tom_liste_med_klare_medier():  # Fejl FILER, også ved første kopi
def test_time_machine_ikke_undtaget():  # Fejl TIME_MACHINE, før pg_dump er kaldt
def test_ny_mac_halvtom_base():         # tom lokal mappe, god kopi på serveren: rimelig=False
def test_fil_kan_ikke_hentes():         # ét nyt forsøg af hele listen, så Fejl FILER; ingen kopi med rigtigt navn
def test_kladde_kraever_ikke_fil()
def test_medie_paa_variant():           # media_variant's bøtte er mediets bøtte
def test_afbrudt_upload():              # sftp dør halvvejs: Fejl SFTP, intet slettet begge steder, næste kørsel lykkes
def test_fuld_server():                 # som ovenfor
def test_rundtur_opdager_aendret_byte():# Fejl RUNDTUR
def test_forkert_noegle():              # Fejl NOEGLE, før pg_dump er kaldt
def test_for_lidt_disk():               # < 2 GB: Fejl PLADS, før pg_dump er kaldt
def test_halvtom_base():                # person 1000 -> 500: rimelig=False, intet slettet, Fejl FALD efter gemt kopi
def test_samtidig_koersel():            # Fejl LAAST
def test_rester_ryddes_ved_start():     # efterladt arbejdsmappe fra kill -9 er væk efter næste kørsel
def test_pg_dump_argumenter():          # -Fc, --lock-wait-timeout=60s, adgangskoden er kun i miljøet
def test_oprydning_roerer_ikke_fremmede_filer():  # "noter.txt", et gammelt dump og en kopi uden kvittering ligger der stadig
def test_midlertidige_paa_serveren():   # .daa-kopi-….del over 2 dage slettes ved start, også når kopien bagefter fejler; yngre røres ikke
def test_udskrift_uden_persondata():    # opdigtet titel, filsti og nøgle findes hverken i udskrift, log eller Fejl
```

- [ ] **Step 2:** Kør dem; de fejler.
- [ ] **Step 3:** Skriv modulerne. Rækkefølgen er designets trin 1-10. Bindende detaljer:
  - `caffeinate -i -w <pid>` startes først. Er nettet væk, prøves der hvert 30. sekund i 5 minutter.
  - Modtageren til `age` udledes med `age-keygen -y` af `~/.private/age/daa-dump.key` og skal begynde med `age17f59` og slutte med `q0e7`.
  - Rækker (`person`, `fact`, `media`, `media_variant`, `auth.users`, `change_set`, `change_event`) tælles ved at føre `pg_restore -a -f -` direkte ind i `dumplaeser`; kun de nødvendige felter fra `media` beholdes i hukommelsen. Derefter læses hele dumpet med `pg_restore -f /dev/null`.
  - `sftp -b -` med `BatchMode=yes`, `StrictHostKeyChecking=yes`, `ConnectTimeout=20`, `ServerAliveInterval=15`. I testtilstand bruges `-D /usr/libexec/sftp-server`.
  - `kopi` starter sine programmer i én procesgruppe og stopper gruppen, når den selv stopper. Efter `kill -9` kan et barn leve videre; det skriver kun i sin egen undermappe og sit eget `.del`-navn.
  - Oprydning sker hver for sig lokalt og på serveren, ud fra det sted, der ryddes. Kopien slettes før kvitteringen.
- [ ] **Step 4:** Kør hele mappen; grøn, 0 skippede.
- [ ] **Step 5:** Commit: `feat(backup): tag, krypter og kontroller en komplet kopi`.

### Task 4: Kommandoerne

**Files:** Create `cli.py`, `sikkerhedskopi.zsh`, `test_cli.py`.

**Interfaces (produces):** kommandoerne `kopi`, `status`, `godkend <navn>`, `udpak <navn> <mappe>`, `kraev-frisk`. Slutkode 0 = i orden, 1 = stoppet, 2 = forkert brug.

- [ ] **Step 1: Skriv testene**

```python
def test_status_linjer():      # "OK nyeste: daa-kopi-… (2 dage gammel)", "ANTAL lokalt 3", "ANTAL server 3"
def test_status_uden_kopi():   # "STOP INGEN_KOPI", slutkode 1
def test_status_naar_en_kopi_kun_findes_ét_sted():   # "BEMÆRK KUN_ET_STED: 1"
def test_godkend_skriver_begge_steder()  # tager låsen, serveren først; anden kørsel er uden virkning
 def test_godkend_ukendt_navn_afvises()
def test_udpak():              # db.dump og filer/ på plads; mappen undtaget fra Time Machine; sha efterprøvet før oplåsning
def test_udpak_i_git_repo_afvises()      # STOP MAPPE_I_REPO
def test_udpak_i_ikke_tom_mappe_afvises()
def test_udpak_usikker_sti_i_pakken():   # tarfile filter="data"
def test_kraev_frisk():        # ≤ 12 timer og samme antal change_set/change_event: 0; 13 timer: KOPI_GAMMEL; ny ændring: KOPI_NYE_DATA; kun ét sted: KUN_ET_STED
def test_ukendt_argument():    # slutkode 2, intet kaldt
```

- [ ] **Step 2:** Kør dem; de fejler.
- [ ] **Step 3:** Skriv modulet. Prods antal hentes med `kopi.antal_nu(m) -> dict[str,int]` (`psql` i en READ ONLY-transaktion, kun `change_set` og `change_event`). `kraev-frisk` udskriver ved succes stien til den lokale kopi og dens sha256, så prod-scriptet kan nævne begge.
- [ ] **Step 4:** Kør dem; grønne. `zsh -n tools/sikkerhedskopi/sikkerhedskopi.zsh` er tavs.
- [ ] **Step 5:** Commit: `feat(backup): kommandoer til kopi, status og udpakning`.

### Task 5: Prøve med rigtige programmer og første kopi

**Files:** Create `proev-lokalt.sh`, `docs/runbooks/sikkerhedskopi.md`. Modify `tests/ikke-i-ci.txt`, `docs/README.md`, `docs/decisions.md`.

- [ ] **Step 1:** `proev-lokalt.sh` opretter en base med præfikset `sk_test_` fra `schema.sql` på en lokal socket, opdigtede personer og medier, en lokal Storage-attrap, en engangsnøgle og `sftp-server`. Den kører `kopi` to gange, `status`, `udpak`, gendanner i en ny base og sammenligner antal i alle tabeller. Den dræber derefter en `kopi` med `kill -9` og kører igen. Slutlinje: `OK proev-lokalt`. Den fjerner selv de to baser, den har oprettet.
- [ ] **Step 2:** Kør den. Forventet: `OK proev-lokalt`. Registrér den i `tests/ikke-i-ci.txt` med årsag (kræver macOS, `age` og lokal superbruger).
- [ ] **Step 3:** Runbooken på almindeligt dansk: hvad der sker, kommandoerne, hvad hver `STOP`-kode betyder, og hvad man gør. Gendannelse i en lokal base følger `generalproeve` i `koer-blok.zsh`: logning slås fra på basen først. Udpakningen og basen slettes bagefter; runbooken viser kommandoerne. `docs/decisions.md`: ugentlig kopi, sletteregel og svaret på #423 punkt 26.
- [ ] **Step 4:** Commit, push, kladde-PR. Codex-review (`gpt-6.2-sol`, high) og Opus-slutkontrol (high), fordi scriptet håndterer persondata og sletter filer.
- [ ] **Step 5 (Projektejeren):** `zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi`. Forventet: `OK kopi: daa-kopi-… kontrolleret begge steder` og `ANTAL`-linjer. Tallene for personer, fakta, medier og filer sammenlignes med prods (kun optællinger). Derefter gendannes kopien lokalt efter runbooken, og antallene sammenlignes igen.
- [ ] **Step 6:** Notér dato, størrelse, tid og sha256 i runbooken. PR'en mærkes [MÅ MERGES].

---

## PR 2: den faste rytme

### Task 6: `launchd` og beskeder

**Files:** Create `planlaeg.py`, `test_planlaeg.py`. Modify `cli.py` (kommandoerne `installer`, `afinstaller`, `tjek`, `proeve`), runbooken.

**Interfaces (produces):** `planlaeg.plister(app: Path) -> dict[str, dict]`; `planlaeg.tjek(m, nu, koer_kopi, besked, dialog) -> None`; `planlaeg.installer(m, repo: Path)`; `planlaeg.afinstaller(m)`; `planlaeg.udgave_afviger(app: Path) -> bool` (bruges af både `status` og `tjek`; henter ikke fra nettet)

| Opgave | Hvornår |
|---|---|
| `dk.danmarksadelsaarbog.sikkerhedskopi.kopi` | onsdag kl. 22.00 |
| `dk.danmarksadelsaarbog.sikkerhedskopi.tjek` | hver dag kl. 9, 13, 17 og 21 samt ved login (`RunAtLoad`) |

- [ ] **Step 1: Skriv testene**

```python
def test_plister():            # Weekday 3, Hour 22, Minute 0; fire tidspunkter; fulde stier; ingen EnvironmentVariables med hemmeligheder
def test_tjek_frisk():         # 3 dage: hverken kopi, besked eller dialog
def test_tjek_over_7_dage():   # kopi startes, ingen dialog, når den lykkes
def test_tjek_over_8_dage_og_kopien_fejler():  # rækkefølge: kopi, besked, dialog
def test_tjek_laast():         # LAAST er ikke en fejl: ingen besked
def test_tjek_rydder_rester()  # klartekst fra kill -9 er væk efter næste tjek, også når kopien er frisk
def test_tjek_kopi_kun_paa_mac(); def test_tjek_server_svarer_ikke()  # sidste kendte svar; besked efter 8 dage
def test_tjek_fald():          # nyeste er rimelig=False og ikke godkendt: kun dialog, der nævner godkend; INGEN ny kopi, ellers fyldes disken
def test_tjek_over_183_dage(): # besked om gammel kopi
def test_tjek_gammel_installation():  # filernes sha256 afviger fra origin/main:tools/sikkerhedskopi: besked, men kopien kører. status viser det samme
def test_andre_merges_giver_ingen_besked()   # nyt commit på main, samme filer
def test_besked_uden_persondata()
def test_installer_kraever_main():    # mappen afviger fra origin/main: STOP IKKE_MAIN
def test_installer_igen_opdaterer(); def test_afinstaller_roerer_ikke_kopier()
```

- [ ] **Step 2:** Kør dem; de fejler.
- [ ] **Step 3:** Skriv modulet. `installer` kopierer mappen til `app/` med `VERSION` (commit, hovedmappens sti fra `git rev-parse --git-common-dir`, aldrig et worktree, og sha256 pr. fil) og kører `proeve` som en engangsopgave gennem `launchd`. `proeve` gør klar-tjekket (database, Storage, nøgle, server, skrivning og sletning af en tom fil på serveren) og viser en prøvebesked. Først når den svarer `OK proeve` inden for 2 minutter, indlæses de to opgaver med `launchctl bootstrap gui/<uid>`. Ellers fjernes alt igen: `STOP PROEVE`.
- [ ] **Step 4:** Kør testene; grønne. Kør `plutil -lint` på begge filer lokalt.
- [ ] **Step 5:** Commit, PR og review som i Task 5.
- [ ] **Step 6 (Projektejeren, efter merge):** `… installer`. Forventet: `OK installer: onsdag kl. 22 og fire daglige tjek`, og en besked på skærmen. Fremkald derefter én fejl med runbookens kommando, og se, at beskeden kommer.
- [ ] **Step 7:** Efter to onsdage: `… status` viser to ugentlige kopier taget af opgaven. Notér det i runbooken.

---

## PR 3: gendannelse og faste krav

### Task 7: Vejledning og øvelse

**Files:** Create `docs/runbooks/gendan-fra-sikkerhedskopi.md`, `tools/sikkerhedskopi/sammenlign.py`, `test_sammenlign.py`.

**Interfaces (produces):** `sammenlign.py <ældre.dump> <nyere.dump>` udskriver kun antal og skriver en 0600-SQL-fil i arbejdsmappen med det, der skal lukkes eller fjernes.

- [ ] **Step 1: Skriv testene.** Personer, konti (`auth.users`) og medier, der findes i den ældre, men ikke i den nyere, kommer på fjernelseslisten. For personer i begge vinder den mest lukkede værdi af `levende`, `privat` og `staged`; for medier `maa_publiceres=false`. Personer, der kun findes i den nyere, røres ikke. Udskriften rummer ingen id'er.
- [ ] **Step 2:** Kør dem; de fejler. **Step 3:** Skriv modulet med `dumplaeser`. Slå kolonnernes navne op i `schema.sql`. **Step 4:** Grønne.
- [ ] **Step 5:** Skriv vejledningen med designets to forløb og syv trin. Personer fjernes med den eksisterende »Slet helt«-vej, ikke med rå sletning. Gæstekontrollen er læsende. Hent Auth-indstillingernes liste fra Supabases side, og lad projektejeren notere værdierne i sin adgangskodemanager.
- [ ] **Step 6:** Prøv hele rækkefølgen lokalt på opdigtede data, så langt det kan lade sig gøre uden Supabase, og skriv i vejledningen, hvad der først kan prøves i øvelsen.
- [ ] **Step 7 (Projektejeren, særskilt ja på dagen):** øvelsen i et tomt, lukket projekt i EU med nøglen fra adgangskodemanageren. Notér tid og rettelser. Projektet slettes samme dag.
- [ ] **Step 8:** Commit: `docs(backup): vejledning til gendannelse`.

### Task 8: Krav ved prod-ændringer og »Slet helt«

**Files:** Modify `docs/database-current-state.md` (§5 punkt 3), `docs/runbooks/personsletning-prod.md` (nyt punkt 8 i ceremonien), `docs/decisions.md`, `docs/changelog.md`, `CLAUDE.md` (én linje under »DB«).

- [ ] **Step 1:** §5 punkt 3: »Kør `kopi`. Nye prod-scripts kalder `kraev-frisk`, før de skriver, og stopper, hvis den gør. Generalprøven bruger dumpet fra `udpak`.« Vis kaldet som et eksempel på fire linjer zsh.
- [ ] **Step 2:** Sletningens punkt 8: »Når udbakken er tom: kør `kopi`. Sletningen er først færdig, når den siger `OK kopi`.«
- [ ] **Step 3:** `docs/decisions.md`: B1 opfyldes af `kopi`; de gamle scripts ændres ikke.
- [ ] **Step 4:** Commit og PR. Kryds R39-38 af i #860 og punkt 26 af i #423, når øvelsen er gennemført.

**mobil:** ikke relevant; intet i apperne ændres.
