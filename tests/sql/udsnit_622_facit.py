"""Facit for udsnit af registret (#622 punkt 1b, trin 1), regnet af de rækker, kalderen selv kan læse (pk.fuld i fixtures/pk-fuld.sql).

Reglerne er »Aftalen« i docs/superpowers/plans/2026-12-30-flere-slaegter-hentning-622-trin1.md og står her én gang til, uafhængigt af databasens
kroppe. Medlemskaberne kan kalderen ikke læse; de er hentet som ejer, og reglen om, hvem der må se dem, står i Facit.

`uden` slår én regel fra. Det bruges kun til at vise, at testdata og facit opdager, hvis reglen mangler (REGLER).
"""
import collections

BARN = {'barn', 'adopteret_barn', 'plejebarn', 'stedbarn'}  # BARN_ROLLER i packages/core/src/personNavn.ts
BESIDDELSE = {'ejer', 'medejer', 'panthaver'}               # BESIDDELSE_ROLLER og erBesiddelse i packages/core/src/estates.ts
DEL = 4000
UDGIVET = {'active', 'historical'}

REGLER = {
    'samme_som': 'personens andre poster følger med', 'samme_som_begge_veje': 'samme_som følges også baglæns',
    'stop': 'der gås ikke videre fra en post med slægt', 'stop_paa_posten': 'kernen standser ved posten, ikke ved personen',
    'uden_linje_har_slaegt': 'et medlem uden linje har slægt', 'koordinat_har_slaegt': 'en koordinat med linjekode giver slægt',
    'medlemskab_giver_ikke_slaegt': 'et medlemskab af en linje uden koordinat er ikke nok til at standse',
    'medlemmer_er_kerne': 'alle medlemmer begynder i kernen', 'skema': 'skemaets kanoniske linje går forud for linjens række',
    'udgivet': 'en slægt, der ikke er udgivet, tæller ikke for gæsten', 'led_ud': 'ét led mere om kernen', 'aner': 'alle aner',
    'kun_barn_har_aner': 'adoptivforældre er ikke aner', 'stifter': 'linjens stifter er med, også uden for udsnittet', 'alle_linjer': 'stifteren for hver linje, også dem, svaret ikke bruger', 'kun_delens_linjer': 'navnelistens del har kun stifterne for sine egne linjer',
    'person_har_slaegt': 'visesUnder standser ved personen, ikke ved posten', 'ikke_soeskende': 'visesUnder går ikke direkte til søskende',
    'kontrol_barn': 'forældre til poster i grupper', 'kontrol_par': 'familier med to partnere i grupper', 'kontrol_alle_partnere': 'alle familiens partnere',
    'ejerroller': 'kun ejer, medejer og panthaver', 'aegtefaelle': 'anekredsen har ægtefællerne med',
}


def hoved(k):  # compareLineHead + person_id
    g, n, e = k['generation_local'], k['printed_number'], k['printed_number_label']
    return (g is None, g or 0, n is not None, n or 0, e if e is not None else '' if n is None else str(n), k['person_id'])


class Facit:
    """d: fuld, medlemskaber, slaegter [{id,status}], ejere [{estate_id,person_id,rolle}], godser [id], redaktion."""

    def __init__(self, d, uden=None):
        assert uden is None or uden in REGLER, uden
        self.uden, self.f, red = uden, d['fuld'], d['redaktion']
        f = self.f
        self.synlige = [p['id'] for p in f['personer']]
        self.kendt = set(self.synlige)
        self.vises = {s['id'] for s in d['slaegter'] if red or uden == 'udgivet' or s['status'] in UDGIVET}
        self.familie, self.af = collections.defaultdict(list), collections.defaultdict(list)
        for m in f['familiemedlemmer']:
            r = {**m, 'r': m['rolle'].lower()}
            self.familie[m['family_id']].append(r); self.af[m['person_id']].append(r)
        self.nabo = collections.defaultdict(set)
        if uden != 'samme_som':
            for e in f['samme_som']:
                self.nabo[e['alias']].add(e['canonical'])
                if uden != 'samme_som_begge_veje': self.nabo[e['canonical']].add(e['alias'])
        medl = [m for m in d['medlemskaber'] if m['art'] in ('agnatic', 'editorial') and m['person_id'] in self.kendt and m['slaegt_id'] in self.vises]
        self.medlemmer = collections.defaultdict(set)
        for m in medl: self.medlemmer[m['slaegt_id']].add(m['person_id'])
        self.uden_linje = [{'person_id': m['person_id'], 'slaegt_id': m['slaegt_id']} for m in medl if m['slaegt_id'] not in m['linjers']]
        # Kildens linjekode → slægt, som keyFor i packages/core/src/lineage.ts.
        # Begge lister er i id-orden, og den sidste række for en kode gælder; for skemaet vælges den, før der ses på dens kanoniske linjer.
        kode = {(l['source_id'], l['kode']): l['slaegt_id'] for l in f['linjer'] if l['kode']}
        if uden != 'skema':
            skema = {s['id']: s for s in f['skemaer'] if s['kind'] == 'stamtavle'}
            sidste = {(skema[e['scheme_id']]['source_id'], e['code']): e for e in f['skemaindgange'] if e['scheme_id'] in skema}
            for n, e in sidste.items():
                linjer = {x['lineage_id'] for x in f['skemalinjer'] if x['entry_id'] == e['id'] and x['relation_kind'] == 'canonical'}
                if len(linjer) == 1: kode[n] = skema[e['scheme_id']]['slaegt_id']
        self.slaegt = collections.defaultdict(set)  # postens egne slægter
        if uden != 'koordinat_har_slaegt':
            for k in f['koordinater']:
                s = kode.get((k['source_id'], k['legacy_line_code']))
                if s in self.vises: self.slaegt[k['person_id']].add(s)
        if uden != 'uden_linje_har_slaegt':
            for u in self.uden_linje: self.slaegt[u['person_id']].add(u['slaegt_id'])
        if uden == 'medlemskab_giver_ikke_slaegt':
            for m in medl: self.slaegt[m['person_id']].add(m['slaegt_id'])
        self.boern = {m['person_id'] for m in f['familiemedlemmer'] if m['rolle'].lower() in BARN}
        self.ejere, self.godser = d['ejere'], d['godser']

    # Vandringerne
    def poster(self, ider):
        ud, koe = set(), [x for x in ider if x in self.kendt]
        while koe:
            x = koe.pop()
            if x not in ud: ud.add(x); koe += self.nabo[x]
        return ud

    def _familie(self, ider): return {m['person_id'] for x in ider for r in self.af[x] for m in self.familie[r['family_id']]}

    def _via(self, ider, egen, andres):
        return {m['person_id'] for x in ider for r in self.af[x] if r['r'] in egen for m in self.familie[r['family_id']] if m['r'] in andres and m['person_id'] != x}

    def foraeldre(self, ider): return self._via(ider, BARN if self.uden == 'kun_barn_har_aner' else {'barn'}, {'partner'})

    def med_aner(self, ider):
        alle = nye = set(ider)
        while nye and self.uden != 'aner':
            nye = self.poster(self.foraeldre(nye) - alle) - alle
            alle = alle | nye
        return alle

    def egne_slaegter(self, person): return set().union(*(self.slaegt.get(x, ()) for x in person))

    def slaegter(self, pid):
        """visesUnder på hele personer: egne slægter, ellers dem, ægtefæller, forældre og børn fører til."""
        set_, koe, ud = set(), [self.poster({pid})], set()
        if self.uden == 'person_har_slaegt': koe = [{pid}]
        foerste = koe[0]
        while koe:
            person = koe.pop()
            if person <= set_: continue
            set_ |= person
            egne = self.egne_slaegter(person)
            if egne:
                ud |= egne
                if person == foerste: return sorted(egne)
                continue
            naer = self._via(person, {'partner'}, {'partner', 'barn'}) | self._via(person, {'barn'}, {'partner', 'barn'} if self.uden == 'ikke_soeskende' else {'partner'})
            koe += [{x} if self.uden == 'person_har_slaegt' else self.poster({x}) for x in naer - set_]
        return sorted(ud)

    def kerne(self, start):
        kerne = nye = self.poster(start)
        while nye:
            nye = self.poster(self._familie(nye) - kerne) - kerne
            kerne = kerne | nye
            if self.uden != 'stop':
                har = lambda x: self.egne_slaegter(self.poster({x})) if self.uden == 'stop_paa_posten' else self.slaegt.get(x)
                nye = {x for x in nye if not har(x)}
        return kerne

    # Felterne
    def koordinater(self, ider, del_=False):
        alle = self.uden == 'kun_delens_linjer' if del_ else self.uden != 'alle_linjer'
        brugt = {(k['source_id'], k['legacy_line_code']) for k in self.f['koordinater'] if k['legacy_line_code'] and (k['person_id'] in ider or alle)}
        bedst = {}
        for k in self.f['koordinater']:
            n = (k['source_id'], k['legacy_line_code'])
            if n in brugt and (n not in bedst or hoved(k) < hoved(bedst[n])): bedst[n] = k
        stiftere = set() if self.uden == 'stifter' else {(k['person_id'], k['source_id']) for k in bedst.values()}
        return [k for k in self.f['koordinater'] if k['person_id'] in ider or (k['person_id'], k['source_id']) in stiftere]

    def _evidens(self, navn, emner):
        e = self.f[navn]; fakta = [x for x in e['fakta'] if emner is None or x['subjekt_id'] in emner]; fid = {x['id'] for x in fakta}
        konk = [x for x in e['konklusioner'] if x['target_id'] in fid]; aid = {x['valgt_assertion_id'] for x in konk}
        ud = {'fakta': fakta, 'konklusioner': konk, 'paastande': [x for x in e['paastande'] if x['id'] in aid]}
        if 'henvisninger' in e: ud['henvisninger'] = [x for x in e['henvisninger'] if x['assertion_id'] in aid]
        return ud

    def raekker(self, ider):
        f = self.f; medl = [m for m in f['familiemedlemmer'] if m['person_id'] in ider]; familier = {m['family_id'] for m in medl}
        begge = lambda navn, a, b: [r for r in f[navn] if r[a] in ider and r[b] in ider]
        return {'version': 1, 'personer': [p for p in f['personer'] if p['id'] in ider], 'familiemedlemmer': medl,
                'ugifte_familier': [x for x in f['ugifte_familier'] if x in familier],
                'samme_som': begge('samme_som', 'alias', 'canonical'), 'postmarkeringer': begge('postmarkeringer', 'subjekt_id', 'objekt_id'),
                'skilsmisser': self._evidens('skilsmisser', familier), 'foedenavne': self._evidens('foedenavne', ider),
                'adelsnavne': self._evidens('adelsnavne', None), 'foraeldre_ukendt': self._evidens('foraeldre_ukendt', ider),
                'koordinater': self.koordinater(ider), 'slaegter_uden_linje': self._uden_linje(ider)}

    def _uden_linje(self, ider): return sorted((u for u in self.uden_linje if u['person_id'] in ider), key=lambda u: (u['person_id'], u['slaegt_id']))

    # De fire opslag
    def udsnit(self, slaegt=None, person=None):
        """public_slaegt_udsnit. None = SQL NULL."""
        assert (slaegt is None) != (person is None)
        if person is not None:
            if person not in self.kendt: return None
            slaegter = self.slaegter(person)
            if len(slaegter) == 1: return self.udsnit(slaegt=slaegter[0])
            kerne = self.kerne({person})
        else:
            if slaegt not in self.vises: return None
            slaegter = [slaegt]
            kerne = self.kerne({x for x, s in self.slaegt.items() if slaegt in s} | (set() if self.uden == 'medlemmer_er_kerne' else self.medlemmer[slaegt]))
        alle = self.med_aner(kerne if self.uden == 'led_ud' else kerne | self.poster(self._familie(kerne)))
        return {**self.raekker(alle), 'slaegter': slaegter, 'kant': sorted(alle - kerne)}

    def ane_kreds(self, personer):
        if not set(personer) <= self.kendt: return None
        en = self.poster(personer)
        return self.raekker(self.med_aner(en if self.uden == 'aegtefaelle' else en | self.poster(self._via(en, {'partner'}, {'partner'}))))

    def navneliste(self, del_):
        ider = {x for x in self.synlige if x // DEL == del_ - 1}
        if del_: return {'version': 1, 'del': del_, 'personer': [{**p, 'er_barn': p['id'] in self.boern} for p in self.f['personer'] if p['id'] in ider],
              'koordinater': self.koordinater(ider, True), 'slaegter_uden_linje': self._uden_linje(ider)}
        grupper = {x for e in self.f['samme_som'] for x in e.values()}
        kontrol = []
        for fid, medl in sorted(self.familie.items()):
            barn = any(m['r'] == 'barn' and m['person_id'] in grupper for m in medl) and self.uden != 'kontrol_barn'
            par = sum(m['r'] == 'partner' and m['person_id'] in grupper for m in medl) > 1 and self.uden != 'kontrol_par'
            for m in medl:
                i_gruppe = m['person_id'] in grupper
                if (barn and (m['r'] == 'partner' or m['r'] == 'barn' and i_gruppe)) or (par and m['r'] == 'partner' and (i_gruppe or self.uden != 'kontrol_alle_partnere')):
                    kontrol.append({'family_id': fid, 'person_id': m['person_id'], 'rolle': m['rolle']})
        kontrol.sort(key=lambda m: (m['family_id'], m['person_id'], m['rolle']))
        return {'version': 1, 'del': 0, 'dele': 1 + max(self.synlige, default=0) // DEL, 'samme_som': self.f['samme_som'], 'kontrolraekker': kontrol}

    def besiddelser(self):
        ejer = collections.defaultdict(set)
        for e in self.ejere:
            if e['person_id'] in self.kendt and (e['rolle'].lower() in BESIDDELSE or self.uden == 'ejerroller'): ejer[e['estate_id']].add(e['person_id'])
        return {'version': 1, 'besiddelser': [{'estate_id': g, 'slaegter': sorted({s for x in ejer[g] for s in self.slaegter(x)})} for g in sorted(self.godser)]}


def ider(svar):
    """Alle personnumre, et svar nævner, hvor de end står."""
    ud = set()
    def gaa(x, noegle=''):
        if isinstance(x, dict):
            for k, v in x.items(): gaa(v, k)
        elif isinstance(x, list):
            for v in x: gaa(v, noegle)
        elif isinstance(x, int) and (noegle in ('person_id', 'subjekt_id', 'objekt_id', 'alias', 'canonical', 'kant')): ud.add(x)
    if svar:
        gaa({k: v for k, v in svar.items() if k not in ('skilsmisser', 'adelsnavne')})
        ud |= {p['id'] for p in svar.get('personer', ())}
    return ud
