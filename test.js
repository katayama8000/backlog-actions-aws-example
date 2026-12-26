const assert = require('node:assert/strict')
const html = require('node:fs').readFileSync('index.html', 'utf8')

assert.match(html, /<title>\s*[^\s<][^<]*<\/title>/i, 'Expected a non-empty page title')
assert.match(html, /<h1>\s*[^\s<][^<]*<\/h1>/i, 'Expected a non-empty h1')
console.log('Site checks passed')
