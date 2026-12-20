#!/bin/bash
# Afprøver worktree-up og worktree-down i et midlertidigt repo med sin egen origin. Rører ikke dette repo.
#   bash tools/worktree/test-worktree.sh
set -uo pipefail
her=$(cd "$(dirname "$0")" && pwd -P)
t=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/wt-test.XXXXXX")" && pwd -P)
echo "Testmappe: $t"
export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.invalid GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=test@example.invalid
fejl=0; ud=""; kode=0
koer() { ud=$("$@" </dev/null 2>&1); kode=$?; }
# Kører med en rigtig pseudoterminal og taster $1 som svar.
tast() { ud=$(python3 - "$@" <<'PY' 2>&1
import os, pty, sys
pid, fd = pty.fork()
if pid == 0: os.execv(sys.argv[2], sys.argv[2:])
ud = b""; sendt = False
while True:
    try: d = os.read(fd, 4096)
    except OSError: break
    if not d: break
    ud += d
    if not sendt and b"alt andet afbryder" in ud: os.write(fd, sys.argv[1].encode() + b"\n"); sendt = True
sys.stdout.write(ud.decode()); sys.exit(os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1]))
PY
); kode=$?; }
tjek() { # navn, forventet exit, tekst der skal stå i output
  if [ "$kode" = "$2" ] && [[ "$ud" == *"$3"* ]]; then echo "ok    $1"
  else echo "FEJL  $1 (exit $kode, ventede $2 og »$3«)"; printf '%s\n' "$ud" | sed 's/^/      /'; fejl=1; fi
}
sand() { local n="$1"; shift; if "$@"; then echo "ok    $n"; else echo "FEJL  $n"; fejl=1; fi; }

git init -q --bare -b main "$t/origin.git"
git clone -q "$t/origin.git" "$t/r" 2>/dev/null; cd "$t/r" || exit 1
git checkout -q -b main
mkdir web mobile
printf '.env\n.env.*\n.worktrees/\nnode_modules/\nwork/\n' > .gitignore
echo '{"name":"t","version":"1.0.0","private":true}' > package.json
echo '{"name":"t","version":"1.0.0","lockfileVersion":3,"requires":true,"packages":{"":{"name":"t","version":"1.0.0"}}}' > package-lock.json
touch web/a mobile/a; git add -A; git commit -qm start; git push -q origin main
git checkout -q -b docs/gammel   # hovedmappen står på en gammel gren, som i virkeligheden
up="$her/worktree-up"; down="$her/worktree-down"; w="$t/r/.worktrees/feat-x"

koer "$up" main;               tjek "up afviser main" 2 "Brug:"
koer "$up" uden-praefiks;      tjek "up afviser gren uden præfiks" 2 "Brug:"
echo 'HEMMELIG=abc123' > mobile/.env
koer "$up" feat/x;             tjek "up melder manglende env" 3 "MANGLER  mobile/.env (findes i hovedmappen)"
sand "up viser ikke env-indhold" test "${ud/abc123/}" = "$ud"
sand "up kopierer ikke env" test ! -e "$w/mobile/.env"
sand "up sætter ingen upstream" test -z "$(git config branch.feat/x.merge)"
koer "$up" feat/x;             tjek "up afviser eksisterende mappe" 1 "findes allerede"
echo a=1 > "$t/env"
koer "$down" "$t/r" docs/gammel;  tjek "down afviser hovedmappen" 1 "hovedmappen kan ikke fjernes"
koer "$down" "$w" feat/y;         tjek "down afviser forkert gren" 1 "ikke på feat/y"
echo ny > "$w/ny.txt"
koer "$down" "$w" feat/x;         tjek "down afviser ucommittet" 1 "ucommittet"
git -C "$w" add ny.txt; git -C "$w" commit -qm ny
koer "$down" "$w" feat/x;         tjek "down afviser upushet" 1 "1 commit(s) findes ikke på GitHub"
git -C "$w" push -q -u origin feat/x 2>/dev/null
koer "$down" "$w" feat/x;         tjek "down afviser ikke-merget" 1 "ikke merget i origin/main"
git clone -q "$t/origin.git" "$t/anden"; git -C "$t/anden" merge -q --no-ff -m merge origin/feat/x; git -C "$t/anden" push -q origin main
git worktree lock --reason "session z" "$w"
koer "$down" "$w" feat/x;         tjek "down afviser låst mappe" 1 "låst: session z"
git worktree unlock "$w"
(cd "$w" && exec sleep 30) & s=$!; sleep 1
koer "$down" "$w" feat/x;         tjek "down afviser mappe i brug" 1 "i brug af: sleep"
kill "$s"; wait "$s" 2>/dev/null
cp mobile/.env "$w/mobile/.env"; echo 'HEMMELIG=kunher' > "$w/web/.env.local"; mkdir "$w/work"; echo u > "$w/work/u æ.txt"
koer "$down" "$w" feat/x;         tjek "down lister og venter" 4 "Intet er slettet"
tjek "down ser identisk kopi" 4 "mobile/.env (4 KB) – identisk"
tjek "down ser unik fil" 4 "web/.env.local (4 KB) – FINDES KUN HER"
tjek "down ser ignoreret mappe" 4 "work (4 KB) – mappe med 1 filer"
sand "down viser ikke env-indhold" test "${ud/kunher/}" = "$ud"
sand "mappen står endnu" test -d "$w"
koer "$down" "$w" feat/x --bekraeft abc;     tjek "down har ingen kode-vej" 2 "Brug:"
ud=$(echo feat/x | "$down" "$w" feat/x 2>&1); kode=$?; tjek "down tager ikke svar fra et rør" 4 "Intet er slettet"
tast nej "$down" "$w" feat/x;                tjek "down afbryder ved andet svar" 1 "afbrudt. Intet er slettet"
sand "mappen står stadig" test -d "$w"
git push -q origin --delete feat/x; git fetch -q --prune   # upstream væk, som efter merge på GitHub
tast feat/x "$down" "$w" feat/x;             tjek "down sletter, når grenens navn tastes" 0 "Mappen er fjernet"
sand "mappen er væk" test ! -e "$w"
sand "grenen er væk" test -z "$(git branch --list feat/x)"
sand "hovedmappens env er urørt" grep -q abc123 mobile/.env
echo; [ "$fejl" = 0 ] && echo "ALLE BESTÅET" || echo "FEJL"
echo "Testmappen er ikke slettet: $t"
exit "$fejl"
