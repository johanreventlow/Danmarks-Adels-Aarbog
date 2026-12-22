# Rensning af et navn i ændringsloggen før en fuld sletning (#783 trin 2)

Status: udkast til projektejeren, 2026-12-22. Bygger på trin 1 (`red_person_navn_i_log`, §106).
Eksempelnavne er opdigtede.

## 1. Hvad redaktøren får

I »Slet helt« viser trin 1, hvor navnet bliver stående i gamle tekster om andre. Trin 2 tilføjer:

1. Et flueben ved hvert fund. Ingen er sat på forhånd. »Vælg alle sikre fund« vælger kun dem med det fulde, nuværende navn.
2. En advarsel, så snart et flueben er sat: *»Navnet fjernes for altid fra de valgte tekster i loggen. De ændringer, teksterne hører til, kan ikke
   fortrydes bagefter.«* og antallet af ændringer, det gælder.
3. Knappen skifter fra »Slet helt« til »Fjern navnet N steder, og slet helt«. Uden flueben virker dialogen som i dag.

»enke efter Anders Eksempel, sognepræst« bliver til »enke efter [navn fjernet], sognepræst« i loggen.

## 2. Rækkefølge: først rensning, så sletning

Efter sletningen kender databasen ikke navnet. Derfor renses der **før** sletningen, i et selvstændigt kald. Lykkes rensningen, og fejler
sletningen, findes personen stadig, og sletningen kan prøves igen. Prisen er, at de rensede ændringer har mistet deres fortrydelse uden en
sletning.

Fravalgt:

- **Rensning inde i sletningen:** forhåndsvisningen har taget 7,2 s af de 8 s; mere arbejde under de samme låse kan spærre for store profiler.
- **Rensning bagefter med navnet fra browseren:** lukkes fanen imellem, er navnet tabt, og databasen kan ikke kontrollere, hvad der fjernes.

## 3. Databasen

**`public.red_rens_navn_i_log(p_person_id bigint, p_steder jsonb) RETURNS jsonb`**, kun `redaktion`.

- `p_steder` er en liste af `{tabel, pk, felt}` fra søgningen, 1–200 stk.; ellers `22023`.
- Funktionen finder selv navnene ud fra personen; browseren sender dem ikke. Navnebygningen flyttes til en fælles, lukket hjælpefunktion, som
  søgningen også bruger, så de to ikke kan komme til at mene noget forskelligt.
- Hvert sted skal stadig være et fund. Er ét ikke det, afvises hele kaldet (`RENS_STED_AENDRET`), og dialogen søger igen.
- På et valgt sted erstattes **alle** forekomster af personens navne, i `foer` og `efter`, i **alle** logposter om samme række og felt. Ellers
  blev navnet stående i naboposten.
- **Levende tekst først:** står navnet stadig i feltet i den levende række, afvises stedet (`RENS_STAAR_I_TEKSTEN`). Ellers ville næste
  rettelse skrive navnet i loggen igen. Dialogen viser det på forhånd uden flueben: »Ret teksten først«.
- Kun tekst ændres; `row_pk`, id'er, typer og datoer røres aldrig.
- Handlingen skriver ét ændringssæt, `operation='rens_navn'`, med teksten »Fjernede et navn N steder i ændringsloggen«. Det nævner hverken navn eller
  person og har ingen logposter.

**Ingen vej tilbage.** `change_set` får kolonnen `renset_at timestamptz`, som sættes på hvert sæt, hvis logposter er renset.
`red_fortryd_change_set` afviser et sådant sæt med `FORTRYD_RENSET`, også med `p_force`; det samme gælder `rens_navn`-sættet selv. Historikken viser
»Kan ikke fortrydes: et navn er fjernet« i stedet for knappen, på web og mobil. Rammer rensningen kun sættets overskrift (`summary`), kan sættet stadig
fortrydes, for overskriften genskabes ikke.

**Låse.** Fortryd/slet-låsen tages eksklusivt, som fortrydelsen gør, og derefter sættene i id-orden. En fortrydelse og en rensning kan dermed
ikke løbe samtidig. `lock_timeout` 5 s.

## 4. Hvad trin 2 ikke fjerner

- Det, søgningen ikke finder: fornavne alene, stavevarianter og omskrivninger (»hans enke«).
- Levende tekster om andre. De står på dialogens kontrolliste og rettes i hånden.
- Tekster uden for ændringsloggen, fx OCR-rettelsernes originaler (`import_korrektion`, `paastand_korrektion`) og importens egen log
  (`creation_import_write`). Planen skal måle, om de kan rumme et slettet navn i en tekst om en anden, og om kontrollisten dækker dem.
- Bogens trykte tekst.
- Sikkerhedskopier. De slettes efter højst 90 dage.

## 5. Prøver (skrives først)

- Navnet er væk i `foer`, `efter` og `summary` for de valgte steder, også ved flere poster om samme felt og i indlejret JSON.
- Et sted uden flueben er uændret. En anden persons navn i samme tekst er uændret.
- `FORTRYD_RENSET` med og uden `p_force`; et sæt, der ikke er renset, kan stadig fortrydes.
- Rensning og derefter sletning: en søgning i hele loggen giver 0 forekomster, også i rensningens eget sæt.
- Levende tekst, et ændret sted, over 200 steder, forkert rolle og ukendt person afvises, og intet er ændret.
- Fejler sletningen efter rensningen, siger dialogen, at navnet er fjernet, og at personen ikke er slettet.
- 200 steder på under 8 s i prods størrelse. Samtidig fortrydelse og rensning uden deadlock.
- Opgradering fra prods nuværende kode, to gange. Historikken på web og mobil.

## 6. Prod

Én ny kolonne, én ny funktion, en lukket hjælpefunktion og nye kroppe i søgningen, fortrydelsen og historikken. Ingen data ændres ved udrulningen. Kolonnen
tilføjes uden standardværdi, så `change_set` kun låses et øjeblik. Backup, øvelse på en lokal kopi og særskilt ja som ved trin 1.

## 7. Valg til projektejeren

**Fjern kun navnet, eller hele teksten?** Anbefaling: kun navnet. Resten af teksten er historik om en anden person, og redaktøren kan se uddraget og vurdere det.
Ulempen er, at sammenhængen kan afsløre personen (»enke efter [navn fjernet], sognepræst i Eksempelby«). Skal det kunne lade sig gøre, kan »Fjern hele
teksten« tilføjes som et valg pr. fund.
