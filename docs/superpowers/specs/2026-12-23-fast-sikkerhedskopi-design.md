# Fast sikkerhedskopi af database og billeder

Fund R39-38 (#860), #423 punkt 26, #622 trin 4. Status: godkendt af projektejeren 23/12. Kopien (del 1) og den faste kørsel (del 2) er bygget; gendannelse til et nyt projekt (del 3) er på vej.

## Hvorfor

Forsvinder databasen, mistes alt siden sidste kopi, og den tages i dag kun lige før en databaseændring. Når der bliver længere mellem
ændringerne, vokser hullet, uden at nogen mærker det. Billedfilerne har ingen beskrevet kopi; databasens kopi rummer kun oplysningerne om dem.
De nyere prod-scripts har heller ikke trinet med en kopi uden for maskinen, som B1 kræver (`docs/decisions.md` 2026-10-27).

**Målt 23/12:** databasen fylder 153 MB, og de 648 billedfiler 36 MB. Hver kopi kan derfor være komplet.

## Mål

1. Der findes altid en kontrolleret kopi af database **og** billeder, som højst er 8 dage gammel, på maskinen og uden for den.
2. Projektejeren får besked, når det ikke er tilfældet, også hvis scriptet slet ikke er startet.
3. En kopi kan blive til en fungerende side igen ved at følge en skrevet vejledning, som er øvet mindst én gang.
4. Ingen kopi, scriptet har lavet, bliver ældre end 90 dage, så længe der kommer en ny hver uge (projektejeren 24/12, jf. #783; før et halvt år). Den nyeste gode kopi slettes aldrig.

**Ikke mål:** kopi for hvert minut, betalt Supabase-plan (kan komme oveni), oprydning i de dumps, der allerede ligger i `~/.private`, og backup af
kode (git) eller af de private arbejdsmapper.

**Må aldrig ske:** ukrypterede data forlader maskinen; persondata eller filnavne fra billedlageret havner i en log, i git eller i en besked; en god kopi
slettes, før en nyere er kontrolleret; scriptet skriver i prod.

## Veje, der er overvejet

- **A. Automatisk på projektejerens Mac, ugentligt. Valgt 23/12.** Genbruger nøgle, server og kontrol, der allerede er i brug. Kører først, når Mac'en er tændt.
- **B. Samme script, startet i hånden.** Fravalgt: det glemmes, netop når der er stille.
- **C. Automatisk på GitHub.** Fravalgt: adgang til alle data, også om nulevende, ville ligge hos en tredjepart, i et offentligt repo.

## Sådan virker det

Ét script, `tools/sikkerhedskopi/sikkerhedskopi.zsh`, med fire kommandoer:

| Kommando | Gør |
|---|---|
| `kopi` | Tager, krypterer, sender, henter tilbage og kontrollerer én komplet kopi. Rydder derefter op |
| `status` | Siger, hvor gammel den nyeste kontrollerede kopi er, og hvor mange der findes. Læser kun |
| `installer` | Sætter den ugentlige kørsel og det daglige tjek op på Mac'en, eller opdaterer dem |
| `afinstaller` | Fjerner de to igen. Kopierne røres ikke |

### En kopi, trin for trin

1. **Klar?** Scriptets egne rester fra en afbrudt kørsel ryddes. Mindst 2 GB fri disk, nøglen passer til den offentlige nøgle, serveren svarer, og både database og
   `SUPABASE_URL` er det rigtige projekt. Er nettet ikke klar efter vågeblus, prøves der igen i nogle minutter, men ikke ved afvist login, certifikat eller ukendt server. Afviger Mac'ens ur over 5 minutter fra
   databasens, stoppes der, for uret bestemmer, hvad der slettes. En lås sikrer, at kun én kørsel er i gang.
2. **Database:** `pg_dump -Fc` gennem Session pooler på port 5432 med `sslmode=verify-full`, så det også
   kontrolleres, at det er Supabase i den anden ende ([Supabase](https://supabase.com/docs/guides/platform/ssl-enforcement)). Dumpet er ét samlet øjebliksbillede og kan tages, mens siden er i brug.
3. **Billeder:** alle filer i alle bøtter hentes med læsekald til Storage. Hver fil i dumpets `storage.objects` skal stå på listen fra
   Storage, ellers er listen afkortet, og kopien er ikke godkendt.
4. **Passer de sammen?** Medier med status `klar` og deres små udgaver skal have en fil, og en kontrolsum i `media` skal passe.
   - *Kunne ikke hentes*, eller forkert kontrolsum: ét nyt forsøg, derefter er kopien ikke godkendt.
   - *Findes heller ikke i Storage:* kopien godkendes med en advarsel og et antal. Ellers ville én ødelagt post stoppe alle kopier.
   - Ufærdige uploads (`kladde`, `fejlet`) og filer uden medie tælles kun.
5. **Er den rimelig?** Hele dumpet læses igennem (`pg_restore -f /dev/null`). Antal personer, fakta, medier og filer sammenlignes med forrige kopi. Er et af dem faldet
   mere end 10 %, beholdes kopien, der gives besked, og intet slettes, før projektejeren har set på det. Det samme gælder, også ved den
   første kopi, når over 10 % af de klare medier mangler en fil, medmindre antallet eller andelen ikke er steget siden den forrige gode kopi. Begge kopiers
   tal vises, før projektejeren bliver bedt om at godkende.
6. **Pak og kryptér:** dump, billeder og en indholdsliste (kontrolsummer, antal, størrelse, commit på main) samles i én fil og krypteres med `age` til projektejerens
   offentlige nøgle.
7. **Send** til SFTP-serveren under et midlertidigt navn.
8. **Hent tilbage**, sammenlign byte for byte, lås op, og kontrollér listen. Først nu får filen sit rigtige navn og er **kontrolleret**.
9. **Kvittering** ved siden af filen på serveren og i den lokale log: dato, størrelse, antal og kontrolsum. Ingen navne, stier eller id'er. Så kan man se, hvilke kopier der er
   gode, også når Mac'en er væk. Hele kvitteringen har et segl (HMAC-SHA256 med en nøgle afledt af age-nøglen). En kvittering uden rigtigt segl
   er ugyldig overalt, så en fremmed med adgang til serveren hverken kan bytte en kopi ud, skjule et fald eller få noget slettet.
10. **Ryd op:** ukrypterede mellemfiler slettes altid, også efter en fejl. Derefter gamle kopier efter reglen nedenfor.

Kopien ligger krypteret to steder: på serveren og i `~/.private/sikkerhedskopi/`. Mapper har rettigheden 700 og filer 600. Mellemfilerne ligger i en mappe, der er undtaget fra
Time Machine, så de ikke forlader maskinen ukrypteret efter et strømsvigt.

### Hvor længe gemmes kopier

- Alle gode kopier i 30 dage (projektejeren 24/12), så kopien fra lige før en prod-ændring ikke fjernes af den næste i samme uge.
- Derefter den nyeste kontrollerede kopi i hver af de seneste 8 kalenderuger og den første i hver måned. Ved hver ny kopi slettes alt over 83 dage, så intet når over 90. Tages der flere kopier i samme uge,
  tæller de som én, så en travl uge ikke skubber de andre ud.
- Der ryddes kun op efter en kontrolleret og rimelig ny kopi, kun i filer med scriptets eget navnemønster **og** en kvittering, og aldrig i den nyeste. Scriptets egne
  midlertidige filer på serveren ryddes efter 2 dage. Ville reglen fjerne den nye kopi eller den sidste gode, stoppes der, og intet slettes.
- Lykkes ingen kopier i lang tid, slettes de gamle altså ikke. Det daglige tjek siger til, når en kopi er over 90 dage.

Oprydningen er automatisk sletning, og godkendelsen af dette design er godkendelsen af den. Den rører aldrig andre filer.

### Rytme og besked

- To `launchd`-opgaver: `kopi` hver onsdag kl. 22 (projektejeren 23/12: en hverdagsaften er Mac'en oftest tændt) og et lille `status`-tjek flere gange om dagen og ved login. Var Mac'en i vågeblus, køres opgaven ved opvågning; var den
  slukket, springes tidspunktet over ([Apple](https://developer.apple.com/library/archive/documentation/MacOSX/Conceptual/BPSystemStartup/Chapters/ScheduledJobs.html)).
  Derfor de mange tjek, og derfor starter tjekket selv en kopi, når den nyeste er over 7 dage. Finder det låsen optaget, er det ikke en fejl.
- En besked på Mac'en, når en kopi fejler. Er den nyeste over 8 dage, kommer der en dialog, som bliver stående, for en almindelig besked kan være skjult af Fokus. Tjekket
  er en selvstændig opgave, så det også opdager, at den ugentlige aldrig er startet.
- `installer` kører hele klar-tjekket og en prøvebesked **gennem `launchd`**, som hverken har terminalens stier eller en åben SSH-nøgle. Virker det ikke dér, er installationen ikke
  færdig. Programmer kaldes med fuld sti. Opgaverne kræver, at projektejeren er logget ind på Mac'en.
- `installer` lægger en fast kopi af scriptet uden for repoet. Ellers ville den ugentlige kørsel bruge den gren, hovedmappen tilfældigt står på. `status` siger til, når
  den installerede udgave ikke er den på main.

### Før ændringer i prod og efter »Slet helt«

- **B1 opfyldes af `kopi` selv.** Nye prod-scripts bruger en kontrolleret kopi som restorepunkt, taget lige før. De stopper, hvis der er gemt noget siden (samme sammenligning af
  ændringssæt som i dag). Så findes hvert restorepunkt to steder. De gamle scripts ændres ikke.
- **»Slet helt« er først færdig, når en kontrolleret kopi er taget bagefter,** og først når billedfilerne er slettet (udbakken er tom), ellers kommer de med i den nye kopi.
  Tilføjes i `docs/runbooks/personsletning-prod.md`.

## Gendannelse

`docs/runbooks/gendan-fra-sikkerhedskopi.md` med to forløb.

**Én ting er gået galt** (noget er slettet eller ødelagt): kopien gendannes i en lokal base, og det tabte hentes derfra. Prod erstattes ikke.

**Alt er tabt:** et nyt Supabase-projekt i EU, i denne rækkefølge:

1. Luk projektets Data API, før der kommer data i det. Et nyt projekt giver ellers gæster adgang til nye tabeller.
2. Udvidelser og roller, derefter login-data (`auth`), derefter vores egne skemaer og data. `profiles` og andre tabeller peger på login-data. `auth` og `storage` findes i forvejen i
   et nyt projekt, så de gendannes særskilt ([Supabase](https://supabase.com/docs/guides/platform/migrating-within-supabase/backup-restore)). De præcise kommandoer fastlægges i øvelsen.
3. `db-rls.sql` og politikkerne på `storage`. Derefter sammenlignes rettigheder og politikker med dem i dumpet (`pg_restore -s`).
4. Auth-indstillinger (adresser, mail, captcha) sættes efter en liste i vejledningen; de er ikke med i en databasekopi.
5. Det, der er sket siden kopien, gennemgås og skjules (nedenfor).
6. Bøtten `media` oprettes som privat, og filerne lægges op, først når det er skjult (rækkefølgen er foreslået 24/12). Derefter prøves adgangen som gæst med læsekald: 0 nulevende.
   `db-verify.sql` lægger testrækker ind og køres derfor kun på en lokal kopi.
7. Data API åbnes, nye nøgler i Vercel og appen, og siden er tilbage.

**Det, der er skjult eller slettet, må ikke komme tilbage.** Databasen husker med vilje ikke, hvem der er slettet helt, og en ældre kopi ruller også valg som »privat« tilbage.

**Regel (foreslået 24/12, afventer projektejeren).** Den erstatter sammenligningen af to kopier, som tre kontroller i træk fandt nye huller i.

- Et nyt projekt gendannes altid fra den nyeste kopi, der kan pakkes ud og læses. En ældre lægges aldrig i det, når en nyere kan læses.
- Er noget i den nyeste ødelagt eller tomt, hentes netop det fra en ældre kopi i en lokal base, som i »Én ting er gået galt«, mens siden stadig er lukket.
- Kan den nyeste ikke læses, bruges den næste, og tidsrummet nedenfor bliver længere.
- Siden åbnes ikke, før projektejeren har gennemgået tiden siden kopien ud fra egne noter og mails: »Slet helt«, private og nulevende, det, der er rettet, fordi nogen bad om
  det, billeder, login-konti og redaktører. De skjules, før der åbnes. Intet værktøj finder dem.
- Alle login spærres, idet de lægges ind. Projektejerens eget åbnes lige før siden, med ny adgangskode; andres først, når »Slet helt« er gentaget.
- Alt, der skriver i det nye projekt, går gennem `tools/sikkerhedskopi/gendan.zsh`, som stopper, hvis projektet ikke er mærket med netop den kopi.
- Er databasen ændret, siden kopien blev taget, lægges ændringerne på før reglerne og gæstekontrollen.

**Øvelsen:** én fuld gendannelse i et tomt, lukket projekt i EU med en rigtig kopi. Vejledningen rettes undervejs, og tiden noteres. Projektet slettes samme dag.
Øvelsen lægger data om nulevende i et nyt projekt, så den kræver projektejerens særskilte ja på dagen.

## Hvad kan stadig gå galt

- **Mac og server rammes samtidig**, eller en fremmed får kontrol over Mac'en og sletter begge steder. Tager serverens udbyder egne øjebliksbilleder, dækker det. Skal undersøges.
- **Nøglen mistes.** Den ligger i `~/.private/age/` og i adgangskodemanageren. Øvelsen bruger den fra adgangskodemanageren, så vi ved, at den virker.
- **Op til en uges arbejde** kan gå tabt mellem to kopier. Efter en stor redigeringsdag kan `kopi` køres i hånden.
- **Mac'en er slukket i ugevis.** Så er der hverken kopi eller besked. Kun en overvågning uden for maskinen kan løse det; det fravælges nu og genbesøges, når medlemmer betaler.

## Overladt til byggeren

- Projekt-id, fejlkoder og oprydning ved afbrydelse følger formen i `tools/person-kreds-622-ddl/koer-blok.zsh`; krypteringen og rundturen følger `docs/runbooks/review-trin-b-prod.md`.
- Hemmeligheder læses som i de scripts. De må ikke stå i `launchd`-filerne, i kommandolinjen eller i loggen.
- Billederne hentes med `SUPABASE_SERVICE_ROLE` og kun med læsekald. S3-nøgler er ikke smallere ([Supabase](https://supabase.com/docs/guides/storage/s3/authentication)).
- Mac'en holdes vågen under en kopi (`caffeinate`).

## Bevis

- **Tests uden prod** (opdigtede data, lokal Postgres, falsk Storage og lokal mappe som server): en hel kopi; en fil, der ikke findes; en fil, der ikke kan hentes; en ufærdig upload; en forkert kontrolsum; en halvtom base; afbrudt upload; forkert nøgle;
  for lidt disk; to samtidige kørsler; `kill -9` midt i en kørsel. Efter hver fejl: ingen ukrypterede rester og ingen slettede kopier.
- **Oprydningen** prøves med et års opdigtede datoer og fremmede filer i mappen, som ikke må røres.
- **Første rigtige kopi** køres af projektejeren. Den gendannes lokalt, og antal personer, fakta og medier sammenlignes med prod.
- **Færdig**, når to ugentlige kørsler er lykkedes af sig selv, en fremkaldt fejl har givet besked, og øvelsen er gennemført.

## Rækkefølge

1. Scriptet med tests og projektejerens første kopi. Det alene lukker det største hul: billederne.
2. Den ugentlige kørsel og beskederne.
3. Vejledningen og øvelsen.
4. Kravet i skabelonen for prod-scripts og i sletningsvejledningen.

**mobil:** ikke relevant; intet i apperne ændres.
