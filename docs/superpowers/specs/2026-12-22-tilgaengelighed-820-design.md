# Tilgængelighed på web og mobil (#820 PR E)

**Hvorfor.** Læsere, der bruger tastatur, skærmlæser eller har svagt syn, kan i dag ikke bruge dele af siden:
filtrene i stamtræets søgning, svaret på »Er vi i familie?«, bladring i billeder og hjælpeteksten i Generationer.
Fundene er R38-27, 30, 31, 32 og 33 i `docs/reviews/38-helhedsreview-web-mobil-2026-12-22.md`.

## Løsning

| Fund | Rettelse |
|---|---|
| R38-27 web | Linjevalg, bogmærkefilter, sortering og bogstaver bliver `<button>` med `aria-pressed`. Udseendet er uændret. |
| R38-30 web | Ét skjult statusfelt i `RelateView`, som findes hele tiden. `Resultat` sender sin tekst op, også når der ikke er en forbindelse, og når læseren skifter vej. Overskriften er ikke længere selv et live-felt, så svaret læses kun op én gang. |
| R38-30 mobil | Svaret siges med `announceForAccessibilityWithOptions(…, { queue: true })`, når skærmen er fremme og svaret er nyt. |
| R38-31 mobil | Billedvisningens knapper ligger ved siden af baggrunden, ikke inde i den. Alle læserens knapper får rolle, valg får tilstand, billedknapper får navn, og personsidens afsnit er overskrifter. »Åbn profil« og »Centrér« i stamtræets kolonner bliver handlinger på kortet, fordi VoiceOver ikke kan nå en knap inde i en knap. |
| R38-32 mobil | Hjælpeteksten får `inkMuted`. Et tryk på et kort i en anden generation flytter visningen dertil og vælger personen. Et tryk på kortet i midten åbner stadig profilen. |
| R38-33 web | Mørke flader mærkes `data-flade-moerk`; inde i dem er fokusringen `goldOnInverse`. Lyse øer (kortet i det forstørrede kort) mærkes `data-flade-lys` og beholder bordeaux. |

### Mobildelen af de ærlige beskeder (R38-12 og R38-14)

Ligger her, så der kun skal bygges til telefonen én gang. Efter #818/#819 viser appen allerede et banner, når dele af
opstarten mangler, og en mangelfuld kopi gemmes ikke som hel. Tilbage var to ting:

- »Om slægten« skrev »Ingen slægts-narrativ registreret endnu«, når hentningen fejlede. Nu står der »Indledningen kunne
  ikke hentes.« med »Prøv igen«. Et tomt svar vises som før.
- En hentning uden svar stod med »Henter slægtsdata…« uden ende. Efter 10 sekunder står der »Det tager længere end
  normalt.« med »Prøv igen«. Knappen starter et forsøg mere ved siden af det første, og det første svar vinder, så et
  langsomt net ikke straffes for et tryk. Værnet mod svar fra en tidligere login-identitet er uændret.

Web-delen ligger i filer, som #622 arbejder i, og følger, når #825 er merget.

## Overvejet og fravalgt

- **Dobbelt fokusring overalt** (lys og mørk): virker uden mærker, men ændrer udseendet på alle lyse flader.
- **R38-30 med fokus på svaret:** flytter læseren væk fra feltet, hvor de måske vil vælge en ny person.

## Ikke med

- **R38-28** (listen »Steder i udsnittet« på web) kræver en ændring i `OverviewMapView.tsx`, som #622 arbejder i.
  Den følger, når #622 er merget.
- Redaktionens skærme og filterrækken i `Redaktion.tsx`.

## Prøver

Web: rolle, tilstand og tastatur i `TreeSearch`; statusfeltet er samme element før og efter svaret; fokusringens farve
måles i en rigtig browser (e2e). Mobil: knapperne i billedvisningen har ingen trykbar forælder; oplæsning kun ved nyt
svar; tryk på et kort i en anden generation. En rigtig skærmlæser er ikke prøvet; det kræver telefonen.
