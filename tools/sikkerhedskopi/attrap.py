"""Små erstatninger for de eksterne programmer, så testene kører ens på alle maskiner. Bruges kun af tests.

Kaldes som: python attrap.py <program> <mappe> <argumenter …>. Tilstanden læses fra <mappe>/tilstand.json, og hvert
kald noteres i <mappe>/kald.jsonl.
"""
import json
import os
import re
import sys
import time
from pathlib import Path

HOVED = b"attrap-age\n"
STDERR = "Opdigtet Titel media/hemmelig-sti.jpg opdigtet-noegle"  # må aldrig nå udskrift eller fejltekst


def xor(b: bytes) -> bytes:
    return b.translate(bytes(i ^ 0x5A for i in range(256)))


def sum_(b: bytes) -> bytes:
    import hashlib  # kun her, så de andre programmer starter hurtigere
    return hashlib.sha256(b).digest()


def krypter(modtager: str, klar: bytes) -> bytes:
    return HOVED + modtager.encode() + b"\n" + sum_(klar) + xor(klar)


def pg_dump(arg, t):
    ud = Path(arg[arg.index("-f") + 1])
    ud.write_bytes(t["dump"].encode()[:100])
    if t.get("vent"):
        time.sleep(60)
    if t.get("pg_dump_fejl"):
        return 1
    ud.write_bytes(t["dump"].encode())


def pg_restore(arg, t):
    if t.get("pg_restore_fejl") and t["pg_restore_fejl"] in arg:
        return 1
    tekst = Path(arg[-1]).read_bytes()
    if "-l" in arg:
        for i, linje in enumerate(tekst.decode().split("\n")):
            if linje.startswith("COPY "):
                skema, tabel = linje.split(" ")[1].split(".")
                print(f"{i}; 0 {i} TABLE DATA {skema} {tabel} postgres")
    elif "-a" in arg:
        sys.stdout.buffer.write(tekst)


def psql(arg, t):
    sql = arg[arg.index("-c") + 1]
    if "server_version_num" in sql:
        print(t.get("server_version", "170006"))
        return 0
    print(t.get("antal_nu", "2|4") if "change_event" in sql else t["ur"] if "clock_timestamp" in sql else "1")
    return 2 if t.get("psql_fejl") else 0


def offentlig(noeglefil: str) -> str:
    """De opdigtede offentlige nøgler til filens hemmelige: AGE-SECRET-KEY-1ABC giver age1abc."""
    return "\n".join("age1" + x.removeprefix("AGE-SECRET-KEY-1").strip().lower()
                     for x in Path(noeglefil).read_text().split("\n") if x.startswith("AGE-SECRET-KEY-"))


def age_keygen(arg, t):
    print(offentlig(arg[-1]))


def age(arg, t):
    if "-d" in arg:
        modtager = offentlig(arg[arg.index("-i") + 1]).encode()
        hoved, _, rest = Path(arg[-1]).read_bytes().removeprefix(HOVED).partition(b"\n")
        klar = xor(rest[32:])
        if hoved != modtager or sum_(klar) != rest[:32]:
            return 1
        sys.stdout.buffer.write(klar)
        return 0
    klar = sys.stdin.buffer.read()
    if t.get("age_bytter"):  # en pakke, der kan låses op, men ikke rummer det, der blev lagt i
        klar = klar.replace(*(x.encode() for x in t["age_bytter"]))
    Path(arg[arg.index("-o") + 1]).write_bytes(krypter(arg[arg.index("-r") + 1], klar))
    return 1 if t.get("age_fejl") else 0


def brud(t, ord_):
    """Sand de første `antal` gange, kommandoen kommer. Hver gang tæller én byte i filen »brud«."""
    b = t.get("sftp_brud")
    if not b or b["ord"] != ord_:
        return False
    with open(Path(sys.argv[2]) / "brud", "ab") as f:
        f.write(b"x")
        return f.tell() <= b.get("antal", 1)


def sftp(arg, t):
    b = t.get("sftp_brud", {})
    if t.get("sftp_nede") or b.get("derefter_nede") and (Path(sys.argv[2]) / "brud").exists():
        return 255
    for linje in sys.stdin.read().splitlines():
        if t.get("sftp_haenger") and linje.startswith(t["sftp_haenger"]):
            time.sleep(60)
        ord_, *a = [(x[1] or x[2]).replace('\\"', '"') for x in re.finditer(r'"((?:[^"\\]|\\")*)"|(\S+)', linje)]
        brudt = brud(t, ord_)
        if brudt and not t["sftp_brud"].get("efter"):
            return 255
        if t.get("sftp_fejl") and any(ord_ == o and a[-1].endswith(e) for o, e in t["sftp_fejl"]):
            if ord_ == "put":
                Path(a[1]).write_bytes(Path(a[0]).read_bytes()[:50])
            return t.get("sftp_kode", 1)
        try:
            if ord_ == "ls":
                for p in sorted(Path(a[-1]).iterdir()):
                    s = p.lstat()
                    print(f"{'d' if p.is_dir() else '-'}rw-------    ? 501      0      {s.st_size:>10} Dec 23 20:17 {p}")
            elif ord_ == "mkdir":
                Path(a[0]).mkdir()
            elif ord_ == "chmod" and t.get("chmod_afviser"):
                return 1
            elif ord_ == "chmod":
                Path(a[1]).chmod(int(a[0], 8))
            elif ord_ == "put":
                Path(a[1]).write_bytes(Path(a[0]).read_bytes())
            elif ord_ == "get":
                b = Path(a[0]).read_bytes()
                if t.get("byt_byte") and a[0].endswith(".del"):
                    b = b[:-1] + bytes([b[-1] ^ 1])
                Path(a[1]).write_bytes(b)
            elif ord_ == "rename" and t.get("rename_afviser") and Path(a[1]).exists():
                return 1  # en server uden posix-rename
            elif ord_ == "rename":
                os.replace(a[0], a[1])
            elif ord_ == "rm":
                os.remove(a[0])
            else:
                return 1
        except OSError:
            return 1
        if brudt:  # kommandoen er udført, men svaret nåede ikke frem
            return 255


def tmutil(arg, t):
    if arg[0] == "isexcluded":
        print(f"[{'Included' if t.get('tm_med') else 'Excluded'}]  {arg[1]}")


def caffeinate(arg, t):
    time.sleep(60)


def osascript(arg, t):
    return 1 if t.get("osascript_fejl") else 0


def uden_osascript(argumenter, i_stedet="echo RIGTIG DIALOG"):
    """Plistens miljø har ingen testflag, så en fejl i vagten ville ellers vise en rigtig dialog. Står navnet der stadig, køres intet."""
    ud = [x.replace("/usr/bin/osascript", i_stedet) for x in argumenter]
    if any("osascript" in x for x in ud):
        raise AssertionError("osascript kan stadig nås")
    return ud


def launchctl(arg, t):
    """Indlæste opgaver er filer i <mappe>/launchd. Prøven startes med de argumenter og det miljø, dens plist har."""
    import plistlib
    import subprocess
    mappe = Path(sys.argv[2]) / "launchd"
    mappe.mkdir(exist_ok=True)
    if t.get("launchd_haenger") == arg[0]:
        time.sleep(60)
    if t.get("launchd_nede"):
        return 1
    fil = mappe / arg[1].rsplit("/", 1)[1]
    if arg[0] == "print":
        return 0 if arg[1].count("/") == 1 or fil.exists() else 113
    if arg[0] == "bootout":
        if not fil.exists() or any(fil.name.endswith(x) for x in t.get("launchd_slipper_ikke", [])):
            return 3
        fil.unlink()
    elif arg[0] == "bootstrap":
        plist = plistlib.loads(Path(arg[2]).read_bytes())
        if any(plist["Label"].endswith(x) for x in t.get("launchd_afviser", [])) or (mappe / plist["Label"]).exists():
            return 5
        (mappe / plist["Label"]).write_bytes(Path(arg[2]).read_bytes())
        if plist.get("RunAtLoad") and plist["Label"].endswith(".proeve"):
            (Path(sys.argv[2]) / "proeve_svar").write_text(t.get("proeve_svar", "BEMÆRK START: x\nOK proeve\n"))
            with open(plist["StandardOutPath"], "ab") as ud:  # launchd venter ikke på opgaven
                subprocess.Popen(uden_osascript(plist["ProgramArguments"]), env=plist["EnvironmentVariables"], cwd=plist["WorkingDirectory"],
                                 stdin=subprocess.DEVNULL, stdout=ud, stderr=ud, start_new_session=True)
    else:
        return 1


def git(arg, t):
    print(t.get("commit", "a" * 40))


if __name__ == "__main__":
    navn, mappe, *arg = sys.argv[1:]
    with open(Path(mappe) / "kald.jsonl", "a") as f:
        f.write(json.dumps({"navn": navn, "arg": arg, "pid": os.getpid(), "miljoe": dict(os.environ), "env": {
            k: v for k, v in os.environ.items() if k.startswith(("PG", "SUPABASE_", "SFTP_"))}}) + "\n")
    tilstand = json.loads((Path(mappe) / "tilstand.json").read_text())
    if arg == ["--version"]:
        if tilstand.get("kan_ikke_starte") == navn:
            sys.exit(1)
        print(f"{navn} (PostgreSQL) {tilstand.get('klient', '17.6')} (Homebrew)")
        sys.exit(0)
    print(STDERR, tilstand.get("stderr", {}).get(navn, ""), STDERR, file=sys.stderr)
    sys.exit(globals()[navn.replace("-", "_")](arg, tilstand) or 0)
