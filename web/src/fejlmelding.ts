// Webbens ende af fejlmeldingen (#820 R38-34); hvad der må sendes, afgøres i @daa/core. Uden VITE_FEJLMELDING_URL sendes intet.
import { lavFejlmelder, type FejlDel } from '@daa/core';

const meld = lavFejlmelder('web', import.meta.env.VITE_FEJLMELDING_URL, (url, init) => fetch(url, { ...init, keepalive: true, credentials: 'omit' }));

export function meldFejl(del: FejlDel, fejl: unknown): void {
  meld(del, window.location.pathname, fejl);
}
