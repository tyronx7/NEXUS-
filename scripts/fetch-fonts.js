const fs = require('fs');
const path = require('path');
const https = require('https');

const fontsDir = path.join(__dirname, '..', 'www', 'assets', 'fonts');
const cssPath = path.join(fontsDir, 'fonts.css');
let css = fs.readFileSync(cssPath, 'utf8');

const urls = [...new Set([...css.matchAll(/url\((https:\/\/fonts\.gstatic\.com\/[^)]+)\)/g)].map(m => m[1]))];

function download(url) {
  return new Promise((resolve, reject) => {
    https.get(url, res => {
      if (res.statusCode >= 300 && res.statusCode < 400 && res.headers.location) {
        return download(res.headers.location).then(resolve, reject);
      }
      if (res.statusCode !== 200) return reject(new Error(`${url} -> ${res.statusCode}`));
      const chunks = [];
      res.on('data', c => chunks.push(c));
      res.on('end', () => resolve(Buffer.concat(chunks)));
    }).on('error', reject);
  });
}

(async () => {
  for (const url of urls) {
    const filename = url.split('/').pop();
    const buf = await download(url);
    fs.writeFileSync(path.join(fontsDir, filename), buf);
    css = css.split(url).join('./' + filename);
    console.log('downloaded', filename, buf.length, 'bytes');
  }
  fs.writeFileSync(cssPath, css);
  console.log('fonts.css rewritten with local paths');
})().catch(err => { console.error(err); process.exit(1); });
