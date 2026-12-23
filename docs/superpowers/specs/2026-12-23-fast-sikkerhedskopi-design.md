# Fast sikkerhedskopi af database og billeder

Fund R39-38 (#860), #423 punkt 26, #622 trin 4. Status: design til godkendelse; intet er bygget.

## Hvorfor

Forsvinder databasen, mistes alt siden sidste kopi, og den tages i dag kun lige før en databaseændring. Når der bliver længere mellem
ændringerne, vokser hullet, uden at nogen mærker det. Billedfilerne har ingen beskrevet kopi; databasens kopi rummer kun oplysningerne om dem.
De nyere prod-scripts har heller ikke trinet med en kopi uden for maskinen, som B1 kræver (`docs/decisions.md` 2026-10-27).

**Målt 23/12:** databasen fylder 153 MB, og de 648 billedfiler 36 MB. Hver kopi kan derfor være komplet.

## Mål

1. Der findes altid en kontrolleret kopi af database **og** billeder, som højst er 8 dage gammel, på maskinen og uden for den.
2. Projektejeren får besked, når det ikke er tilfældet, også hvis scriptet slet ikke er startet.
3. En kopi kan blive til en fungerende side igen ved at følge en skrevet vejledning, som er øvet mindst én gang.
4. Ingen kopi, scriptet har lavet, bliver ældre end et halvt år (183 dage).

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

1. **Klar?** Mindst 2 GB fri disk, nøglen passer til den offentlige nøgle, serveren svarer, og målet er det rigtige projekt. Ellers stop, før noget hentes.
   En lås sikrer, at kun én kørsel er i gang.
2. **Database:** `pg_dump -Fc` gennem Session pooler på port 5432 med `sslmode=require`. Dumpet er ét samlet øjebliksbillede og kan tages, mens siden er i brug.
3. **Billeder:** alle filer i alle bøtter hentes med læsekald til Storage.
4. **Passer de sammen?** Hver fil, som `media` og `media_variant` i dumpet peger på, skal være hentet. Har `media` en kontrolsum, skal den passe. En fil, der er
   uploadet eller slettet undervejs, giver ét nyt forsøg; mangler den stadig, er kopien ikke godkendt. Filer uden medie tælles kun.
5. **Pak og kryptér:** dump, billeder og en indholdsliste (kontrolsummer, antal, størrelse, commit på main) samles i én fil og krypteres med `age` til projektejerens
   offentlige nøgle.
6. **Send** til SFTP-serveren under et midlertidigt navn, som først ændres til det rigtige, når filen er hel.
7. **Hent tilbage**, sammenlign byte for byte, lås op, og kontrollér listen og `pg_restore --list`. Først nu er kopien **kontrolleret**.
8. **Kvittering** i den lokale log: dato, størrelse, antal filer og kontrolsum. Ingen navne, stier eller id'er.
9. **Ryd op:** ukrypterede mellemfiler slettes altid, også efter en fejl. Derefter gamle kopier efter reglen nedenfor.

Kopien ligger krypteret to steder: på serveren og i `~/.private/sikkerhedskopi/`. Mapper har rettigheden 700 og filer 600.

### Hvor længe gemmes kopier

- De 8 nyeste ugentlige og den første i hver af de seneste 6 måneder. Intet ældre end 183 dage.
- Der ryddes kun op efter en kontrolleret ny kopi, kun i filer med scriptets eget navnemønster **og** en linje i loggen, og aldrig i den nyeste.
- Lykkes ingen kopier i lang tid, slettes de gamle altså ikke. Det daglige tjek siger til, når en kopi er over 183 dage.

Oprydningen er automatisk sletning, og godkendelsen af dette design er godkendelsen af den. Den rører aldrig andre filer.

### Rytme og besked

- To `launchd`-opgaver: `kopi` hver søndag og et lille `status`-tjek hver dag. Var Mac'en på vågeblus, kører opgaven, når den vågner; var den slukket, tager det
  daglige tjek over og starter en kopi, når den nyeste er over 7 dage.
- En besked på Mac'en, når en kopi fejler, eller den nyeste er over 8 dage. Tjekket er en selvstændig opgave, så det også opdager, at den ugentlige aldrig er startet.
- `installer` lægger en fast kopi af scriptet uden for repoet. Ellers ville den ugentlige kørsel bruge den gren, hovedmappen tilfældigt står på. `status` siger til, når
  den installerede udgave ikke er den på main.

### Før ændringer i prod og efter »Slet helt«

- Prod-scripts tager fortsat deres eget dump og kræver derudover en kontrolleret kopi, der er højst 12 timer gammel. Det gælder nye scripts; de seks gamle ændres ikke.
- Lige efter »Slet helt« køres `kopi`. Så rummer den nyeste kopi ikke den slettede. Tilføjes i `docs/runbooks/personsletning-prod.md`.

## Gendannelse

`docs/runbooks/gendan-fra-sikkerhedskopi.md` med to forløb:

- **Én ting er gået galt** (noget er slettet eller ødelagt): kopien gendannes i en lokal base, og det tabte hentes derfra. Prod erstattes ikke.
- **Alt er tabt:** nyt Supabase-projekt i EU → database → billeder → login og roller → `db-verify.sql` og kontrol som gæst (0 nulevende synlige) → nye nøgler i Vercel og
  appen → adressen åbnes. Siden åbnes ikke, før gæstekontrollen er grøn.

**Slettede personer må ikke komme tilbage.** Databasen husker med vilje ikke, hvem der er slettet helt. Bruges en ældre kopi end den nyeste, sammenlignes personernes
id'er med den nyeste kopi; de, der mangler dér, gennemgås og slettes igen, før siden åbnes.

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
- Billederne hentes kun med læsekald. Findes der en smallere adgang end `SUPABASE_SERVICE_ROLE`, bruges den.

## Bevis

- **Tests uden prod** (opdigtede data, lokal Postgres, falsk Storage og lokal mappe som server): en hel kopi; en fil, der mangler; en forkert kontrolsum; afbrudt upload; forkert nøgle;
  for lidt disk; to samtidige kørsler. Efter hver fejl: ingen ukrypterede rester og ingen slettede kopier.
- **Oprydningen** prøves med et års opdigtede datoer og fremmede filer i mappen, som ikke må røres.
- **Første rigtige kopi** køres af projektejeren. Den gendannes lokalt, og antal personer, fakta og medier sammenlignes med prod.
- **Færdig**, når to ugentlige kørsler er lykkedes af sig selv, en fremkaldt fejl har givet besked, og øvelsen er gennemført.

## Rækkefølge

1. Scriptet med tests og projektejerens første kopi. Det alene lukker det største hul: billederne.
2. Den ugentlige kørsel og beskederne.
3. Vejledningen og øvelsen.
4. Kravet i skabelonen for prod-scripts og i sletningsvejledningen.

**mobil:** ikke relevant; intet i apperne ændres.
