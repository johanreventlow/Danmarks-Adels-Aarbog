export function download(blob: Blob, name: string): void {
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = name;
  a.click();
  // Downloadet skal kunne overtage URL'en, inden den frigives.
  window.setTimeout(() => URL.revokeObjectURL(url), 1000);
}
