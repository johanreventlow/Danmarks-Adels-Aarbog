# Runbook: steder fase 4 — de 328 godkendte stedafgørelser føres ind i prod (#602)

Design: `docs/superpowers/specs/2026-12-11-steder-fase4-koersel-design.md`; plan:
`docs/superpowers/plans/2026-12-11-steder-fase4.md`. Værktøj: `tools/steder-fase4/` (`generer.py`, `foer.sql`,
`fortryd.py`, `prod.zsh.skabelon`); test: `tests/sql/test-steder-fase4.sh`.

**Hvad sker der?** Afgørelserne fra fase 2 (omdøb, sammenlæg, flyt fakta, nye steder, navneformer og detaljer) føres
ind gennem de eksisterende writere i ÉN transaktion: går noget galt, er intet ændret. Ingen DDL. Hver kørsel kan fortrydes
helt eller afgørelse for afgørelse.

**Ingen skrivning til prod uden projektejerens ja til `godkendelse.json`** (trin 6). Prod-trinnene (7) køres kun i
projektejerens eget shell.

## Regler for filer og udskrift

- Alle private filer ligger i `~/.private/steder-fase4/` (mapper 0700, filer 0600) og aldrig i et git-checkout. Filer
  overskrives aldrig; hver kørsel får et nyt navn med UTC-tid.
- **Udskrift fra kørsler med rigtige data går ALTID direkte til en privat fil.** Kvitterings- og facit-linjerne parrer
  faktum-id'er med bogens ordlyd; de må aldrig vises i en chat eller sendes til en model. Kun **beviset**
  (`STEDER_FASE4_BEVIS …`) og slutlinjen for fortryd (`STEDER_FASE4_FORTRYDT …`) må vises.
- Det gælder også `foer.json` (trin 1), blokkens udskrift (trin 3, 7) og fortrydelsens udskrift (trin 4).
- Alle `psql`-kald, der giver kvittering, facit eller bevis, bruger **`psql -X -At -1 -v ON_ERROR_STOP=1`**. Uden `-At`
  får linjerne et foranstillet mellemrum, og `fortryd.py` afviser dem; uden `-1` afviser blokken selv kørslen
  (`STEDER_FASE4_IKKE_EN_TRANSAKTION`).

## Trin

### 1. Før-billedet fra prod (read-only)

`foer.json` er billedet af de rækker, kørslen rører. Blokken sammenligner prod med det, før den skriver første ord.

```
psql -X -At -v ON_ERROR_STOP=1 -f tools/steder-fase4/foer.sql > ~/.private/steder-fase4/foer-<UTC>.json
```

(forbindelsen fra `~/.Renviron`; prod, kun læsning). Er `foer.json` **mere end et døgn gammel**, eller er en stedwriter
brugt i mellemtiden (`red_flyt_fakta_sted`, `red_sted_navneformer`, sammenlægning, omdøb, `red_opret_sted`), så startes
forfra fra dette trin: generering, generalprøve og godkendelse hører til netop dette før-billede.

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

### 3. Generalprøve på en frisk kopi af prod

Kopien er en frisk restore af prod (med `ANALYZE`, og med de samme fakta som `foer.json`). Kopien indeholder levende
personer: den droppes først efter måling og ja (trin 9).

**Tjek først, at kopiens bruger er medlem af rollen `anon`** — blokken skifter til den (anon-kontrollen) og stopper ellers
midt i kørslen:

```
psql -X -At -c "SELECT pg_has_role(current_user, 'anon', 'MEMBER')"
```

Forvent `t`. Generalprøven kører med flaget, der får blokken til at *skrive* facit:

```
psql -X -At -1 -v ON_ERROR_STOP=1 -c "SET app.steder_fase4_generalproeve = 'ja'" \
     -f ~/.private/steder-fase4/ud-<UTC>/datablok.sql > ~/.private/steder-fase4/generalproeve-<UTC>.out 2>&1
tail -1 ~/.private/steder-fase4/generalproeve-<UTC>.out
```

(`tail -1` er beviset og er den eneste linje, der vises.) Forvent `tilstand=skriv`, `kald=…`, `saet=…` og `detaljer=… offentlige=…`
som planens tal. Tag tid på kørslen: hele blokken kører under et loft på 110 s pr. sætning og 10 s på låse.

Facit er blokkens udtryk for, hvad writerne gør, uafhængigt af sekvenserne (id'er). Det gøres til filer:

```
python3 -I tools/steder-fase4/generer.py --facit ~/.private/steder-fase4/generalproeve-<UTC>.out ~/.private/steder-fase4/ud-<UTC>/facit.json
python3 -I tools/steder-fase4/generer.py --facit-sql ~/.private/steder-fase4/ud-<UTC>/facit.json ~/.private/steder-fase4/ud-<UTC>/facit.sql
```

Prod køres derefter i *sammenligningstilstand* (facit.sql og blokken i samme transaktion, uden flaget): giver writerne i
prod noget andet end i generalprøven, stopper blokken med `STEDER_FASE4_EFTER: kald <nr> facit`.

### 4. Fortryd-prøve på kopien (hele kørslen)

Generalprøvens udskrift indeholder kvitteringerne og beviset. `fortryd.py` kræver, at filen har præcis **én** `STEDER_FASE4_BEVIS`-linje
fra *samme kørsel* som alle kvitteringslinjerne, så den får kørslens egen fil (aldrig en blanding af to kørsler):

```
python3 -I tools/steder-fase4/fortryd.py ~/.private/steder-fase4/generalproeve-<UTC>.out \
     ~/.private/steder-fase4/ud-<UTC>/plan.json ~/.private/steder-fase4/foer-<UTC>.json ~/.private/steder-fase4/ud-<UTC>/fortryd.sql
psql -X -At -1 -v ON_ERROR_STOP=1 -f ~/.private/steder-fase4/ud-<UTC>/fortryd.sql > ~/.private/steder-fase4/fortryd-proeve-<UTC>.out 2>&1
tail -1 ~/.private/steder-fase4/fortryd-proeve-<UTC>.out
```

Forvent `STEDER_FASE4_FORTRYDT saet=<n>` (n = antallet af sæt) og, at stedtabellerne, navneformerne, koblingerne, faktaenes
steder og godserne er lig `foer.json`. En afvigelse stopper fortrydelsen med `STEDER_FASE4_EFTER: fortryd …`, og intet er
fortrudt. Fortryd af **én** afgørelse: `… fortryd.py <udskrift> <plan.json> <foer.json> <ud.sql> --afgoerelse <id>`.

Efter fortrydelsen er kopien ikke længere lig prod-før-billedet i `change_set` (der er kommet fortryd-sæt). Tag en ny kopi
til trin 5 og til tørkørslen i trin 7, hvis de skal være lig prod.

### 5. Anon-REST mod viewet på kopien

Efter en generalprøve *uden* fortrydelse (en kopi, hvor blokken er kørt): hent `fact_steddetalje` som anon mod kopiens
PostgREST. Anon skal kun se detaljer ved afdøde, ikke-private personers fakta (præcis `offentlige=<n>` fra beviset);
levende og private personers detaljer må ikke ses (0 lækket). Dette er et sikkerhedskrav fra CLAUDE.md (RLS verificeres som anon),
ikke en formalitet.

### 6. Projektejerens godkendelse

Projektejeren godkender ved at oprette `~/.private/steder-fase4/godkendelse.json` med de **syv** shaer og filernes stier:

```
{"filer":  {"afgoerelser": "…", "samlet": "…", "afvigelser": "…", "foer": "…",
            "plan": "…/ud-<UTC>/plan.json", "datablok": "…/ud-<UTC>/datablok.sql",
            "facit": "…/ud-<UTC>/facit.json", "facit_sql": "…/ud-<UTC>/facit.sql"},
 "sha256": {"afgoerelser": "<sha>", "samlet": "<sha>", "afvigelser": "<sha>", "foer": "<sha>",
            "plan": "<sha>", "datablok": "<sha>", "facit": "<sha>"}}
```

De syv shaer er de fire input, `plan.json`, `datablok.sql` og `facit.json`. `facit.sql` har ingen egen sha: skabelonen
genskaber den af den godkendte `facit.json` (med `generer.py --facit-sql`) og kræver, at den er byte-ens med filen i
godkendelsen. Så er blokken, facit og planen bundet til det, der blev set på kopien.

### 7. Prod: tør kørsel og kørsel (kun i projektejerens shell)

Kopiér skabelonen: `cp tools/steder-fase4/prod.zsh.skabelon ~/.private/steder-fase4/prod.zsh` (0700). Kør fra et checkout af
`main` med koden fra PR'en (skabelonen bruger `generer.py` derfra til at genskabe `facit.sql`):

```
STEDER_FASE4_REPO=<checkout> zsh ~/.private/steder-fase4/prod.zsh ~/.private/steder-fase4/godkendelse.json
STEDER_FASE4_REPO=<checkout> zsh ~/.private/steder-fase4/prod.zsh ~/.private/steder-fase4/godkendelse.json --jeg-mener-det
```

Før kørslen: tjek `origin/main` for nye DB-commits siden generalprøven (parallel DB-ændring ugyldiggør generalprøven) og
**at ingen redaktør arbejder** (vindue uden andre).

Skabelonen:

1. tjekker alle syv shaer og `facit.sql` **før der oprettes forbindelse**;
2. afviser, hvis `PGOPTIONS` eller miljøet nævner `steder_fase4_generalproeve`;
3. tager forbindelsen fra `~/.Renviron` (aldrig i filen) og kræver prods projekt-id i værten eller brugeren;
4. tjekker i basen, at brugeren er medlem af `anon` og at generalprøve-flaget ikke står i basen;
5. **kun med `--jeg-mener-det`:** backup `pg_dump -Fc` (0600; kræver en `pg_dump` ≥ 17) til
   `~/.private/steder-fase4/daa-prod-<UTC>-foer-steder-fase4.dump`;
6. kører `facit.sql` og `datablok.sql` i ÉN `psql -X -At -1 -v ON_ERROR_STOP=1` (tør kørsel: `BEGIN … ROLLBACK`), med
   udskriften direkte i en privat fil;
7. kræver bevislinjen med `tilstand=sammenlign`, de godkendte input-shaer og planens sha, og viser kun den.

Den tørre kørsel skal slutte med `TOER_KOERSEL_OK`; den rører intet. Kørslen slutter med `DEPLOY_OK`. Gem backupens sha og
udskriftens filnavn. Udskriften (`koersel-<UTC>-prod.out`) er fortrydelsens input.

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
psql -X -At -1 -v ON_ERROR_STOP=1 -f ~/.private/steder-fase4/fortryd-<UTC>.sql > ~/.private/steder-fase4/fortryd-<UTC>.out 2>&1
tail -1 ~/.private/steder-fase4/fortryd-<UTC>.out
```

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
| `STEDER_FASE4_EFTER: fortryd <del>` | en berørt række afviger fra `foer.json` efter fortrydelsen | fejl, intet fortrudt |
| `STEDER_FASE4_STI`, `STEDER_FASE4_REGEL <n>` | kun Python: en sti uden for den private rod, eller en regelovertrædelse | intet skrevet |
