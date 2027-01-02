# Køn fra bøgerne: Ahlefeldt (1929) og Bardenfleth (1948)

Sætter det køn, der er læst i bøgerne, på personer uden køn, og derefter på deres ægtefæller. Beslutningen står i `docs/decisions.md` (2027-01-02), baggrunden i issue #1012.
**Status: bygget og prøvet med opdigtede data. Ikke kørt i databasen.**

## Tal på listerne

| | Ahlefeldt | Bardenfleth |
|---|---|---|
| Poster | 1.380 | 95 |
| Sættes af reglen, hvis kønnet mangler | 1.301 | 74 |
| Sættes efter gennemsyn (kun læst af fornavnet) | 20 | 15 |
| Sættes ikke: kan være nulevende | 59 | 6 |

Ægtefællerne kommer oveni. Listerne har navne og ligger i det private kilderepo under `koen/`. De laves igen med `python3 koen/lav_lister.py <mappen med hovedrepoet>` derfra.

## Før kørslen

1. Ahlefeldts 11 grennavne er skrevet ind i Redaktionen. Kønnet er med til at afgøre, hvem der arver dem.
2. PR #1045 (godser og embeder) og #1042 (våben på en person) er kørt og merget, og ingen import eller udgivelse er i gang.
3. Kørslen er en ændring uden for importen. Derefter kan Ahlefeldt-importen ikke længere fortrydes som helhed. Det følger beslutningen 31/12 om at beholde den.

## Kørslen

Prøve i databasen; alt rulles tilbage igen. Vælg et tidspunkt uden andre ændringer, for de berørte personer er låst imens:

```bash
zsh tools/koen/koer.zsh ../danmarks-adels-aarbog-kilder/koen/daa-1929-ahlefeldt-saettes.json ../danmarks-adels-aarbog-kilder/koen/daa-1948-bardenfleth-saettes.json
```

Rapporten har antal, person-id'er og slægtsnavne, aldrig personnavne:

- **BOGENS PERSONER:** `saettes` og `har_samme_koen` er de gode. `har_andet_koen`, `samme_person_modsiger` og `aegtefaelle_modsiger` ændres ikke og skal ses efter. `poster_uden_person` skal være 0.
- **ÆGTEFÆLLER:** hvor mange der får køn, og hvem der ikke gør.
- **Slægtsnavne:** hvilke viste navne der skifter, og for hvor mange. Her skal kun stå grennavne, der er skrevet ind.

Ser prøven rigtig ud, tages en frisk sikkerhedskopi (`docs/runbooks/sikkerhedskopi.md`). Den samme kommando med `--jeg-mener-det` til sidst gemmer ændringen.

**Tid:** 11 sekunder lokalt for 1.380 opdigtede personer med Ahlefeldts slægtstræ og grennavne. Prod er ikke målt.

**Fortryd:** Rapportens to `change_set_id` fortrydes hver for sig, ægtefællerne først, med `red_fortryd_change_set`. Lokalt tog det 4 og 9 sekunder, så det kan være for langsomt til
knappen i Redaktionen. Så gøres det fra Mac'en.

## Forslag: køn i nye bøger

Ikke bygget. `tools/ny-udgave` og `tools/7b-importstart` ændres ikke før 13. januar.

**Anbefaling: samme script som et fast trin efter importen og før udgivelsen.** Importprogrammet og databasens funktioner ændres ikke.

1. **Udtrækket** skal have `koen` og `koen_kilde` (`bog` eller `udledt`) på alle poster, som i 1929. Bardenfleth havde det kun på 22 af 95, fordi udtrækket var lavet på en anden måde.
2. **Listen** laves med `tools/koen/koen_fordeling.py`, før importen begynder. Tidligere bøger bruges som støtte for fornavnene, så listen til gennemsyn bliver kortere for hver bog.
3. **Kontrollen** før importen stopper, hvis en post mangler køn og ikke står på listen til gennemsyn.
4. **Kørslen** af `tools/koen/koer.zsh` bliver et trin i vejledningen, efter at personerne er oprettet og før udgivelsen, så læserne aldrig ser bogen uden køn.

**Ulempen:** kørslen er en ændring uden for importen, så skal importen fortrydes som helhed bagefter, kan kønnene spærre for det. Det skal prøves på en kopi, før trinnet lægges ind.

**Fravalgt:** at udvide importens egen regel `koen-v1`. Databasen efterprøver i dag kun ni titelord og måtte have en ny regel og en databaseændring. Det er mere arbejde for samme resultat.
