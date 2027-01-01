// Appene har id'er som tekst eller tal; databasens typer siger tal. I et filter skrives begge ens i adressen, så her ændres
// kun typen, aldrig værdien (#860 R39-22).
export const dbId = (id: number | string): number => id as number;
export const dbIder = (ider: readonly (number | string)[]): number[] => ider as number[];
