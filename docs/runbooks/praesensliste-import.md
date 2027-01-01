# Import af en trykt præsensliste (#883)

`tools/praesensliste-import/liste.py` fører én præsensliste fra `plan.json` til et udgivet tillæg. Hvordan planen laves, står i `/daa-presens`
(`.claude/skills/daa-presens/SKILL.md`, punkt 1-7). Kernens egne regler og fejl står i [tillægskernen](2026-12-26-tillaegskerne-ddl.md), afsnit 6 og 7.

## Rækkefølgen for flere lister

**Én liste ad gangen, den ældste først.** En liste er helt færdig i prod (`efter` er grøn, og `--optael` er kørt), før arket til den næste laves: det
næste ark skal se det, den forrige har skrevet. Skal noget tages tilbage, er det den **nyeste** liste først.

For hver liste: først hele vejen på en frisk kopi af prod, så i prod.

## Før du begynder

Hver liste har sin egen private mappe (`chmod 700`, uden for git eller ignoreret) med `plan.json`, `importklar.json` og `liste.json`:

```json
{"noegle": "opdigtet-1901", "kilde": {"titel": "Opdigtet præsensliste", "udgave": "1901", "aar": 1901},
 "maerke": "Præsensliste over nulevende, DAA 1901", "citat": "DAA 1901, s. {page_from}", "stamtavle": {"id": 1, "udgave": "2018-20"},
 "plan_udgave": "daa:1901"}
```

`noegle` er kildens og importens navn i basen og kan ikke skiftes bagefter. `stamtavle` er den kilde, listens poster er genkendt på.
`plan_udgave` er feltet `udgave` i `plan.json`, skrevet af i hånden: passer de ikke sammen, hører filerne til hver sin liste, og alt stopper, før noget skrives.

**I prod kræver to ting projektejerens særskilte ja for hver liste:** `kilde` (mærket kan aldrig fjernes, og efter det første kan sletteblokken ikke rulles
tilbage, se [sletning af bogens tekst](bogtekst-sletning-prod.md)) og `udgiv`.

**Gem listens mappe, også når listen er udgivet.** `efter` og `fortryd` kan ikke bruges uden den: arket, tillægget er udgivet med
(`prod/udgivet-ark.json`), findes kun dér; basen har kun dets sum. Tag en kopi af hele mappen lige efter `udgiv`, et sted der er lige så privat.

**To slægter i samme bind** er to lister med hver sin mappe og hver sin `noegle`; `udgave` må gerne være den samme.

## Trinnene

```bash
python3 tools/praesensliste-import/liste.py <trin> --mappe <mappe> --kopi <lokal base>
python3 tools/praesensliste-import/liste.py <trin> --mappe <mappe> --prod
```

| Trin | Hvad sker der | Skal have `--skriv` |
|---|---|---|
| `kilde` | Listens kilderække og mærket | ja |
| `opret` | Profilerne og importen | ja |
| `forbered` | Bogens tekst og forslagene som private rækker; ingen læser ser dem | ja |
| `ark` | Arket. Læs `spoergsmaal.txt` (eller `ark.html`), og svar i `kernesvar.json` | |
| `synlighed` | Ville nogen blive synlig eller skjult? | |
| `proev` | Hele udgivelsen, rullet tilbage. Tid og antal | |
| `udgiv` | Prøven igen, og så skrivningen | ja |
| `efter` | De rækker, der står i basen nu, mod arkets tal, og hvem læserne ser. Kør derefter `tools/vielse-tekst-ddl/koer-blok.zsh --optael` | |
| `fortryd` | Alt, læserne kan se af tillægget, tilbage. **Listens tekst og forslag bliver** (se nederst) | ja |
| `status` | Hvad basen selv siger. Skriver aldrig | |

Uden `--skriv` er de skrivende trin en prøve, der rulles tilbage. I prod skal en skrivning også have `--jeg-mener-det` og en
[frisk sikkerhedskopi](sikkerhedskopi.md). `synlighed`, `proev`, `udgiv` og `fortryd` opdaterer først databasens statistik
(`ANALYZE`); i prod sker det kun med `--jeg-mener-det`, så brug det også til `synlighed`, `proev` og prøven af `fortryd`. Prøver i prod holder redaktørerne ude, mens de kører: brug dem, når ingen redigerer. Regn med 2-3 minutter for en liste med 80 personer; prods server er 3-5 gange langsommere end en lokal kopi. `udgiv` prøver først og skriver så, og tager derfor det dobbelte.

Alle trin kan køres igen. Alt, der er lavet af en base, ligger i `<mappe>/kopi-<base>/` eller `<mappe>/prod/`, og `log/` dér har den fulde udskrift. Den kan
rumme navne og må ikke sendes videre. Skærmen viser kun antal, id'er, summer og koder.

`udgiv` stopper, hvis pakken ikke er den, `proev` var grøn med, eller hvis prøven tog over 180 sekunder (serveren stopper udgivelsen efter 360). I prod skal en kopi også have en
grøn prøve med samme plan, samme `liste.json` (byte for byte) og samme antal af hver slags. Id'er og pakkens sum er forskellige i de to baser og sammenlignes ikke, så læs også arket i prod.

**Svarene fra kopien kan ikke kopieres til prod.** Spørgsmål om titler, datoer og vielser har id'er, der er forskellige fra base til base. Svar igen i prods egen
`kernesvar.json` med kopiens `afgoerelser.txt` ved siden af.

## Når noget stopper

| Kode | Hvad gør du |
|---|---|
| `LISTE_UDFALD_UKENDT` (exit 3) | Forbindelsen røg, eller du trykkede Ctrl-C, under eller lige efter en skrivning. Vent et minut, kør `status`, og kør så samme trin igen: det spørger basen først |
| `LISTE_STADIG_I_GANG` | Den forrige kørsel arbejder stadig i basen. Vent |
| `LISTE_SYNLIGHED` | Skriv fødsels- eller dødsdatoen for de nævnte id'er i Redaktionen, og kør `ark` igen. Tillægget må ikke selv ændre, hvem der kan ses |
| `LISTE_PAKKE_AENDRET` | Svar, ark eller base er ændret siden prøven. Den nye pakke er nu prøvet; se tallene, og kør `udgiv` igen |
| `TILLAEG_TIDSGRAENSE` | Serveren stoppede efter 360 sekunder. Kør trinnet igen med frisk statistik (i prod med `--jeg-mener-det`), når serveren har lidt at lave |
| `LISTE_FOR_LANGSOM` | Vent, til serveren er hurtigere, og kør `proev` igen |
| `LISTE_KILDE_UDEN_NOEGLE` | Basen har en præsensliste med samme udgave og uden nøgle. Det kan være den samme liste, lagt ind i hånden; se på den først |
| `LISTE_FORKERT_BASE` | Basen med det navn er en anden end sidst (fx en ny kopi). Omdøb undermappen, og begynd forfra mod den nye |
| `LISTE_PLAN_UDGAVE` | `liste.json` og `plan.json` hører til hver sin liste. Ret den forkerte |
| `LISTE_JSON_AENDRET` | `liste.json` er rettet efter `opret`. Læg den gamle tilbage; på en kopi kan du også begynde forfra |
| `LISTE_REDAKTOER` | Basen skal have præcis én redaktør |

**Planen er ændret**, efter at `opret` er skrevet: importen kan kun bruges med sin egen plan. På en kopi: lav en ny kopi, og begynd forfra. I prod: stop, og spørg.
Bogens poster er da måske allerede skrevet, og de kan ikke læses ind én gang til fra samme kilde (`RECORD_HELPOST_AMBIGUOUS`).

**`fortryd` lige efter `forbered`** kræver et besvaret ark. Ingen læser kan se det forberedte, så det kan også blive liggende.

**`fortryd` sletter ikke listens tekst.** Det, `forbered` skrev (posternes ordlyd, personaer og forslag om nulevende), bliver i de private tabeller sammen med
kilden, mærket, profilerne og bogføringen. Ingen læser kan se det, men det er i basen og i sikkerhedskopierne. Skal teksten om én person væk, sker det med
[sletning af bogens tekst](bogtekst-sletning-prod.md).

**En liste, der er fortrudt, kan ikke udgives igen med dette script** uden videre; se [tillægskernen](2026-12-26-tillaegskerne-ddl.md), afsnit 7, om `red_genaabn_import`. Den vej er ikke prøvet her.
