# Sikkerhedskopien: tag den, se til den, få data tilbage

Forsvinder databasen eller billederne, er denne kopi vejen tilbage. **Den kører først af sig selv, når du har kørt
`installer`** (se »Den faste ugentlige kørsel«). Indtil da findes der kun de kopier, du selv tager. Bliver der længe mellem dem, mister
du alt siden den sidste.

Design: [fast sikkerhedskopi](../superpowers/specs/2026-12-23-fast-sikkerhedskopi-design.md).

## Hvad der bliver kopieret, og hvor det ligger

- **Med:** hele databasen (også login-konti) og alle billedfiler. Appens indstillinger hos Supabase og Vercel er ikke med, og det er
  koden heller ikke (den ligger i git).
- **Krypteret:** hver kopi er én fil, `daa-kopi-<dato>T<klokkeslæt>Z.tar.age` (tidspunktet er i UTC). Ved siden af ligger en
  kvittering (`.json`) med antal, størrelse, sha256 (filens »fingeraftryk«) og et **segl**. Kvitteringen rummer ingen navne.
- **Seglet** kan kun laves med din age-nøgle og dækker hele kvitteringen. Har nogen på serveren byttet en kopi ud eller rettet i en
  kvittering, passer det ikke, og værktøjet bruger ikke kopien. En kopi uden rigtigt segl kan ikke pakkes ud med værktøjet.
- **To steder:** på din Mac i `~/.private/sikkerhedskopi/kopier/` og på serveren i undermappen `sikkerhedskopi/` i din SFTP-mappe.
- **Hvor længe:** alle gode kopier i 30 dage, så kopien fra lige før en ændring stadig findes, hvis fejlen først opdages senere. Derefter
  den nyeste i hver af de seneste 8 uger (regnet fra i dag) og den første i hver måned. Ingen kopi bliver over 90 dage, når der tages én om ugen: der slettes ved hver ny kopi, og grænsen dér er 83 dage. Men
  **den nyeste gode kopi slettes aldrig**.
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
   først (`ssh-add <stien til nøglen>`), for scriptet kan ikke spørge. Den faste kørsel kræver en nøgle **uden** adgangskode, se
   »Den faste ugentlige kørsel«.
5. Python 3.11 eller nyere, PostgreSQL 17 og `age` fra Homebrew.
6. Mindst 2 GB fri disk.
7. Mac'ens ur er rigtigt (Systemindstillinger, »Indstil dato og tid automatisk«). Uret bestemmer, hvilke gamle kopier der slettes.

**Kun én Mac må tage kopier.** To Mac'er kan komme til at skrive oven i hinanden på serveren. Skifter du Mac, så hold op med at tage
kopier på den gamle, før den nye begynder. `udpak` må gerne køres fra en anden Mac.

## Kommandoerne til daglig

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

Ved den første kopi er der intet at sammenligne med: hold selv tallene op mod prod.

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

Stopper `kopi` med `FALD` eller `IKKE_RIMELIG`, er filen gemt begge steder, men tæller ikke som god, før du har set på tallene. De
står lige over `STOP`-linjen, de nye først og derefter den forrige gode kopis:

```
ANTAL person <tal>
…
BEMÆRK FORRIGE: daa-kopi-<tid>.tar.age
ANTAL forrige_person <tal>
…
STOP FALD: …
```

**Sammenlign dem dér, før du gør andet.** `godkend` spørger ikke; den godkender med det samme. Er du i tvivl, så vent. Intet bliver
slettet imens. Er faldet tilsigtet (fx fordi du har ryddet op), så kør først derefter:

```bash
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh godkend "daa-kopi-<tid>.tar.age"
```

```
ANTAL person <tal>
…
BEMÆRK FORRIGE: daa-kopi-<tid>.tar.age
ANTAL forrige_person <tal>
…
OK godkend: daa-kopi-<tid>.tar.age er godkendt begge steder
```

Bliver `godkend` afbrudt, så kør den igen. Den må også køres, hvis serverens kvittering mangler: er kopien hel begge steder,
genskabes kvitteringen ud fra den på Mac'en.

### udpak: lås en kopi op

```bash
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh udpak "daa-kopi-<tid>.tar.age" "$HOME/daa-udpak"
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

**Den ser ikke billedfiler, der er skiftet eller slettet direkte i Supabase Storage**, for dem står der intet om i databasens
ændringslog. Har du rørt filer dér, så tag en ny kopi, uanset hvad den siger.

## Den faste ugentlige kørsel

Når den er sat op, gør din Mac to ting af sig selv, så længe du er logget ind:

- **Hver onsdag kl. 22** tager den en kopi. Sover Mac'en, sker det, når den vågner. Er den slukket, springes det over.
- **Hver dag kl. 9, 13, 17 og 21, og når du logger ind,** ser et lille tjek efter. Er den nyeste gode kopi over 7 dage, tager tjekket selv
  en ny. Det rydder også ukrypterede rester væk efter en afbrudt kørsel.

Går alt godt, hører du ingenting. Ellers:

| Du ser | Det betyder | Gør |
|---|---|---|
| En kort besked øverst til højre | En kopi lykkedes ikke, eller noget skal ses efter. Koden er den samme som i tabellerne nedenfor. | Slå koden op. Tjekket prøver selv igen, når den nyeste kopi er over 7 dage. |
| Et vindue, der bliver stående | Den nyeste gode kopi er **over 8 dage**, eller en kopi venter på, at du siger god for den. Vinduet lukker selv efter 3,5 time og kommer igen ved næste tjek. | Gør det, der står. Nævner det `godkend`, så se tallene i loggen (nedenfor) først. |
| »… kopier er over 90 dage gamle« | En gammel kopi er ikke blevet slettet. Den kan rumme et navn, der skulle være væk. | Kør `kopi`, som rydder op. Kommer beskeden igen, så giv Claude den: kopien mangler nok en gyldig kvittering, og så sletter værktøjet den aldrig selv. |
| »… bruger ikke samme udgave som main, eller den er skadet« | Som regel: værktøjet er ændret, siden du installerede det. Kopierne tages stadig, men med den gamle udgave. | Kør `installer` igen. |
| »Den faste kørsel er ikke i orden: …« | Udgaven eller en af de to opgaver mangler. | Kør `installer` igen. |
| Et vindue: »Sikkerhedskopien kan ikke starte« | Værktøjet kom slet ikke i gang, fx fordi Python eller den installerede udgave mangler. | Kør `installer` igen; mangler Python, siger den det. |
| »… og advarslen kunne ikke vises« | En tidligere kørsel kunne ikke starte, og Mac'en ville heller ikke vise vinduet om det. | Kør `status`, og kør `installer` igen, hvis den nævner den faste kørsel. |
| »En anden kørsel er i gang netop nu« | Den nyeste kopi er gammel, men en ny er måske på vej. | Intet, medmindre vinduet kommer igen ved næste tjek. Så hænger kørslen: genstart Mac'en. |

**Mens en kopi venter på dit ja, tager den faste kørsel ingen nye**, heller ikke om onsdagen; i stedet kommer vinduet igen. Kører du selv
`kopi`, tages der en ny som altid. Er tallene forkerte, så find årsagen, og kør derefter selv `kopi`.

En automatisk kopi stoppes efter 6 timer, og tjekket venter højst 5 minutter på serveren, så en forbindelse, der hænger, ikke kan
holde en advarsel tilbage.

Er Mac'en slukket i ugevis, er der hverken kopi eller besked.

### Sæt den op

SFTP-nøglen skal kunne bruges uden adgangskode, for der er ingen til at taste den. Har din en, så lav en ny kun til dette:

```bash
ssh-keygen -t ed25519 -N "" -f ~/.ssh/daa_sikkerhedskopi
cat ~/.ssh/daa_sikkerhedskopi.pub
```

Læg den linje, der bliver vist, ind i serverens kontrolpanel (helst så nøglen kun må bruge SFTP), og ret `SFTP_KEY` i
`~/.private/sftp-dump.env` til `~/.ssh/daa_sikkerhedskopi`. Prøv med `status`. Gem også den nye nøgle uden for Mac'en.

Hent derefter main, og installér. Kør det fra roden af et checkout, der står på main:

```bash
git pull --ff-only
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh installer
```

```
OK installer: onsdag kl. 22 og fire daglige tjek
```

Undervejs kører den en prøve på samme måde, som Mac'en selv vil gøre det: den tjekker databasen, billedlageret, nøglen og serveren,
ser efter, at `pg_dump` er ny nok til databasen, lægger en tom fil på serveren og sletter den igen, og viser beskeden **»Prøve: beskeder fra sikkerhedskopien virker.«** Det tager højst
2 minutter. **Så du ikke beskeden,** så slå notifikationer til for »Script Editor« i Systemindstillinger under Notifikationer (den viser
beskeder for scripts), og kør `installer` igen.

**Se også efter »Tillad i baggrunden«** i Systemindstillinger under Generelt, Log ind-emner. Mac'en viser typisk en meddelelse om et nyt
emne, når du installerer. Se, hvilket navn opgaverne står under (det kan være et programnavn som `env` eller `sh`), og skriv det ned.
**Slår du det fra dér, kommer der hverken kopi eller besked**, og værktøjet kan ikke selv opdage det.

Lykkes prøven ikke, bliver intet ændret, og en tidligere installation kører videre. Bliver `installer` afbrudt undervejs, så kør den
igen; den gør resten færdig. Står der **`BEMÆRK STOPPET`**, er den faste kørsel gået i stå, også den gamle: genstart Mac'en, kør
`installer` igen, og se efter med `status`. Første tjek går i gang med det samme; er din
nyeste kopi over 7 dage, tager det en ny med det samme.

`installer` lægger en fast udgave af værktøjet i `~/.private/sikkerhedskopi/udgaver`; `app` er en genvej til den, der er i brug, og den forrige bliver liggende til næste gang. Så det er ligegyldigt, hvilken gren dit repo står
på bagefter. Kør samme kommandoer igen, når du får besked om en ny udgave.

### Se, om den kører

```bash
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh status
tail -40 ~/.private/sikkerhedskopi/log/kopi.log
tail -40 ~/.private/sikkerhedskopi/log/tjek.log
```

`status` viser den nyeste kopis alder og siger til, når den installerede udgave eller en af opgaverne mangler. `kopi.log` er onsdagens kørsler, `tjek.log` de daglige tjek og de kopier, de selv tager; dér står
tallene også, når en kopi venter på `godkend`. Loggene rummer ingen persondata og bliver ikke større end ca. 200 kB.

### Fremkald én fejl, så du ved, at beskeden kommer

Gør det én gang efter den første installation. **Vent først, til det første tjek er færdigt:** den sidste linje i `tjek.log` (se ovenfor) skal
være `OK tjek`. Ellers sker der ingenting, for Mac'en starter ikke et tjek til, mens det første kører. Tager det en kopi, kan det vare
længe. Du skjuler serverens indstillinger et øjeblik, så tjekket ikke kan begynde:

```bash
mv ~/.private/sftp-dump.env ~/.private/sftp-dump.env.skjult
launchctl kickstart gui/$(id -u)/dk.danmarksadelsaarbog.sikkerhedskopi.tjek
```

Inden for et minut skal der komme **både en kort besked og et vindue**, der begynder med »Det daglige tjek af sikkerhedskopien virker ikke:
OPSAETNING«. Kommer kun vinduet, så se efter notifikationerne ovenfor. Luk vinduet, **læg straks filen tilbage**, og se, at alt er i orden
igen:

```bash
mv ~/.private/sftp-dump.env.skjult ~/.private/sftp-dump.env
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh status
```

### Slå den fra

```bash
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh afinstaller
```

```
OK afinstaller: den faste kørsel er fjernet; kopierne er ikke rørt
```

Derefter er du tilbage til kun at have de kopier, du selv tager. Er en kopi i gang, siger den `STOP LAAST`; vent, og prøv igen. Siger den
`STOP LAUNCHD`, er en opgave ikke fjernet endnu; kør kommandoen igen.

## STOP-koder: kopien eller kommandoen blev ikke gennemført

Ved de fleste gælder: prøv én gang til. Kommer samme kode igen, så giv Claude hele `STOP`-linjen. Den rummer ingen persondata.

| Kode | Hvad det betyder | Hvad du gør |
|---|---|---|
| `AFBRUDT` | Kørslen blev stoppet (Ctrl-C eller lukket vindue). | Kør igen. |
| `APP` | (`installer`, `afinstaller`) Der ligger noget med navnet `app` i `~/.private/sikkerhedskopi`, som `installer` ikke selv har lavet. Det bliver ikke rørt. | Flyt det et andet sted hen, og kør kommandoen igen. |
| `AGE_OPSAETNING` | En testindstilling for nøglen mangler. Sker kun i testtilstand. | Fjern `SIKKERHEDSKOPI_TEST` og `SIKKERHEDSKOPI_ROD` fra Terminalen (åbn et nyt vindue). |
| `BESKED` | (`proeve`, en del af `installer`) Mac'en ville ikke vise en besked. | Kør `installer` igen. Bliver det ved, så giv Claude linjen. |
| `CAFFEINATE` | Scriptet kunne ikke holde Mac'en vågen. | Prøv igen. |
| `CERTIFIKAT` | Filen, der bruges til at kontrollere, at det er Supabase i den anden ende, mangler eller er ændret. | Hent repoet igen (`git status` viser, om filen er ændret). Omgå den ikke. |
| `DATABASE` | Databasen svarer ikke eller afviser. Linjen slutter med årsagen, når den er kendt; se »Årsagen sidst i linjen«. | Uden årsag: se, om projektet er sat på pause hos Supabase, og tjek linjerne i `~/.Renviron`. |
| `DISK` | Mac'en kunne ikke læse eller skrive en fil. | Tjek fri plads, og at den mappe, du har nævnt, ligger i en mappe, der findes. |
| `DUMP` | Databasen kunne ikke kopieres eller kopien ikke læses. Fx en databaseændring, der kørte samtidig. Linjen kan slutte med årsagen. | Se »Årsagen sidst i linjen«. Uden årsag: vent, til ændringen er færdig, og kør igen. |
| `FALD` | Personer, fakta, medier eller filer er faldet over 10 %, eller over 10 % af de klare medier mangler en fil (gælder også den første kopi). Kopien er gemt, intet er slettet. | Sammenlign tallene over `STOP`-linjen, og find ud af hvorfor. Er det i orden: `godkend`. Ellers rør intet, og gendan det tabte fra en ældre kopi. |
| `FILER` | Billeder kunne ikke hentes eller passer ikke med databasen. »Listen fra Storage mangler …« betyder, at Supabase ikke viste alle filer, eller at en fil blev slettet, mens kopien kørte. Der er ikke taget nogen kopi. | Prøv igen. Hjælper det ikke, så giv Claude linjen med tallene. |
| `FORBINDELSE` | En oplysning til databasen mangler i `~/.Renviron` eller er skrevet forkert. Der må kun stå én vært, og ingen komma, mellemrum, skråstreg eller `=`. | Ret linjen, som teksten nævner. |
| `FORKERT_PROJEKT` | `~/.Renviron` peger på et andet projekt end det rigtige. | Ret den. Intet er kopieret. |
| `GIT` | (`installer`) Repoet kan ikke læses. | Kør fra roden af repoet. |
| `HOME` | Terminalen har ingen hjemmemappe sat. | Åbn et nyt Terminal-vindue. |
| `IKKE_LOKAL` | Testtilstand peger på noget, der ikke er lokalt. Sker kun i testtilstand. | Åbn et nyt Terminal-vindue uden `SIKKERHEDSKOPI_`-variabler. |
| `IKKE_MAIN` | (`installer`) Mappen med værktøjet er ikke den samme som på main. Intet er installeret. | Skift til main, `git pull --ff-only`, og kør igen. |
| `IKKE_RIMELIG` | Kopien er gemt, men den forrige kopis tal mangler eller kan ikke bruges. | Sammenlign selv tallene over `STOP`-linjen med prod, og kør `godkend`, hvis de er rigtige. |
| `INGEN_KOPI` | Der er ingen god kopi (eller den nyeste er ikke godkendt). | Kør `kopi`. |
| `KOPI_AENDRET` | En kopi mangler eller er ikke den samme som i kvitteringen. Brug den ikke. | Tag en ny kopi, og brug en anden kopi til gendannelse. Giv Claude besked. |
| `KOPI_GAMMEL` | (`kraev-frisk`) Den nyeste kopi er over 12 timer gammel. | Kør `kopi`. |
| `KOPI_NYE_DATA` | (`kraev-frisk`) Der er gemt ændringer efter kopien. | Kør `kopi`. |
| `KRYPTERING` | Kopien kunne ikke krypteres. Intet er sendt. | Tjek, at `age` er installeret, og prøv igen. |
| `KUN_ET_STED` | Den nyeste gode kopi findes kun på Mac'en eller kun på serveren. | Kør `kopi`. |
| `KVITTERING` | Kvitteringen mangler eller er ugyldig (også forkert segl) mindst ét sted, så kopien kan ikke godkendes. | Tag en ny kopi. |
| `KVITTERING_AFVIGER` | De to kvitteringer er ikke ens. | Godkend ikke. Tag en ny kopi, og giv Claude besked. |
| `KVITTERING_FALSK` | (`udpak`) Kvitteringens segl passer ikke. Enten er kopien eller kvitteringen ændret på serveren, eller også er nøglefilen en anden end den, kopien blev taget med. Intet er hentet eller låst op. | Tjek, at `~/.private/age/daa-dump.key` er den rigtige. Er den det, så **brug ikke kopien**: vælg en anden, og giv Claude besked. |
| `KVITTERING_UENIG` | Mac og server er uenige om kopiens indhold. Noget er ændret. | Brug ikke den kopi. Vælg en anden, og giv Claude besked. |
| `LAAST` | En anden kørsel er i gang. | Vent, til den er færdig. |
| `LAUNCHD` | (`installer`, `afinstaller`) Mac'en ville ikke tage imod eller slippe en opgave. Ved `installer` står der en `BEMÆRK`-linje før: `UAENDRET` (den tidligere kørsel er i brug igen, og det er kontrolleret), `STOPPET` (den er helt eller delvist gået i stå) eller `FJERNET` (der er ingen fast kørsel). Står der ingen, er intet ændret. | Ved `STOPPET`: genstart Mac'en, og kør `installer` igen. Ellers: kør kommandoen igen, og genstart Mac'en først, hvis det ikke hjælper. Se efter med `status`. |
| `MANGLER` | (loggen) Den installerede udgave kunne ikke startes. | Kør `installer` igen. |
| `MAPPE_I_REPO` | Du ville pakke ud inde i et git-repo, hvor data kunne blive delt. | Vælg en mappe uden for repoet, fx `"$HOME/daa-udpak"`. |
| `MAPPE_I_ROD` | Du ville pakke ud i sikkerhedskopiens egen mappe. | Vælg en anden mappe. |
| `MAPPE_IKKE_TOM` | Mappen til udpakning har allerede indhold. | Vælg en tom eller ny mappe. |
| `NAVN` | Der findes allerede en kopi med samme tidspunkt. | Vent et øjeblik, og kør igen. |
| `NOEGLE` | Nøglefilen mangler, rummer ikke præcis én nøgle eller er ikke den aftalte. | Hent den rigtige fra adgangskodemanageren til `~/.private/age/daa-dump.key`. |
| `OPLAASNING` | Kopien kunne ikke låses op. | Tjek, at nøglefilen er den rigtige. Prøv ellers en anden kopi. |
| `OPSAETNING` | `~/.Renviron` eller `~/.private/sftp-dump.env` kan ikke læses. | Tjek, at filen findes. |
| `PAKKE` | Pakken rummer ikke det, den skal. Intet er pakket ud. | Brug en anden kopi, og giv Claude besked. |
| `PLADS` | Under 2 GB fri disk. | Frigør plads. |
| `PORT` | Databasens port i `~/.Renviron` er ikke 5432. | Brug Supabases »Session pooler« (port 5432). |
| `PROEVE` | (`installer`) Prøven mislykkedes. Efter kolon står prøvens egen kode og forklaring. Intet er ændret: en tidligere installation kører videre. | Slå prøvens kode op her. Står der »svarede ikke«, så prøv igen. |
| `PROGRAMMER` | (`installer`) `pg_dump`, `pg_restore` eller `age` kan ikke starte, eller `pg_dump` er ældre end databasen. | `brew upgrade postgresql@17 age`. Er databasen gået op i en ny hovedversion, så giv Claude linjen. |
| `PYTHON` | Den rigtige Python mangler. | `brew install python`. |
| `RESTER` | **Ukrypterede data kan ligge tilbage** på den sti, beskeden nævner. | Slet mappen med det samme. Har du flyttet den, så slet den, hvor den er nu. |
| `RUNDTUR` | Filen på serveren er ikke den, der blev sendt. Intet gammelt er slettet. | Kør igen. |
| `SFTP` | Serveren kan ikke nås eller afviser. Tallet efter `sluttede med kode` siger hvor: **`255`** er forbindelsen (net, login eller ukendt vært), **`1`** er selve filen eller mappen på serveren (mappen findes ikke, manglende rettighed eller ingen plads). | `255`: se »Årsagen sidst i linjen«, tjek nettet og punkt 4 under »Før den første kopi«. `1`: tjek `SFTP_DIR`, rettighederne og pladsen i serverens kontrolpanel. |
| `SFTP_NOEGLE` | (`installer`) Serveren afviste login. Den faste kørsel kan ikke taste en adgangskode, så nøglen skal kunne bruges uden. | Lav en nøgle uden adgangskode, se »Sæt den op«. Har den ingen, så tjek `SFTP_USER`, `SFTP_KEY` og nøglen i serverens kontrolpanel. |
| `SFTP_OPSAETNING` | En `SFTP_`-linje mangler eller er skrevet forkert. | Ret den linje, teksten nævner. |
| `SKADET` | Værktøjets egne filer er skadet, afkortet eller mangler. | Kør `installer` igen (fra et rent checkout af main). |
| `SLETTEREGEL` | En sikring slog til: oprydningen ville have fjernet den nyeste kopi. Den nye kopi er gemt, og intet er slettet. | Giv Claude linjen, før du tager flere kopier. |
| `STOERRELSE` | Kopien mangler eller har forkert størrelse, så den kan ikke godkendes. | Tag en ny kopi. |
| `STORAGE_HENT` | Et billede kunne ikke hentes. | Kør igen. |
| `STORAGE_LISTE` | Listen over billeder kunne ikke hentes. | Kør igen. Tjek `SUPABASE_SERVICE_ROLE`, hvis det gentager sig. |
| `STORAGE_OPSAETNING` | `SUPABASE_SERVICE_ROLE` mangler i `~/.Renviron`. | Tilføj linjen. |
| `TESTFLAG` | En testindstilling er kun halvt sat. | Åbn et nyt Terminal-vindue. |
| `TID` | En automatisk kopi tog over 6 timer og blev stoppet. Intet gammelt er slettet. | Tjek nettet, og kør selv `kopi`. |
| `TIME_MACHINE` | Mappen med ukrypterede data kunne ikke undtages fra Time Machine. Intet er skrevet i den. | Prøv igen. Ved `udpak`: vælg en mappe i din hjemmemappe. |
| `UKENDT_KOPI` | Der er ingen kopi med det navn. | Tjek navnet (se filerne i `~/.private/sikkerhedskopi/kopier/`). |
| `UR` | Mac'ens ur afviger over 5 minutter fra databasens. Intet er skrevet på serveren, og intet er slettet. | Slå »Indstil dato og tid automatisk« til, og kør igen. Er uret rigtigt (fx lige efter dvale), så prøv igen. |
| `UVENTET` | En fejl, scriptet ikke har forudset. | Giv Claude linjen. |

### Årsagen sidst i linjen

`DATABASE`, `DUMP` og `SFTP` kan slutte med en af disse. Programmernes egen tekst vises aldrig, for den kan rumme data.

| Årsag | Hvad du gør |
|---|---|
| certifikatet kunne ikke godkendes | Stop, og prøv fra et andet net (ikke et hotel eller en café). Bliver det ved, så giv Claude linjen. Omgå det ikke. |
| login blev afvist | Databasen: tjek `SUPABASE_PASSWORD` i `~/.Renviron`. Serveren: tjek `SFTP_USER` og `SFTP_KEY`, og kør `ssh-add <stien til nøglen>`, hvis nøglen har en adgangskode. |
| serveren er ukendt eller har et andet fingeraftryk | Log ind med `sftp` én gang i hånden, og sammenlign fingeraftrykket med det noterede. Er det skiftet uden varsel, så spørg udbyderen først. |
| PostgreSQL-programmerne er ældre end databasen | Opdatér dem: `brew upgrade postgresql@17`. Er databasen gået op i en ny hovedversion, så giv Claude linjen. |
| databasen giver ikke adgang til alt, der skal kopieres | Giv Claude linjen. |
| disken er fuld | Frigør plads på Mac'en. |
| serverens navn kan ikke slås op | Tjek nettet. Er det i orden, så tjek værtsnavnet i filen. |
| forbindelsen blev afvist | Tjek porten, og at projektet eller serveren kører. |
| serveren svarede ikke i tide | Tjek nettet, og prøv igen. |

## BEMÆRK-koder: noget, du skal vide, men det er ikke nødvendigvis en fejl

| Kode | Hvad det betyder | Hvad du gør |
|---|---|---|
| `BESKED_FEJLEDE` | (loggen) En besked kunne ikke vises på skærmen. | Tjek notifikationer i Systemindstillinger. |
| `BYTE_SIZE` | Så mange billeder har en anden størrelse end den, databasen har noteret. Kopien tages alligevel. | Giv Claude tallet. |
| `DIALOG_FEJLEDE` | (`status`, loggen) Værktøjet kunne ikke starte, og Mac'en ville heller ikke vise vinduet om det. Næste tjek siger det på skærmen og fjerner linjen. | Se i loggen hvorfor, og kør `installer` igen. |
| `FAST_KOERSEL` | (`status`) Den installerede udgave eller en af opgaverne mangler, eller Mac'en ville ikke svare på det. Der tages måske ingen faste kopier. | Kør `installer` igen. |
| `FJERNET` | (`installer`) Den første opsætning gik galt til sidst, og opgaverne er fjernet igen. Der tages ingen faste kopier. | Se `STOP`-linjen, og kør `installer` igen. |
| `FORRIGE` | (`kopi`, der stopper, og `godkend`) Den forrige gode kopi, hvis tal vises til sammenligning. | Sammenlign. |
| `GAMMEL_UDGAVE` | Den faste kørsel bruger ikke samme udgave som main, udgaven er skadet, eller det kan ikke afgøres (fx fordi repoet er flyttet). | Kør `installer` igen. |
| `GRUNDLAG_MANGLER` | Den forrige kopis tal kan ikke læses, så den nye kan ikke sammenlignes. | Se `IKKE_RIMELIG`. |
| `IKKE_GODKENDT` | En nyere kopi venter på, at du ser på den. | `godkend`, eller lad den ligge. |
| `INGEN_GOD_FORRIGE` | Der er ældre kopier, men ingen god. Den nye regnes som den første. | Sammenlign selv tallene med prod. |
| `KOPI_FREMTID` | Så mange kopier er dateret ude i fremtiden og tælles ikke med. | Tjek Mac'ens ur, og giv Claude besked. |
| `KOPI_GAMMEL` | Den nyeste gode kopi er over 8 dage gammel. | Kør `kopi`. |
| `KOPI_OEDELAGT` | En nyere kopi mangler eller har forkert størrelse. | Kør `kopi`, og giv Claude besked. |
| `KUN_ET_STED` | Så mange gode kopier findes kun ét sted. | Kør `kopi`, hvis den nyeste er en af dem. |
| `KUN_SERVERENS_KVITTERING` | (`udpak`) Der er ingen kvittering på Mac'en, så serverens bruges. | Se »På en ny Mac«. |
| `KVITTERING_UGYLDIG` | Så mange kvitteringer kan ikke læses eller har et forkert segl, fordi nogen eller noget har ændret dem. De tæller ikke med nogen steder: ikke som gode kopier, ikke til sammenligning og ikke, når gamle kopier vælges til sletning. Kopierne ved siden af slettes ikke. | Giv Claude tallet. Kommer det pludseligt, så skift adgangen til serveren. |
| `LAAST` | (loggen) En anden kørsel var i gang, da tjekket eller onsdagens kopi kom. | Intet. |
| `LISTET_UDEN_FIL` | Lageret nævner filer, der ikke findes, og som intet billede i databasen bruger. | Intet. |
| `MANGLER_I_STORAGE` | Så mange billeder står i databasen, men filen findes ikke. Kopien er god, men billedet er væk. | Se på det, når du har tid. |
| `MANGLER_STEGET` | Der mangler flere billeder end sidst. | Undersøg straks: en ældre kopi kan stadig have filerne. |
| `MAPPE_RETTIGHEDER` | Mappen på serveren er oprettet, men serveren ville ikke lukke den for andre brugere. Kopierne er stadig krypterede. | Sæt rettigheden til 700 i serverens kontrolpanel, hvis det kan lade sig gøre. |
| `OPRYDNING` | (`kopi`) Den nye kopi er god, men gamle kunne ikke ryddes væk. (`installer`) Noget midlertidigt blev liggende. | Intet; næste kørsel prøver igen. |
| `SERVER` | Serveren kan ikke nås; koden bagefter siger hvorfor. **`SERVER: TID`** betyder, at den ikke svarede inden for 5 minutter; det handler ikke om en kopi, der blev stoppet. | Ved `TID`: intet, tjekket spørger igen næste gang. Står den der flere gange i træk, så tjek nettet og serverens kontrolpanel. Ellers: se `STOP`-tabellen. |
| `START` | (loggen) Hvornår kørslen begyndte, i UTC. | Intet. |
| `STOPPET` | (`installer`) Mac'en ville hverken have de nye opgaver eller tage de gamle tilbage, eller det kan ikke ses. **Der tages måske ingen faste kopier, og der kommer måske ingen besked.** | Genstart Mac'en, kør `installer` igen, og se efter med `status`. |
| `UAENDRET` | (`installer`) Mac'en ville ikke have de nye opgaver. Den forrige udgave er i brug igen, og begge opgaver er kontrolleret. | Se `STOP`-linjen, og kør `installer` igen. |
| `UKRYPTERET` | (`udpak`) Mappen rummer ukrypterede data. | Slet den bagefter. |
| `VENTER_PAA_NETTET` | Databasen, billedlageret eller serveren svarer ikke endnu. Der prøves igen i højst 5 minutter. | Vent. |

## Når noget bliver afbrudt

- **Under `kopi`** (lukket vindue, strømsvigt): intet er tabt. Næste `kopi` eller tjek rydder selv de ukrypterede mellemfiler væk. Er den faste kørsel ikke sat op,
  og kører du ikke snart `kopi`, så slet mappen `~/.private/sikkerhedskopi/arbejde` med hånden.
- **Under `udpak`** (processen dræbt eller strømsvigt): **der kan ligge ukrypterede filer i den mappe, du valgte, og scriptet rydder
  dem aldrig væk.** Slet mappen selv: `rm -rf "$HOME/daa-udpak"`.

## På en ny Mac

Hele vejen fra en tom Mac til læsbare data. Du skal bruge det, du gemte uden for Mac'en (»Før den første kopi«). Alt køres i ét
Terminal-vindue. Vejledningen gælder en Mac med Apple-chip (scriptet bruger programmerne i `/opt/homebrew`).

**1. Installér programmerne.** Homebrew først (se brew.sh), derefter:

```bash
brew install git postgresql@17 age python
ls /opt/homebrew/bin/python3 /opt/homebrew/bin/age /opt/homebrew/opt/postgresql@17/bin/initdb /opt/homebrew/opt/postgresql@17/bin/pg_restore
```

Den sidste linje skal vise alle fire filer. Der skal ikke startes nogen Postgres-tjeneste. (Skal den nye Mac også tage kopier, så
kør desuden `brew link postgresql@17`.) Hent derefter repoet fra GitHub (`git clone` med adressen fra repoets side), og gå ind i
mappen med `cd`.

**2. Læg nøgler og indstillinger på plads.** Kun dig selv må kunne læse dem. `nano` åbner en tom fil to gange:
indsæt først age-nøglen, derefter `SFTP_`-linjerne. Gem hver gang med Ctrl-O og Enter, og luk med Ctrl-X.

```bash
mkdir -p ~/.private/age ~/.ssh
chmod 700 ~/.private ~/.private/age ~/.ssh
nano ~/.private/age/daa-dump.key
nano ~/.private/sftp-dump.env
chmod 600 ~/.private/age/daa-dump.key ~/.private/sftp-dump.env
```

Læg så SSH-nøglen i den fil, `SFTP_KEY`-linjen nævner, og kør `chmod 600` på den. Hedder din bruger noget andet på den nye Mac, så
ret stien i `SFTP_KEY`-linjen først. Er nøglen væk, så lav en ny med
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

Den nederste linje er den nyeste; navnet er det sidste stykke, `daa-kopi-<tid>.tar.age`. Hent kvitteringen til den
(erstat `<tid>` med tidspunktet fra navnet):

```bash
echo "get \"$SFTP_DIR/sikkerhedskopi/daa-kopi-<tid>.tar.age.json\" \"$HOME/kvittering.json\"" \
  | sftp -b - -P "${SFTP_PORT:-22}" -i "$SFTP_KEY" "$SFTP_USER@$SFTP_HOST"
cat "$HOME/kvittering.json"
```

Står der `"rimelig": false` **og** `"godkendt": false`, så har ingen sagt god for tallene: brug kopien før.

**5. Pak ud.** Erstat igen `<tid>`.

```bash
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh udpak "daa-kopi-<tid>.tar.age" "$HOME/daa-udpak"
```

`BEMÆRK KUN_SERVERENS_KVITTERING: 1` er ventet på en ny Mac: der er kun kvitteringen fra serveren. Seglet i den er kontrolleret med
din nøgle, før noget blev hentet, så du behøver ikke at have noteret noget om kopien. Siger den `STOP KVITTERING_FALSK`, så læs
tabellen; **omgå det ikke** ved at låse filen op med `age` selv, for så kører du måske en fremmeds data ind i databasen.

**6. Gendan** efter næste afsnit fra trin 2.

## Gendan i en lokal database

Til når noget er slettet eller ødelagt, og til at bevise, at kopien virker. Prod røres ikke. Er hele projektet tabt, så læs først
»Er hele Supabase-projektet tabt«. Brug samme Terminal-vindue hele vejen.

Databasen oprettes som en **engangsdatabase inde i udpakningsmappen**, ikke i Mac'ens almindelige Postgres. Mappen er allerede
undtaget fra Time Machine, og database, logfil og alle mellemfiler forsvinder, når mappen slettes. **Gør det samme dag** (trin 6).

**1. Pak ud** (se `udpak` ovenfor) i `"$HOME/daa-udpak"`.

**2. Start engangsdatabasen.** Ryd først indstillinger, der kunne pege et andet sted hen:

```bash
for v in $(env | grep -o '^PG[A-Z0-9_]*'); do unset $v; done
U="$HOME/daa-udpak"
B=/opt/homebrew/opt/postgresql@17/bin
P=54329
tmutil isexcluded "$U"
```

Der skal stå `[Excluded]`. Ellers stop. Start så databasen. Den kan kun nås gennem en fil i mappen (ikke over nettet), og den skriver
ingen data i sin log:

```bash
"$B/initdb" -D "$U/klynge" -U postgres -E UTF8 --locale=C --auth=trust > "$U/initdb.log"
LC_ALL=C "$B/pg_ctl" -D "$U/klynge" -l "$U/postgres.log" -w start -o "-k '$U' -p $P -c listen_addresses='' -c unix_socket_permissions=0700 -c log_min_messages=panic -c log_min_error_statement=panic -c log_statement=none -c log_min_duration_statement=-1 -c log_min_duration_sample=-1 -c log_duration=off -c log_transaction_sample_rate=0 -c log_parameter_max_length_on_error=0"
```

Kontrollér, før der kommer data i:

```bash
"$B/psql" -X -h "$U" -p $P -U postgres -d postgres -Atc "SELECT inet_server_addr() IS NULL"
"$B/psql" -X -h "$U" -p $P -U postgres -d postgres -Atc "SHOW data_directory"
"$B/psql" -X -h "$U" -p $P -U postgres -d postgres -Atc "SELECT current_setting('log_min_messages') || current_setting('log_min_error_statement') || current_setting('log_statement')"
```

Der skal stå `t`, en mappe, der ender på `daa-udpak/klynge`, og `panicpanicnone`. Står der andet, så gå til trin 6.

**3. Opret roller og en tom database.** Rollerne findes kun i engangsdatabasen.

```bash
for r in anon authenticated service_role; do
  "$B/psql" -X -q -h "$U" -p $P -U postgres -d postgres -c "CREATE ROLE $r NOLOGIN"
done
"$B/createdb" -h "$U" -p $P -U postgres daa_gendan
```

**4. Læg data ind.**

```bash
LC_ALL=C "$B/pg_restore" -h "$U" -p $P -U postgres --no-owner -d daa_gendan "$U/db.dump" 2> "$U/restore.fejl.txt"; echo "slutkode $?"
grep -cE '(^|[^A-Za-z0-9_])"?(public|private)"?\."?[a-z_]' "$U/restore.fejl.txt"
grep -oE 'COPY failed for table "[^"]*"|Command was: COPY [^ ]+' "$U/restore.fejl.txt"
```

En kopi fra Supabase giver normalt nogle fejl i Supabases egne dele. Det er i orden, når alt dette gælder:

- Slutkoden er `0`, eller den er `1` og sidste linje i fejlfilen begynder med `pg_restore: warning: errors ignored on restore:`.
- Tallet er `0`: ingen fejl i vores egne dele (`public` og `private`).
- Den sidste kommando skriver højst `Command was: COPY vault.secrets`. Den viser de tabeller, der ikke fik deres rækker. `vault.secrets`
  er Supabases boks til hemmeligheder; den kræver en udvidelse, som ikke findes på Mac'en, og den var tom i prod 24/12 2026. Tages
  boksen i brug, skal indholdet gemmes for sig.

Ellers er gendannelsen ikke hel. Tabelnavnene må du give Claude. Det beviser ikke alene, at alt er med; derfor trin 5. Fejlfilen kan
rumme persondata: send den ikke til nogen, heller ikke til Claude.

**5. Sammenlign antallene.**

```bash
"$B/psql" -X -h "$U" -p $P -U postgres -d daa_gendan -At -F ' ' -c "SELECT 'person', count(*) FROM public.person UNION ALL SELECT 'fact', count(*) FROM public.fact
  UNION ALL SELECT 'media', count(*) FROM public.media UNION ALL SELECT 'konti', count(*) FROM auth.users
  UNION ALL SELECT 'change_set', count(*) FROM public.change_set UNION ALL SELECT 'change_event', count(*) FROM public.change_event"
find "$U/filer" -type f | wc -l
"$B/psql" -X -h "$U" -p $P -U postgres -d daa_gendan -Atc "SELECT count(*) FROM auth.identities"
"$B/pg_restore" -a -n auth -t identities -f - "$U/db.dump" | awk '/^COPY /{i=1; next} /^\\\.$/{i=0} i' | wc -l
```

Tallene skal være de samme som `ANTAL`-linjerne fra `kopi` (tallet lige efter dem er `filer`). De to sidste tal
er login-identiteterne i databasen og i kopien; de skal være ens, ellers kan nogen af kontiene ikke logge ind. Første gang sammenlignes de også med prod: kør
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

**6. Ryd op, samme dag.** Alt i mappen rummer data om nulevende. Stop først databasen. Blokken virker også i et nyt vindue.

```bash
U="$HOME/daa-udpak"
B=/opt/homebrew/opt/postgresql@17/bin
"$B/pg_ctl" -D "$U/klynge" -m fast -w stop
"$B/pg_ctl" -D "$U/klynge" status
```

Der skal stå `pg_ctl: no server running`. Først derefter slettes mappen:

```bash
rm -rf "$HOME/daa-udpak"
rm -f "$HOME/kvittering.json"
```

## Er hele Supabase-projektet tabt

Vejledningen til et helt nyt Supabase-projekt kommer i en senere PR. Indtil da:

1. Pak kopien ud og gendan den lokalt som ovenfor. Så ved du, at data er der.
2. **Et nyt projekt skal holdes lukket, til adgangen er kontrolleret.** Slå Data API fra, *før* der kommer data i det, og lad hverken
   hjemmesiden eller appen pege på det. Et nyt projekt giver ellers gæster adgang til nye tabeller, og kopien rummer oplysninger om
   nulevende.
3. Åbn det først, når rettigheder og politikker er på plads og prøvet som gæst: 0 nulevende må kunne ses. Rækkefølgen står i designet
   under [»Alt er tabt«](../superpowers/specs/2026-12-23-fast-sikkerhedskopi-design.md#gendannelse). Tag Claude med på det.

## Den første kopi

Udfyldes af projektejeren efter den første rigtige kopi.

| Felt | Værdi |
|---|---|
| Dato | 24/12 2026 (`daa-kopi-20261224T080626Z.tar.age`) |
| Størrelse (`ANTAL bytes`) | 61.721.496 (ca. 62 MB) |
| Tid, kopien tog | ikke målt |
| Gendannet lokalt | 24/12 2026: alle syv antal og login-identiteterne ens; 139 fejl i Supabases egne dele, ingen i `public`/`private`; én tabel uden rækker, efter alt at dømme den tomme `vault.secrets` |
| sha256 (`OK sha256`) | `fa8e21637e30968eb31d7e84ecbbcb30acf75c56024bdee9a27a09e1e83d8e73` |
