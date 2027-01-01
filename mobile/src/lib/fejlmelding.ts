// Appens ende af fejlmeldingen (#820 R38-34); hvad der må sendes, afgøres i @daa/core. Uden EXPO_PUBLIC_FEJLMELDING_URL sendes intet.
import { lavFejlmelder } from '@daa/core';

export const meldFejl = lavFejlmelder('mobil', process.env.EXPO_PUBLIC_FEJLMELDING_URL, (url, init) => fetch(url, init));
