import { useCallback, useRef, useState } from 'react';
import { fetchRedaktionPersoner, type RedPerson } from './data/redaktionRead';

// Redaktionens personliste (#860 R39-10). Listen, overskriften og sletteboksen viser navn og år herfra. Hele listen hentes
// sjældent, så efter en rettelse hentes personens egen linje. Hvert opslag får et nummer: et svar tæller kun, hvis intet nyere
// opslag har svaret for samme person, uanset i hvilken rækkefølge svarene lander.
export function usePersonListe() {
  const [persons, setPersons] = useState<RedPerson[]>([]);
  const [foraeldede, setForaeldede] = useState<string[]>([]); // gemt, men linjen kunne ikke hentes igen
  const nr = useRef(0);
  const visteListe = useRef(0);
  const slettede = useRef(new Set<string>());
  const linjer = useRef(new Map<string, { nr: number; person?: RedPerson }>());

  const hentLinje = useCallback((id: string): Promise<void> => {
    const mit = ++nr.current;
    linjer.current.set(id, { nr: mit, person: linjer.current.get(id)?.person }); // den forrige linje er stadig nyere end en ældre liste
    const nyeste = () => linjer.current.get(id)?.nr === mit;
    return fetchRedaktionPersoner(id).then((svar) => {
      if (!nyeste()) return;
      const person = svar.find((p) => p.id === id);
      if (person) {
        linjer.current.set(id, { nr: mit, person });
        setPersons((alle) => alle.map((p) => (p.id === id ? person : p)));
      }
      setForaeldede((ider) => ider.filter((x) => x !== id));
    }).catch((e) => {
      console.warn('[redaktion] personens linje kunne ikke hentes:', e);
      if (nyeste()) setForaeldede((ider) => (ider.includes(id) ? ider : [...ider, id]));
    });
  }, []);

  const hentPersonLinje = useCallback((id: string) => { void hentLinje(id); }, [hentLinje]);

  const hentAllePersoner = useCallback(async () => {
    const mit = ++nr.current;
    const svar = await fetchRedaktionPersoner();
    if (mit < visteListe.current) return svar; // en nyere liste står der allerede
    visteListe.current = mit;
    for (const [id, l] of linjer.current) if (l.nr < mit) linjer.current.delete(id);
    // Det, der er tilbage, er bestilt efter listen og derfor nyere.
    setPersons(svar.filter((p) => !slettede.current.has(p.id)).map((p) => linjer.current.get(p.id)?.person ?? p));
    setForaeldede((ider) => ider.filter((id) => linjer.current.has(id)));
    return svar;
  }, []);

  // Slettet helt kan ikke fortrydes, så en liste, der er bestilt før sletningen, må ikke sætte personen tilbage.
  const fjernPerson = useCallback((id: string) => {
    slettede.current.add(id);
    linjer.current.delete(id);
    setPersons((alle) => alle.filter((p) => p.id !== id));
    setForaeldede((ider) => ider.filter((x) => x !== id));
  }, []);

  return { persons, setPersons, foraeldede, hentLinje, hentPersonLinje, hentAllePersoner, fjernPerson };
}
