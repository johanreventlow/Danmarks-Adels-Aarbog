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

`basis.json` (`daa-presens-basis/1`): `personer: [{id, slaegt, navn, koen, doed: bool, foedsel: [min,max]|null, fakta: [{id, type, vaerdi, min, max}]}]`,
`familier: [{id, partnere: [id], boern: [id]}]`. `id` er en tekst: stamtavlens node nu, databasens person-id senere.

`tillaeg.json` (`daa-presens-tillaeg/1`): `udgave`, `basis_sha256`, `eksport_sha256`, `personer`, `familier`, `paastande`, `kort`, `optaelling`.

## Del A

### Opgave A1: Basis

**Interface:** `basis_af_stamtavle(poster: list[dict], udgave: str) -> dict` · `laeg_til(basis: dict, plan: dict) -> dict` (nye personer og familier fra en plan bliver kendte i den næste liste).

- [ ] Test først: en opdigtet stamtavle med to ægteskaber giver to familier med de rigtige børn; `laeg_til` ændrer ikke sit input; et ukendt id i en familie giver `BASIS_UKENDT_PERSON`.
- [ ] Byg på `noder_af_stamtavle` i `presens_sammenlign.py`; læs ikke stamtavlen på en ny måde.
- [ ] Commit: `feat(presens): saml det, vi har, i ét format til tillægget (#883)`

### Opgave A2: Kendt, ny eller kort (T2, N1, N2, N3)

**Interface:** `afgoer_personer(eksport: dict, identitet: dict[str,int], basis: dict, svar: dict) -> list[dict]`; hver række har `noegler`, `udfald`, `basis_id`, `grund`, `levende`.

| Udfald | Når |
|---|---|
| `kendt` | Identiteten fører til netop én person i basis |
| `kort` | Et muligt træf; flere personer i basis; samme fødselsdato som en anden i **hele** basis eller som en anden ny i listen, og navnene kan være den samme; ingen fødselsdato og samme navn |
| `kort` | Ingen vej til en person i basis gennem forælder eller ægtefælle (N3) |
| `ny` | Alt andet |
| `ikke_oprettet` | Kun gennem et svar i arket |

- [ ] Tests, én pr. række, og disse:

```python
def test_ny_uden_doedstegn_er_levende_uanset_alder():
    p = plan(liste(post("a", foedt="1890-01-01", foraelder="far")), basis(person("far")))
    assert [(x["udfald"], x["levende"]) for x in p["personer"] if "a" in x["noegler"]] == [("ny", True)]

def test_aegtefaelle_uden_doedstegn_er_levende():        # eksporten siger null: listen ved det ikke, men personen skjules
    p = plan(liste(post("a", gift=[aegte("b")])), basis(person("a")))
    assert ny(p, "a/v1")["levende"] is True

def test_samme_nye_person_som_post_og_som_aegtefaelle_er_et_kort():
    p = plan(liste(post("a", gift=[aegte("Eva Prøve", foedt="1950-02-03")]), post("e", navn="Eva Prøve", foedt="1950-02-03", foraelder="far")),
             basis(person("a"), person("far")))
    assert kort(p, "MULIG_DUBLET")

def test_loes_person_gennem_en_anden_loes_er_stadig_loes():
    p = plan(liste(post("x"), post("y", foraelder="x")), basis(person("a")))
    assert {k["grund"] for k in p["kort"]} == {"UDEN_BAAND"}
```

- [ ] Dødstegn fra listen giver `levende: false`; for en kendt person er feltet altid `null` (vi rører det ikke).
- [ ] Kontrol: et kort uden svar må ikke blive til `ny`, og et svar uden kort giver `SVAR_RAMMER_IKKE`.
- [ ] Commit: `feat(presens): afgør, hvem i listen der er ny (#883)`

### Opgave A3: Familier (N4, N5, N6)

**Interface:** `afgoer_familier(eksport, personer, basis, svar) -> list[dict]`; hver række har `udfald` (`findes`, `udvid`, `opret`, `kort`), `familie_id`, `partnere`, `boern`, `bevis` og `virkning`.

- [ ] Tests, én pr. række i N4's tabel: begge kendt og par i én familie → `udvid`; mindst én ny → samme familie som ægteskabet opretter; begge kendt, ikke et par → kort; kun én forælder → kort,
  også når basis kun kender én familie.
- [ ] To nye søskende i samme nye familie giver én `opret` med to børn, ikke to familier.
- [ ] En forælder, der kun er nævnt i barnets post → kort (T8). Adoptiv-, pleje- og stedbarn → kort.
- [ ] `slægtskab_til_overhoved` er kun et bånd, når slægtskabet er barn; ellers en oplysning til kortet. 14 af dem står i 2012-14.
- [ ] `virkning` forudsiger kun det, basis viser: `lukker_familien`, `tom_familie_hos_afdoed`, `kilde_paa_boerneflok` (`samme_familie` eller `nyt_aegteskab`). Databasens tal går forud i del B.
- [ ] Barnet får listens slægt, når det har egen post og faren hører til slægten; går båndet gennem moren → kort. En ægtefælle får ingen slægt.
- [ ] Commit: `feat(presens): vælg familie for nye børn og ægtefæller (#883)`

### Opgave A4: Påstande (T3, T4, N7)

**Interface:** `afgoer_paastande(eksport, personer, basis, svar) -> list[dict]`; hver række har `noegle`, `type`, `udfald`, `faktum_id`, `trykt`, `grundlag`.

- [ ] Genbrug `bedoem` fra `presens_sammenlign.py` til at afgøre ens, ændret og modstrid. Skriv ikke en ny sammenligning.
- [ ] Tests: bekræftet peger på det faktum, der har værdien, ikke det første af typen; to fakta med samme værdi → kort; stilling prøves mod både `erhverv` og `titel`; ny adelstitel → kort;
  dødsdato på en kendt, levende person → udfald `doedsfald` og aldrig en ændring af `levende`; vielse uden netop én familie → kort.
- [ ] En ny persons påstande er alle `nyt`. En ny persons fødested kommer kun med som tekst, aldrig i datofeltet.
- [ ] `fødenavn`, `kaldenavn`, skilsmisse, `til` og ordener følger tabellen »Hvad der kommer med« i designet. Det, der ikke skrives, får udfaldet `kun_i_teksten` med grund.
- [ ] Regnskabet: `antal(eksport) == sum(antal pr. udfald)` for personer, relationer og påstande, ellers `TILLAEG_REGNSKAB`.
- [ ] Commit: `feat(presens): afgør hver oplysning i listen (#883)`

### Opgave A5: Kommandoen og facit

- [ ] `presens_tillaeg.py importklar.json --basis basis.json --sammenligning s.json [--svar svar.json] --ud tillaeg.json --ny-basis basis2.json`. Udskriften er kun antal.
- [ ] En opdigtet slægt med stamtavle og tre lister ligger som fixture i testen: en person er ny i liste 1, kendt i liste 2 og død i liste 3. Ingen person findes to gange i den sidste basis.
- [ ] **Facit, lokalt:** de seks Reventlow-lister med 1939 som eneste stamtavle. Nye og kort tilsammen skal give 54, 0, 0, 21, 1, 4 og fordelingen i designets afsnit 8. En afvigelse forklares
  post for post, før tallet i designet rettes.
- [ ] Facit 2: samme lister mod 2018-20 giver 0 nye.
- [ ] Commit: `feat(presens): kør tillæggets plan fra kommandolinjen (#883)`

### Opgave A6: Arket (T5)

**Interface:** `byg_ark(plan: dict) -> str` (HTML) · `laes_svar(plan: dict, svar: dict) -> dict`.

- [ ] Fem dele: bekræftet, nyt, ændret, nye personer, dødsfald. Hver del godkendes samlet. Hvert kort har postens tekst (uden bopæl), side og valgmuligheder i almindeligt dansk.
- [ ] Øverst: antal pr. del, og hvilke familier der lukkes for gæster eller får en tom familie (N6).
- [ ] Valg træffes i arket og hentes som én fil. Den bærer planens kontrolsum; passer den ikke, stopper `laes_svar` med `ARK_FORAELDET`.
- [ ] Test: hvert kort i planen findes i arket netop én gang; en værdi med `<script>` vises som tekst; et ubesvaret kort giver `KORT_UBESVARET`.
- [ ] Genbrug udseendet fra den generator, der byggede `ark.html`, hvis den er i repoet; ellers et enkelt ark uden eksterne filer.
- [ ] Se arket i en browser med den opdigtede slægt.
- [ ] Commit: `feat(presens): vis tillægget som ét ark med samlet godkendelse (#883)`

**Færdigt med del A:** alle tests grønne, facit passer, og en liste kan tages fra tekst til godkendt plan uden en database.

## Del B: rammer

**Fælles adgangskrav:** 7b's import er kørt i prod, og pausen er ophævet. Projektejeren har svaret på designets afsnit 10. Bardenfleths D1-D3 er i main.
Ingen SQL skrives før. Intet i del B rører prod, før projektejeren har sagt særskilt ja til netop den ændring.

Gælder hver opgave: ny tabel klassificeres i `creation_import_tabelklasse()`; en ny `red_*` føjes til de tre lister (rls, verify, migrations); opgraderingstest fra prods udgave;
7b's tests og testvektorer er uændrede; `get_advisors` efter DDL.

| # | Opgave | Kræver | Bevis | Rammer prod |
|---|---|---|---|---|
| B1 | **Sletning af den ordrette tekst** (mangel 9). Egen spec: hvor teksten ligger, og hvad der bliver stående om de andre i samme post | Projektejerens svar | En opdigtet nulevende slettes, og teksten findes ingen steder | DDL, ændrer personsletningen |
| B2 | **Udgivelsen i ét stykke** (T7): serverfunktion, der tager importens række, fortryd/slet-låsen og stedstrukturens lås; importprogrammet kører batch, `skrevet` og aktivering på én forbindelse | B3 | [Prøverne](../../evidensbaseret-genimport/praesenslister-forundersoegelse/proever/README.md) som tests, nu gennem `apply_reimport.R` og mod et rigtigt `red_fortryd_change_set`. Fejl midtvejs efterlader intet synligt | DDL + program |
| B3 | **Importart og binding** (T1, T2): `tillaeg` i profilen, `kendt_person`, egne regler for vielser og dækning | | Levende, privat, afdød, kladde og `samme_som`-gruppe giver de rigtige svar | DDL |
| B4 | **Forslag fra listen** (T8): klausuler, overskrifter som kildested, `relation.parent` | B3 | Hver påstand kan føres tilbage til bogens linje. Hver post har mindst én klausul, ellers standser dækningen | DDL |
| B5 | **Skriverne** `tillaeg_faktum` og vielser (T3, T4), regel for `person.occupation` | B3, B4 | Ingen konklusion er ændret; udfaldstabellen i T3 | DDL |
| B6 | **Fortrydelse** (T6): skjul og fortryd samlet; vinduet ser kun på importens egne rækker i en kendt familie | B2, B5 | Indholds-hash før og efter er ens, og den gamle binding på børneflokken gælder igen. Omvendt rækkefølge håndhæves | DDL + program |
| B7 | **Basis og ark fra databasen:** læsende script, der kun viser antal og id'er | B5 | Samme plan som fra udtrækket på Reventlow, eller en forklaret forskel | Kun læsning |
| B8 | **Prøve af 2012-14** på en frisk lokal kopi. Varighed og låse måles | B1-B7 | Designets afsnit 9 for opdatering | Nej |
| B9 | **Oprettelse** (N1-N7): levende og private personer, bånd til kendte familier | B1, B5, D1-D3 | Den opdigtede slægt fra A5 hele vejen gennem databasen; tællinger som gæst og medlem passer med arket | DDL |
| B10 | **Prod:** DDL, kilderække, import af 2012-14, udgivelse | Alt ovenfor | Hvert skridt har sin egen kopi, prøve og ja | Ja |

B1 spærrer både B8 og B9 i prod: 48 af de 89 personer i 2012-14 står som levende, så også en ren opdatering gemmer tekst om nulevende.

**Rækkefølge:** B1 → B3 → B4 → B5 → B2 → B6 → B7 → B8 → B10, og B9 når en liste med nye personer står for tur.

## Åbent

- Projektejerens tre svar (designets afsnit 10) og de 7 forskelle i det lokale ark.
- `aegteskab_markoerer` overser 19 af listernes 187 vielser. Arket tæller mod eksportens egen liste; om tælleren skal rettes, afgøres i B4 med 7b's tal som kontrol.
