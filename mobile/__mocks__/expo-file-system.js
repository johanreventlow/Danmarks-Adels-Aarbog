// Minimal in-memory mock af expo-file-system (kun det, lokalKopi/lager.ts bruger).
// Testhjælpere: __reset(), __failNextMove(), __filer (uri -> indhold).
const filer = new Map();
let failMove = false;

class File {
  constructor(...dele) {
    const base = dele
      .map((d) => (typeof d === 'string' ? d : d.uri))
      .map((d, i) => (i === 0 ? d.replace(/\/+$/, '') : d.replace(/^\/+|\/+$/g, '')));
    this.uri = base.join('/');
  }
  get exists() {
    return filer.has(this.uri);
  }
  create(opts) {
    if (filer.has(this.uri) && !(opts && opts.overwrite)) throw new Error('findes allerede');
    filer.set(this.uri, '');
  }
  // Asynkron som i SDK 58: glemmer koden await, flytter move() en tom fil, og testen fejler.
  async write(indhold) {
    await new Promise((r) => setTimeout(r, 0));
    filer.set(this.uri, String(indhold));
  }
  async text() {
    if (!filer.has(this.uri)) throw new Error('findes ikke');
    return filer.get(this.uri);
  }
  delete() {
    if (!filer.has(this.uri)) throw new Error('findes ikke');
    filer.delete(this.uri);
  }
  async move(mål, opts) {
    if (failMove) {
      failMove = false;
      throw new Error('move afbrudt');
    }
    if (!filer.has(this.uri)) throw new Error('findes ikke');
    if (filer.has(mål.uri) && !(opts && opts.overwrite)) throw new Error('målet findes');
    filer.set(mål.uri, filer.get(this.uri));
    filer.delete(this.uri);
    this.uri = mål.uri;
  }
}

const Paths = { cache: { uri: 'file:///cache/' } };

module.exports = {
  File,
  Paths,
  __filer: filer,
  __reset: () => {
    filer.clear();
    failMove = false;
  },
  __failNextMove: () => {
    failMove = true;
  },
};
