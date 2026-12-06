import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import { App } from './lab/App';
import './lab/lab.css';

createRoot(document.getElementById('root')!).render(<StrictMode><App /></StrictMode>);
