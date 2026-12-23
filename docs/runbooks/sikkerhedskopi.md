# Sikkerhedskopien: tag den, se til den, få data tilbage

Forsvinder databasen eller billederne, er denne kopi vejen tilbage. **Intet kører af sig selv endnu.** Indtil den faste ugentlige
kørsel kommer i en senere PR, findes der kun de kopier, du selv tager. Bliver der længe mellem dem, mister du alt siden den sidste.

Design: [fast sikkerhedskopi](../superpowers/specs/2026-12-23-fast-sikkerhedskopi-design.md).

## Hvad der bliver kopieret, og hvor det ligger

- **Med:** hele databasen (også login-konti) og alle billedfiler. Appens indstillinger hos Supabase og Vercel er ikke med, og det er
  koden heller ikke (den ligger i git).
- **Krypteret:** hver kopi er én fil, `daa-kopi-<dato>T<klokkeslæt>Z.tar.age` (tidspunktet er i UTC). Ved siden af ligger en
  kvittering (`.json`) med antal, størrelse og sha256 (filens »fingeraftryk«). Kvitteringen rummer ingen navne.
- **To steder:** på din Mac i `~/.private/sikkerhedskopi/kopier/` og på serveren i undermappen `sikkerhedskopi/` i din SFTP-mappe.
- **Hvor længe:** den nyeste gode kopi i hver af de seneste 8 uger og den første i hver af de seneste 6 måneder. Intet ældre end et
  halvt år (183 dage), men **den nyeste gode kopi slettes aldrig**. Tager du flere kopier i samme uge, fjernes de mellemste
  igen. Det er meningen.
- **Hvornår der slettes:** kun lige efter en ny, god kopi. Fejler kopierne, bliver de gamle liggende.

## Før den første kopi

### Gem dette uden for Mac'en

Går Mac'en tabt, er det eneste, du har, det du har gemt et andet sted. Læg det i adgangskodemanageren:

| Gem | Mangler det, så … |
|---|---|
| **age-nøglen** (indholdet af `~/.private/age/daa-dump.key`) | … kan **ingen kopi nogensinde låses op**. Kopierne på serveren er værdiløse. |
| **SFTP-indstillingerne** (alle linjer i `~/.private/sftp-dump.env`) | … ved du ikke, hvor kopierne ligger. Du må finde oplysningerne hos serverens udbyder. |
| **SSH-nøglen** (filen, `SFTP_KEY` peger på), eller login til serverens kontrolpanel | … kan du ikke hente kopierne. Med adgang til kontrolpanelet kan du lægge en ny nøgle ind; uden begge dele er kopierne utilgængelige. |
| **`SUPABASE_`-linjerne** i `~/.Renviron` | … kan du stadig pakke ud og gendanne, men ikke tage nye kopier. Linjerne kan findes igen i Supabases kontrolpanel (adgangskoden kun ved at skifte den). |

Notér gerne også serverens fingeraftryk, så du kan kontrollere det ved første login fra en ny Mac.

### På den Mac, der tager kopierne

1. `~/.private/age/daa-dump.key` findes.
2. `~/.Renviron` har linjerne `SUPABASE_HOST`, `SUPABASE_USER`, `SUPABASE_PASSWORD` og `SUPABASE_SERVICE_ROLE`.
3. `~/.private/sftp-dump.env` har `SFTP_HOST`, `SFTP_USER`, `SFTP_DIR` og `SFTP_KEY` (og `SFTP_PORT`, hvis porten ikke er 22).
   Værdierne skal stå direkte, uden variabler og kommentarer på linjen.
4. Du har før logget ind på serveren fra denne Mac, så den er kendt. Har SFTP-nøglen en adgangskode, så læg den i nøgleagenten
   først (`ssh-add <stien til nøglen>`), for scriptet kan ikke spørge. En nøgle uden adgangskode er først nødvendig, når kopien skal
   køre automatisk.
5. Python 3.11 eller nyere, PostgreSQL 17 og `age` fra Homebrew.
6. Mindst 2 GB fri disk.

## De fem kommandoer

Kør dem i Terminal fra roden af repoet. Tallene og navnene nedenfor er eksempler: **erstat `<tid>`** med tidspunktet fra kopiens navn,
og behold anførselstegnene (uden dem læser Terminal `<` og `>` som noget andet). Går noget galt, står der `STOP <KODE>: …`, se
tabellen længere nede.

### kopi: tag en ny kopi

```bash
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi
```

```
OK kopi: daa-kopi-<tid>.tar.age kontrolleret begge steder
ANTAL person <tal>
ANTAL fact <tal>
ANTAL media <tal>
ANTAL konti <tal>
ANTAL change_set <tal>
ANTAL change_event <tal>
ANTAL filer <tal>
ANTAL bytes <tal>
OK sha256: <64 tegn>
```

Den kan være stille længe. Luk ikke vinduet. »Kontrolleret« betyder, at filen er hentet tilbage fra serveren, låst op og
sammenlignet med det, der blev sendt. Der kan stå `BEMÆRK`-linjer over `OK`, og `SLETTET lokalt: <tal>` / `SLETTET server: <tal>`,
når gamle kopier er ryddet væk.

### status: hvor gammel er den nyeste kopi?

```bash
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh status
```

```
OK nyeste: daa-kopi-<tid>.tar.age (<tal> dage gammel)
ANTAL lokalt <tal>
ANTAL server <tal>
```

Den læser kun. **Før den første kopi** skriver den `STOP INGEN_KOPI: der er ingen god kopi`; det er som det skal være. Kan serveren
ikke nås, skriver den kun `ANTAL lokalt <tal>` og `BEMÆRK SERVER: <KODE>`.

### godkend: sig ja til en kopi, hvor tallene ser forkerte ud

Stopper `kopi` med `FALD` eller `IKKE_RIMELIG`, er filen gemt begge steder, men tæller ikke som god, før du har set på tallene.
Er faldet tilsigtet (fx fordi du har ryddet op), så:

```bash
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh godkend "daa-kopi-<tid>.tar.age"   # erstat <tid>
```

```
ANTAL person <tal>
…
BEMÆRK FORRIGE: daa-kopi-<tid>.tar.age
ANTAL forrige_person <tal>
…
OK godkend: daa-kopi-<tid>.tar.age er godkendt begge steder
```

Sammenlign de nye tal med `forrige_`-tallene. Er du i tvivl, så vent: kør ikke `godkend`. Intet bliver slettet imens.

### udpak: lås en kopi op

```bash
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh udpak "daa-kopi-<tid>.tar.age" "$HOME/daa-udpak"   # erstat <tid>
```

```
OK udpak: daa-kopi-<tid>.tar.age er pakket ud i <mappen>
BEMÆRK UKRYPTERET: slet mappen bagefter med: rm -rf <mappen>
```

**Mappen rummer nu alle oplysninger ukrypteret, også om nulevende.** Vælg en tom eller ny mappe direkte i din hjemmemappe, ikke på
Skrivebordet eller i Dokumenter (de kan være synkroniseret til iCloud). Slet den, så snart du er færdig.

### kraev-frisk: er der en helt frisk kopi?

Bruges af scripts, der ændrer prod, men du kan også køre den selv.

```bash
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kraev-frisk
```

```
OK kopi_frisk: <stien til kopien>
OK kopi_sha256: <64 tegn>
```

Den siger kun OK, når den nyeste kopi er god begge steder, højst 12 timer gammel, og der ikke er gemt ændringer siden.

## STOP-koder: kopien eller kommandoen blev ikke gennemført

Ved de fleste gælder: prøv én gang til. Kommer samme kode igen, så giv Claude hele `STOP`-linjen. Den rummer ingen persondata.

| Kode | Hvad det betyder | Hvad du gør |
|---|---|---|
| `AFBRUDT` | Kørslen blev stoppet (Ctrl-C eller lukket vindue). | Kør igen. |
| `AGE_OPSAETNING` | En testindstilling for nøglen mangler. Sker kun i testtilstand. | Fjern `SIKKERHEDSKOPI_TEST` og `SIKKERHEDSKOPI_ROD` fra Terminalen (åbn et nyt vindue). |
| `CAFFEINATE` | Scriptet kunne ikke holde Mac'en vågen. | Prøv igen. |
| `CERTIFIKAT` | Filen, der bruges til at kontrollere, at det er Supabase i den anden ende, mangler eller er ændret. | Hent repoet igen (`git status` viser, om filen er ændret). Omgå den ikke. |
| `DATABASE` | Databasen svarer ikke, eller adgangskoden er forkert. | Se, om projektet er sat på pause hos Supabase, og tjek linjerne i `~/.Renviron`. |
| `DISK` | Mac'en kunne ikke læse eller skrive en fil. | Tjek fri plads, og at den mappe, du har nævnt, ligger i en mappe, der findes. |
| `DUMP` | Databasen kunne ikke kopieres eller kopien ikke læses. Fx en databaseændring, der kørte samtidig. | Vent, til ændringen er færdig, og kør igen. |
| `FALD` | Personer, fakta, medier eller filer er faldet over 10 %. Kopien er gemt, intet er slettet. | Find ud af hvorfor. Er det i orden: `godkend`. Ellers rør intet, og gendan det tabte fra en ældre kopi. |
| `FILER` | Billeder kunne ikke hentes eller passer ikke med databasen. | Prøv igen. Hjælper det ikke, så giv Claude linjen med tallene. |
| `FORBINDELSE` | En oplysning til databasen mangler i `~/.Renviron` eller er skrevet forkert. | Ret linjen, som teksten nævner. |
| `FORKERT_PROJEKT` | `~/.Renviron` peger på et andet projekt end det rigtige. | Ret den. Intet er kopieret. |
| `HOME` | Terminalen har ingen hjemmemappe sat. | Åbn et nyt Terminal-vindue. |
| `IKKE_LOKAL` | Testtilstand peger på noget, der ikke er lokalt. Sker kun i testtilstand. | Åbn et nyt Terminal-vindue uden `SIKKERHEDSKOPI_`-variabler. |
| `IKKE_RIMELIG` | Kopien er gemt, men der er ingen tal at sammenligne med. | Sammenlign tallene selv, og kør `godkend`, hvis de er rigtige. |
| `INGEN_KOPI` | Der er ingen god kopi (eller den nyeste er ikke godkendt). | Kør `kopi`. |
| `KOPI_AENDRET` | En kopi mangler eller er ikke den samme som i kvitteringen. Brug den ikke. | Tag en ny kopi, og brug en anden kopi til gendannelse. Giv Claude besked. |
| `KOPI_GAMMEL` | (`kraev-frisk`) Den nyeste kopi er over 12 timer gammel. | Kør `kopi`. |
| `KOPI_NYE_DATA` | (`kraev-frisk`) Der er gemt ændringer efter kopien. | Kør `kopi`. |
| `KRYPTERING` | Kopien kunne ikke krypteres. Intet er sendt. | Tjek, at `age` er installeret, og prøv igen. |
| `KUN_ET_STED` | Den nyeste gode kopi findes kun på Mac'en eller kun på serveren. | Kør `kopi`. |
| `KVITTERING` | Kvitteringen mangler eller er ugyldig det ene sted, så kopien kan ikke godkendes. | Tag en ny kopi. |
| `KVITTERING_AFVIGER` | De to kvitteringer er ikke ens. | Godkend ikke. Tag en ny kopi, og giv Claude besked. |
| `KVITTERING_UENIG` | Mac og server er uenige om kopiens indhold. Noget er ændret. | Brug ikke den kopi. Vælg en anden, og giv Claude besked. |
| `LAAST` | En anden kørsel er i gang. | Vent, til den er færdig. |
| `MAPPE_I_REPO` | Du ville pakke ud inde i et git-repo, hvor data kunne blive delt. | Vælg en mappe uden for repoet, fx `"$HOME/daa-udpak"`. |
| `MAPPE_I_ROD` | Du ville pakke ud i sikkerhedskopiens egen mappe. | Vælg en anden mappe. |
| `MAPPE_IKKE_TOM` | Mappen til udpakning har allerede indhold. | Vælg en tom eller ny mappe. |
| `NAVN` | Der findes allerede en kopi med samme tidspunkt. | Vent et øjeblik, og kør igen. |
| `NOEGLE` | Nøglefilen mangler eller er ikke den aftalte nøgle. | Hent den rigtige fra adgangskodemanageren til `~/.private/age/daa-dump.key`. |
| `OPLAASNING` | Kopien kunne ikke låses op. | Tjek, at nøglefilen er den rigtige. Prøv ellers en anden kopi. |
| `OPSAETNING` | `~/.Renviron` eller `~/.private/sftp-dump.env` kan ikke læses. | Tjek, at filen findes. |
| `PAKKE` | Pakken rummer ikke det, den skal. Intet er pakket ud. | Brug en anden kopi, og giv Claude besked. |
| `PLADS` | Under 2 GB fri disk. | Frigør plads. |
| `PORT` | Databasens port i `~/.Renviron` er ikke 5432. | Brug Supabases »Session pooler« (port 5432). |
| `PYTHON` | Den rigtige Python mangler. | `brew install python`. |
| `RESTER` | **Ukrypterede data kan ligge tilbage** på den sti, beskeden nævner. | Slet mappen med det samme. Har du flyttet den, så slet den, hvor den er nu. |
| `RUNDTUR` | Filen på serveren er ikke den, der blev sendt. Intet gammelt er slettet. | Kør igen. |
| `SFTP` | Serveren kan ikke nås eller afviser. | Tjek nettet og punkt 4 under »Før den første kopi«. Er serveren fuld, så frigør plads. |
| `SFTP_OPSAETNING` | En `SFTP_`-linje mangler eller er skrevet forkert. | Ret den linje, teksten nævner. |
| `STOERRELSE` | Kopien mangler eller har forkert størrelse, så den kan ikke godkendes. | Tag en ny kopi. |
| `STORAGE_HENT` | Et billede kunne ikke hentes. | Kør igen. |
| `STORAGE_LISTE` | Listen over billeder kunne ikke hentes. | Kør igen. Tjek `SUPABASE_SERVICE_ROLE`, hvis det gentager sig. |
| `STORAGE_OPSAETNING` | `SUPABASE_SERVICE_ROLE` mangler i `~/.Renviron`. | Tilføj linjen. |
| `TESTFLAG` | En testindstilling er kun halvt sat. | Åbn et nyt Terminal-vindue. |
| `TIME_MACHINE` | Mappen med ukrypterede data kunne ikke undtages fra Time Machine. Intet er skrevet i den. | Prøv igen. Ved `udpak`: vælg en mappe i din hjemmemappe. |
| `UKENDT_KOPI` | Der er ingen kopi med det navn. | Tjek navnet (se filerne i `~/.private/sikkerhedskopi/kopier/`). |
| `UVENTET` | En fejl, scriptet ikke har forudset. | Giv Claude linjen. |

## BEMÆRK-koder: noget, du skal vide, men det er ikke nødvendigvis en fejl

| Kode | Hvad det betyder | Hvad du gør |
|---|---|---|
| `BYTE_SIZE` | Så mange billeder har en anden størrelse end den, databasen har noteret. Kopien tages alligevel. | Giv Claude tallet. |
| `FORRIGE` | (`godkend`) Den forrige gode kopi, hvis tal vises til sammenligning. | Sammenlign. |
| `GRUNDLAG_MANGLER` | Den forrige kopis tal kan ikke læses, så den nye kan ikke sammenlignes. | Se `IKKE_RIMELIG`. |
| `IKKE_GODKENDT` | En nyere kopi venter på, at du ser på den. | `godkend`, eller lad den ligge. |
| `INGEN_GOD_FORRIGE` | Der er ældre kopier, men ingen god. Den nye regnes som den første. | Sammenlign selv tallene med prod. |
| `KOPI_FREMTID` | Så mange kopier er dateret ude i fremtiden og tælles ikke med. | Tjek Mac'ens ur, og giv Claude besked. |
| `KOPI_GAMMEL` | Den nyeste gode kopi er over 8 dage gammel. | Kør `kopi`. |
| `KOPI_OEDELAGT` | En nyere kopi mangler eller har forkert størrelse. | Kør `kopi`, og giv Claude besked. |
| `KUN_ET_STED` | Så mange gode kopier findes kun ét sted. | Kør `kopi`, hvis den nyeste er en af dem. |
| `KUN_SERVERENS_KVITTERING` | (`udpak`) Der er ingen kvittering på Mac'en, så serverens bruges. | Se »På en ny Mac«. |
| `KVITTERING_UGYLDIG` | Så mange kvitteringer kan ikke læses og springes over. | Giv Claude tallet. |
| `LISTET_UDEN_FIL` | Lageret nævner filer, der ikke findes, og som intet billede i databasen bruger. | Intet. |
| `MANGLER_I_STORAGE` | Så mange billeder står i databasen, men filen findes ikke. Kopien er god, men billedet er væk. | Se på det, når du har tid. |
| `MANGLER_STEGET` | Der mangler flere billeder end sidst. | Undersøg straks: en ældre kopi kan stadig have filerne. |
| `OPRYDNING` | Den nye kopi er god, men gamle kunne ikke ryddes væk. | Intet; næste kopi prøver igen. |
| `SERVER` | Serveren kan ikke nås; koden bagefter siger hvorfor. | Se `STOP`-tabellen. |
| `UKRYPTERET` | (`udpak`) Mappen rummer ukrypterede data. | Slet den bagefter. |

## Når noget bliver afbrudt

- **Under `kopi`** (lukket vindue, strømsvigt): intet er tabt. Næste `kopi` rydder selv de ukrypterede mellemfiler væk. Kører du den
  ikke snart, så slet mappen `~/.private/sikkerhedskopi/arbejde` med hånden.
- **Under `udpak`** (processen dræbt eller strømsvigt): **der kan ligge ukrypterede filer i den mappe, du valgte, og scriptet rydder
  dem aldrig væk.** Slet mappen selv: `rm -rf "$HOME/daa-udpak"`.

## På en ny Mac

Hele vejen fra en tom Mac til læsbare data. Du skal bruge det, du gemte uden for Mac'en (»Før den første kopi«). Alt køres i ét
Terminal-vindue. Vejledningen gælder en Mac med Apple-chip (scriptet bruger programmerne i `/opt/homebrew`).

**1. Installér programmerne.** Homebrew først (se brew.sh), derefter:

```bash
brew install git postgresql@17 age python
brew link postgresql@17
brew services start postgresql@17
ls /opt/homebrew/bin/python3 /opt/homebrew/bin/psql /opt/homebrew/bin/pg_restore /opt/homebrew/bin/age
```

Den sidste linje skal vise alle fire filer. Hent derefter repoet fra GitHub (`git clone` med adressen fra repoets side), og gå ind i
mappen med `cd`.

**2. Læg nøgler og indstillinger på plads.** Kun dig selv må kunne læse dem.

```bash
mkdir -p ~/.private/age ~/.ssh
chmod 700 ~/.private ~/.private/age ~/.ssh
nano ~/.private/age/daa-dump.key      # indsæt age-nøglen; gem med Ctrl-O og Enter, luk med Ctrl-X
nano ~/.private/sftp-dump.env         # indsæt SFTP_-linjerne
chmod 600 ~/.private/age/daa-dump.key ~/.private/sftp-dump.env
```

Læg så SSH-nøglen i den fil, `SFTP_KEY`-linjen nævner, og kør `chmod 600` på den. Er nøglen væk, så lav en ny med
`ssh-keygen -t ed25519 -f ~/.ssh/daa_sftp`, læg indholdet af `~/.ssh/daa_sftp.pub` ind i serverens kontrolpanel, og ret
`SFTP_KEY`-linjen. Har nøglen en adgangskode, så kør `ssh-add <stien til nøglen>`. `SUPABASE_`-linjerne skal du ikke bruge her.

**3. Log ind på serveren første gang, så den bliver kendt.**

```bash
set -a; source ~/.private/sftp-dump.env; set +a
sftp -P "${SFTP_PORT:-22}" -i "$SFTP_KEY" "$SFTP_USER@$SFTP_HOST"
```

Du bliver spurgt, om du stoler på serveren. Sammenlign fingeraftrykket med det, du har noteret eller ser i kontrolpanelet, svar
`yes`, og skriv `exit`.

**4. Find den nyeste kopi.** Der er ingen liste på den nye Mac, så spørg serveren (samme vindue):

```bash
echo "ls -1 \"$SFTP_DIR/sikkerhedskopi\"" \
  | sftp -b - -P "${SFTP_PORT:-22}" -i "$SFTP_KEY" "$SFTP_USER@$SFTP_HOST" | grep '\.tar\.age$' | tail -3
```

Den nederste linje er den nyeste; navnet er det sidste stykke, `daa-kopi-<tid>.tar.age`. Hent kvitteringen til den:

```bash
echo "get \"$SFTP_DIR/sikkerhedskopi/daa-kopi-<tid>.tar.age.json\" \"$HOME/kvittering.json\"" \
  | sftp -b - -P "${SFTP_PORT:-22}" -i "$SFTP_KEY" "$SFTP_USER@$SFTP_HOST"   # erstat <tid>
cat "$HOME/kvittering.json"
```

Står der `"rimelig": false` **og** `"godkendt": false`, så har ingen sagt god for tallene: brug kopien før. Har du noteret kopiens
sha256 (se nederst), så sammenlign med feltet `sha256`.

**5. Pak ud.**

```bash
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh udpak "daa-kopi-<tid>.tar.age" "$HOME/daa-udpak"   # erstat <tid>
```

`BEMÆRK KUN_SERVERENS_KVITTERING: 1` er ventet på en ny Mac: det er serverens egen oplysning om filen, der er brugt, og derfor
sha256-sammenligningen i trin 4.

**6. Gendan** efter næste afsnit fra trin 2. På en ny Mac mangler de lokale roller; trin 2 opretter dem.

## Gendan i en lokal database

Til når noget er slettet eller ødelagt, og til at bevise, at kopien virker. Prod røres ikke. (Gendannelse til et helt nyt
Supabase-projekt får sin egen vejledning.) Brug samme Terminal-vindue hele vejen.

**1. Pak ud** (se `udpak` ovenfor) i `"$HOME/daa-udpak"`.

**2. Sørg for, at du kun taler med Mac'ens egen database.**

```bash
for v in $(env | grep -o '^PG[A-Z0-9_]*'); do unset $v; done
psql -X -d postgres -Atc 'SELECT inet_server_addr() IS NULL'
```

Der skal stå `t`. Står der andet, så stop her.

```bash
psql -X -d postgres -Atc "SELECT count(*) FROM pg_roles WHERE rolname IN ('anon','authenticated','service_role','postgres')"
```

Der skal stå `4`. Står der mindre (fx på en ny Mac), så opret dem, der mangler, og tæl igen. Rollerne kan ikke logge ind, og
roller, der findes i forvejen, ændres ikke:

```bash
for r in anon authenticated service_role postgres; do
  if [ -z "$(psql -X -d postgres -Atc "SELECT 1 FROM pg_roles WHERE rolname = '$r'")" ]; then
    psql -X -d postgres -c "CREATE ROLE $r NOLOGIN"
  fi
done
```

**3. Slå den automatiske sikkerhedskopiering fra, før der oprettes noget.** Den gendannede database ligger ukrypteret i Postgres'
egen mappe, og den mappe er **ikke** undtaget fra Time Machine. Se først, om den er slået til:

```bash
defaults read /Library/Preferences/com.apple.TimeMachine AutoBackup
```

`1` betyder til; `0` eller en fejl om, at værdien ikke findes, betyder fra (spring så videre, og slå den ikke til bagefter). Står der
`1`, så giv først Terminal fuld diskadgang (Systemindstillinger > Anonymitet & sikkerhed > Fuld diskadgang, og åbn Terminal igen),
og kør:

```bash
sudo tmutil disable
defaults read /Library/Preferences/com.apple.TimeMachine AutoBackup
```

Der skal nu stå `0`. Bruger du andre programmer til sikkerhedskopi af hele Mac'en, så sæt dem også på pause. **Slet databasen samme
dag** (trin 7), og slå først derefter til igen.

**4. Opret en tom database, og slå logningen fra på den, før der kommer data i.** Ellers kan en fejlbesked skrive persondata i
Postgres' log.

```bash
createdb daa_gendan
for g in log_min_messages=panic log_min_error_statement=panic log_statement=none log_min_duration_statement=-1 \
         log_min_duration_sample=-1 log_duration=off log_transaction_sample_rate=0 log_parameter_max_length_on_error=0; do
  psql -X -q -d postgres -c "ALTER DATABASE daa_gendan SET ${g%%=*} = '${g#*=}'"
done
psql -X -d daa_gendan -Atc "SELECT current_setting('log_min_messages') || current_setting('log_min_error_statement') || current_setting('log_statement')"
```

Der skal stå `panicpanicnone`. Ellers stop.

**5. Læg data ind.**

```bash
LC_ALL=C pg_restore --no-owner -d daa_gendan "$HOME/daa-udpak/db.dump" 2> "$HOME/daa-udpak/restore.fejl.txt"; echo "slutkode $?"
grep -cE '(^|[^A-Za-z0-9_])"?(public|private)"?\."?[a-z_]' "$HOME/daa-udpak/restore.fejl.txt"
```

En kopi fra Supabase giver normalt nogle fejl i Supabases egne dele. Det er i orden, når begge gælder: slutkoden er `0`, eller den er
`1` og sidste linje i fejlfilen begynder med `pg_restore: warning: errors ignored on restore:`; og det andet tal er `0`. Ellers er
gendannelsen ikke hel. Fejlfilen kan rumme persondata: send den ikke til nogen, heller ikke til Claude.

**6. Sammenlign antallene.**

```bash
psql -X -d daa_gendan -At -F ' ' -c "SELECT 'person', count(*) FROM public.person UNION ALL SELECT 'fact', count(*) FROM public.fact
  UNION ALL SELECT 'media', count(*) FROM public.media UNION ALL SELECT 'konti', count(*) FROM auth.users
  UNION ALL SELECT 'change_set', count(*) FROM public.change_set UNION ALL SELECT 'change_event', count(*) FROM public.change_event"
find "$HOME/daa-udpak/filer" -type f | wc -l
```

Tallene skal være de samme som `ANTAL`-linjerne fra `kopi` (det sidste tal er `filer`). Første gang sammenlignes de også med prod: kør
samme `SELECT` i Supabases SQL Editor, og `SELECT count(*) FROM storage.objects` for filerne. Er der redigeret siden kopien, kan
prod være lidt foran.

**Skal du finde et bestemt billede:** filerne ligger som `filer/<bøtte>/<nummer>` uden navne. `indhold.json` fortæller, hvilket
nummer der er hvilken fil (`boette` og `sti`):

```bash
python3 -c 'import json, sys
for nr, f in json.load(open(sys.argv[1], encoding="utf-8"))["filer"].items():
    print("filer/" + f["boette"] + "/" + nr, f["sti"], sep="\t")' "$HOME/daa-udpak/indhold.json"
```

Listen kan rumme navne på personer; send den ikke videre.

**7. Ryd op, samme dag.** Alt det her rummer data om nulevende.

```bash
dropdb daa_gendan
rm -rf "$HOME/daa-udpak"
rm -f "$HOME/kvittering.json"
```

Stod der `1` i trin 3, så slå sikkerhedskopieringen til igen, og se, at der står `1`:

```bash
sudo tmutil enable
defaults read /Library/Preferences/com.apple.TimeMachine AutoBackup
```

## Den første kopi

Udfyldes af projektejeren efter den første rigtige kopi.

| Felt | Værdi |
|---|---|
| Dato | |
| Størrelse (`ANTAL bytes`) | |
| Tid, kopien tog | |
| sha256 (`OK sha256`) | |
