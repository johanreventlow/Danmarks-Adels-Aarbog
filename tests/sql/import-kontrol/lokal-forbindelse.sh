# tests/sql/import-kontrol/lokal-forbindelse.sh — fælles fail-closed miljøvagt for test-import-sammenligning.sh og
# test-import-ende-til-ende.sh (Codex HØJ4 = Fable I1). Sources (». <fil>«) og kaldes FØR første psql, createdb, dropdb
# eller Rscript:
#   lokal_miljoe [socket]   før enhver forbindelse. Afviser med IMPORT_MILJOE_IKKE_LOKAL (exit 1, uden forbindelses-
#                           forsøg), når PGSERVICE, PGSERVICEFILE eller PGHOSTADDR er sat (de kan føre libpq til en
#                           anden server end PGHOST), eller når PGHOST hverken er tom, én absolut sti (unix-socket-mappe)
#                           eller localhost/127.0.0.1 (CI's TCP). Med »socket« kræves unix-socket (PGHOST tom eller en
#                           sti). PGOPTIONS og PGDATABASE fjernes stille (scriptene vælger selv basen og sessionen), og
#                           alle fem fjernes, så intet kaldt værktøj kan arve dem. En PGHOST med komma (flere værter)
#                           eller en PGPORT med andet end cifre afvises.
#   lokal_server <db>       efter miljøet: forbinder til <db> og sætter LOKAL_SERVER til serverens adresse (tom ved
#                           unix-socket). Er PGHOST tom eller en sti, skal inet_server_addr() være NULL (unix-socket);
#                           ellers IMPORT_MILJOE_IKKE_LOKAL.
# Kendt rest: over localhost/127.0.0.1 kan en loopback-tunnel eller proxy til en fjern server ikke skelnes fra en lokal
# server (serverens egen adresse er ikke klientens). Det er accepteret, fordi scriptene kun køres af udviklere lokalt
# (unix-socket) og i CI (TCP til jobbets egen PostgreSQL-service); kopi-tilstanden kræver unix-socket.

lokal_miljoe_afvis() { echo "IMPORT_MILJOE_IKKE_LOKAL: $1" >&2; exit 1; }

lokal_miljoe() {
  local kraev_socket=${1:-} v
  for v in PGSERVICE PGSERVICEFILE PGHOSTADDR; do
    [ -z "${!v:-}" ] || lokal_miljoe_afvis "$v er sat (${!v}); scriptet afviser alt, der kan føre libpq uden om PGHOST"
  done
  unset PGSERVICE PGSERVICEFILE PGHOSTADDR PGOPTIONS PGDATABASE
  case "${PGPORT:-}" in *[!0-9]*) lokal_miljoe_afvis "PGPORT=$PGPORT er ikke ét portnummer" ;; esac
  case "${PGHOST:-}" in
    *,*) lokal_miljoe_afvis "PGHOST=$PGHOST nævner flere værter" ;;
    ''|/*) ;;
    localhost|127.0.0.1)
      [ -z "$kraev_socket" ] || lokal_miljoe_afvis "PGHOST=$PGHOST er TCP; denne tilstand kræver unix-socket (PGHOST tom eller en socket-mappe)" ;;
    *) lokal_miljoe_afvis "PGHOST=$PGHOST er hverken en lokal socket-mappe, localhost eller 127.0.0.1" ;;
  esac
}

lokal_server() {
  LOKAL_SERVER=$(psql -X -At -v ON_ERROR_STOP=1 -d "$1" -c "SELECT coalesce(host(inet_server_addr()),'')") \
    || lokal_miljoe_afvis "serverens adresse kunne ikke læses fra $1"
  case "${PGHOST:-}" in
    ''|/*) [ -z "$LOKAL_SERVER" ] || lokal_miljoe_afvis "PGHOST='${PGHOST:-}' (unix-socket), men serveren svarer over TCP ($LOKAL_SERVER)" ;;
  esac
}
