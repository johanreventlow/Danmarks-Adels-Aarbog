import { describe, it, expect } from 'vitest';
import { parseFolgesvendPath, pathForMode, labelOfMode, detailOpenFor, personPath, estatePath, slaegtPath, stamtraePath, soegPath, slaegtskabPath, type Mode } from '../data/nav';

const tom = { personId: null, fokusId: null, estateId: null, slaegt: null, q: null, relA: null, relB: null, omdiriger: null };

describe('parseFolgesvendPath — ny grammatik', () => {
  it('/ (og tom sti) → hovedsiden', () => {
    expect(parseFolgesvendPath('/')).toEqual({ ...tom, mode: 'home' });
    expect(parseFolgesvendPath('')).toEqual({ ...tom, mode: 'home' });
  });
  it('slægtens sider', () => {
    expect(parseFolgesvendPath('/slaegt/reventlow')).toEqual({ ...tom, mode: 'about', slaegt: 'reventlow' });
    expect(parseFolgesvendPath('/slaegt/reventlow/stamtrae')).toEqual({ ...tom, mode: 'tree', slaegt: 'reventlow' });
    expect(parseFolgesvendPath('/slaegt/reventlow/praesens').mode).toBe('praesens');
    expect(parseFolgesvendPath('/slaegt/reventlow/besiddelser').mode).toBe('estates');
    expect(parseFolgesvendPath('/slaegt/reventlow/besiddelser', '?visning=kort').mode).toBe('kort');
    expect(parseFolgesvendPath('/slaegt/reventlow/vaaben').mode).toBe('arms');
  });
  it('stamtræet med fokus åbner personen', () => {
    expect(parseFolgesvendPath('/slaegt/reventlow/stamtrae', '?fokus=482')).toEqual({ ...tom, mode: 'tree', slaegt: 'reventlow', fokusId: '482' });
  });
  it('ukendt slægt eller side → ukendtSlaegt, ikke forsiden', () => {
    expect(parseFolgesvendPath('/slaegt/findes-ikke').mode).toBe('ukendtSlaegt');
    expect(parseFolgesvendPath('/slaegt/reventlow/findes-ikke').mode).toBe('ukendtSlaegt');
  });
  it('sider over slægterne', () => {
    expect(parseFolgesvendPath('/person/482')).toEqual({ ...tom, mode: 'person', personId: '482' });
    expect(parseFolgesvendPath('/besiddelse/7')).toEqual({ ...tom, mode: 'estates', estateId: '7' });
    expect(parseFolgesvendPath('/slaegtskab')).toEqual({ ...tom, mode: 'relate' });
    expect(parseFolgesvendPath('/slaegtskab', '?a=1&b=2')).toEqual({ ...tom, mode: 'relate', relA: '1', relB: '2' });
    expect(parseFolgesvendPath('/slaegtskab', '?b=2')).toEqual({ ...tom, mode: 'relate', relB: '2' });
    expect(parseFolgesvendPath('/soeg', '?q=Conrad')).toEqual({ ...tom, mode: 'soeg', q: 'Conrad' });
    expect(parseFolgesvendPath('/soeg').q).toBe('');
    expect(parseFolgesvendPath('/min-side/bogmaerker').mode).toBe('bookmarks');
    expect(parseFolgesvendPath('/min-side')).toEqual({ ...tom, mode: 'minSide' });
    expect(parseFolgesvendPath('/min-side/').omdiriger).toBeNull();
  });
  it('ødelagt kodning i stien kaster ikke', () => {
    expect(parseFolgesvendPath('/slaegt/reventlow%').mode).toBe('ukendtSlaegt');
  });
  it('ukendt sti øverst → ukendtSide, ikke forsiden (#462)', () => {
    for (const sti of ['/findes-ikke', '/x/y/z', '/slaegt', '/person', '/besiddelse', '/estate', '/gods', '/min-side/x',
      '/stamtrae/x', '/forside', '/x/index.html', '/constructor', '/toString']) {
      expect(parseFolgesvendPath(sti), sti).toEqual({ ...tom, mode: 'ukendtSide' });
    }
  });
  it('ekstra led efter en kendt side → ukendtSide (#462)', () => {
    for (const [sti, q = ''] of [['/soeg/a/b'], ['/slaegtskab/x'], ['/person/1/x'], ['/besiddelse/7/x'], ['/min-side/bogmaerker/x'],
      ['/estate/7/x'], ['/gods/7/x'], ['/soeg/a', '?q=x'], ['/slaegtskab/x', '?a=1&b=2']]) {
      expect(parseFolgesvendPath(sti, q), sti + q).toEqual({ ...tom, mode: 'ukendtSide' });
    }
  });
  it('/index.html (rewrite-målet) og efterstillet skråstreg er stadig kendte', () => {
    expect(parseFolgesvendPath('/index.html')).toEqual({ ...tom, mode: 'home' });
    expect(parseFolgesvendPath('/person/1/').mode).toBe('person');
    expect(parseFolgesvendPath('/besiddelse/7/').mode).toBe('estates');
    expect(parseFolgesvendPath('/slaegtskab/').mode).toBe('relate');
    expect(parseFolgesvendPath('/soeg/').mode).toBe('soeg');
    expect(parseFolgesvendPath('/soeg/', '?q=x')).toEqual({ ...tom, mode: 'soeg', q: 'x' });
    expect(parseFolgesvendPath('/estate/7/').omdiriger).toBe('/besiddelse/7');
    expect(parseFolgesvendPath('/estate/7')).toEqual({ ...tom, mode: 'estates', estateId: '7', omdiriger: '/besiddelse/7' });
    expect(parseFolgesvendPath('/gods/7')).toEqual({ ...tom, mode: 'estates', estateId: '7', omdiriger: '/besiddelse/7' });
    expect(parseFolgesvendPath('/min-side/bogmaerker/').mode).toBe('bookmarks');
    expect(parseFolgesvendPath('/slaegt/reventlow/').mode).toBe('about');
  });
  it('siden under en kendt slægt, der hedder som en objektegenskab, findes ikke', () => {
    expect(parseFolgesvendPath('/slaegt/reventlow/constructor').mode).toBe('ukendtSlaegt');
  });
});

describe('id i stien er et positivt heltal (#462)', () => {
  // Som location.pathname leverer dem: procent-kodede. ١٢ er arabisk-indiske cifre.
  const ugyldige = ['abc', '1a', 'e1', '-1', '+1', '1.5', '1e3', '0x1', '0', '000', '1%2Fx', '%20', '1%20', '%201', '1%0A', ' ',
    '12345678901234567890', '١٢', '%D9%A1%D9%A2', '１'];
  it.each(['person', 'besiddelse', 'estate', 'gods'])('/%s/<ikke et id> → ukendtSide uden omdirigering', (side) => {
    for (const id of ugyldige) {
      expect(parseFolgesvendPath(`/${side}/${id}`), id).toEqual({ ...tom, mode: 'ukendtSide' });
    }
  });
  // 19 cifre er over 2^53: id'et må ikke gå gennem Number().
  it.each(['1', '531', '9223372036854775807'])('id %s går uændret igennem', (id) => {
    expect(parseFolgesvendPath(`/person/${id}`)).toEqual({ ...tom, mode: 'person', personId: id });
    expect(parseFolgesvendPath(`/person/${id}/`)).toEqual({ ...tom, mode: 'person', personId: id });
    expect(parseFolgesvendPath(`/besiddelse/${id}`)).toEqual({ ...tom, mode: 'estates', estateId: id });
    for (const side of ['estate', 'gods']) {
      expect(parseFolgesvendPath(`/${side}/${id}`)).toEqual({ ...tom, mode: 'estates', estateId: id, omdiriger: `/besiddelse/${id}` });
    }
  });
});

describe('gamle stier omdirigeres', () => {
  const tilfaelde: [string, string, Mode][] = [
    ['/stamtrae', '/slaegt/reventlow/stamtrae', 'tree'],
    ['/about', '/slaegt/reventlow', 'about'],
    ['/estates', '/slaegt/reventlow/besiddelser', 'estates'],
    // Fra før fase 7a (»Godser« → »Besiddelser«): én omdirigering.
    ['/slaegt/reventlow/godser', '/slaegt/reventlow/besiddelser', 'estates'],
    ['/gods/7', '/besiddelse/7', 'estates'],
    ['/arms', '/slaegt/reventlow/vaaben', 'arms'],
    ['/praesens', '/slaegt/reventlow/praesens', 'praesens'],
    ['/relate', '/slaegtskab', 'relate'],
    ['/bookmarks', '/min-side/bogmaerker', 'bookmarks'],
    ['/estate/7', '/besiddelse/7', 'estates'],
  ];
  it.each(tilfaelde)('%s → %s', (gammel, ny, mode) => {
    const p = parseFolgesvendPath(gammel);
    expect(p.omdiriger).toBe(ny);
    expect(p.mode).toBe(mode); // første render er allerede rigtig
  });
  it('/person/<id> er uændret og omdirigeres ikke', () => {
    expect(parseFolgesvendPath('/person/1').omdiriger).toBeNull();
  });
});

describe('pathForMode + rundtur', () => {
  const modes: Mode[] = ['home', 'tree', 'estates', 'relate', 'arms', 'about', 'bookmarks', 'minSide', 'kort', 'praesens', 'soeg'];
  it('pathForMode(minSide) er /min-side', () => {
    expect(pathForMode('minSide')).toBe('/min-side');
  });
  it('parse(pathForMode(m)).mode === m, uden omdirigering', () => {
    for (const m of modes) {
      const [sti, q = ''] = pathForMode(m).split('?');
      const p = parseFolgesvendPath(sti, q ? `?${q}` : '');
      expect(p.mode).toBe(m);
      expect(p.omdiriger).toBeNull();
    }
  });
});

describe('stier med id og query', () => {
  it('person, gods, slægt, stamtræ og søgning', () => {
    expect(personPath('482')).toBe('/person/482');
    expect(estatePath('7')).toBe('/besiddelse/7');
    expect(slaegtPath()).toBe('/slaegt/reventlow');
    expect(stamtraePath()).toBe('/slaegt/reventlow/stamtrae');
    expect(stamtraePath('reventlow', '482')).toBe('/slaegt/reventlow/stamtrae?fokus=482');
    expect(soegPath('Conrad Reventlow')).toBe('/soeg?q=Conrad%20Reventlow');
    expect(soegPath('')).toBe('/soeg');
  });
  it('er den modsatte retning af parseFolgesvendPath', () => {
    expect(parseFolgesvendPath(personPath('482')).personId).toBe('482');
    expect(parseFolgesvendPath(estatePath('7')).estateId).toBe('7');
    const [sti, q] = stamtraePath('reventlow', '482').split('?');
    expect(parseFolgesvendPath(sti, `?${q}`).fokusId).toBe('482');
    expect(parseFolgesvendPath('/soeg', soegPath('Ida Benedicte').slice(5)).q).toBe('Ida Benedicte');
  });
});

describe('labelOfMode', () => {
  it('giver sidens navn', () => {
    expect(labelOfMode('tree')).toBe('Stamtræ');
    expect(labelOfMode('estates')).toBe('Besiddelser');
  });
  it('tom for modes uden navn', () => {
    expect(labelOfMode('home')).toBe('');
  });
});

describe('detailOpenFor (§5 split)', () => {
  it('tree: detalje åben KUN når URL har en person', () => {
    expect(detailOpenFor('tree', 'p1')).toBe(true);   // …/stamtrae?fokus=p1
    expect(detailOpenFor('tree', null)).toBe(false);  // /stamtrae (træet centreret, men lukket)
  });
  it('øvrige modes har ingen detalje — heller ikke slægtskab (vejens trin er links)', () => {
    for (const m of ['relate', 'home', 'bookmarks', 'estates', 'arms'] as Mode[]) expect(detailOpenFor(m, 'p1')).toBe(false);
  });
});

describe('slaegtskabPath', () => {
  it('kun de valgte personer i adressen; tur-retur gennem parseren', () => {
    expect(slaegtskabPath()).toBe('/slaegtskab');
    expect(slaegtskabPath('1')).toBe('/slaegtskab?a=1');
    expect(slaegtskabPath(null, '2')).toBe('/slaegtskab?b=2');
    const sti = slaegtskabPath('a b', '2&3');
    const [p, q] = sti.split('?');
    expect(parseFolgesvendPath(p, `?${q}`)).toMatchObject({ relA: 'a b', relB: '2&3' });
  });
});

describe('flere slægter', () => {
  const FLERE = [{ slug: 'ask', navn: 'Ask', id: '2' }, { slug: 'reventlow', navn: 'Reventlow', id: '1' }];
  it('en slægt fra listen har de samme sider', () => {
    expect(parseFolgesvendPath('/slaegt/ask', '', FLERE)).toEqual({ ...tom, mode: 'about', slaegt: 'ask' });
    expect(parseFolgesvendPath('/slaegt/ask/besiddelser', '?visning=kort', FLERE)).toMatchObject({ mode: 'kort', slaegt: 'ask' });
    expect(parseFolgesvendPath('/slaegt/ask/godser', '', FLERE).omdiriger).toBe('/slaegt/ask/besiddelser');
  });
  it('før listen er hentet, venter et ukendt slug; bagefter findes det ikke', () => {
    expect(parseFolgesvendPath('/slaegt/ask', '', undefined, true)).toMatchObject({ mode: 'slaegtVenter', slaegt: 'ask' });
    expect(parseFolgesvendPath('/slaegt/ask', '', [FLERE[1]]).mode).toBe('ukendtSlaegt');
    // En side, der ikke findes, og et slug, der ikke kan være et, spørger ikke databasen.
    expect(parseFolgesvendPath('/slaegt/ask/findesikke', '', undefined, true).mode).toBe('ukendtSlaegt');
    expect(parseFolgesvendPath("/slaegt/a'%20OR%201=1", '', undefined, true).mode).toBe('ukendtSlaegt');
    expect(parseFolgesvendPath('/slaegt/reventlow', '', undefined, true).mode).toBe('about');
  });
  it('stamtræet uden slægt: kun med en person og kun, når der er flere slægter', () => {
    expect(stamtraePath(null, '7')).toBe('/stamtrae?fokus=7');
    expect(stamtraePath(null)).toBe('/slaegt/reventlow/stamtrae');
    expect(parseFolgesvendPath('/stamtrae', '?fokus=7', FLERE)).toEqual({ ...tom, mode: 'tree', fokusId: '7' });
    expect(parseFolgesvendPath('/stamtrae', '?fokus=7', [FLERE[1]])).toMatchObject({ slaegt: 'reventlow', omdiriger: expect.any(String) });
    expect(parseFolgesvendPath('/stamtrae', '', FLERE).omdiriger).toBe('/slaegt/reventlow/stamtrae');
  });
});

it('/kort er det fælles kort og omdirigeres ikke', () => {
  expect(parseFolgesvendPath('/kort')).toMatchObject({ mode: 'faelleskort', slaegt: null });
  expect(parseFolgesvendPath('/kort').omdiriger).toBeFalsy();
});
