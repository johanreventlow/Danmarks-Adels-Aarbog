import { color, fontFamily, radius, shadow } from '../theme';

// Temaets tokens som CSS-variabler på :root. Navnene følger tokennavnene i kebab-form:
// color.surfaceRaised -> --c-surface-raised, fontFamily.serif -> --font-serif, radius.card -> --radius-card,
// shadow.card -> --shadow-card. Værdierne kommer udelukkende fra packages/theme; lab.css refererer kun variablerne.
const kebab = (name: string): string => name.replace(/[A-Z]/g, letter => `-${letter.toLowerCase()}`);

export function themeVars(): Record<string, string> {
  const vars: Record<string, string> = {};
  for (const [name, value] of Object.entries(color)) vars[`--c-${kebab(name)}`] = value;
  for (const [name, value] of Object.entries(fontFamily)) vars[`--font-${name}`] = value;
  for (const [name, value] of Object.entries(radius)) vars[`--radius-${name}`] = `${value}px`;
  for (const [name, value] of Object.entries(shadow)) vars[`--shadow-${name}`] = value;
  return vars;
}

export function applyThemeVars(root: HTMLElement = document.documentElement): void {
  for (const [name, value] of Object.entries(themeVars())) root.style.setProperty(name, value);
}
