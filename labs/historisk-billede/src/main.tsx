import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import './fonts';
import { App } from './lab/App';
import { applyThemeVars } from './lab/theme-vars';
import './lab/lab.css';

// Temaets farver skrives som CSS-variabler, før noget tegnes (lab.css bruger kun variablerne).
applyThemeVars();

createRoot(document.getElementById('root')!).render(<StrictMode><App /></StrictMode>);
