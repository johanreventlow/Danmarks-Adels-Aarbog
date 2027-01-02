#!/usr/bin/env python3
"""Låselister for tillægget (#883), læst af schema.sql uden database. Kør fra repoets rod.

  python3 tests/sql/tillaeg-laase-inventar.py            prøven laase_inventar: listerne regnes igen og sammenlignes med facit (.tsv)
  python3 tests/sql/tillaeg-laase-inventar.py --skriv    skriver facit; påstandene prøves stadig
  python3 tests/sql/tillaeg-laase-inventar.py --fanger   den negative prøve laase_inventar_fanger: opdigtede brud skal give fejl
  --schema <fil>                                         en anden schemafil

Exit 0 = alt holder, 1 = mindst én påstand holder ikke. En påstand, der ikke holder, er et fund om låseformen: ret den ikke for at få grønt.

Formålet: red_tillaeg_laas venter kun på sin allerførste lås, P0 (daa-reimport for pakkens og grundlagets profiler, sorteret). P1 til P8 og
rækkerne tager den med try eller NOWAIT. Den, der venter, holder altså kun P0-låse, og så kan en ring med tillægget kun opstå, hvis en anden
beder om P0 med noget i hånden eller tager flere P0 i en anden orden. Det prøver (f) for alle offentlige funktioner, og det kan ikke undtages.
Løftet gælder, til red_tillaeg_laas er færdig. De senere trin kan vente op til 300 ms på en glemt række, en fremmednøgle eller en unik nøgle med
alle låsene i hånden, og imens kan en redaktør få 40P01. NOWAIT springer kun ventetiden på rækken over: på en tabellås ventes der til lock_timeout.
Resten af listerne viser, hvem der kan få tillægget til at stoppe med TILLAEG_LAAS_OPTAGET, og hvor de andre stadig kan låse hinanden fast.
P-numrene er dem i blokken »GLOBAL LÅSEORDEN FOR IMPORTENS WRITERE OG OVERGANGE« i schema.sql; valget står i docs/decisions.md (2026-12-26).

Fire slags navngivne lister, som alle skal passe præcist: en ny funktion giver exit 1, og det gør en funktion, der ikke længere passer, også.
  KENDT_SENE  påstand (b): de funktioner, der tager P0-P2 eller P4 efter change_set. Prøven er ikke et ja til en ny: den skal vurderes.
  OMVENDT     påstand (f): de funktioner, der holder en af de navngivne låse og beder om en, der står tidligere i ORDEN, med hver sin grund.
  K3          påstand (c): de redaktørfunktioner, der låser en række før change_set uden P1a. Rækkerne i målet tages derfor med NOWAIT.
  (læsning)   NAVNE (den lukkede liste over låsenavne), DYNAMISK med DYNAMISK_SUM, NOEGLER_UDEN_TEKST og TRIGGERTEKSTER: det, et menneske
              har læst, fordi metoden ikke kan. Ændres teksten, skal den læses igen; at rette kontrolsummen alene er at sige, at det er sket.

Liste 1: hver offentlig funktion, der åbner et ændringssæt (begin_change_set) eller selv låser change_set (»direkte«).
  art      redaktør, eller import = kræver importens skriver (require_reimport_*_editor); de kører kun i et program, ikke fra appen
  P1a      fortryd/slet-låsen; »(sent)« = først efter change_set
  før      låse, der tages, før change_set er sikkert åbnet; »?« = change_set kan være åbnet på en af vejene. »T« = gennem en trigger
  klasse   K4 P1a eksklusiv · K2 række først, med P1a · K5 P2 først, uden P1a · K3 række først, uden P1a · K1 ingen række før change_set
           (P1a-kolonnen viser, om en K1 har P1a først)
Liste 2: de rækkelåse, importens funktioner og et trins egne INSERT tager. Fremmednøglernes FOR KEY SHARE står med »barn.kolonne«.

To valg, der former svarene:
  * Påstand (c) om K3 gælder kun art redaktør. Importens egne funktioner har også klasse K3, men tælles ikke med.
  * Importfunktioner, der afviser at køre uden en import begyndt i samme transaktion (de har teksten BEGYNDT, selv eller i et kald, de altid
    gør), regnes som om de allerede holder de låse, private.begin_import_kerne altid tager (P1-P4). Ellers ville deres gentagelse af P1 og
    P4 efter change_set ligne sene låse. Det er en læsning af teksten, ikke en prøve.
Linjenumre står ikke i facit (så skulle det skrives om ved enhver ændring), men i fejlteksterne.

Metoden følger tests/sql/person-purge-lock-inventory.py og går videre: rækkefølge, grene, kald til bunds, triggere (også UPDATE OF og
udskudte), ON DELETE, fremmednøgler. Den sidste definition af en funktion gælder. Metoden kan IKKE se:
  * Ringe med tre eller flere parter. (f) sammenligner to låse i én funktion ad gangen; to par, der hver for sig er i orden, kan sammen med
    en tredje lukke en ring. Det skete: en import holdt P2 og ventede på P7, red_flyt_barn holdt P7 og ventede på P1a, og tillægget holdt P1a
    og ventede på P2. Tillæggets sikkerhed hviler derfor på, at det kun venter på P0, ikke på (f)'s undtagelser.
  * Dynamisk SQL. Hver funktion med EXECUTE står i DYNAMISK med det, den gør, skrevet i hånden, bundet til en kontrolsum af sætningerne. En
    parameter, der bærer SQL eller et tabelnavn, følges ikke tilbage til kalderen. CREATE PROCEDURE og CREATE RULE afvises.
  * Betingelser. En lås i en gren regnes som mulig, men ikke som holdt. Kun fem slags betingelser læses: p_lock, p_trin, TG_OP, UPDATE
    OF-kolonner og faste roller ved INSERT i relation (ROLLE_KONTROL). Triggeres WHEN og TG_TABLE_NAME læses ikke. Listerne kan derfor vise
    låse, der aldrig tages.
  * trg_creation_import (oprettes i en løkke på alle tabeller): den virker kun under en import, hvor P1, P2 og P4 allerede er taget.
  * Hvor mange og præcis hvilke rækker, og i hvilken orden de tages; kun WHERE-teksten vises.
  * Programmets egne låse og rækkefølgen mellem dets kald. Påstand (f) ser ét kald ad gangen. Importprogrammet tager P0 (daa-reimport) som det
    første efter BEGIN og derefter P3 og P4 (red_preflight_reimport_authorization) før P1. Læst i apply_reimport_helpers.R;
    reverse_reimport_legacy_migration_helpers.R tager også P0 først.
  * P0 for flere profiler, når de tages i hver sit kald i samme transaktion. Inden for ét kald må P0 kun tages ét sted: enten én gang eller i en
    løkke fra P0_LOEKKER, hvis ORDER BY er bundet. En funktion, der kalder sig selv, følges ikke.
  * Om to grene udelukker hinanden: (f) regner med, at alt, der står tidligere i teksten, kan være taget. Den kan altså vise et par for meget.
  * Flere kald efter hinanden i én transaktion, ud over importens begyndelse ovenfor (appen sender ét kald pr. transaktion;
    importprogrammet sender flere).
  * Databasens egne låse ud over FOR KEY SHARE ved INSERT/UPDATE: unikke nøgler, fremmednøglekontrol ved sletning af forælderen, sekvenser.
  * Egne nye rækker: en UPDATE af en række, funktionen lige har indsat, vises som en rækkelås.
  * Funktioner uden for schema.sql og databasens faktiske tilstand (prod kan afvige).
Det er grundlag for et review, ikke et bevis for, at baglås er umulig.
"""
import argparse
import hashlib
import pathlib
import re
import sys
from collections import defaultdict, deque

ORD = r'[A-Za-z_]\w*'
IDENT = r'(?:' + ORD + r'\.)?' + ORD
STYRKER = ['KEY SHARE', 'SHARE', 'NO KEY UPDATE', 'UPDATE']


# ---------- tekst ----------

def uden(sql, strenge):
    """Blanker kommentarer (og med strenge=True også tekststrenge); positioner og linjer bevares."""
    token = r"'(?:''|[^'])*'|--[^\n]*|/\*[\s\S]*?\*/"
    def blank(m):
        if m[0][0] == "'" and not strenge:
            return m[0]
        return re.sub(r'[^\n]', ' ', m[0])
    return re.sub(token, blank, sql)


def slutparentes(tekst, start):
    """Positionen af parentesen, der lukker den i start."""
    dybde = 0
    for i in range(start, len(tekst)):
        if tekst[i] == '(':
            dybde += 1
        elif tekst[i] == ')':
            dybde -= 1
            if dybde == 0:
                return i
    raise ValueError('parentes uden slutning: ' + tekst[start:start + 60])


def flad(tekst):
    """Teksten med alt inde i parenteser blanket (parenteserne bliver)."""
    ud, dybde = [], 0
    for tegn in tekst:
        if tegn == ')':
            dybde -= 1
        ud.append(tegn if dybde <= 0 else ' ')
        if tegn == '(':
            dybde += 1
    return ''.join(ud)


def del_komma(tekst):
    f, dele, fra = flad(tekst), [], 0
    for m in re.finditer(',', f):
        dele.append(tekst[fra:m.start()])
        fra = m.end()
    dele.append(tekst[fra:])
    return [d.strip() for d in dele if d.strip()]


def komma_steder(tekst):
    """(fra, til) for hvert led i en kommaliste."""
    skel = [-1] + [m.start() for m in re.finditer(',', flad(tekst))] + [len(tekst)]
    return [(a + 1, b) for a, b in zip(skel, skel[1:])]


# ---------- schema ----------

SYNONYM = {'int': 'integer', 'int4': 'integer', 'int8': 'bigint', 'bool': 'boolean', 'timestamptz': 'timestamp with time zone',
           'varchar': 'character varying', 'float8': 'double precision'}


def argtyper(tekst):
    typer = []
    for arg in del_komma(tekst):
        arg = re.sub(r'\s+', ' ', re.split(r'\bDEFAULT\b|:=|=', arg, flags=re.I)[0].strip())
        m = re.match(r'(INOUT|IN|OUT|VARIADIC)\s+', arg, re.I)
        if m:
            arg = arg[m.end():]
            if m[1].upper() == 'OUT':
                continue
        ord_ = arg.split(' ')
        t = ' '.join(ord_[1:]) if len(ord_) > 1 and arg.lower() not in ('double precision', 'timestamp with time zone') else arg
        t = t.lower().removeprefix('public.').removeprefix('pg_catalog.')
        bas, hale = re.match(r'([^\[]*)(.*)', t).groups()
        typer.append(SYNONYM.get(bas.strip(), bas.strip()) + hale)
    return tuple(typer)


class Skema:
    def __init__(self, sql):
        self.sql = uden(sql, False)
        self.funk = {}          # (navn, argtyper) -> dict
        self.ved_navn = defaultdict(list)
        self.tabeller, self.visninger = set(), set()
        self.fk = defaultdict(list)       # barn -> [(kolonner, forælder, ved sletning)]
        self.trig = defaultdict(list)     # (tabel, hændelse) -> [(navn, tidspunkt, udskudt, kolonner, funktion)]
        self.register = set()
        self.ulaeste = []       # tekster om det, metoden ikke læser
        self._funktioner()
        self._tabeller()
        self._triggere()
        self._ulaest()

    def linje(self, pos):
        return self.sql.count('\n', 0, pos) + 1

    def _funktioner(self):
        sql, pos, ddl = self.sql, 0, list(self.sql)
        moenster = re.compile(r'\bCREATE(?:\s+OR\s+REPLACE)?\s+FUNCTION\s+(' + IDENT + r')\s*\(|'
                              r'^\s*DROP\s+FUNCTION\s+(?:IF\s+EXISTS\s+)?(' + IDENT + r')\s*\(', re.I | re.M)
        while m := moenster.search(sql, pos):
            navn = self.fuldt((m[1] or m[2]))
            luk = slutparentes(sql, m.end() - 1)
            noegle = (navn, argtyper(sql[m.end():luk]))
            if m[2]:
                self.funk.pop(noegle, None)
                pos = luk
                continue
            d = re.search(r'\bAS\s+(\$\w*\$)', sql[luk:], re.I)
            if d is None:
                raise ValueError('funktion uden dollartegn-krop: ' + navn)
            start = luk + d.end()
            slut = sql.find(d[1], start)
            if slut < 0:
                raise ValueError('funktion uden slutning: ' + navn)
            hale = sql[slut:sql.find(';', slut)]
            sprog = re.search(r'\bLANGUAGE\s+(\w+)', sql[luk:start] + hale, re.I)
            self.funk[noegle] = {'navn': navn, 'noegle': noegle, 'linje': self.linje(m.start()), 'krop': sql[start:slut],
                                 'start': start, 'sprog': sprog[1].lower(), 'hoved': sql[m.end():luk],
                                 'parametre': [a.split()[0].lower() for a in del_komma(sql[m.end():luk])]}
            ddl[m.start():slut + len(d[1])] = re.sub(r'[^\n]', ' ', sql[m.start():slut + len(d[1])])
            pos = slut + len(d[1])
        self.ddl = ''.join(ddl)
        for noegle in self.funk:
            self.ved_navn[noegle[0]].append(noegle)

    @staticmethod
    def fuldt(navn):
        navn = navn.lower()
        return navn if '.' in navn else 'public.' + navn

    def slaa_op(self, navn, blandt):
        """Navn uden skema: public før private, som funktionernes search_path."""
        navn = navn.lower()
        if '.' in navn:
            return navn if navn in blandt else None
        for skema in ('public.', 'private.'):
            if skema + navn in blandt:
                return skema + navn
        return None

    def _tabeller(self):
        kode = uden(self.ddl, True)
        for m in re.finditer(r'\bCREATE(?:\s+OR\s+REPLACE)?\s+(?:MATERIALIZED\s+)?VIEW\s+(' + IDENT + r')', kode, re.I):
            self.visninger.add(self.fuldt(m[1]))
        for m in re.finditer(r'\b(CREATE\s+TABLE(?:\s+IF\s+NOT\s+EXISTS)?|ALTER\s+TABLE(?:\s+ONLY)?)\s+(' + IDENT + r')\b([^;]*);', kode, re.I):
            barn = self.fuldt(m[2])
            if m[1].upper().startswith('CREATE'):
                self.tabeller.add(barn)
                aaben = m[3].find('(')
                if aaben < 0:
                    continue
                dele = del_komma(m[3][aaben + 1:slutparentes(m[3], aaben)])
            else:
                dele = del_komma(m[3])
            for del_ in dele:
                r = re.search(r'\bREFERENCES\s+(' + IDENT + r')(\s*\([^)]*\))?', del_, re.I)
                if not r:
                    continue
                f = re.search(r'\bFOREIGN\s+KEY\s*\(([^)]*)\)', del_, re.I)
                if f:
                    kol = tuple(k.strip().lower() for k in f[1].split(','))
                else:
                    k = re.sub(r'^\s*ADD\s+(?:COLUMN\s+)?(?:IF\s+NOT\s+EXISTS\s+)?', '', del_, flags=re.I)
                    kol = (re.match(r'\s*(\w+)', k)[1].lower(),)
                a = re.search(r'\bON\s+DELETE\s+(CASCADE|SET\s+NULL|SET\s+DEFAULT)', del_[r.end():], re.I)
                post = (kol, self.fuldt(r[1]), re.sub(r'\s+', ' ', a[1].upper()) if a else '')
                if post not in self.fk[barn]:
                    self.fk[barn].append(post)

    def _triggere(self):
        def ny(tabel, navn, tid, haendelser, udskudt, funktion):
            funktion = self.slaa_op(funktion, self.ved_navn)
            if funktion is None:
                raise ValueError('trigger uden funktion: ' + navn)
            kol = re.search(r'\bUPDATE\s+OF\s+(.+)', haendelser, re.I | re.S)
            kolonner = frozenset(k.strip().lower() for k in re.split(r'\bOR\b', kol[1], flags=re.I)[0].split(',')) if kol else None
            for h in re.findall(r'\b(INSERT|UPDATE|DELETE|TRUNCATE)\b', haendelser, re.I):
                post = (navn.lower(), tid.upper(), udskudt, kolonner if h.upper() == 'UPDATE' else None, funktion)
                liste = self.trig[self.fuldt(tabel), h.upper()]
                liste[:] = [p for p in liste if p[0] != post[0]] + [post]
        kode, laest = uden(self.ddl, True), 0
        for m in re.finditer(r'\bCREATE(?:\s+OR\s+REPLACE)?\s+(CONSTRAINT\s+)?TRIGGER\s+(\w+)\s+(BEFORE|AFTER|INSTEAD\s+OF)\s+([^;]*?)\bON\s+(' + IDENT +
                             r')\b([^;]*?)\bEXECUTE\s+(?:FUNCTION|PROCEDURE)\s+(' + IDENT + r')\s*\(', kode, re.I):
            laest += 1
            ny(m[5], m[2], m[3], m[4], bool(re.search(r'INITIALLY\s+DEFERRED', m[6], re.I)), m[7])
        antal = len(re.findall(r'\bCREATE\s+(?:OR\s+REPLACE\s+)?(?:CONSTRAINT\s+)?TRIGGER\b', kode, re.I))
        if antal != laest:
            self.ulaeste.append('%d CREATE TRIGGER, men kun %d kunne læses' % (antal, laest))
        # Tekststrenge, der er delt med || eller linjeskift, samles, så CREATE TRIGGER i en EXECUTE format(...) kan læses.
        samlet = re.sub(r"(?<!')'\s*(?:\|\||\n)\s*'(?!')", '', self.ddl)
        kendt = set()
        for loop in re.finditer(r'FOREACH\s+(?:v_t|v_table)\s+IN\s+ARRAY\s+ARRAY\[([^]]*)\]\s+LOOP(.*?)END\s+LOOP;', samlet, re.I | re.S):
            tabeller = re.findall(r"'([\w.]+)'", loop[1])
            for m in re.finditer(r"CREATE TRIGGER (\w+) (BEFORE|AFTER) ([^']*?) ON %s FOR EACH ROW EXECUTE FUNCTION (" + IDENT + r")\(\)'\s*,\s*v_t\)", loop[2], re.I):
                kendt.add(loop.start(2) + m.start())
                for t in tabeller:
                    ny(t, m[1], m[2], m[3], False, m[4])
            for m in re.finditer(r"CREATE TRIGGER %I (BEFORE|AFTER) (.*?) ON private\.%I.*?EXECUTE FUNCTION (" + IDENT + r")\(\)'\s*,\s*'trg_'\s*\|\|\s*v_table\s*\|\|\s*'(\w+)'", loop[2], re.I | re.S):
                kendt.add(loop.start(2) + m.start())
                for t in tabeller:
                    ny('private.' + t, 'trg_' + t + m[4], m[1], m[2], False, m[3])
        for m in re.finditer(r'INSERT\s+INTO\s+version_pk_registry\b(.*?);', self.ddl, re.I | re.S):
            self.register.update('public.' + t for t in re.findall(r"\(\s*'(\w+)'\s*,\s*ARRAY", m[1]))
        if 'FOR r IN SELECT tabel FROM version_pk_registry LOOP' in self.ddl:
            for t in self.register:
                ny(t, 'trg_log_' + t.split('.')[1], 'AFTER', 'INSERT OR UPDATE OR DELETE', False, 'public.log_change')
        blank = uden(samlet, True)
        for m in re.finditer(r'\bCREATE\s+(?:OR\s+REPLACE\s+)?(?:CONSTRAINT\s+)?TRIGGER\b', samlet, re.I):
            if blank[m.start()].strip() or m.start() in kendt or any(re.match(t, samlet[m.start():], re.S) for t in TRIGGERTEKSTER):
                continue
            self.ulaeste.append('CREATE TRIGGER i en tekststreng uden for de kendte løkker: ' + kort(samlet[m.start():m.start() + 120]))

    def _ulaest(self):
        """Kode, der kan tage låse, men som metoden ikke følger."""
        kode = uden(self.ddl, True)
        for m in re.finditer(r'\bCREATE(?:\s+OR\s+REPLACE)?\s+(PROCEDURE|RULE|FUNCTION)\b\s*([\w.]*)', self.ddl, re.I):
            if kode[m.start()].strip() and m[1].upper() == 'FUNCTION':
                continue
            self.ulaeste.append('CREATE %s %s (schema.sql:%d)%s' % (m[1].upper(), m[2], self.linje(m.start()), '' if kode[m.start()].strip() else ' i en tekststreng'))


# ---------- en funktions forløb ----------

def saetninger(krop, vis, sprog):
    """For hvert ord i kroppen: (sætningens begyndelse, sti, løkker). Stien er de grene (IF, ELSE, CASE, LOOP, blok med EXCEPTION), ordet
    står i; en hændelse går forud for en anden på alle veje, når dens sti er en begyndelse på den andens. Giver også grenenes betingelser og
    de grene, der slutter med RETURN eller RAISE (og hvor)."""
    ud, stak, art, har_exc, betingelse, afsluttet = {}, [], {}, set(), {}, {}
    ny, begyndt, paren, case, foer, slut, naeste = True, 0, 0, 0, '', 0, 0
    hvis = None         # (erstatter den grenen før, hvor betingelsen begynder)
    sidste = ''         # den seneste sætning
    nyt_valg = False    # efter CASE som sætning: det første WHEN

    def slut_gren():
        if re.match(r'(?:RETURN(?!\s+(?:QUERY|NEXT)\b)|RAISE\s+EXCEPTION)\b', sidste, re.I):
            afsluttet[stak[-1]] = begyndt

    def gren(slags, erstat, tekst=None):
        nonlocal naeste
        naeste += 1
        art[naeste] = slags
        betingelse[naeste] = tekst
        if erstat:
            slut_gren()
            stak.pop()
        stak.append(naeste)

    for m in re.finditer(r'[A-Za-z_][\w.]*|[();]', krop):
        o, p = m[0].upper(), m.start()
        efter_end = foer == 'END' and not krop[slut:p].strip()
        foer, slut = o, m.end()
        foerste = (ny and o not in ('(', ')', ';')) or (o == 'WHEN' and nyt_valg)
        if foerste:
            begyndt = p
        ny = False
        ud[p] = (begyndt, tuple(stak))
        if o == '(':
            paren += 1
        elif o == ')':
            paren -= 1
        elif o == ';':
            if paren == 0:
                sidste, ny, case = krop[begyndt:p], True, 0
        elif sprog != 'plpgsql':
            continue
        elif foerste and o == 'IF':
            hvis = (False, m.end())
        elif foerste and o in ('ELSIF', 'ELSEIF'):
            hvis = (True, m.end())
        elif foerste and o == 'WHEN':
            hvis, nyt_valg = (True, m.end()), False
        elif foerste and o == 'ELSE':
            gren('IF', True, 'ellers ' + (betingelse[stak[-1]] or '?'))
            ny = True
        elif foerste and o == 'CASE':
            gren('IF', False)
            nyt_valg = True
        elif foerste and o == 'BEGIN':
            gren('BEGIN', False)
            ny = True
        elif foerste and o == 'EXCEPTION':
            har_exc.add(stak[-1])
            gren('IF', True)
            ny = True
        elif foerste and o == 'DECLARE':
            ny = True
        elif foerste and o == 'END':
            slut_gren()
            stak.pop()
        elif efter_end and o in ('IF', 'LOOP', 'CASE'):
            pass
        elif o == 'CASE':
            case += 1
        elif o == 'END' and case:
            case -= 1
        elif o == 'THEN' and hvis and not case and paren == 0:
            gren('IF', hvis[0], re.sub(r'\s+', ' ', vis[hvis[1]:p]).strip().lower())
            ny, hvis = True, None
        elif o == 'LOOP' and not case and paren == 0:
            gren('LOOP', False)
            ny = True
    if stak:
        raise ValueError('ubalancerede blokke')
    return ({p: (b, tuple(n for n in st if art[n] != 'BEGIN' or n in har_exc), {n for n in st if art[n] == 'LOOP'})
             for p, (b, st) in ud.items()}, betingelse, afsluttet)


# Den lukkede liste over låsenavne: {navn: planens lås, ellers None}. Et navn med »:« til sidst efterfølges af en kilde, en person el.lign.; de
# andre er hele nøglen. Et navn, der ikke står her, og et ufuldstændigt navn ('daa-'||'reimport:') giver en (læsning)-fejl: det kunne være P0.
NAVNE = {
    'daa-reimport:': 'P0', 'daa-fortryd-slet': 'P1a', 'daa-steder-struktur': 'P1b', 'samme_som_mutation': 'P2', 'daa-narrative-record-contract': 'P3',
    'daa-reimport-writer:': 'P4', 'daa-identity-candidates:': 'P8', 'daa-membership-create:': 'P10',
    'daa-1939-v50-production-writer': None, 'daa-creation-import:': None, 'daa-embede:': None, 'daa-fact-create:': None,
    'daa-gods-hoerer-under:': None, 'daa-gods-kopi:': None, 'daa-header-evidence:': None, 'daa-koen-rule:': None, 'daa-koordinat-genopbyg': None,
    'daa-postmarkering': None, 'daa-relation-persona-spouse:': None, 'daa-structure-create:': None, 'daa-text-revision-reconciliation:': None,
}


def laasenavn(argument):
    """(navn, teksten som den står) for en låsenøgle; (None, …), når den ikke begynder med et helt navn fra NAVNE. Funktion og frø regnes med: med et
    andet frø er det en anden lås."""
    m = re.match(r"\s*(?:pg_catalog\.)?(hashtext|hashtextextended)\s*\(\s*(format\s*\(\s*)?'([^']*)'\s*(\|\||,|\))", argument)
    if not m:
        return None, None
    fast = m[3].split('%')[0] if m[2] else m[3]
    helt = fast == m[3] and m[4] != '||'
    navn = next((n for n in NAVNE if (fast.startswith(n) if n.endswith(':') else helt and fast == n)), None)
    froe = m[1] == 'hashtext' if navn == 'samme_som_mutation' else re.search(r',\s*0\s*\)\s*$', argument)
    return (navn if froe else None), m[3]


# Flere P0 i én transaktion skal tages i samme orden af alle: kilde og derefter profilnavn. En løkke, der tager P0, skal stå her med sin tekst
# (sammenlignes med kort()). Uden for dem må en funktion kun bede om P0 én gang, i sin egen sætning.
P0_LOEKKER = {
    'public.red_tillaeg_laas':
        'FOR r IN SELECT * FROM jsonb_to_recordset(v_alle_profiler) p(source_id bigint,profile_id text) '
        'ORDER BY source_id, profile_id COLLATE "C" LOOP '
        "PERFORM pg_advisory_xact_lock(hashtextextended('daa-reimport:'||r.source_id||':'||r.profile_id,0));",
    'private.bogtekst_laas_importer':
        "FOR r IN SELECT * FROM jsonb_to_recordset(p_maengde->'profiler') p(source_id bigint,profile_id text) ORDER BY p.source_id,p.profile_id COLLATE \"C\" "
        "LOOP IF p_trin='ydre' THEN PERFORM pg_advisory_xact_lock(hashtextextended('daa-reimport:'||r.source_id||':'||r.profile_id,0));",
}
# En låsenøgle uden et navn fra listen. Undtagelserne (funktion, nøglen) er set igennem: et uuid med sit eget frø og en nøgle, der altid rummer
# skilletegnet chr(31).
NOEGLER_UDEN_TEKST = {
    ('private.validate_source_record_anchor_event', 'hashtextextended(NEW.source_record_id::text,154155)'),
    ('private.validate_source_record_revision_event', 'hashtextextended(NEW.successor_record_id::text,154155)'),
    ('public.red_ret_ocr_felt', 'hashtextextended(concat_ws(chr(31),p_import_key,p_record_key,p_felt),0)'),
}


def niveau(krop, pos):
    """Teksten på samme parentesniveau før pos i samme sætning (indmad i parenteser blanket)."""
    dybde, i = 0, pos - 1
    while i >= 0:
        if krop[i] == ')':
            dybde += 1
        elif krop[i] == '(':
            if dybde == 0:
                break
            dybde -= 1
        elif krop[i] == ';' and dybde == 0:
            break
        i -= 1
    return i + 1


def fra_liste(tekst):
    """FROM-listens led: (navn eller underforespørgsel, alias)."""
    f = flad(tekst)
    led, fra = [], 0
    skel = list(re.finditer(r',|\b(?:(?:LEFT|RIGHT|FULL|INNER|CROSS)\s+(?:OUTER\s+)?)?JOIN\b', f, re.I))
    for m in skel + [None]:
        led.append(tekst[fra:m.start() if m else len(tekst)])
        fra = m.end() if m else 0
    ud = []
    for l in led:
        fl = re.split(r'\b(?:ON|USING)\b', flad(l), flags=re.I)[0]
        l = l[:len(fl)].strip()
        l = re.sub(r'^(?:LATERAL|ONLY)\s+', '', l, flags=re.I)
        if l.startswith('('):
            luk = slutparentes(l, 0)
            a = re.match(r'\s*(?:AS\s+)?(\w+)', l[luk + 1:], re.I)
            ud.append((l[1:luk], a[1].lower() if a else '', True))
        else:
            a = re.match(r'(' + IDENT + r')\s*(\()?', l)
            if a and not a[2]:
                b = re.match(r'\s*(?:AS\s+)?(\w+)', l[a.end():], re.I)
                ud.append((a[1].lower(), (b[1] if b else a[1].split('.')[-1]).lower(), False))
    return ud


def kort(tekst):
    return re.sub(r'\s+', ' ', tekst).strip()


def raekkelaase(skema, krop, vis):
    """(position, tabel, styrke, hvilke rækker) for hver FOR UPDATE/SHARE i kroppen, også i underforespørgsler."""
    for m in re.finditer(r'\bFOR\s+(NO\s+KEY\s+UPDATE|UPDATE|KEY\s+SHARE|SHARE)\b(?:\s+OF\s+(\w+(?:\s*,\s*\w+)*))?', krop, re.I):
        styrke = re.sub(r'\s+', ' ', m[1].upper())
        start = niveau(krop, m.start())
        af = {a.strip().lower() for a in m[2].split(',')} if m[2] else None
        forsoeg = bool(re.match(r'\s*(?:NOWAIT|SKIP\s+LOCKED)\b', krop[m.end():], re.I))
        for l in _laaste(skema, krop, vis, start, m.start(), af, styrke, m.end()):
            yield l + (forsoeg,)


def _laaste(skema, krop, vis, start, slut, af, styrke, pos):
    f = flad(krop[start:slut])
    valg = list(re.finditer(r'\b(?:SELECT|PERFORM)\b', f, re.I))
    if not valg:
        raise ValueError('FOR UPDATE uden SELECT: ' + kort(krop[start:slut + 20]))
    fra = re.compile(r'(?<!DISTINCT )\bFROM\b', re.I).search(f, valg[-1].end())
    if not fra:
        raise ValueError('FOR UPDATE uden FROM: ' + kort(krop[start:slut + 20]))
    hvor = re.compile(r'\b(?:WHERE|GROUP\s+BY|ORDER\s+BY|LIMIT)\b', re.I).search(f, fra.end())
    ende = hvor.start() if hvor else len(f)
    raekker = ''
    if hvor and hvor[0].upper() == 'WHERE':
        w = re.compile(r'\b(?:ORDER\s+BY|LIMIT)\b', re.I).search(f, hvor.end())
        raekker = kort(vis[start + hvor.end():start + (w.start() if w else len(f))])
    for navn, alias, under in fra_liste(krop[start + fra.end():start + ende]):
        if af is not None and alias not in af:
            continue
        if under:
            off = krop.index(navn, start + fra.end())
            yield from _laaste(skema, krop, vis, off, off + len(navn), None, styrke, pos)
            continue
        tabel = skema.slaa_op(navn, skema.tabeller)
        if tabel:
            yield pos, tabel, styrke, raekker or 'alle'
        elif skema.slaa_op(navn, skema.visninger):
            raise ValueError('FOR UPDATE på en visning: ' + navn)
        else:
            yield pos, '?' + navn, styrke, raekker


# Triggere, der oprettes med EXECUTE format(...) i en løkke, metoden kender på anden vis: trg_log_* læses af version_pk_registry, og
# trg_creation_import(_truncate) er beskrevet i hovedet. Løkkerne FOREACH v_t/v_table IN ARRAY ARRAY[...] læses direkte.
TRIGGERTEKSTER = [
    r'CREATE TRIGGER trg_log_%1\$s AFTER INSERT OR UPDATE OR DELETE ON %1\$I FOR EACH ROW EXECUTE FUNCTION log_change\(\)',
    r"CREATE TRIGGER trg_creation_import AFTER INSERT OR UPDATE OR DELETE ON %s FOR EACH ROW WHEN \(coalesce\(current_setting\(''app\.creation_import_batch'', true\), ''''\) <> ''''\) "
    r"EXECUTE FUNCTION private\.creation_import_capture\(\)",
    r"CREATE TRIGGER trg_creation_import_truncate BEFORE TRUNCATE ON %s FOR EACH STATEMENT WHEN \(coalesce\(current_setting\(''app\.creation_import_batch'', true\), ''''\) <> ''''\) "
    r"EXECUTE FUNCTION private\.creation_import_truncate_afvis\(\)",
]
# Dynamisk SQL (EXECUTE) kan ikke læses af kroppen. Hver funktion med EXECUTE skal stå her med det, den gør, og i DYNAMISK_SUM med en
# kontrolsum af det, der blev læst; ellers fejler prøven.
# `register` = tabellerne i version_pk_registry. 'læser' = kun SELECT uden lås.
DYNAMISK = {
    'public._version_lock_row': [('raekke', 'register', 'UPDATE')],
    'public._version_upsert_row': [('dml', 'register', 'INSERT'), ('dml', 'register', 'UPDATE')],
    'public._version_delete_row': [('dml', 'register', 'DELETE')],
    'private.import_fortryd_slet_tabel': [('dml', 'fortryd', 'DELETE')],
    # Tabellerne og kolonnerne, private.bogtekst_steder() mærker daek_tekst eller daek_json:
    'private.bogtekst_laas_raekker': [('raekke', 'bogtekst', 'UPDATE')], 'private.bogtekst_udfoer': [('dml', 'bogtekst', 'UPDATE')],
    # Kun SELECT uden lås:
    'private.bogtekst_raekke': [], 'private.bogtekst_plan': [], 'private.bogtekst_noter': [],
    'public._version_current_row': [], 'public.red_fortryd_change_set': [], 'public.red_slet_person_helt': [],
    'private.validate_estate_kobling': [], 'private.place_henvisninger': [], 'private.vaaben_slet_i_brug': [], 'private.creation_import_after_sha': [],
    'private.creation_import_raekke': [], 'private.import_fortryd_beregn': [], 'private.import_vindue_vurder': [],
    # Kontrolsummen over et tillægs grundlag (opgave 5a): SELECT over elleve faste tabelnavne og et opslag, om målets id'er findes, i fem:
    'private.tillaeg_tilstand': [], 'public.red_tillaeg_status': [], 'public.red_tillaeg_laas': [],
    # Kalder ét trins funktion fra private.tillaeg_trin(), og selve kaldet låser intet. Trinnene står som rødder i KALDERE,
    # for metoden kan ikke følge dispatchens dynamiske kald. Kaldet står i en delransaktion, men en fejl i den rejses altid igen, så en lås slippes ikke:
    'public.red_apply_reimport_tillaeg': [],
    # Kun DDL i engangsovergange, som ingen redaktør og intet trin kalder:
    'private.ensure_reimport_operations': [], 'private.apply_narrative_record_cutover': [],
    'private.apply_narrative_record_contract_acl': [],
}


def dynamisk_sum(f):
    """Kontrolsum af EXECUTE-sætningerne og af de sætninger, der sætter de variable, de bruger (i flere led). En ændring kræver et nyt blik på
    DYNAMISK. Parametre følges ikke: hvad kalderen sender, ses ikke her."""
    vis, krop = f['krop'], uden(f['krop'], True)
    skel = [-1] + [m.start() for m in re.finditer(';', krop)] + [len(krop)]
    led = [(krop[a + 1:b], kort(vis[a + 1:b])) for a, b in zip(skel, skel[1:])]
    med, variable, foer = {i for i, (k, _) in enumerate(led) if re.search(r'\bEXECUTE\b', k, re.I)}, set(), None
    while foer != (len(med), len(variable)):
        foer = len(med), len(variable)
        for i in med:
            variable |= {v.lower() for v in re.findall(r'\b(?:v_\w+|r)\b', led[i][0])}
        for i, (k, _) in enumerate(led):
            sat = re.findall(r'\b(\w+)\s*:=', k) + re.findall(r'\bFOR\s+(\w+)\s+IN\b', k, re.I)
            for m in re.finditer(r'\bINTO\s+(?:STRICT\s+)?(\w+(?:\s*,\s*\w+)*)', k, re.I):
                sat += re.findall(r'\w+', m[1])
            if variable & {v.lower() for v in sat}:
                med.add(i)
    return hashlib.sha256('\n'.join(led[i][1] for i in sorted(med)).encode()).hexdigest()[:12]


DYNAMISK_SUM = {
    'private.apply_narrative_record_contract_acl': '805898654a17', 'private.apply_narrative_record_cutover': '940e0584dc61',
    'private.bogtekst_laas_raekker': '450229aa168c', 'private.bogtekst_noter': 'd6eb1662617d', 'private.bogtekst_plan': '98b1f14e3e0c',
    'private.bogtekst_raekke': '98d56c1777db', 'private.bogtekst_udfoer': 'e05e129bd626',
    'private.creation_import_after_sha': 'd64f6e71a09f', 'private.creation_import_raekke': 'd64f6e71a09f',
    'private.ensure_reimport_operations': '25527e7acf4e', 'private.import_fortryd_beregn': '150daa51da37',
    'private.import_fortryd_slet_tabel': 'a13c835eea8f', 'private.import_vindue_vurder': '1a38705a006a',
    'private.place_henvisninger': '54bc79c3b53d', 'private.vaaben_slet_i_brug': '5d0cd8361f1a', 'private.tillaeg_tilstand': '38aabe201426', 'public.red_tillaeg_laas': '91d9bab2a2bd', 'private.validate_estate_kobling': '82fbd1fe2436',
    'public._version_current_row': 'd1346870e3cb', 'public._version_delete_row': 'e907b5ca6af6', 'public._version_lock_row': 'c4879fcd4fa4',
    'public._version_upsert_row': '8ca8447b998d', 'public.red_fortryd_change_set': 'c735a1e85d01',
    'public.red_slet_person_helt': '94f40716647c', 'public.red_tillaeg_status': '1d0ca747f0d8', 'public.red_apply_reimport_tillaeg': '913c9ea53a4a',
}


def laas_argument(skema, maal, argumenter):
    """Kaldets værdi for parameteren p_lock: 'false', 'p_lock' (den ydre funktions egen) eller 'true' (alt andet)."""
    for noegle in skema.ved_navn[maal]:
        navne = skema.funk[noegle]['parametre']
        if 'p_lock' not in navne:
            continue
        for a in (dele := del_komma(argumenter)):
            if m := re.match(r'p_lock\s*(?:=>|:=)\s*(.+)', a, re.I | re.S):
                return m[1].strip().lower() if m[1].strip().lower() in ('false', 'p_lock') else 'true'
        i = navne.index('p_lock')
        if i < len(dele):
            v = dele[i].strip().lower()
            return v if v in ('false', 'p_lock') else 'true'
        return 'false' if re.search(r'p_lock\s+boolean\s+default\s+false', skema.funk[noegle]['hoved'], re.I) else 'true'
    return 'true'


def trin_argument(skema, maal, argumenter):
    """Kaldets faste tekst for parameteren p_trin (private.bogtekst_laas_importer tager P0 i trin »ydre« og P4 og P1 i trin »import«)."""
    navne = skema.funk[skema.ved_navn[maal][0]]['parametre']
    if 'p_trin' not in navne:
        return None
    dele = del_komma(argumenter)
    m = re.fullmatch(r"'(\w+)'", dele[navne.index('p_trin')]) if len(dele) == len(navne) else None
    return m and m[1]


# trg_enforce_samme_som (INSERT i relation) tager kun P2, når rollen er samme_som/ikke_samme_som OG begge ender er personer. En INSERT med en
# fast rolle eller en fast anden endetype i VALUES udelukkes af teksten selv. Er begge variable, skal funktionen stå her med den kontrol i
# kroppen, der afviser identitetsrollerne; mangler teksten, regnes låsen med.
IDENTITET = 'trg_enforce_samme_som'
ROLLE_KONTROL = {
    'public.red_relation': ["IF p_rolle = 'samme_som' THEN RAISE EXCEPTION", "IF p_rolle = 'ikke_samme_som' THEN RAISE EXCEPTION"],
    'public.red_marker_post': ["IF p_rolle IS NULL OR p_rolle NOT IN ('henviser_til','fejlpost_af')"],
    'public.red_tilfoej_relation': ["IF p_objekt_type NOT IN ('organisation','estate') THEN RAISE EXCEPTION"],
}


def uden_identitet(f, krop, rest, vis, kolonner):
    """Triggerne, som denne INSERT i relation beviseligt ikke udløser låse i."""
    if f['navn'] in ROLLE_KONTROL and all(t in kort(f['krop']) for t in ROLLE_KONTROL[f['navn']]):
        return frozenset({IDENTITET})
    v = re.search(r'\bVALUES\s*\(', rest, re.I)
    if not kolonner or not v:
        return frozenset()
    navne = [x.lower() for x in re.findall(r'\w+', rest[kolonner.end():slutparentes(rest, kolonner.end() - 1)])]
    luk = slutparentes(rest, v.end() - 1)
    if rest[luk + 1:].lstrip().startswith(','):
        return frozenset()
    vaerdi = dict(zip(navne, [vis[v.end() + a:v.end() + b].strip() for a, b in komma_steder(rest[v.end():luk])]))
    fast = {k: x[1:-1] for k, x in vaerdi.items() if re.fullmatch(r"'[^']*'", x)}
    if fast.get('rolle', 'samme_som') not in ('samme_som', 'ikke_samme_som') or any(
            fast.get(k, 'person') != 'person' for k in ('subjekt_type', 'objekt_type')):
        return frozenset({IDENTITET})
    return frozenset()


def haendelser(skema, f):
    """Kroppens hændelser i den rækkefølge, de udføres: (position, art, data, sikker, linje). Sikker = altid udført, når man når dertil."""
    vis = f['krop']
    krop = re.sub(r'(?m)^\s*#\w[^\n]*', lambda m: ' ' * len(m[0]), uden(vis, True))      # fx #variable_conflict
    sted, betingelse, afsluttet = saetninger(krop, vis, f['sprog'])
    retur = [(betingelse[n], pos) for n, pos in afsluttet.items() if betingelse[n] and not sted[pos][1][:-1]]
    ud = []

    def ny(pos, art, data, ordpos, kald=False):
        start, sti, loekker = sted[ordpos]
        foran = krop[start:ordpos]
        sikker = True
        if kald:        # et kald i et udtryk kan være sprunget over (CASE, AND, WHERE ...)
            sikker = not re.search(r'\b(?:CASE|AND|OR|WHERE|FROM|IF|ELSIF|COALESCE|LOOP)\b', foran, re.I)
        ud.append({'pos': pos, 'art': art, 'data': data, 'sikker': sikker, 'linje': skema.linje(f['start'] + ordpos), 'loekker': loekker,
                   'sti': sti, 'grene': {betingelse[n] for n in sti if betingelse[n]},
                   'efter': {b for b, r in retur if r < ordpos}})

    def alene(start, luk):          # kaldet er hele sætningen, altså udført præcis én gang (ikke pr. række i en FROM)
        return bool(re.search(r'\b(?:PERFORM|SELECT)\s+$', krop[:start], re.I) and re.match(r'\s*(?:;|$)', krop[luk + 1:]))

    def saetningsslut(p):
        i = krop.find(';', p)
        return len(krop) if i < 0 else i

    for m in re.finditer(r'(?<![\w.])(' + IDENT + r')\s*\(', krop):
        navn = m[1].lower()
        if m.start() not in sted or re.search(r'\bINTO\s+$', krop[max(0, m.start() - 12):m.start()], re.I):
            continue
        luk = slutparentes(krop, m.end() - 1)
        r = re.fullmatch(r'(?:pg_catalog\.)?pg_(try_)?advisory_(xact_)?lock(_shared)?', navn)
        if r:
            if not r[2]:
                raise ValueError('advisory-lås på sessionsniveau i ' + f['navn'])
            navn, tekst = laasenavn(vis[m.end():luk])
            p = NAVNE.get(navn) or 'anden:' + (tekst or kort(vis[m.end():luk]))
            ny(luk, 'advisory', (p, 'delt' if r[3] else 'eksklusiv', bool(r[1])), m.start(), True)
            ud[-1]['alene'] = alene(m.start(), luk)
            if not navn:
                ny(luk, 'noegle', (f['navn'], kort(vis[m.end():luk])), m.start())
            continue
        maal = skema.slaa_op(navn, skema.ved_navn)
        if maal and maal != f['navn']:
            ny(luk, 'kald', maal, m.start(), True)
            ud[-1]['alene'] = alene(m.start(), luk)
            ud[-1]['laas'] = laas_argument(skema, maal, krop[m.end():luk])
            if trin := trin_argument(skema, maal, vis[m.end():luk]):
                ud[-1]['trin'] = trin
    for m in re.finditer(r'\bLOCK\s+TABLE\s+([\w.,\s]+?)\s+IN\s+([A-Z ]+?)\s+MODE', krop, re.I):
        for t in m[1].split(','):
            tabel = skema.slaa_op(t.strip(), skema.tabeller)
            ny(m.end(), 'tabellaas', (tabel, m[2].upper()), m.start())
            ud[-1]['forsoeg'] = bool(re.match(r'\s*NOWAIT\b', krop[m.end():], re.I))
    for pos, tabel, styrke, raekker, forsoeg in raekkelaase(skema, krop, vis):
        o = max(p for p in sted if p < pos)
        ny(pos, 'raekke', (tabel, styrke, raekker), o)
        ud[-1]['forsoeg'] = forsoeg
    for m in re.finditer(r'\b(INSERT\s+INTO|DELETE\s+FROM|(?<!FOR )(?<!KEY )(?<!DO )UPDATE|MERGE\s+INTO)\s+(?:ONLY\s+)?(' + IDENT + r')\b', krop, re.I):
        tabel = skema.slaa_op(m[2], skema.tabeller)
        verbum = m[1].split()[0].upper()
        if tabel is None:
            if m[2].lower() not in ('set', 'of') and not m[2].lower().startswith('pg_temp.'):
                ny(m.end(), 'ukendt', (verbum, m[2].lower()), m.start())
            continue
        slut = saetningsslut(m.end())
        rest = krop[m.end():slut]
        fl = flad(rest)
        if verbum == 'INSERT':
            k = re.match(r'(?:\s+AS\s+\w+)?\s*\(', rest)
            kol = None
            if k and not re.match(r'\s*(?:SELECT|WITH)\b', rest[k.end():], re.I):
                kol = frozenset(x.lower() for x in re.findall(r'\w+', rest[k.end():slutparentes(rest, k.end() - 1)]))
            ny(slut, 'dml', (tabel, 'INSERT', kol, 'ny række'), m.start())
            ud[-1]['uden_trigger'] = uden_identitet(f, krop, rest, vis[m.end():slut], k) if tabel == 'public.relation' else frozenset()
            if c := re.search(r'\bDO\s+UPDATE\s+SET\b', fl, re.I):
                ny(slut, 'dml', (tabel, 'UPDATE', satte(rest[c.end():]), 'samme nøgle (ON CONFLICT)'), m.start())
        else:
            if verbum == 'MERGE':
                kol = None
            else:
                s_ = re.search(r'\bSET\b', fl, re.I)
                kol = satte(rest[s_.end():]) if s_ else None
            h = re.search(r'\bWHERE\b', fl, re.I)
            hs = re.compile(r'\bRETURNING\b', re.I).search(fl, h.end()) if h else None
            raekker = kort(vis[m.end() + h.end():m.end() + (hs.start() if hs else len(fl))]) if h else 'alle'
            for v in (('INSERT', 'UPDATE', 'DELETE') if verbum == 'MERGE' else (verbum,)):
                ny(slut, 'dml', (tabel, v, kol, raekker), m.start())
    if m := re.search(r'\bEXECUTE\b', krop, re.I):
        ny(m.end(), 'dynamisk', f['navn'], m.start())
    ud.sort(key=lambda x: x['pos'])
    return ud


def satte(tekst):
    """Kolonnerne i en SET-liste."""
    f = flad(tekst)
    slut = re.search(r'\b(?:FROM|WHERE|RETURNING)\b', re.sub(r'(?i)DISTINCT\s+FROM', lambda m: ' ' * len(m[0]), f), re.I)
    ud = set()
    for led in del_komma(tekst[:slut.start() if slut else len(tekst)]):
        venstre = led.split('=')[0]
        ud.update(x.lower() for x in re.findall(r'\w+', venstre))
    return frozenset(ud)


# ---------- samlet forløb ----------

CS = 'public.change_set'
NYE = {'public.estate', 'public.organisation'}
BEGYNDT = 'c.begin_xid=pg_current_xact_id_if_assigned()'
# Tabeller, et trin selv indsætter i: de låse, databasen og triggerne tager ved INSERT, vises på liste 2 som kalderen »INSERT <tabel>«.
INDSAET = ['public.' + t for t in ('fact', 'assertion', 'citation', 'conclusion', 'person', 'family', 'family_member', 'relation', 'estate',
                                   'organisation', 'place', 'story', 'person_lineage_membership')] + [
    'private.' + t for t in ('interpretation_promotion', 'source_persona_identity', 'source_persona_identity_event')]
SVAG = {'delt': 0, 'eksklusiv': 1, 'KEY SHARE': 0, 'SHARE': 0, 'NO KEY UPDATE': 1, 'UPDATE': 1}


class Analyse:
    def __init__(self, skema):
        self.s = skema
        self.ev = {}
        fr = [f for f in skema.funk.values() if f['navn'] == 'private.import_fortryd_raekkefoelge']
        fortryd = [skema.fuldt(t) for t in re.findall(r"'([a-z_.]+)'", fr[0]['krop'])] if fr else []
        # {tabel: de kolonner, en UPDATE sætter; None = alle}
        self.saet = {'register': dict.fromkeys(sorted(skema.register)), 'fortryd': dict.fromkeys(fortryd), 'bogtekst': defaultdict(frozenset)}
        for f in skema.funk.values():
            if f['navn'] == 'private.bogtekst_steder':
                for t, k in re.findall(r"\('([a-z_.]+)', ARRAY\[([^]]*)\], 'daek_(?:tekst|json)'", f['krop']):
                    self.saet['bogtekst'][t] |= frozenset(re.findall(r"'(\w+)'", k))
        self.raa = []
        for noegle, f in skema.funk.items():
            raa = haendelser(skema, f)
            self.raa += raa
            self.ev[noegle] = self._udvid(raa, f)
        tom = {'pos': 0, 'sikker': True, 'linje': 0, 'loekker': set(), 'sti': (), 'grene': set(), 'efter': set()}
        for t in INDSAET:
            self.ev['INSERT ' + t.removeprefix('public.'), ()] = self._dml(tom, t, 'INSERT', None, 'ny række', set())
        self._opsummer()

    def _udvid(self, haendelser_, f):
        ud = []
        for h in haendelser_:
            if h['art'] == 'dynamisk':
                sum_ = dynamisk_sum(f)
                if f['navn'] not in DYNAMISK:
                    self.s.ulaeste.append('ukendt dynamisk SQL i %s (schema.sql:%d): læs den, og tilføj den i DYNAMISK med %s' % (vis_navn(f['navn']), h['linje'], sum_))
                elif DYNAMISK_SUM.get(f['navn']) != sum_:
                    self.s.ulaeste.append('dynamisk SQL i %s (schema.sql:%d) er ændret: læs den igen, ret DYNAMISK, og sæt DYNAMISK_SUM til %s' % (
                        vis_navn(f['navn']), h['linje'], sum_))
                for art, saet, hvad in DYNAMISK.get(f['navn'], ()):
                    for t, kol in self.saet[saet].items():
                        d = (t, hvad, 'dynamisk SQL') if art == 'raekke' else (t, hvad, kol, 'dynamisk SQL')
                        ud += self._udvid([dict(h, art=art, data=d, sikker=False)], f)
            elif h['art'] == 'raekke' and h['data'][0] == CS:
                ud += [h, dict(h, art='cs', data='FOR ' + h['data'][1])]
            elif h['art'] == 'raekke' and h['data'][0] == 'private.creation_import':
                ud += [h, dict(h, art='advisory', data=('P1', h['data'][1], h.get('forsoeg', False)))]
            elif h['art'] == 'tabellaas' and h['data'][0] == CS:
                ud.append(dict(h, art='cs', data='LOCK TABLE ' + h['data'][1]))
            elif h['art'] == 'dml':
                ud += self._dml(h, *h['data'], set())
            else:
                ud.append(h)
        return sorted(ud, key=lambda x: x['pos'])

    def _dml(self, h, tabel, verbum, kol, raekker, set_):
        """Rækkelås, fremmednøgler, triggere og ON DELETE for én INSERT/UPDATE/DELETE."""
        if (tabel, verbum, kol) in set_:
            return []
        set_.add((tabel, verbum, kol))
        ud = []
        if tabel == CS:
            ud.append(dict(h, art='cs', data=verbum))
        if verbum == 'INSERT' and tabel in NYE:
            ud.append(dict(h, art='ny', data=tabel))
        if verbum != 'INSERT':
            ud.append(dict(h, art='raekke', data=(tabel, 'UPDATE' if verbum == 'DELETE' else 'NO KEY UPDATE', raekker), sikker=False))
            if tabel == 'private.creation_import':
                ud.append(dict(h, art='advisory', data=('P1', 'UPDATE' if verbum == 'DELETE' else 'NO KEY UPDATE', False), sikker=False))
        for t in self.s.trig[tabel, verbum]:
            navn, tid, udskudt, kun, funktion = t
            if navn in h.get('uden_trigger', ()):
                continue
            if verbum == 'UPDATE' and kun and kol is not None and not kun & kol:
                continue
            ud.append(dict(h, art='kald', data=funktion, sikker=False, verbum=verbum, trigger='%s på %s' % (navn, tabel.removeprefix('public.')),
                           pos=float('inf') if udskudt else h['pos']))
        if verbum in ('INSERT', 'UPDATE'):
            for k, foraelder, _ in self.s.fk[tabel]:
                if kol is None or set(k) & kol:
                    ud.append(dict(h, art='raekke', sikker=False, fk=True,
                                   data=(foraelder, 'KEY SHARE', '%s.%s' % (tabel.removeprefix('public.'), ','.join(k)))))
        if verbum == 'DELETE':
            for barn, liste in self.s.fk.items():
                for k, foraelder, sletning in liste:
                    if foraelder == tabel and sletning:
                        v = 'DELETE' if sletning == 'CASCADE' else 'UPDATE'
                        ud += self._dml(h, barn, v, None if v == 'DELETE' else frozenset(k),
                                        'følger %s (ON DELETE %s)' % (tabel.removeprefix('public.'), sletning), set_)
        return ud

    def _opsummer(self):
        """Pr. knude: kan den nå change_set, gør den det altid, og hvilke advisory-låse har den altid bagefter. En knude er (funktion, laas);
        for varianterne, se af()."""
        trin = {(n, h['trin']) for ev in self.ev.values() for h in ev if 'trin' in h for n in self.s.ved_navn[h['data']]}
        self.knuder = [(n, l) for n in self.ev for l in (True, False, 'INSERT', 'UPDATE', 'DELETE')] + sorted(trin)
        self.kan = dict.fromkeys(self.knuder, False)
        self.altid = dict.fromkeys(self.knuder, False)
        self.holder = dict.fromkeys(self.knuder, frozenset())
        aendret = True
        while aendret:
            aendret = False
            for k in self.knuder:
                kan, altid, holder = self.kan[k], self.altid[k], self.holder[k]
                for h in self.af(k):
                    fast = h['sikker'] and not h['sti']
                    if h['art'] == 'cs':
                        kan, altid = True, altid or fast
                    elif h['art'] == 'advisory' and fast and not h['data'][2]:
                        holder = holder | {h['data'][:2]}
                    elif h['art'] == 'kald':
                        m = self.maal(h, k[1])
                        kan = kan or any(self.kan[x] for x in m)
                        if fast:
                            altid = altid or all(self.altid[x] for x in m)
                            holder = holder | frozenset.intersection(*(self.holder[x] for x in m))
                if (kan, altid, holder) != (self.kan[k], self.altid[k], self.holder[k]):
                    self.kan[k], self.altid[k], self.holder[k] = kan, altid, holder
                    aendret = True

    def af(self, k):
        """Funktionens hændelser i den variant: p_lock=false udelader grenen IF p_lock; en trigger kaldt ved INSERT udelader grenene for de
        andre handlinger og alt efter en gren IF TG_OP='INSERT', der slutter med RETURN."""
        if k[1] is True:
            return self.ev[k[0]]
        if k[1] is False:
            return [h for h in self.ev[k[0]] if 'p_lock' not in h['grene']]
        if k[1] not in ('INSERT', 'UPDATE', 'DELETE'):
            trin = re.compile(r"(ellers )?p_trin ?= ?'(\w+)'")
            return [h for h in self.ev[k[0]] if all(bool(m[1]) != (m[2] == k[1]) for g in h['grene'] if (m := trin.fullmatch(g)))]
        op = re.compile(r"tg_op ?= ?'(\w+)'")
        return [h for h in self.ev[k[0]]
                if all(m[1].upper() == k[1] for g in h['grene'] if (m := op.fullmatch(g)))
                and not any((m := op.fullmatch(g)) and m[1].upper() == k[1] for g in h['efter'])]

    def maal(self, h, laas):
        """Knuderne, et kald går til (alle funktioner med det navn)."""
        l = h['verbum'] if 'trigger' in h else h['trin'] if 'trin' in h else {'false': False, 'p_lock': laas is not False}.get(h.get('laas'), True)
        return [(n, l) for n in self.s.ved_navn[h['data']]]

    def fra(self, rod):
        """Alle låse, der kan nås fra rod: (hændelse, kan_cs, skal_cs, holdt, via_trigger, funktion, kæde). kan_cs: change_set kan være åbnet
        før låsen; skal_cs: det er det på alle veje."""
        v0 = ((rod, True), False, False, False)
        holdt_i, vej, koe = {v0: self.forudsat(rod)}, {v0: ()}, deque([v0])
        while koe:
            v = koe.popleft()
            for h, kan, skal, holdt in self._gennem(v, holdt_i[v]):
                if h['art'] != 'kald':
                    continue
                for m in self.maal(h, v[0][1]):
                    w = (m, v[1] or 'trigger' in h, kan, skal)
                    if w in holdt_i:
                        if holdt_i[w] <= holdt:
                            continue
                        holdt_i[w] = holdt_i[w] & holdt
                    else:
                        holdt_i[w] = holdt
                        vej[w] = vej[v] + ((v[0][0][0], h['linje'], h.get('trigger')),)
                    koe.append(w)
        for v in holdt_i:
            for h, kan, skal, holdt in self._gennem(v, holdt_i[v]):
                if h['art'] in ('advisory', 'raekke', 'cs', 'tabellaas', 'ny'):
                    yield h, kan, skal, holdt, v[1], v[0][0], vej[v]

    def forudsat(self, rod):
        """Låsene, som importens begyndelse har taget tidligere i samme transaktion, for en funktion, der selv (eller i et kald, den altid gør)
        afviser at køre uden en import begyndt i transaktionen."""
        def kraever(noegle):
            f = self.s.funk.get(noegle)
            return bool(f) and BEGYNDT in f['krop']
        if kraever(rod) or any(h['art'] == 'kald' and h['sikker'] and not h['sti'] and all(kraever(n) for n in self.s.ved_navn[h['data']])
                               for h in self.ev[rod]):
            return frozenset.intersection(*(self.holder[n, True] for n in self.s.ved_navn['private.begin_import_kerne']))
        return frozenset()

    def naaet(self, rod):
        """Navnene på alle funktioner, der kan nås fra rod."""
        set_, koe = {rod}, [rod]
        while koe:
            for h in self.ev[koe.pop()]:
                if h['art'] == 'kald':
                    nye = set(self.s.ved_navn[h['data']]) - set_
                    set_ |= nye
                    koe += nye
        return {n[0] for n in set_}

    def _gennem(self, v, holdt0):
        k, _, kan0, skal0 = v
        ev, foer = self.af(k), []       # foer: (sti, løkker, kan, skal, holder) for hver hændelse før denne
        def cs(h):
            return h['art'] == 'cs' or (h['art'] == 'kald' and any(self.kan[x] for x in self.maal(h, k[1])))
        for i, h in enumerate(ev):
            i_loekke = h['loekker'] and any(cs(g) and g['loekker'] & h['loekker'] for g in ev[i + 1:])
            kan, skal, holdt = bool(kan0 or i_loekke), skal0, holdt0
            for sti, g_kan, g_skal, g_holder in foer:
                kan = kan or g_kan
                if h['sti'][:len(sti)] == sti:
                    skal, holdt = skal or g_skal, holdt | g_holder
            yield h, kan, skal, holdt
            if h['art'] == 'cs':
                foer.append((h['sti'], True, h['sikker'], frozenset()))
            elif h['art'] == 'advisory' and h['sikker'] and not h['data'][2]:
                foer.append((h['sti'], False, False, frozenset({h['data'][:2]})))
            elif h['art'] == 'kald':
                m = self.maal(h, k[1])
                foer.append((h['sti'], cs(h), h['sikker'] and all(self.altid[x] for x in m),
                             frozenset.intersection(*(self.holder[x] for x in m)) if h['sikker'] else frozenset()))


# ---------- listerne ----------

BEGIN = 'public.begin_change_set'
KRITISKE = {'P0', 'P1', 'P1a', 'P1b', 'P2', 'P4'}
# Påstand (b): (funktion, lås, funktionen med låsen). De to første åbner change_set og kalder derefter red_slet_familie_link, som tager P1a delt;
# de er den ene side af ringen med tre parter (hovedet). Personsletningen låser rækker i change_set før P2 (kendt rest i låseordenens blok i
# schema.sql). De to sletninger retter til sidst importrækken (P1), som de for en mærket kilde låste i begyndelsen.
KENDT_SENE = {('red_flyt_barn', 'P1a', 'red_slet_familie_link'), ('red_vaelg_foraeldre', 'P1a', 'red_slet_familie_link'),
              ('red_slet_person_helt', 'P2', 'red_slet_person_helt'), ('red_slet_person_helt', 'P1', 'private.bogtekst_udfoer'),
              ('red_slet_kildetekst', 'P1', 'private.bogtekst_udfoer')}
# Påstand (c). De syv sidste er biografiens (private.mutate_person_narrative_record m.fl.): de låser source_record og derefter change_set.
K3 = {'red_ret_paastand', 'red_ret_ocr_paastand', 'red_ret_ocr_felt', 'red_reverse_placement_membership', 'red_slet_medierelation_uden_evidens',
      'red_upsert_person_narrative_record', 'red_publicer_person_narrative_record', 'red_revider_publiceret_person_narrative_record',
      'red_revalider_person_narrative_record', 'red_kasser_person_narrative_record', 'red_tilbagetraek_person_narrative_record',
      'red_fortryd_person_narrative_publication_event'}
IMPORTVAGTER = {'private.require_reimport_writer_editor', 'private.require_reimport_1939_editor'}


# Påstand (f): den globale rækkefølge i schema.sql, med P0 = daa-reimport først. P6 = rækker i private.source_record, P7 = change_set (rækker
# eller tabel). I red_tillaeg_laas venter et tillæg KUN på P0, og dér holder det kun P0-låse; resten tages med try eller NOWAIT (»Låseformen«).
# Derfor kan kun én slags par lukke en ring med det, uanset hvor mange der er med: en funktion, der holder noget andet, eller en P0 for en anden
# profil, og beder om P0. Sådan et par kan ikke undtages. De andre par rammer ikke tillægget; grunden siger, hvad de betyder for de andre.
ORDEN = ['P0', 'P1', 'P1a', 'P1b', 'P2', 'P3', 'P4', 'P6', 'P7', 'P8']
# Planens første udgave, hvor programmet tog P3 og P4 før red_tillaeg_laas; bruges kun af --fanger.
ORDEN_GAMMEL = ['P0', 'P3', 'P4', 'P1', 'P1a', 'P1b', 'P2', 'P6', 'P7', 'P8']
_PERSONNARRATIV = {'red_upsert_person_narrative_record', 'red_publicer_person_narrative_record', 'red_revider_publiceret_person_narrative_record',
                   'red_revalider_person_narrative_record', 'red_kasser_person_narrative_record', 'red_tilbagetraek_person_narrative_record',
                   'red_fortryd_person_narrative_publication_event'}
# grund: [(holder, beder om, funktionerne)]
_SLETNINGER = {'red_slet_person_helt', 'red_slet_kildetekst'}
OMVENDT = {
    'P3 tages delt af alle, der kører under kontrakt 2, så ingen venter på den (en eksklusiv P3 vises som »P3 eksklusiv« og er ikke undtaget)': [
        ('P3', 'P1', _SLETNINGER),
        ('P3', 'P1a', _SLETNINGER | {'red_fortryd_change_set', 'red_slet_person', 'red_reverse_reimport_cases'}),
        ('P3', 'P1b', _SLETNINGER | {'red_fortryd_change_set', 'red_reverse_reimport_cases'}),
        ('P3', 'P2', _SLETNINGER | {'red_fortryd_change_set', 'red_slet_person', 'red_apply_reimport_cases', 'red_reverse_reimport_cases'}),
        ('P4', 'P3', {'red_finalize_import_batch'})],
    'mærket kilde (#883): importprogrammets orden, P0, P3, P4 og P1, før P1a. P0 for de samme profiler holder importer gennem importprogrammet '
    'ude imens; et kald direkte i databasen tager ikke P0': [
        ('P4', 'P1', _SLETNINGER), ('P4', 'P1a', _SLETNINGER), ('P4', 'P1b', _SLETNINGER)],
    'tager til sidst en række igen, som sletningen har låst fra begyndelsen: importrækken og posterne i private.bogtekst_laasemaengde': [
        ('P1a', 'P1', _SLETNINGER), ('P1b', 'P1', _SLETNINGER), ('P2', 'P1', _SLETNINGER), ('P6', 'P1', _SLETNINGER), ('P7', 'P1', _SLETNINGER),
        ('P8', 'P1', _SLETNINGER), ('P7', 'P6', _SLETNINGER)],
    'kendt rest: sletningerne tager P2 efter P4-P8 og P6 og P7 efter P8. Mod en import på en anden profil kan det give 40P01 (låseordenens blok i '
    'schema.sql, #397 R37B-6)': [
        ('P4', 'P2', _SLETNINGER), ('P6', 'P2', _SLETNINGER), ('P7', 'P2', {'red_slet_person_helt'}), ('P8', 'P2', _SLETNINGER),
        ('P8', 'P6', _SLETNINGER), ('P8', 'P7', _SLETNINGER)],
    'tager P2 igen: fortrydelsen har set hele sættet igennem og taget P2 før change_set, når en samme_som-relation er med (B52a)': [
        ('P7', 'P2', {'red_fortryd_change_set'})],
    'kendt rest (#397 R37B-6): kan give 40P01 mod red_fortryd_change_set. Var den ene side af ringen med tre parter, da tillægget ventede på P2': [
        ('P7', 'P1a', {'red_flyt_barn', 'red_vaelg_foraeldre'})],
    'afviser under kontrakt 2 (NARRATIVE_RECORD_LEGACY_WRITER_DISABLED), før den tager andet end P3; prøves på teksten (AFVISER_K2)': [
        ('P2', 'P1a', {'red_reverse_reimport_cases'}),
        ('P2', 'P1b', {'red_reverse_reimport_cases'}),
        ('P6', 'P1a', {'red_reverse_reimport_cases'}),
        ('P6', 'P1b', {'red_reverse_reimport_cases'})],
    'biografiens funktioner tager change_set i private.narrative_record_state og låser derefter den samme post igen': [
        ('P7', 'P6', _PERSONNARRATIV)],
    'importens egne trin: importer på samme profil holdes ude af P4 (og, gennem importprogrammet, af P0); P6-P8 tager hvert trin i sin egen orden (låseordenens blok)': [
        ('P6', 'P4', {'red_preflight_reimport_name_completion', 'red_preflight_1939_v50_name_completion'}),
        ('P7', 'P6', {
            'red_activate_reimport_batch', 'red_activate_1939_v50_batch', 'red_apply_reimport_person_create', 'red_apply_1939_v50_person_create',
            'red_apply_reimport_cases', 'red_apply_reimport_import_activate', 'red_apply_reimport_import_hide', 'red_apply_reimport_legacy_migration',
            'red_apply_reimport_person_from_persona', 'red_reverse_reimport', 'red_reverse_1939_v50_reimport'}),
        ('P8', 'P6', {'red_apply_reimport_import_activate', 'red_apply_reimport_import_hide', 'red_apply_reimport_person_from_persona',
                      'red_apply_reimport_publication_identity', 'red_apply_reimport_publication_persona', 'red_apply_reimport_record_persona',
                      'red_apply_reimport_record_persona_create'}),
        ('P8', 'P7', {'red_apply_reimport_import_activate', 'red_apply_reimport_import_hide', 'red_apply_reimport_import_reverse',
                      'red_apply_reimport_person_from_persona'})],
}
assert not any(x == 'P0' for par in OMVENDT.values() for _, x, _ in par), 'et par, der beder om P0, kan ikke undtages'
AFVISER_K2 = {'red_reverse_reimport_cases'}
AFVISNING_K2 = ("PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-narrative-record-contract',0)); IF public.narrative_record_contract_version()>=2 "
                "THEN RAISE EXCEPTION 'NARRATIVE_RECORD_LEGACY_WRITER_DISABLED'; END IF;")


def vis_navn(navn):
    return navn.removeprefix('public.')


def vis_noegle(noegle, skema):
    return vis_navn(noegle[0]) + ('' if len(skema.ved_navn[noegle[0]]) == 1 else '(%s)' % ','.join(noegle[1]))


def daekket(holdt, data):
    return any(p == data[0] and SVAG[s] >= SVAG[data[1]] for p, s in holdt)


def kaede(vej, funktion, linje):
    led = ['%s (schema.sql:%d)%s' % (vis_navn(n), l, ' gennem triggeren ' + t if t else '') for n, l, t in vej]
    return ' → '.join(led + ['%s (schema.sql:%d)' % (vis_navn(funktion), linje)])


def offentlige(a):
    triggere = {p[4] for liste in a.s.trig.values() for p in liste}
    return sorted(n for n in a.s.funk if n[0].startswith('public.') and n[0] not in triggere)


def raa_naaer_begin(a):
    """Uafhængig, grov søgning efter de offentlige funktioner, der når begin_change_set: kun navne i kroppen, uden grene og rækkefølge."""
    navne = {n: {m.lower() for m in re.findall(r'(?<![\w.])(' + IDENT + r')\s*\(', uden(f['krop'], True))} for n, f in a.s.funk.items()}
    naaer, foer = {BEGIN}, None
    while foer != naaer:
        foer = set(naaer)
        kort_navn = {n.split('.')[1] for n in naaer} | naaer
        naaer |= {n[0] for n, kald in navne.items() if kald & kort_navn}
    return naaer


def liste1(a):
    """(linjer, sene låse [((funktion, lås, funktionen med låsen), tekst)], noter, klasser, funktioner der når begin_change_set)."""
    linjer, sene, noter, klasser, med_begin = [], [], [], {}, set()
    for n in offentlige(a):
        if not a.kan[n, True] or n[0] == BEGIN:
            continue
        foer, efter, adv_foer, adv_efter, p1a = set(), set(), {}, {}, []
        funktioner, brud = a.naaet(n), {}
        for h, kan, skal, holdt, trigger, funktion, vej in a.fra(n):
            if h['art'] == 'raekke':
                tekst = vis_navn(h['data'][0]) + ':' + h['data'][1] + (':FK' if h.get('fk') else '') + (':T' if trigger else '')
                if not skal:
                    foer.add(tekst + ('?' if kan else ''))
                if kan:
                    efter.add(tekst)
            elif h['art'] == 'advisory':
                p, styrke, _ = h['data']
                if not skal:
                    adv_foer[p + ':' + styrke] = 1
                if kan and not daekket(holdt, h['data']):
                    adv_efter[p + ':' + styrke] = 1
                    if p in KRITISKE:
                        brud.setdefault((p, styrke, funktion[0], h['linje']), (kaede(vej, funktion[0], h['linje']), holdt))
                if p == 'P1a':
                    p1a.append((SVAG[styrke], styrke, kan))
        begin = BEGIN in funktioner
        if begin:
            med_begin.add(n[0])
        for (p, styrke, f, _), (k, holdt) in sorted(brud.items()):
            tekst = '%s tager %s (%s) efter change_set: %s' % (vis_navn(n[0]), p, styrke, k)
            # Uden begin_change_set og med P1a holdt: tillægget (P1a eksklusiv) kommer aldrig forbi P1a, mens funktionen kører.
            if not begin and p in ('P1b', 'P2') and daekket(holdt, ('P1a', 'delt')):
                noter.append(tekst)
            else:
                sene.append(((vis_navn(n[0]), p, vis_navn(f)), tekst))
        art = 'import' if funktioner & IMPORTVAGTER else 'redaktør'
        foerste = any(not kan for _, _, kan in p1a)
        staerk = max(p1a)[1] if p1a else 'ingen'
        if foerste and staerk == 'eksklusiv':
            k = 'K4'
        elif foer and foerste:
            k = 'K2'
        elif any(x.startswith('P2:') for x in adv_foer):
            k = 'K5'
        elif foer:
            k = 'K3'
        else:
            k = 'K1'
        klasser[vis_navn(n[0])] = (k, art)
        linjer.append('\t'.join(['1', vis_noegle(n, a.s), art, 'begin_change_set' if begin else 'direkte',
                                 staerk + ('' if foerste or not p1a else ' (sent)'), ','.join(sorted(adv_foer)) or '-', ','.join(sorted(foer)) or '-',
                                 ','.join(sorted(adv_efter)) or '-', ','.join(sorted(x for x in efter if not x.endswith(':T'))) or '-',
                                 ','.join(sorted(x for x in efter if x.endswith(':T'))) or '-', k]))
    return linjer, sene, noter, klasser, med_begin


def p0_raekkefoelge(a):
    """P0 for flere profiler: kun i en løkke fra P0_LOEKKER, ellers ét kald, der er hele sætningen. To steder efter hinanden fanger (f)."""
    def p0(h):
        return h['art'] == 'advisory' and h['data'][0] == 'P0'
    naar, foer = {n for n, ev in a.ev.items() if any(p0(h) for h in ev)}, None
    while naar != foer:
        foer = set(naar)
        naar |= {n for n, ev in a.ev.items() if any(h['art'] == 'kald' and set(a.s.ved_navn[h['data']]) & naar for h in ev)}
    ud = []
    for n in sorted(naar):
        bundet = P0_LOEKKER.get(n[0])
        if bundet and bundet not in kort(a.s.funk[n]['krop']):
            ud.append('(f) løkken med P0 i %s er ændret: læs rækkefølgen, og ret P0_LOEKKER' % vis_navn(n[0]))
        for h in a.ev[n]:
            if (p0(h) or h['art'] == 'kald' and set(a.s.ved_navn[h['data']]) & naar) and (not h.get('alene') or h['loekker'] and not bundet):
                ud.append('(f) %s kan bede om P0 flere gange i ukendt rækkefølge (schema.sql:%d); er det ét kald, så skriv det som sin egen sætning, PERFORM f(…);' % (vis_navn(n[0]), h['linje']))
    return ud + ['(f) %s tager ikke længere P0: ret P0_LOEKKER' % x for x in sorted(set(P0_LOEKKER) - {n[0] for n in naar})]


def omvendte(a, orden):
    """{(funktion, holder, beder om): tekst} for hver offentlig funktion, der kan holde en lås og derefter bede om en, der står tidligere i orden.
    En lås, den med sikkerhed holder i forvejen, og et forsøg (try, NOWAIT) tæller ikke som at bede om den; men for P0 tæller
    også en, den holder, for det kan være en anden profil. »andet« er enhver anden lås og
    meldes kun, når der bedes om P0."""
    def laas(h):
        if h['art'] == 'advisory' and h['data'][0] in orden:
            return h['data']
        if h['art'] == 'raekke' and h['data'][0] == 'private.source_record':
            return 'P6', h['data'][1], h.get('forsoeg', False)
        if h['art'] == 'cs':
            return 'P7', h['data'], h.get('forsoeg', False)
        if h['art'] in ('advisory', 'raekke', 'tabellaas'):
            return 'andet', '', True

    def tager(k, h):
        l = laas(h)
        if l:
            return {(l[0], l[1], k[0][0], h['linje'])} if l[0] != 'andet' else {('andet', '', '', 0)}
        return set().union(*(alt[m] for m in a.maal(h, k[1]))) if h['art'] == 'kald' else set()

    def gennem(k, foer):
        ev, foer = a.af(k), set(foer)
        for i, h in enumerate(ev):
            senere = [g for g in ev[i + 1:] if g['loekker'] & h['loekker']] if h['loekker'] else []
            yield h, foer.union(*(tager(k, g) for g in senere))
            foer |= tager(k, h)

    alt, aendret = dict.fromkeys(a.knuder, frozenset()), True       # alle låse, der kan nås fra knuden
    while aendret:
        aendret = False
        for k in a.knuder:
            ny = alt[k].union(*(tager(k, h) for h in a.af(k)))
            if ny != alt[k]:
                alt[k], aendret = ny, True
    ud = {}
    for rod in offentlige(a):
        if rod[0] == BEGIN:
            continue
        sikkert = {}
        for h, _, _, holdt, _, funktion, _ in a.fra(rod):
            noegle = funktion, h['linje'], h['data']
            sikkert[noegle] = sikkert.get(noegle, holdt) & holdt
        kan, koe = {(rod, True): frozenset()}, deque([(rod, True)])
        while koe:
            k = koe.popleft()
            for h, foer in gennem(k, kan[k]):
                for m in a.maal(h, k[1]) if h['art'] == 'kald' else ():
                    if m not in kan or not foer <= kan[m]:
                        kan[m] = kan.get(m, frozenset()) | foer
                        koe.append(m)
        for k, foer0 in kan.items():
            for h, foer in gennem(k, foer0):
                l = laas(h)
                if not l or l[2] or l[0] != 'P0' and daekket(sikkert.get((k[0], h['linje'], h['data']), frozenset()), l):
                    continue
                for y, styrke, funktion, linje in sorted(foer):
                    if y == 'andet':
                        if l[0] == 'P0':
                            ud[vis_navn(rod[0]), y, 'P0'] = '%s kan holde en anden lås og beder om P0 i %s (schema.sql:%d)' % (vis_navn(rod[0]), vis_navn(k[0][0]), h['linje'])
                    elif y == l[0] == 'P0':
                        ud[vis_navn(rod[0]), 'P0', 'P0'] = '%s beder om P0 to steder: %s (schema.sql:%d) og %s (schema.sql:%d); rækkefølgen er ukendt' % (
                            vis_navn(rod[0]), vis_navn(funktion), linje, vis_navn(k[0][0]), h['linje'])
                    elif orden.index(l[0]) < orden.index(y):
                        holder = y + (' eksklusiv' if y == 'P3' and styrke != 'delt' else '')
                        ud.setdefault((vis_navn(rod[0]), holder, l[0]), '%s holder %s og beder om %s: %s (schema.sql:%d), så %s (schema.sql:%d)' % (
                            vis_navn(rod[0]), holder, l[0], vis_navn(funktion), linje, vis_navn(k[0][0]), h['linje']))
    return ud


KALDERE = ['private.require_reimport_open_batch', 'private.decide_interpretation_core', 'private.decide_source_persona_identity',
           'private.lock_identity_people', 'private.validate_interpretation_promotion_items', 'private.import_overgang_laas',
           'private.tillaeg_trin_godkendelse', 'private.tillaeg_trin_accept', 'private.tillaeg_trin_person', 'private.tillaeg_trin_faktum',
           'private.tillaeg_trin_vielse', 'private.tillaeg_trin_ny_person',
           'private.tillaeg_trin_ny_familie',
           'private.tillaeg_trin_nyt_barn', 'private.tillaeg_trin_nyt_maal', 'private.tillaeg_trin_forhold'] + [
    'public.red_' + x for x in ('begin_import_batch', 'begin_import_overgang', 'finalize_import_batch', 'import_skrevet')] + [
    'public.red_apply_reimport_' + x for x in ('import_godkendelse', 'interpretation_accept', 'person_from_persona', 'identity_rule',
                                               'fact_create', 'family_marriage', 'import_activate', 'import_hide', 'import_reverse')]

# Påstand (d): (kalder, funktionen med låsen, tabel, styrke, noget af rækkernes tekst), afskrevet fra planens opgave 1.
KRAEVET = [
    ('private.decide_interpretation_core',) * 2 + ('private.interpretation', 'UPDATE', 'id=p_interpretation_id'),
    ('private.require_reimport_open_batch', 'private.lock_reimport_writer', 'P4', 'eksklusiv', ''),
    ('private.require_reimport_open_batch',) * 2 + ('private.reimport_batch', 'UPDATE', 'id=batch_id'),
    ('private.decide_source_persona_identity',) * 2 + ('private.source_persona', 'UPDATE', ''),
    ('private.decide_source_persona_identity',) * 2 + ('private.source_persona_identity', 'UPDATE', ''),
    ('private.decide_source_persona_identity', 'private.lock_family_rows', 'person', 'UPDATE', 'id=ANY(p_person_ids)'),
    ('private.decide_source_persona_identity', 'private.lock_family_rows', 'family', 'UPDATE', 'id IN (SELECT family_id'),
    ('private.decide_source_persona_identity', 'private.lock_family_rows', 'family_member', 'UPDATE', 'family_id IN (SELECT family_id'),
    ('private.lock_identity_people',) * 2 + ('person', 'UPDATE', ''),
    ('private.validate_interpretation_promotion_items',) * 2 + ('private.interpretation', 'UPDATE', ''),
    ('private.validate_interpretation_promotion_items',) * 2 + ('private.interpretation_promotion_rule_line', 'UPDATE', ''),
    ('private.validate_interpretation_promotion_items',) * 2 + ('private.source_persona', 'UPDATE', ''),
    ('private.validate_interpretation_promotion_items',) * 2 + ('private.source_persona_identity', 'UPDATE', ''),
    ('private.validate_interpretation_promotion_items',) * 2 + ('private.source_persona_placement', 'SHARE', ''),
    ('private.validate_interpretation_promotion_items',) * 2 + ('fact', 'SHARE', ''),
    ('private.validate_interpretation_promotion_items',) * 2 + ('assertion', 'NO KEY UPDATE', ''),
    ('private.import_overgang_laas',) * 2 + ('P2', 'eksklusiv', ''),
    ('private.import_overgang_laas',) * 2 + ('private.source_record', 'UPDATE', 'import_narrativer'),
    ('private.import_overgang_laas',) * 2 + ('change_set', 'ACCESS EXCLUSIVE', 'hele tabellen'),
    ('private.import_overgang_laas',) * 2 + ('P8', 'eksklusiv', ''),
    ('private.import_overgang_laas',) * 2 + ('private.source_persona', 'UPDATE', ''),
    ('private.import_overgang_laas', 'private.lock_identity_people', 'person', 'UPDATE', ''),
    ('private.import_overgang_laas', 'private.lock_family_rows', 'family', 'UPDATE', ''),
    ('private.import_overgang_laas', 'private.lock_family_rows', 'family_member', 'UPDATE', ''),
    ('private.import_overgang_laas',) * 2 + ('private.creation_import_udskudt', 'UPDATE', ''),
    ('INSERT citation',) * 2 + ('source', 'KEY SHARE', 'citation.source_id'),
    ('INSERT fact',) * 2 + ('place', 'KEY SHARE', 'fact.sted_id'),
    ('INSERT family_member',) * 2 + ('person', 'KEY SHARE', 'family_member.person_id'),
    ('INSERT family_member',) * 2 + ('family', 'KEY SHARE', 'family_member.family_id'),
    # En påstands og en konklusions mål er polymorft og har ingen fremmednøgle: faktum låses af triggeren, ikke af databasen selv.
    ('INSERT assertion', 'private.validate_polymorf_subjekt_findes (trigger)', 'fact', 'KEY SHARE', ''),
    ('INSERT conclusion', 'enforce_relation_evidence_target (trigger)', 'fact', 'KEY SHARE', ''),
]


def liste2(a):
    linjer = set()
    for kalder in KALDERE + sorted(n[0] for n in a.ev if n[0].startswith('INSERT ')):
        rod = a.s.ved_navn.get(kalder) or [(kalder, ())]
        for n in rod:
            if n not in a.ev:
                raise ValueError('kalderen findes ikke i schemaet: ' + kalder)
            for h, _, _, _, trigger, funktion, _ in a.fra(n):
                if h['art'] == 'raekke':
                    tabel, styrke, raekker = h['data']
                elif h['art'] == 'advisory':
                    (tabel, styrke, _), raekker = h['data'], '-'
                    if tabel == 'P1':
                        continue        # rækken i creation_import står der allerede
                elif h['art'] == 'cs' and h['data'].startswith('LOCK TABLE '):
                    tabel, styrke, raekker = CS, h['data'].removeprefix('LOCK TABLE '), 'hele tabellen'
                else:
                    continue
                linjer.add('\t'.join(['2', vis_navn(kalder), vis_navn(funktion[0]) + (' (trigger)' if trigger else ''), vis_navn(tabel), styrke, raekker]))
    return sorted(linjer)


def laase_undtagelser():
    """De nøjagtige linjer standser fortsat en ny lås, også efter --skriv."""
    fil = pathlib.Path(__file__).with_name('tillaeg-laase-undtagelser.tsv')
    begrundelse, linjer = None, {}
    for linje in fil.read_text(encoding='utf-8').splitlines()[2:]:
        if not linje:
            begrundelse = None
        elif linje.startswith('# '):
            begrundelse = linje[2:]
        elif begrundelse and linje not in linjer and linje.count('\t') == 5:
            linjer[linje] = begrundelse
        else:
            raise ValueError(f'Undtagelsen mangler en gruppe, gentages eller har forkert form: {linje}')
    return linjer


def laase_daekket(a, linjer):
    navne = a.s.ved_navn.get('public.red_tillaeg_laas', [])
    if len(navne) != 1:
        return ['(d) laase_daekket: red_tillaeg_laas mangler eller har flere former']
    styrker = {s: i for i, s in enumerate(STYRKER + ['ACCESS EXCLUSIVE'])}
    styrker.update(delt=0, eksklusiv=1)
    holdt, orden, fejl = {}, [], []
    for h in a.ev[navne[0]]:
        art, data = h['art'], h['data']
        if art == 'raekke' or art == 'advisory':
            tabel, styrke = data[:2]
            if art == 'raekke':
                if tabel == 'private.source_record':
                    orden.append('P6')
                if not h.get('forsoeg'):
                    fejl.append('(d) laase_daekket: rækkelåsen på %s mangler NOWAIT' % tabel)
            if art == 'advisory' and tabel in ORDEN:
                orden.append(tabel)
                if tabel not in ('P0', 'P1') and not data[2]:
                    fejl.append('(d) laase_daekket: %s kan vente' % tabel)
        elif art == 'cs' and data.startswith('LOCK TABLE '):
            tabel, styrke = 'change_set', data.removeprefix('LOCK TABLE ')
            orden.append('P7')
            if not h.get('forsoeg'):
                fejl.append('(d) laase_daekket: P7 mangler NOWAIT')
        elif art == 'tabellaas' and not h.get('forsoeg'):
            fejl.append('(d) laase_daekket: tabellåsen på %s mangler NOWAIT' % data[0])
            continue
        else:
            continue
        tabel = vis_navn(tabel)
        holdt[tabel] = max(holdt.get(tabel, -1), styrker[styrke])
    if list(dict.fromkeys(orden)) != ORDEN:
        fejl.append('(d) laase_daekket: P0-P8 afviger fra ORDEN')
    uden = set()
    for linje in linjer:
        _, _, _, tabel, styrke, _ = linje.split('\t')
        if holdt.get(tabel, -1) < styrker[styrke]:
            uden.add(linje)
    begrundede = laase_undtagelser().keys()
    fejl.extend('(d) laase_daekket: udækket lås uden begrundelse: '+x for x in sorted(uden - begrundede))
    fejl.extend('(d) laase_daekket: fjern undtagelse for en lås, der er væk eller dækket: '+x for x in sorted(begrundede - uden))
    return fejl


def proev(sql, facit, orden=ORDEN):
    """(fejl, linjer, opsummering). Fejlene begynder med påstandens bogstav."""
    skema = Skema(sql)
    a = Analyse(skema)
    fejl = []
    for n, ev in a.ev.items():
        for h in ev:
            if h['art'] == 'ukendt' or (h['art'] == 'raekke' and h['data'][0].startswith('?')):
                fejl.append('(læsning) ukendt tabel %s i %s (schema.sql:%d)' % (h['data'], vis_navn(n[0]), h['linje']))
            if h['art'] == 'noegle' and h['data'] not in NOEGLER_UDEN_TEKST:
                fejl.append('(læsning) låsenøglen i %s (schema.sql:%d) har ikke et kendt, helt navn (listen NAVNE; navnet skrives som én fast tekst uden ::text): %s' % (vis_navn(n[0]), h['linje'], h['data'][1]))
    fejl += ['(læsning) ' + x for x in skema.ulaeste]
    noegler, dynamiske = ({h['data'] if art == 'noegle' else h['data'] for h in a.raa if h['art'] == art} for art in ('noegle', 'dynamisk'))
    fejl += ['(læsning) %s har ikke længere låsenøglen %s: ret NOEGLER_UDEN_TEKST' % x for x in sorted(NOEGLER_UDEN_TEKST - noegler)]
    brugt = {navn for f in skema.funk.values() for navn in NAVNE if "'" + navn in f['krop']}
    fejl += ['(læsning) ingen funktion bruger længere låsenavnet %s: ret NAVNE' % x for x in sorted(set(NAVNE) - brugt)]
    fejl += ['(læsning) %s har ikke længere EXECUTE: ret DYNAMISK' % x for x in sorted((set(DYNAMISK) | set(DYNAMISK_SUM)) - dynamiske)]
    fejl += p0_raekkefoelge(a)
    for navn in AFVISER_K2:
        for n in skema.ved_navn['public.' + navn]:
            if not re.search(r'\bBEGIN\b\s*' + re.escape(AFVISNING_K2), kort(skema.funk[n]['krop'])):
                fejl.append('(f) %s afviser ikke længere kontrakt 2 som det første: grunden i OMVENDT holder ikke' % navn)
    l1, sene, noter, klasser, med_begin = liste1(a)
    l2 = liste2(a)
    fejl += laase_daekket(a, l2)
    raa = {n[0] for n in offentlige(a)} & raa_naaer_begin(a) - {BEGIN}
    fejl += ['(a) %s når begin_change_set, men står ikke på liste 1' % vis_navn(n) for n in sorted(raa - med_begin)]
    fejl += ['(b) ' + t for noegle, t in sene if noegle not in KENDT_SENE]
    fejl += ['(b) %s tager ikke længere %s i %s efter change_set: ret KENDT_SENE' % x for x in sorted(KENDT_SENE - {noegle for noegle, _ in sene})]
    k3 = {n for n, (k, art) in klasser.items() if k == 'K3' and art == 'redaktør'}
    fejl += ['(c) %s er K3 (række først, uden P1a), men står ikke på listen K3' % n for n in sorted(k3 - K3)]
    fejl += ['(c) %s er ikke længere K3: ret listen' % n for n in sorted(K3 - k3)]
    omvendt, kendt = omvendte(a, orden), {(f, y, x) for par in OMVENDT.values() for y, x, navne in par for f in navne}
    fejl += ['(f) ' + tekst for noegle, tekst in sorted(omvendt.items()) if noegle not in kendt]
    fejl += ['(f) %s holder ikke længere %s, når den beder om %s: ret OMVENDT' % x for x in sorted(kendt - set(omvendt))]
    delt = [x.split('\t')[1:] for x in l2]
    for kalder, funktion, tabel, styrke, tekst in KRAEVET:
        if not any((k, f, t, s) == (vis_navn(kalder), vis_navn(funktion), tabel, styrke) and tekst in r for k, f, t, s, r in delt):
            fejl.append('(d) liste 2 mangler: %s, %s, %s, %s' % (vis_navn(kalder), vis_navn(funktion), tabel, styrke))
    # P7 dækker nye godser og organisationer: INSERT kommer først, når change_set er åbnet.
    for n in offentlige(a):
        if n[0].startswith('public.red_'):
            for t, linje in sorted({(h['data'], h['linje']) for h, _, skal, *_ in a.fra(n) if h['art'] == 'ny' and not skal}):
                fejl.append('(d) %s indsætter i %s, før change_set er åbnet (schema.sql:%d)' % (vis_navn(n[0]), vis_navn(t), linje))
    linjer = l1 + l2
    if not facit:
        fejl.append('(e) 0 linjer i facit')
    else:
        ny, gammel = set(linjer), set(facit)
        fejl += ['(e) ikke i facit: ' + x[:300] for x in linjer if x not in gammel]
        fejl += ['(e) kun i facit: ' + x[:300] for x in facit if x not in ny]
        if not fejl and linjer != facit:
            fejl.append('(e) rækkefølgen er ikke facits')
    return fejl, linjer, {'n': len(l1), 'm': len(l2), 'k3': len(k3), 'sene': len({noegle for noegle, _ in sene}), 'noter': noter, 'klasser': klasser, 'omvendt': len(omvendt)}


HOVED = ['# Skrevet af tests/sql/tillaeg-laase-inventar.py --skriv. Ret ikke i hånden; kolonnerne er forklaret i scriptets hoved.',
         '# 1\tfunktion\tart\tåbner\tP1a\tadvisory før\trækker før\tadvisory efter\trækker efter\trækker efter (triggere)\tklasse',
         '# 2\tkalder\tfunktion med låsen\ttabel\tstyrke\trækker']


def fanger(sql, facit):
    """Opdigtede brud lægges ind i en kopi af teksten; hvert skal give sin egen fejl (og dermed exit 1). Til sidst prøves det rigtige schema mod
    planens første rækkefølge: påstand (f) skal selv finde den ring, der blev set med to forbindelser."""
    if not facit:
        print('FEJL laase_inventar_fanger: 0 linjer i facit')
        return 1

    def ny(navn, krop):
        return '\nCREATE FUNCTION public.red_proeve_%s() RETURNS void LANGUAGE plpgsql AS $$ BEGIN\n%s\nEND $$;\n' % (navn, krop)

    def om(navn, argumenter, krop):
        """En ny, sidste definition af en rigtig funktion (den sidste gælder), så den ikke længere passer på sin liste."""
        assert re.search(r'FUNCTION (?:public\.)?%s\(' % navn, sql)
        return '\nCREATE OR REPLACE FUNCTION public.%s(%s) RETURNS void LANGUAGE plpgsql AS $$ BEGIN\n%s\nEND $$;\n' % (navn, argumenter, krop)

    aabn = "  PERFORM begin_change_set('proeve','proeve','person',1);\n"
    p1a = "  PERFORM pg_advisory_xact_lock_shared(hashtextextended('daa-fortryd-slet',0));\n"
    person = '  PERFORM 1 FROM person WHERE id=1 FOR UPDATE;\n'
    rigtig = sql
    hoved = 'CREATE OR REPLACE FUNCTION private.lock_family_rows(p_person_ids bigint[])'
    orden = 'ORDER BY p.source_id,p.profile_id COLLATE "C" LOOP\n    IF p_trin='
    assert sql.count(orden) == 1
    sql = sql.replace(orden, orden.replace(' LOOP', ' DESC LOOP'))
    k2 = "  IF public.narrative_record_contract_version()>=2 THEN RAISE EXCEPTION 'NARRATIVE_RECORD_LEGACY_WRITER_DISABLED'; END IF;\n"
    i = sql.index(k2, sql.index('CREATE OR REPLACE FUNCTION public.red_reverse_reimport_cases('))
    sql = sql[:i] + sql[i + len(k2):]
    i = sql.index('\nBEGIN\n', sql.index('CREATE OR REPLACE FUNCTION private.place_henvisninger(')) + len('\nBEGIN\n')
    sql = sql[:i] + "  EXECUTE 'SELECT 1 FROM public.place WHERE id=$1 FOR UPDATE' USING p_place_id;\n" + sql[i:]
    ind = re.search(re.escape(hoved) + r'.*?\bBEGIN\n', sql, re.S).end()
    sql = (sql[:ind] + '  PERFORM 1 FROM public.place WHERE id=1 FOR UPDATE;\n' + sql[ind:] + ny('sen', aabn + p1a) + ny('kaldt', p1a) +
           ny('kalder', aabn + '  PERFORM red_proeve_kaldt();') + ny('gods', "  INSERT INTO estate(navn) VALUES ('Prøvegaard');\n" + aabn) +
           ny('org', "  INSERT INTO organisation(navn) VALUES ('Prøveselskab');\n" + aabn) +
           ny('raekke', person + aabn) +
           ny('omvendt', "  PERFORM private.lock_reimport_writer(1,'proeve');\n" + p1a) +
           ''.join(ny(navn, person + '  PERFORM pg_advisory_xact_lock(hashtextextended(%s,0));' % noegle) for navn, noegle in (
               ('delt_navn', "'daa-'||'reimport:'||'1:proeve'"), ('format', "format('daa-%s:%s:%s','reimport',1,'proeve')"))) +
           ny('p0to', ''.join("  PERFORM pg_advisory_xact_lock(hashtextextended('daa-reimport:%d:proeve',0));\n" % k for k in (2, 1))) +
           ny('p0fra', "  PERFORM pg_advisory_xact_lock(hashtextextended('daa-reimport:'||k,0)) FROM unnest(ARRAY[2,1]) k;") +
           ny('p0loekke', '  FOR i IN 1..2 LOOP PERFORM red_proeve_p0(); END LOOP;') +
           ny('p0', "  PERFORM pg_advisory_xact_lock(hashtextextended('daa-reimport:1:proeve',0));\n") +
           ny('p0sent', p1a + '  PERFORM red_proeve_p0();') + ny('p0raekke', person + '  PERFORM red_proeve_p0();') +
           ny('parameter', "  PERFORM private.proeve_laas('daa-fortryd-slet');") +
           '\nCREATE FUNCTION private.proeve_laas(p_noegle text) RETURNS void LANGUAGE sql AS $$ SELECT pg_advisory_xact_lock(hashtextextended(p_noegle,0)) $$;\n' +
           ny('variabel', "  DECLARE v_n text:='daa-fortryd-slet'; BEGIN PERFORM pg_advisory_xact_lock(hashtextextended(v_n,0)); END;") +
           '\nCREATE PROCEDURE public.red_proeve_procedure() LANGUAGE plpgsql AS $$ BEGIN PERFORM 1 FROM person FOR UPDATE; END $$;\n' +
           "\nDO $$ BEGIN EXECUTE 'CREATE TRIGGER trg_proeve AFTER INSERT ON public.fact ' || 'FOR EACH ROW EXECUTE FUNCTION public.red_proeve_kaldt()'; END $$;\n" +
           ny('kontrakt', "  PERFORM pg_advisory_xact_lock(hashtextextended('daa-narrative-record-contract',0));\n" + p1a) +
           om('red_vaelg_foraeldre', 'p_assertion_id bigint, p_konfidens text DEFAULT NULL', aabn) +
           om('red_ret_paastand', 'p_assertion_id bigint, p_forventet jsonb, p_grund text, p_interpretation_id uuid, p_dato jsonb DEFAULT NULL', aabn))
    venter = [
        ('P1a efter begin_change_set', '(b) red_proeve_sen tager P1a'),
        ('P1a efter begin_change_set, i en kaldt funktion', '(b) red_proeve_kalder tager P1a'),
        ('ny rækkelås i en kaldt funktion', '(e) ikke i facit: 2\tprivate.decide_source_persona_identity\tprivate.lock_family_rows\tplace\tUPDATE'),
        ('INSERT i estate før begin_change_set', '(d) red_proeve_gods indsætter i estate'),
        ('INSERT i organisation før begin_change_set', '(d) red_proeve_org indsætter i organisation'),
        ('en kendt sen funktion, der ikke længere passer', '(b) red_vaelg_foraeldre tager ikke længere P1a'),
        ('en ny funktion med rækken først og uden P1a', '(c) red_proeve_raekke er K3'),
        ('P4 før P1a, uden change_set', '(f) red_proeve_omvendt holder P4 og beder om P1a'),
        ('eksklusiv P3 før P1a', '(f) red_proeve_kontrakt holder P3 eksklusiv og beder om P1a'),
        ('et kendt omvendt par, der ikke længere passer', '(f) red_vaelg_foraeldre holder ikke længere P7'),
        ('P0 efter P1a, i en kaldt funktion', '(f) red_proeve_p0sent holder P1a og beder om P0'),
        ('P0 efter en personrække', '(f) red_proeve_p0raekke kan holde en anden lås og beder om P0'),
        ('P0 for to kilder i omvendt orden', '(f) red_proeve_p0to beder om P0 to steder'),
        ('P0 pr. række i en FROM', '(f) red_proeve_p0fra kan bede om P0 flere gange'),
        ('P0 i en løkke gennem en kaldt funktion', '(f) red_proeve_p0loekke kan bede om P0 flere gange'),
        ('ORDER BY … DESC i sletningens løkke med P0', '(f) løkken med P0 i private.bogtekst_laas_importer er ændret'),
        ('et låsenavn sat sammen af to stykker', '(læsning) låsenøglen i red_proeve_delt_navn '),
        ('et låsenavn sat sammen med format()', '(læsning) låsenøglen i red_proeve_format '),
        ('låsenøgle som parameter til en hjælper', '(læsning) låsenøglen i private.proeve_laas '),
        ('låsenøgle i en variabel', '(læsning) låsenøglen i red_proeve_variabel '),
        ('EXECUTE med FOR UPDATE i en funktion på DYNAMISK', '(læsning) dynamisk SQL i private.place_henvisninger '),
        ('trigger oprettet i en DO-blok', '(læsning) CREATE TRIGGER i en tekststreng uden for de kendte løkker: CREATE TRIGGER trg_proeve'),
        ('CREATE PROCEDURE', '(læsning) CREATE PROCEDURE public.red_proeve_procedure'),
        ('kontrakt 2-afvisningen fjernet', '(f) red_reverse_reimport_cases afviser ikke længere kontrakt 2'),
        ('en funktion på listen K3, der ikke længere passer', '(c) red_ret_paastand er ikke længere K3'),
    ]
    # Fjern en konkret rækkelås, og gør en anden ventende. De skal fanges uafhængigt af TSV-facit.
    ankor = 'WHERE p.id=ANY(v_maalraekker.personer) ORDER BY p.id FOR UPDATE NOWAIT;'
    assert sql.count(ankor) == 1
    sql = sql.replace(ankor, ankor.replace('FOR UPDATE NOWAIT', 'FOR SHARE NOWAIT'))
    medlem = 'WHERE m.family_id=ANY(v_familier) ORDER BY m.family_id,m.person_id,m.rolle COLLATE "C" FOR UPDATE NOWAIT;'
    assert sql.count(medlem) == 1
    sql = sql.replace(medlem, medlem.replace(' NOWAIT', ''))
    # En eksisterende undtagelse for story dækker ikke en ny linje, der rammer samme tabel.
    sql = sql.replace('  PERFORM 1 FROM public.place WHERE id=1 FOR UPDATE;\n',
                      '  PERFORM 1 FROM public.place WHERE id=1 FOR UPDATE;\n'
                      '  PERFORM 1 FROM public.story WHERE id=1 FOR UPDATE;\n', 1)
    venter += [
        ('for svag lås på person', '(d) laase_daekket: udækket lås uden begrundelse:'),
        ('ventende medlemslås', '(d) laase_daekket: rækkelåsen på public.family_member mangler NOWAIT'),
        ('ny lås på en tabel med andre undtagelser',
         '(d) laase_daekket: udækket lås uden begrundelse: 2\tprivate.decide_source_persona_identity\tprivate.lock_family_rows\tstory\tUPDATE'),
    ]
    fejl = proev(sql, facit)[0]
    fejl += ['gammel: ' + x for x in proev(rigtig, facit, ORDEN_GAMMEL)[0]]
    venter.append(('red_slet_person_helt mod planens første rækkefølge (P4 før P1a)', 'gammel: (f) red_slet_person_helt holder P1a og beder om P4'))
    # #883: fristens luk (red_luk_import_vindue_nu) har sine låse som sit eneste værn mod et samtidigt fortryd. Hver for sig, for uden låsen på
    # change_set står funktionen slet ikke på liste 1.
    start = rigtig.index('CREATE OR REPLACE FUNCTION public.red_luk_import_vindue_nu(')
    slut = rigtig.index('END $red_luk_import_vindue_nu$;', start)
    for navn, gammel, erstatning, tekst in (
            ('fristens luk uden rækkelås', 'WHERE id=p_import_id FOR UPDATE', 'WHERE id=p_import_id',
             '(f) red_luk_import_vindue_nu holder P2 og beder om P1'),
            ('fristens luk uden lås på change_set', 'LOCK TABLE public.change_set IN ACCESS EXCLUSIVE MODE;', '',
             '(e) kun i facit: 1\tred_luk_import_vindue_nu')):
        krop = rigtig[start:slut]
        assert krop.count(gammel) == 1
        fejl += [navn + ': ' + x for x in proev(rigtig[:start] + krop.replace(gammel, erstatning) + rigtig[slut:], facit)[0]]
        venter.append((navn, navn + ': ' + tekst))
    mangler = [navn for navn, tekst in venter if not any(x.startswith(tekst) for x in fejl)]
    for navn in mangler:
        print('FEJL laase_inventar_fanger: »%s« blev ikke fanget' % navn)
    if not mangler:
        print('OK laase_inventar_fanger: %d af %d opdigtede brud fanget' % (len(venter), len(venter)))
    return int(bool(mangler))


def main():
    p = argparse.ArgumentParser(description='Låselister for tillægget (#883); se scriptets hoved.')
    p.add_argument('--skriv', action='store_true', help='skriv facit')
    p.add_argument('--fanger', action='store_true', help='den negative prøve')
    p.add_argument('--schema', type=pathlib.Path, default=pathlib.Path('schema.sql'))
    arg = p.parse_args()
    fil = pathlib.Path(__file__).with_suffix('.tsv')
    sql = arg.schema.read_text(encoding='utf-8')
    facit = [x for x in fil.read_text(encoding='utf-8').split('\n') if x and not x.startswith('#')] if fil.exists() else []
    if arg.fanger:
        return fanger(sql, facit)
    fejl, linjer, tal = proev(sql, facit)
    if arg.skriv:
        fil.write_text('\n'.join(HOVED + linjer) + '\n', encoding='utf-8')
        fejl = [x for x in fejl if not x.startswith('(e)')]
    for x in tal['noter']:
        print('NOTE laase_inventar: uden begin_change_set og dækket af P1a, som holdes fra begyndelsen: ' + x)
    for x in fejl:
        print('FEJL laase_inventar: ' + x.removeprefix('(e) ' if x == '(e) 0 linjer i facit' else ''))
    print('%s laase_inventar: %d + %d linjer, K3=%d, %d kendte sene advisory-låse, %d kendte omvendte par' % ('FEJL' if fejl else 'OK', tal['n'], tal['m'], tal['k3'], tal['sene'], tal['omvendt']))
    if any(x.startswith('(e)') for x in fejl):
        print('HJÆLP (e): listen over låse er ændret, fx af en ny funktion. Se linjerne igennem, kør python3 tests/sql/tillaeg-laase-inventar.py --skriv, og commit .tsv-filen.')
    if any(not x.startswith('(e)') for x in fejl):
        print('HJÆLP (øvrige fejl): --skriv hjælper ikke. Læs scriptets hoved: ret funktionens rækkefølge, eller vurdér låsen, og skriv den på den navngivne liste med en grund.')
    return int(bool(fejl))


if __name__ == '__main__':
    sys.exit(main())
