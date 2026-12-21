# Runbook: steder fase 4 — de 328 godkendte stedafgørelser føres ind i prod (#602)

> Efter blokken `steder-navneform-detalje` er fase 4-værktøjerne pensioneret til nye kørsler. De kender ikke
> markøren for redaktørens valg. Kvitteringen fra 12/12 kan stadig fortrydes via `red_fortryd_change_set`, som
> beskytter markerede former mod fortryd af ældre ændringer uden `force`. Se [runbooken for navneformsdetaljer](2026-12-12-steder-navneform-detalje.md).

Design: `docs/superpowers/specs/2026-12-11-steder-fase4-koersel-design.md`; plan:
`docs/superpowers/plans/2026-12-11-steder-fase4.md`. Værktøj: `tools/steder-fase4/` (`generer.py`, `foer.sql`,
`fortryd.py`, `prod.zsh.skabelon`); test: `tests/sql/test-steder-fase4.sh`.

**Hvad sker der?** Afgørelserne fra fase 2 (omdøb, sammenlæg, flyt fakta, nye steder, navneformer og detaljer) føres
ind gennem de eksisterende writere i ÉN transaktion: går noget galt, er intet ændret. Ingen DDL. Hver kørsel kan fortrydes
helt eller afgørelse for afgørelse.

**Ingen skrivning til prod uden projektejerens ja til `godkendelse.json`** (trin 6). Prod-trinnene (7) køres kun i
projektejerens eget shell.

## Regler for filer og udskrift

- Start hvert shell til dette arbejde med `umask 077`, så alle filer, du selv opretter, bliver private (skabelonen og
  `kopi.zsh` sætter det selv).
- Alle private filer ligger i `~/.private/steder-fase4/` (mapper 0700, filer 0600) og aldrig i et git-checkout. Filer
  overskrives aldrig; hver kørsel får et nyt navn med UTC-tid.
- **Udskrift fra kørsler med rigtige data går ALTID direkte til en privat fil.** Kvitterings- og facit-linjerne parrer
  faktum-id'er med bogens ordlyd; de må aldrig vises i en chat eller sendes til en model. Kun **beviset**
  (`STEDER_FASE4_BEVIS …`) og slutlinjen for fortryd (`STEDER_FASE4_FORTRYDT …`) må vises.
- Det gælder også `foer.json` (trin 1), blokkens udskrift (trin 3, 7) og fortrydelsens udskrift (trin 4).
- Alle `psql`-kald, der giver kvittering, facit eller bevis, bruger **`psql -X -At -1 -v ON_ERROR_STOP=1`**. Uden `-At`
  får linjerne et foranstillet mellemrum, og `fortryd.py` afviser dem; uden `-1` afviser blokken selv kørslen
  (`STEDER_FASE4_IKKE_EN_TRANSAKTION`).
- **Kopier og prod holdes adskilt.** Alt mod en kopi (trin 3-5) går gennem `tools/steder-fase4/kopi.zsh`, der kræver
  `PGHOST` og `PGDATABASE` eksplicit, afviser prods projekt-id og afviser en server, der ikke er lokal
  (`inet_server_addr()` skal være NULL eller loopback). Alt mod prod går gennem skabelonen (`prod.zsh`), der henter
  forbindelsen fra `~/.Renviron` uden at vise den.

## Trin

### 1. Før-billedet fra prod (read-only)

`foer.json` er billedet af de rækker, kørslen rører. Blokken sammenligner prod med det, før den skriver første ord.
Skabelonens `--foer` bruger skabelonens egen forbindelse (fra `~/.Renviron`, aldrig vist), kører `foer.sql` (kun læsning)
og lægger udskriften direkte i en privat fil:

```
STEDER_FASE4_REPO=<checkout> zsh ~/.private/steder-fase4/prod.zsh --foer
```

Udskriften er `FOER_OK: ~/.private/steder-fase4/foer-<UTC>-<pid>.json …` (filen er 0600). Er `foer.json` **mere end et døgn
gammel**, eller er en stedwriter brugt i mellemtiden (`red_flyt_fakta_sted`, `red_sted_navneformer`, sammenlægning, omdøb,
`red_opret_sted`), så startes forfra fra dette trin: generering, generalprøve og godkendelse hører til netop dette
før-billede. (Skabelonen kopieres først, se trin 7.)

### 2. Generering

De tre godkendte input fra fase 2 (`afgoerelser.json`, `samlet.json`, `afvigelser.json`) og `foer.json` giver planen:

```
python3 -I tools/steder-fase4/generer.py <afgoerelser.json> <samlet.json> <afvigelser.json> ~/.private/steder-fase4/foer-<UTC>.json ~/.private/steder-fase4/ud-<UTC> <redaktør-uid>
```

- Udskriften er præcis to shaer: `plan.json` og `datablok.sql`. Mappen får også `.sha256`-filer.
- Reglerne (`STEDER_FASE4_REGEL <n>`) afviser input, der ikke hænger sammen; regel 8 erstatter det gamle `tjek_idnavn.py`
  (id og navn på en forælder skal passe sammen). Ret årsagen i inputtet, ikke i planen.
- `redaktør-uid` er redaktørens `profiles.id`; blokken stopper med `STEDER_FASE4_AKTOER`, hvis den ikke har en
  redaktionsprofil.
- Koden skal være **committet** (`git rev-parse HEAD`): godkendelsen binder netop det commit (trin 6).

### 3. Generalprøve på en frisk kopi af prod

Kopien er en frisk restore af prod (med `ANALYZE`, og med de samme fakta som `foer.json`) på en LOKAL server. Kopien
indeholder levende personer: den droppes først efter måling og ja (trin 9). Alle kald nedenfor navngiver kopien eksplicit
og går gennem `kopi.zsh`; `K` står for `PGHOST=<lokal socket> PGDATABASE=<kopi> zsh tools/steder-fase4/kopi.zsh`.

**Tjek først, at kopiens bruger er medlem af rollen `anon`** — blokken skifter til den (anon-kontrollen) og stopper ellers
midt i kørslen:

```
K anon-tjek-<UTC>.out -c "SELECT pg_has_role(current_user, 'anon', 'MEMBER')"
cat ~/.private/steder-fase4/anon-tjek-<UTC>.out
```

Forvent `t`. Generalprøven kører med flaget, der får blokken til at *skrive* facit:

```
K generalproeve-<UTC>.out -c "SET app.steder_fase4_generalproeve = 'ja'" -f ~/.private/steder-fase4/ud-<UTC>/datablok.sql
tail -1 ~/.private/steder-fase4/generalproeve-<UTC>.out
```

(`tail -1` er beviset og er den eneste linje, der vises.) Forvent `tilstand=skriv`, `kald=…`, `saet=…` og
`detaljer=… offentlige=…` som planens tal. Tag tid på kørslen: hele blokken kører under et loft på 110 s pr. sætning og
10 s på låse.

Facit er blokkens udtryk for, hvad writerne gør, uafhængigt af sekvenserne (id'er). Det gøres til filer:

```
python3 -I tools/steder-fase4/generer.py --facit ~/.private/steder-fase4/generalproeve-<UTC>.out ~/.private/steder-fase4/ud-<UTC>/facit.json
python3 -I tools/steder-fase4/generer.py --facit-sql ~/.private/steder-fase4/ud-<UTC>/facit.json ~/.private/steder-fase4/ud-<UTC>/facit.sql
```

Prod køres derefter i *sammenligningstilstand* (facit.sql og blokken i samme transaktion, uden flaget): giver writerne i
prod noget andet end i generalprøven, stopper blokken med `STEDER_FASE4_EFTER: kald <nr> facit`.

Facit afhænger af sessionsindstillingerne `extra_float_digits` og `TimeZone`: koordinater skrives som tal i
`change_event`-snapshots, og antallet af cifre følger `extra_float_digits`. Prods server har 0 og UTC, en lokal Postgres
typisk 1 og lokal tid. Blokken sætter selv `SET LOCAL extra_float_digits = 1` (korteste eksakte tal, så fortryd ikke
afrunder koordinater) og `SET LOCAL TimeZone = 'UTC'` (#699), så generalprøve og prod giver samme facit uden noget fra
operatøren. Kørslen 12/12 (§94) var genereret før denne rettelse og blev kørt med prods værdier sat på kopien.

### 4. Fortryd-prøve på kopien (hele kørslen)

Generalprøvens udskrift indeholder kvitteringerne og beviset. `fortryd.py` kræver, at filen har præcis **én** `STEDER_FASE4_BEVIS`-linje
fra *samme kørsel* som alle kvitteringslinjerne, så den får kørslens egen fil (aldrig en blanding af to kørsler):

```
python3 -I tools/steder-fase4/fortryd.py ~/.private/steder-fase4/generalproeve-<UTC>.out \
     ~/.private/steder-fase4/ud-<UTC>/plan.json ~/.private/steder-fase4/foer-<UTC>.json ~/.private/steder-fase4/ud-<UTC>/fortryd.sql
K fortryd-proeve-<UTC>.out -f ~/.private/steder-fase4/ud-<UTC>/fortryd.sql
tail -1 ~/.private/steder-fase4/fortryd-proeve-<UTC>.out
```

Forvent `STEDER_FASE4_FORTRYDT saet=<n>` (n = antallet af sæt) og, at stedtabellerne, navneformerne, koblingerne, faktaenes
steder og godserne er lig `foer.json`. En afvigelse stopper fortrydelsen med `STEDER_FASE4_EFTER: fortryd …`, og intet er
fortrudt. Fortryd af **én** afgørelse: `… fortryd.py <udskrift> <plan.json> <foer.json> <ud.sql> --afgoerelse <id>`.

Efter fortrydelsen er kopien ikke længere lig prod-før-billedet i `change_set` (der er kommet fortryd-sæt). Tag en ny kopi
til trin 5, hvis den skal være lig prod.

### 5. Anon-REST mod viewet på kopien

På en kopi, hvor blokken er kørt (generalprøven *uden* fortrydelse), og med kopiens egen PostgREST (lokal; aldrig prod):

1. **Forventet antal** er `offentlige=<n>` fra generalprøvens bevis.
2. Som anon: `GET <kopiens-rest>/fact_steddetalje?select=fact_id` med headeren `Prefer: count=exact` og kun anon-nøglen.
   Antallet (`Content-Range`) skal være præcis `<n>`.
3. **0 lækket:** hent id'erne på levende/private personers fakta med detaljer (privilegeret, kun id'er, i en privat fil):
   `K lev-priv-<UTC>.out -c "SELECT d.fact_id FROM public.fact_steddetalje d JOIN public.fact f ON f.id = d.fact_id WHERE NOT public.entitet_offentlig(f.subjekt_type, f.subjekt_id) ORDER BY 1"`.
   Som anon: `GET <kopiens-rest>/fact_steddetalje?select=fact_id&fact_id=in.(<id'erne>)` skal give `[]`.
   (`entitet_offentlig('fact', …)` giver altid false og må ikke bruges; udtrykket er subjektets.)

Dette er et sikkerhedskrav (RLS verificeres som anon), ikke en formalitet.

### 6. Projektejerens godkendelse

Projektejeren godkender ved at oprette `~/.private/steder-fase4/godkendelse.json` med **commit**, filernes stier og de
**otte** shaer:

```
{"commit": "<git rev-parse HEAD for koden, 40 tegn>",
 "filer":  {"afgoerelser": "…", "samlet": "…", "afvigelser": "…", "foer": "…",
            "plan": "…/ud-<UTC>/plan.json", "datablok": "…/ud-<UTC>/datablok.sql",
            "facit": "…/ud-<UTC>/facit.json", "facit_sql": "…/ud-<UTC>/facit.sql"},
 "sha256": {"afgoerelser": "<sha>", "samlet": "<sha>", "afvigelser": "<sha>", "foer": "<sha>",
            "plan": "<sha>", "datablok": "<sha>", "facit": "<sha>", "facit_sql": "<sha>"}}
```

De otte shaer er de fire input, `plan.json`, `datablok.sql`, `facit.json` og `facit.sql`. Skabelonen kræver desuden, at
`facit.sql` er byte-ens med det, `generer.py --facit-sql` genskaber af den godkendte `facit.json` (så den er lavet af
den), og at `datablok.sql` bærer de godkendte input-shaer og planens sha. **Koden er bundet af `commit`:** skabelonen
kræver, at `git rev-parse HEAD` i `STEDER_FASE4_REPO` er netop det commit, og at `git status --porcelain --
tools/steder-fase4` er tom. Så er koden, der genskaber facit og fortryder, den godkendte.

### 7. Prod: tør kørsel og kørsel (kun i projektejerens shell)

Kopiér skabelonen: `cp tools/steder-fase4/prod.zsh.skabelon ~/.private/steder-fase4/prod.zsh` (0700). Kør med
`STEDER_FASE4_REPO` pegende på et rent checkout på det godkendte commit:

```
STEDER_FASE4_REPO=<checkout> zsh ~/.private/steder-fase4/prod.zsh ~/.private/steder-fase4/godkendelse.json
STEDER_FASE4_REPO=<checkout> zsh ~/.private/steder-fase4/prod.zsh ~/.private/steder-fase4/godkendelse.json --jeg-mener-det
```

Før kørslen: tjek `origin/main` for nye DB-commits siden generalprøven (parallel DB-ændring ugyldiggør generalprøven) og
**at ingen redaktør arbejder** (vindue uden andre).

Skabelonen:

1. tjekker commit, de otte shaer, `facit.sql` og datablokkens bundne input **før der oprettes forbindelse**;
2. afviser, hvis `PGOPTIONS` eller miljøet nævner `steder_fase4_generalproeve`;
3. tager forbindelsen fra `~/.Renviron` (aldrig i filen) og kræver brugeren `postgres.<prods projekt-id>` eller værten
   `db.<id>.supabase.co`;
4. tjekker i basen, at brugeren er medlem af `anon`, og at generalprøve-flaget ikke står i basen;
5. **kun med `--jeg-mener-det`:** backup `pg_dump -Fc` (0600; kræver en `pg_dump` ≥ 17) til
   `~/.private/steder-fase4/daa-prod-<UTC>-foer-steder-fase4.dump`;
6. kører `facit.sql` og `datablok.sql` i ÉN `psql -X -At -1 -v ON_ERROR_STOP=1` (tør kørsel: `BEGIN … ROLLBACK`), med
   udskriften direkte i en privat fil;
7. kræver bevislinjen med `tilstand=sammenlign`, de godkendte input-shaer og planens sha, og viser kun den.

Den tørre kørsel skal slutte med `TOER_KOERSEL_OK`; den rører intet. Kørslen slutter med `DEPLOY_OK`. Gem backupens sha og
udskriftens filnavn. Udskriften (`koersel-<UTC>-prod.out`) er fortrydelsens input. Fejler noget efter commit, skriver
skabelonen `TRANSAKTIONEN ER COMMITTET — kør ikke igen`; kør da ikke kørslen igen (før-billedet vil afvise den), men fortryd
fra udskriften (se nedenfor), hvis det er nødvendigt.

### 8. Dokumentation

`docs/database-current-state.md` §94 (hvad kørslen gjorde, tal, bevis, backup, katalog uændret — ingen DDL) og
`docs/changelog.md`. `get_advisors` er ikke nødvendig (ingen DDL), men tjek read-only: antallet af sæt med
`operation = 'steder'` er lig `saet` i beviset, og stedsiderne/»Brugt af« viser de nye navne.

### 9. Oprydning af prod-kopien

Kopien rummer levende personer. Mål først, hvad der ligger og hvor meget (databasen, dumps, `.out`-filer), vis det til
projektejeren, og først derefter (ja) droppes kopien og de private udskrifter flyttes eller slettes. Slet aldrig umålt.

## Fortryd efter prod

Kun på projektejerens ja, i et vindue uden andre redaktører, og **før nye stedændringer** (en senere ændring af et berørt
sted stopper fortrydelsen).

```
python3 -I tools/steder-fase4/fortryd.py ~/.private/steder-fase4/koersel-<UTC>-prod.out \
     <plan.json> <foer.json> ~/.private/steder-fase4/fortryd-<UTC>.sql
zsh ~/.private/steder-fase4/prod.zsh --fortryd ~/.private/steder-fase4/fortryd-<UTC>.sql
```

`--fortryd` bruger skabelonens forbindelse (fra `~/.Renviron`) og projekt-id-kontrol, kræver at `fortryd-<UTC>.sql.sha256`
(skrevet af `fortryd.py`) passer til filen, kører den med `psql -X -At -1 -v ON_ERROR_STOP=1`, lægger udskriften direkte i en ny
privat fil (`fortryd-<UTC>-<pid>.out`, 0600) og viser kun slutlinjen `STEDER_FASE4_FORTRYDT saet=<n>` (eller ved fejl
STOP-rapporten).

- Inputtet er **kørslens egen udskrift** (præcis én `STEDER_FASE4_BEVIS` + alle kvitteringslinjer). Udskriften fra en
  tør kørsel eller en generalprøve kan ikke bruges.
- Slutlinjen `STEDER_FASE4_FORTRYDT saet=<n>` betyder, at alt er fortrudt, og at de berørte rækker er lig `foer.json`.
- Fortryd af **én** afgørelse: tilføj `--afgoerelse <id>`; afgørelser fortrydes bedst senest udførte først.
- Tag en ny `pg_dump` før fortrydelsen, hvis der er gået tid siden kørslens backup.

## Koder

| Kode | Hvornår | Hvad sker der |
|---|---|---|
| `STEDER_FASE4_IKKE_EN_TRANSAKTION` | filen køres uden `-1` | fejl, intet skrevet |
| `STEDER_FASE4_STANDARD_STRINGS` | `standard_conforming_strings` er ikke `on` | fejl, intet skrevet |
| `STEDER_FASE4_TILSTAND` | hverken facit eller generalprøve-flag | fejl, intet skrevet |
| `STEDER_FASE4_AKTOER` | uid uden redaktionsprofil | fejl, intet skrevet |
| `STEDER_FASE4_FOERBILLEDE: <del> <id>` | prod afviger fra `foer.json` | fejl, intet skrevet (start forfra fra trin 1) |
| `STEDER_FASE4_EFTER: kald <nr> facit` | writerne gav noget andet end facit | fejl, alt rullet tilbage |
| `STEDER_FASE4_EFTER: <del>` | eftertilstanden afviger fra planen (herunder `gdpr` og anon) | fejl, alt rullet tilbage |
| `STEDER_FASE4_FORTRYD_KVITTERING <sæt>` | et sæt er allerede fortrudt, eller en personsletning har fjernet dets hændelser | fortrydelsen afvises, intet fortrudt |
| `STEDER_FASE4_FORTRYD_KVITTERING foer` | `foer.json` er ikke den, planen blev lavet af | fortrydelsen afvises, intet fortrudt |
| `STEDER_FASE4_EFTER: fortryd <del>` | en berørt række afviger fra `foer.json` efter fortrydelsen | fejl, intet fortrudt |
| `STATUS UKENDT — forbindelsen røg` | psql stoppede med exit 2 under den rigtige kørsel | kør ikke igen; tjek `change_set` med `operation='steder'` først |
| `STEDER_FASE4_STI`, `STEDER_FASE4_REGEL <n>` | kun Python: en sti uden for den private rod, eller en regelovertrædelse | intet skrevet |

`STEDER_FASE4_CI_TCP=1` sættes kun af CI-trinnet: sammen med `STEDER_FASE4_PROD_TEST=1` lader det testtilstanden godtage
CI-databasens docker-adresse bag `localhost`. Brug det aldrig i en operatørs shell.
