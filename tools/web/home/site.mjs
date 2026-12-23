// The built home page, as the server gives it.
import fs from 'node:fs';
const read = name => fs.readFileSync(new URL('../../../web/' + name, import.meta.url), 'utf8');
export const code = read('assets/home/home.js'), css = read('assets/home/home.css');
export const pages = { fr: read('fr/index.html'), en: read('en/index.html'), ar: read('ar/index.html') };
