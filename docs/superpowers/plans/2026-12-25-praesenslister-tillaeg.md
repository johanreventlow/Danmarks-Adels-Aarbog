# Tillæg fra præsenslister: plan

> **For agentic workers:** REQUIRED SUB-SKILL: `superpowers:subagent-driven-development` eller `superpowers:executing-plans`. Trin har afkrydsningsfelter.

**Mål:** Én præsensliste bliver til ét ark og én import, der opdaterer dem, vi har, og opretter nye børn og ægtefæller.
**Design:** [praesenslister-kendte-personer-design.md](../specs/2026-12-24-praesenslister-kendte-personer-design.md) (T1-T8, N1-N7). **Sag:** #883.
**Arkitektur:** En lokal planlægger afgør, hvad listen betyder, mod en *basis* (det, vi har). Den skriver en plan-fil, arket bygges af den, og databasens skrivere udfører den.
Samme planlægger bruges med to baser: stamtavlens udtræk (nu) og et udtræk af databasen (senere).
**Teknik:** Python 3 stdlib, pytest. Databasedelen: PL/pgSQL og R som 7b.

**Del A (lokale værktøjer) er beskrevet i detaljer og kan bygges nu.** Den rører ikke databasen, web eller mobil. **Del B (databasen) er kun rammer med adgangskrav:** 7b's import
kører, og Bardenfleths ændringer rammer de samme skrivere, så linjer og signaturer ville være forældede, før de blev brugt. Del B får sin egen detaljerede plan, når kravene er opfyldt.

## Fælles krav

- Repoet er offentligt. Tests bruger kun opdigtede personer. Ingen navne, datoer eller steder fra listerne i kode, tests, commits, PR'er eller udskrift. Stdout er kun antal og fejlkoder.
- Filer med bogens indhold skrives med `write_private_replace` (0600) i `work_praesensliste_*/`, som git ignorerer. `ark.html` og svar i mappen overskrives aldrig.
- Kun Claude læser bogteksten. Codex må se kode og opdigtede data.
- Tvivl bliver et kort. Programmet gætter ikke, og intet forsvinder stille: hver person, påstand og relation i eksporten ender i netop ét udfald.
- Bopæl er aldrig med. `levende` på en person, vi har, ændres aldrig.
- PR'er med del A må flettes af Claude ved grøn CI og en uafhængig gennemgang uden åbne fund. **PR'er med del B forbliver kladder til projektejeren.**

## Filer i del A

| Fil | Ansvar |
|---|---|
| `.claude/skills/daa-presens/scripts/presens_basis.py` (ny) | Læser det, vi har, til ét format; i del A fra stamtavleudtræk |
| `.claude/skills/daa-presens/scripts/presens_tillaeg.py` (ny) | Planlæggeren: personer, familier, påstande → `tillaeg.json` |
| `.claude/skills/daa-presens/scripts/presens_tillaeg_ark.py` (ny) | Ark og svarkontrol |
| `.claude/skills/daa-presens/scripts/test_presens_tillaeg.py`, `test_presens_tillaeg_ark.py` (nye) | Opdigtede slægter |
| `.claude/skills/daa-presens/SKILL.md` | Kørselsrækkefølgen |

Kør alle tests: `python3 -m pytest .claude/skills/daa-presens/scripts -q`.

### Formater

**`basis.json`** (`daa-presens-basis/1`):
- `personer: [{id, slaegt, doed, noder: [hel node], titler: [str]}]`. Én person pr. identitet, også når vedkommende både har sin egen post og står som ægtefælle. En *hel node* er den, `noder_af_stamtavle`
  og `noder_af_liste` giver, med navn, datoer, steder, titel, stilling, vielser og prosa. `titler` er alle postens titler; noden har kun den første.
- `familier: [{id, partnere: [id], boern: [id], boern_uvist: [id]}]`. Stamtavlens udtræk siger ikke, hvilket ægteskab et barn er af; har forælderen flere, står barnet i `boern_uvist` i hver.
  Et kendt barn i `boern_uvist` hos den rigtige forælder tæller som `findes`.
- `fravalgte: [{id, noder}]`: personer, et svar har sagt ikke skal oprettes.
- `id` er en tekst, der ikke skifter, når flere lister kommer til: personens første node i udgaveordenen (`daa:1939#…`, `daa:1997-99#…`). I del B er den databasens person-id.

Synlighed, faktum-id, konklusioner og vielsesfakta findes kun i databasen. Det, der kræver dem, beregnes i B7 og ikke her.

**`tillaeg.json`** (`daa-presens-tillaeg/1`): `udgave`, `basis_sha256`, `eksport_sha256`, `plan_sha256`, `personer`, `familier`, `relationer`, `paastande`,
`kort: [{id, grund, noegler, valg: [kode]}]`, `svar`, `overfloedige_svar`, `optaelling`. Et kort-id er grund + de sorterede nøgler, så det er det samme næste gang. Nøglerne er både listens poster og personens id i basis: rettes en kobling, gælder det gamle svar ikke den nye person.
Et svar, der ikke længere rammer et kort, eller som peger på noget, der er væk, standser ikke kørslen: det lander i `overfloedige_svar` og vises øverst i arket. Kontrolsummen regnes efter igen, hver gang planen læses (`PLAN_AENDRET`).

**Svar gives i to skridt,** fordi et svar på et kort kan flytte en person til en anden del eller give et nyt kort:
1. **Kortene:** `svar.json` har `basis_sha256`, `eksport_sha256` og `kort: {id: {valg, vaerdi?}}`. Planen laves igen med svarene, til der ingen ubesvarede kort er. »Det er samme person som …« skrives **kun** i
   `kobling.json`, og sammenligningen køres igen; kortet findes så ikke længere. De øvrige svar bliver i `svar.json` og gælder også i næste runde.
2. **Delene:** `godkendelse.json` har `plan_sha256` for den færdige plan, svarene medregnet, og `dele: {del: "godkendt"|"afvist"}`. Ændres et svar bagefter, gælder godkendelsen ikke længere.
3. **Den næste basis** laves først af `presens_tillaeg_ark.py godkend … --ny-basis`. Den kræver, at der ingen kort er, og tager kun det med, der er godkendt og bliver skrevet. Ellers ville en afvist
   oplysning være »bekræftet« i den næste liste.

## Del A

### Opgave A1: Basis

**Interface:** `basis_af_stamtavle(poster: list[dict], udgave: str, identitet: dict[str,int]) -> dict` · `laeg_til(basis: dict, plan: dict, noder: list[dict], identitet: dict[str,int]) -> dict`.
`laeg_til` gør basis klar til den næste liste: nye personer og familier kommer til, og listens noder (`noder_af_liste`) føjes til **både** nye og kendte personer, så en stilling fra denne liste er kendt i den
næste. `titler` og `doed` følger med. Kun det, der bliver skrevet, kommer med, og ethvert åbent kort giver `KORT_UBESVARET`. Har sammenligningen delt en person, basis har som én, stopper
kørslen med `BASIS_FLERE_IDENTITETER`; er en person koblet sammen med sin egen ægtefælle eller forælder eller med overhovedets søskende, er det `KOBLET_MED_SIN_EGEN_FAMILIE`.

- [ ] Test først, med en opdigtet stamtavle: en person med egen post, der også er ægtefælle i en anden, bliver én person med to noder; en forælder med ét ægteskab får børnene i `boern`, en med to i
  `boern_uvist`; en person med to titler har begge i `titler`; en person, der ikke skal oprettes, havner i
  `fravalgte`; en kendt persons nye stilling i liste 1 er bekræftet i liste 2; `laeg_til` ændrer ikke sit input; et ukendt id i en familie giver `BASIS_UKENDT_PERSON`.
- [ ] Byg på `noder_af_stamtavle` i `presens_sammenlign.py`; læs ikke stamtavlen på en ny måde.
- [ ] Commit: `feat(presens): saml det, vi har, i ét format til tillægget (#883)`

### Opgave A2: Kendt, ny eller kort (T2, N1, N2, N3)

**Interface:** `afgoer_personer(eksport: dict, sammenligning: dict, basis: dict, svar: dict) -> list[dict]`. `sammenligning` er hele filen: `identitet` (node → nummer) og `mulige` (næsten-træf).
Hver række har `noegler`, `udfald`, `basis_id`, `grund`, `levende`.

| Udfald | Når |
|---|---|
| `kendt` | Identitetens noder hører til netop én person i basis |
| `kort` `MULIGT_TRAEF` | Personen står i `mulige`, eller noderne peger på flere i basis |
| `kort` `MULIG_DUBLET` | Samme fødselsdato som en anden i **hele** basis eller i listen, og `_faelles_navn` siger ja; uden fødselsdato: samme navn. Også samme fulde navn med højst ét års forskel i fødsel, og uanset datoen: et fælles navn med et andet barn af samme forælder eller med en anden, der er gift med den samme, eller samme ægtefælle og samme vielsesår. En kendts poster i denne liste tæller med |
| `kort` `LEVENDE_ELLER_DOED` | Personen står i to poster, og kun den ene har et dødstegn. En kendt er stadig `kendt`, men kortet skal besvares. Ved svaret »levende« kommer dødstegn og dødsdato ikke videre |
| `kort` `UDEN_BAAND` | Ingen vej til en person i basis gennem forælder eller ægtefælle (N3) |
| `ny` | Alt andet |
| `ikke_oprettet` | Et svar siger det, nu eller i en tidligere liste (`fravalgte`). Tælles for sig og vises i arket |

- [ ] Tests, én pr. række, og disse:

```python
def test_ny_uden_doedstegn_er_levende_uanset_alder():
    p = plan(liste(post("a", foedt="1890-01-01", foraelder="far")), basis(person("far")))
    assert [(x["udfald"], x["levende"]) for x in p["personer"] if "a" in x["noegler"]] == [("ny", True)]

def test_aegtefaelle_uden_doedstegn_er_levende():        # eksporten siger null: listen ved det ikke, men personen skjules
    p = plan(liste(post("a", gift=[aegte("b")])), basis(person("a")))
    assert ny(p, "a/v1")["levende"] is True

def test_samme_nye_person_i_to_poster_uden_kobling_er_et_kort():
    p = plan(liste(post("a", gift=[aegte("Eva Prøve", foedt="1950-02-03")]), post("e", navn="Eva Prøve", foedt="1950-02-03", foraelder="far")),
             basis(person("a"), person("far")), koblet=False)
    assert kort(p, "MULIG_DUBLET")

def test_loes_person_gennem_en_anden_loes_er_stadig_loes():
    p = plan(liste(post("x"), post("y", foraelder="x")), basis(person("a")))
    assert {x["grund"] for x in p["personer"] if x["udfald"] == "kort"} == {"UDEN_BAAND"}
```

- [ ] Kobling af to personer uden fødselsdato i samme liste skal virke, når den står i `kobling.json`. `kobl()` prøver kun de faste koblinger i sit første gennemløb; ret det i `presens_sammenlign.py`
  med en test, og vis, at Reventlows tal er uændrede.
- [ ] Dødstegn i listen giver `levende: false`; for en kendt person er feltet altid `null` (vi rører det ikke).
- [ ] Et kort uden svar bliver aldrig til `ny`. Et svar uden kort lander i `overfloedige_svar`.
- [ ] Commit: `feat(presens): afgør, hvem i listen der er ny (#883)`

### Opgave A3: Familier (N4, N5, N6)

**Interface:** `afgoer_familier(eksport, personer, basis, svar) -> tuple[list[dict], list[dict]]`: familier (`udfald` `findes`/`udvid`/`opret`/`kort`, `familie_id`, `partnere`, `boern`, `bevis`, `virkning`,
`relationer`) og relationer (hver relation i eksporten med sit udfald og sin familie).

**Hvem er barnets forældre?** Eksporten giver én forælder i `til` og evt. `kuld`. Den anden findes sådan, i denne rækkefølge:
1. En forældrenote i barnets post nævner begge.
2. `kuld` er nummeret på forælderens ægteskab.
3. Forælderen har netop ét ægteskab i sin post: ægtefællen dér.
4. Ellers kort `ANDEN_FORAELDER_UVIS`. Det gælder også, når noten nævner en forælder, der ikke kommer med: så må regel 2 og 3 ikke pege på en tredje.

Regel 1-3 dækker alle 41 nye børn, når kun 1939 er kendt (målt 2026-12-25).

**Bånd fra en overskrift** (`slægtskab_til_overhoved`): `mor` eller `far` med `led_op` 1 er overhovedets forælder; `søskende` med `led_op` 1 har samme forælder som overhovedet, som
`noder_af_liste` allerede gør. Alt andet får udfaldet `kun_oplysning` og vises på kortet.

- [ ] Tests, én pr. regel ovenfor og én pr. række i N4's tabel: et par i netop én familie → `udvid`; mindst én ny → den familie, ægteskabet opretter; begge kendt, men ikke et par → kort.
- [ ] To nye søskende i samme nye familie giver én `opret` med to børn, ikke to familier.
- [ ] En forælder uden egen post kan ikke bære beviset (T8). Er ingen af forældrene en post i listen → kort. Adoptiv-, pleje- og stedbarn → kort.
- [ ] Et ægteskab med `til: null` og en ægtefælle med `uden_navn` får udfaldet `kun_oplysning`; der oprettes ingen person uden navn.
- [ ] `virkning` forudsiger kun det, basis kan vise: `ny_levende_i_familien`, `ny_familie_hos_kendt` og `foraelder_faar_flere_familier_med_boern`. Hvad gæster faktisk mister, måles i databasen (B7).
- [ ] Barnet får listens slægt, når det har egen post og faren hører til slægten; går båndet gennem moren → kort. En ægtefælle får ingen slægt.
- [ ] Commit: `feat(presens): vælg familie for nye børn og ægtefæller (#883)`

### Opgave A4: Oplysninger (T3, T4, N7)

**Interface:** `afgoer_paastande(eksport, noder: list[dict], identitet, personer, familier, basis) -> list[dict]`; hver række har `noegle`, `type`, `udfald`, `trykt`, `grundlag`, `mod` (den node i basis,
oplysningen er holdt op mod). `noder` er `noder_af_liste` af samme liste; nodens id er eksportens `noegle`.

Udfaldene i `sammenligning.json` kan **ikke** bruges: `sammenlign()` holder en liste op mod de tidligere lister, ikke mod det, vi har. Genbrug i stedet dens to dele: `fakta([node], …)` giver én nodes
oplysninger normaliseret, og `bedoem(k, gammel, ny)` sammenligner to værdier. Giver navnet `modstrid`, spørges `_med_foedenavn` bagefter, som `sammenlign()` gør; ellers er en gift kvindes to navne
en falsk modstrid. Hver oplysning i listen holdes op mod **hver** af personens noder i basis, og det bedste svar gælder:

| Rang | `bedoem` | Tillæggets udfald |
|---|---|---|
| 1 | `bekraeftet` | `bekraeftet`, på den node, der har værdien |
| 2 | `modstrid` | kort. Står før »mere præcis«: har vi både et år og en præcis dato, må året ikke skjule, at datoen er en anden |
| 3 | `nyt`, »mere præcis« eller »mere fuldstændigt« | `mere_praecis`: påstand på det gamle faktum, aldrig et nyt faktum |
| 4 | `aendret` | `aendret` |
| | Ingen node har oplysningen, men den står i stamtavlens prosa (`_i_prosa`) | `nyt_faktum`, mærket »i prosaen« (T3) |
| | Ingen har den | `nyt_faktum` |

- **Fødsel, død og vielse er én påstand med dato, sted og sogn.** Datoen afgør udfaldet, og stedet følger med som tekst. Er stedet i modstrid, bliver det et kort. Er der ingen dato, afgør stedet det.
- **En vielse holdes op mod begge ægtefællers noder i basis.** Kun den, der har egen post, bærer vielsen i sin node; ellers bliver den skrevet to gange, når hustruen har posten i listen og manden i basis.
- **Stillinger og titler afgøres hver for sig.** Har vi A og B, og listen siger B og C, er B bekræftet, og kun C er `aendret`. Stilling holdes op mod både stilling og `titler`, normaliseret med `_stilling_noegle`.
- **Står personen i to poster i samme liste,** holdes posterne også op mod hinanden. Er de uenige, bliver det et kort.

- [ ] Tests: én pr. række og én pr. punkt ovenfor; to noder i basis, hvor kun den ene har værdien → `bekraeftet`; dødsdato på en person, basis ikke har som død → `doedsfald` og ingen ændring af `levende`;
  ny adelstitel → kort, også når den er en del af en stilling; vielse uden netop én familie → kort.
- [ ] En ny persons oplysninger er alle `nyt_faktum`. Fødested kommer kun med som tekst, aldrig i datofeltet.
- [ ] `fødenavn`, `kaldenavn`, skilsmisse, `til` og ordener følger tabellen »Hvad der kommer med« i designet og får `kun_i_teksten` med grund.
- [ ] Hver påstand i eksporten får netop ét udfald.
- [ ] Regnskab: antal personer, relationer og påstande i eksporten er lig summen af udfald, ellers `TILLAEG_REGNSKAB`.
- [ ] Commit: `feat(presens): afgør hver oplysning i listen (#883)`

### Opgave A5: Kommandoen og facit

- [ ] `presens_tillaeg.py importklar.json --poster poster.json --basis basis.json --sammenligning s.json [--svar svar.json] --ud tillaeg.json`. Udskriften er kun antal. Den næste
  basis laves af `godkend` (skridt 3 ovenfor).
- [ ] En opdigtet slægt med stamtavle og tre lister ligger som fixture i testen: en person er ny i liste 1, kendt i liste 2 og død i liste 3. Ingen person findes to gange i den sidste basis.
- [ ] **Facit, lokalt:** de seks Reventlow-lister med 1939 som eneste stamtavle og en privat svarfil. `ny` + `kort`, talt før svarene, skal pr. liste give 54, 0, 0, 21, 1, 4 og fordelingen i designets
  afsnit 8; `ikke_oprettet` tælles for sig. En afvigelse forklares post for post, før tallet i designet rettes.
- [ ] **Facit 2:** samme lister mod 2018-20: alle personer er `kendt`, 0 `ny` og 0 kort om personer.
- [ ] Commit: `feat(presens): kør tillæggets plan fra kommandolinjen (#883)`

### Opgave A6: Arket (T5)

**Interface:** `byg_ark(plan: dict) -> str` (HTML) · `laes_svar(plan: dict, svar: dict) -> dict`.

- [ ] Seks dele: bekræftet, mere præcist, nyt, ændret, nye personer, dødsfald. Hver del godkendes samlet. Hvert kort har postens tekst (uden bopæl), side og valgmuligheder i almindeligt dansk.
- [ ] Øverst: antal pr. del og de familier, listen føjer nogen til. I B7 kommer det, databasen ved, til: visningen før og efter (T3) og hvad gæster mister (N6).
- [ ] Valg træffes i arket og hentes som `svar.json`; delene kan først godkendes, når planen ingen ubesvarede kort har, og hentes som `godkendelse.json`. Passer kontrolsummen ikke, stopper `laes_svar` med
  `ARK_FORAELDET`.
- [ ] Tests: hvert kort i planen findes i arket netop én gang; en værdi med `<script>` vises som tekst; et ubesvaret kort giver `KORT_UBESVARET`; et ændret svar gør godkendelsen af delene ugyldig.
- [ ] Alt, der skrives om en ny person eller familie, står i delen »nye personer«. Personer, et svar har valgt fra, står under »Oprettes ikke«, og alle svar vises.
- [ ] Et enkelt HTML-ark uden eksterne filer. Se det i en browser med den opdigtede slægt.
- [ ] Commit: `feat(presens): vis tillægget som ét ark med samlet godkendelse (#883)`

**Færdigt med del A:** alle tests grønne, facit passer, og en liste kan tages fra tekst til godkendt plan uden en database.

## Del B: rammer

**Fælles adgangskrav:** 7b's import er kørt i prod, og pausen er ophævet. Projektejeren har svaret på designets afsnit 10. Bardenfleths D1-D3 er i main.
Ingen SQL skrives før. Intet i del B rører prod, før projektejeren har sagt særskilt ja til netop den ændring.

Gælder hver opgave: ny tabel klassificeres i `creation_import_tabelklasse()`; en ny `red_*` føjes til de tre lister (rls, verify, migrations); opgraderingstest fra prods udgave;
7b's tests og testvektorer er uændrede; `get_advisors` efter DDL.

| # | Opgave | Kræver | Bevis | Rammer prod |
|---|---|---|---|---|
| B0 | **I prod 26/12 (§121).** **Vielsen skjules ikke af et barn** (N6, projektejeren 2026-12-25): er begge ægtefæller offentlige, ser gæster vielse og skilsmisse, også når et barn er levende, privat eller kladde. Gælder alle familier, ikke kun listernes. Barnet, familiens billeder og kilder følger fortsat `family_offentlig`. [Eget design](../specs/2026-12-25-synlighed-vielse-og-ti-aar-design.md) og [byggeplan](2026-12-26-vielse-synlighed.md); samme regel og steder som #909 | 7b's første import | Som gæst: vielsen ses, barnet kan hverken ses eller udledes af svaret; en levende eller privat ægtefælle skjuler den stadig. Antal berørte familier er talt før og efter | DDL, adgangsregel |
| B1 | **Sletning af den ordrette tekst** (mangel 9). Valgt af projektejeren 2026-12-25, kun for præsenslister. [Design](../specs/2026-12-25-sletning-af-bogtekst-design.md) og [byggeplan](2026-12-25-sletning-af-bogtekst.md): teksten dækkes, rækkerne bliver. Designet giver også regler til B3 (mærket kilde), B4-B5 (ingen bogtekst i egne hændelser) og N1 (kort ved tidligere dækket tekst; svaret »nej« holder teksten ude af importen) | 7b's første import | En opdigtet nulevende slettes, og teksten fra listen findes ingen steder i databasen | DDL, ændrer personsletningen |
| B2 | **Udgivelsen i ét stykke** (T7): serverfunktion, der tager importens række, fortryd/slet-låsen og stedstrukturens lås; importprogrammet kører batch, `skrevet` og aktivering på én forbindelse | B3 | [Prøverne](../../evidensbaseret-genimport/praesenslister-forundersoegelse/proever/README.md) som tests, nu gennem `apply_reimport.R` og mod et rigtigt `red_fortryd_change_set`. Fejl midtvejs efterlader intet synligt. Tælling som gæst og medlem før commit (designets afsnit 6) | DDL + program |
| B3 | **Importart og binding** (T1, T2): `tillaeg` i profilen, `kendt_person`, egne regler for vielser og dækning | | Levende, privat, afdød, kladde og `samme_som`-gruppe giver de rigtige svar | DDL |
| B4 | **Forslag fra listen** (T8): klausuler, overskrifter som kildested, `relation.parent` | B3 | Hver påstand kan føres tilbage til bogens linje. Hver post har mindst én klausul, ellers standser dækningen | DDL |
| B5 | **Skriverne** `tillaeg_faktum` og vielser (T3, T4), regel for `person.occupation` | B3, B4 | Ingen konklusion er ændret; udfaldstabellen i T3. Stilling prøves mod både `erhverv` og `titel`; et faktum uden gældende konklusion bliver et kort. Kontrolsummen af det, databasen havde, prøves ved skrivning (T5) | DDL |
| B6 | **Fortrydelse** (T6): skjul og fortryd samlet; vinduet ser kun på importens egne rækker i en kendt familie | B2, B5 | Indholds-hash før og efter er ens, og den gamle binding på børneflokken gælder igen. Omvendt rækkefølge håndhæves | DDL + program |
| B7 | **Basis og ark fra databasen:** læsende script, der kun viser antal og id'er. Giver faktum-id, `samme_som`-gruppen, visningen før og efter og det, gæster mister | B5 | Samme plan som fra udtrækket på Reventlow, eller en forklaret forskel | Kun læsning |
| B8 | **Prøve af 2012-14** på en frisk lokal kopi. Varighed og låse måles | B1-B7 | Designets afsnit 9 for opdatering, også tællingen som gæst og medlem | Nej |
| B9 | **Oprettelse** (N1-N7): levende og private personer, bånd til kendte familier. Dubletprøven gentages ved skrivningen (N1) | B0-B7, D1-D3 | Den opdigtede slægt fra A5 hele vejen gennem databasen; tællinger som gæst og medlem passer med arket | DDL |
| B10 | **Prod:** DDL, kilderække, import af 2012-14, udgivelse | B1-B8 | Hvert skridt har sin egen kopi, prøve og ja | Ja |

**Fra B1's plan til B7:** basis fra databasen giver også `slettede` (kendt person, rolle, udgave) og de dækkede tegnpositioner pr. post. Stadig kun nøgler, id og tal, ingen tekst.

**Fra B1's plan til B3 og B10:** har kilden en dækket tekst, eller er en person udeladt, skal manifestet komme fra en eksport med `udelad.json`, og `presens_udelad.py` efterprøver det færdige manifest for personens ord, før det sendes. Databasen kan ikke genkende et slettet navn i en oplysning om en anden.

**Fra B1's plan til B4, B5 og B9:** hver ny skriver føjes til B1's prøveliste (`tests/sql/fixtures/bogtekst.sql`), og B1's prøver `ingen_steder`, `kun_planen` og `de_andre` køres igen. Ellers kan en liste lægge tekst et sted, sletningen ikke finder. B10 begynder ikke uden.

**Fra B0 til B9:** en vielse forbliver synlig, når importen føjer et levende barn til familien. Når blokken `vielse-tekst` er i prod, skjuler databasen selv al anden tekst end dato og sted, og `--fritekst` skal ikke køres efter importen. Kør i stedet
`zsh tools/vielse-tekst-ddl/koer-blok.zsh --optael` efter hver import: den tæller, om en vielse mangler sin dato, og giver exit 1 ved et tab. Indtil da køres den efter hver sådan import.

B1 skal være i prod før B10 og før enhver oprettelse: 48 af de 89 personer i 2012-14 står som levende, så også en ren opdatering gemmer tekst om nulevende.

**Rækkefølge:** B1 → B3 → B4 → B5 → B2 → B6 → B7 → B8 → B10, og B0 og B9 når en liste med nye personer står for tur.

**Fra Bardenfleth-sporet** (gennemlæsning 2026-12-25, ikke prøvet):
- D2, D3 og D8 støder ikke sammen med tillægget. Udkastet er `docs/evidensbaseret-genimport/ny-udgave/udkast-klassisk.sql` på `feat/klassisk-importvaerktoejer` og merges først efter 7b i prod.
- »Kan leve« gælder dér kun hovedposter. Skal et sådant kort også dække ægtefæller, er det en udvidelse i B9, ikke en ændring af deres regel.
- D8's `samme_som`-skriver tager også gruppens lås i batchen, så fortryd/slet-låsen først (B2) er rigtig også dér.
- Dødsreglen læser kun årstal med en kendt form (`private.sikkert_aar`), valgt i profilen.

## Åbent

- De 7 forskelle i det lokale ark.
- `aegteskab_markoerer` overser 19 af listernes 187 vielser. Arket tæller mod eksportens egen liste; om tælleren skal rettes, afgøres i B4 med 7b's tal som kontrol.
