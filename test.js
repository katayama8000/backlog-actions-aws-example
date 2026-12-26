const html = require('node:fs').readFileSync('index.html', 'utf8')
for (const fragment of ['<title>', '<h1>', 'REVISION', '</html>']) {
  if (!html.includes(fragment)) throw Error('Missing ' + fragment)
}
console.log('Site checks passed')
