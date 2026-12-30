// Run only in the isolated, hash-verified upstream source directory.
import { createHash } from 'node:crypto'
import { readFileSync, writeFileSync } from 'node:fs'

const fingerprint = createHash('sha256')
for (const file of ['package.json', 'package-lock.json', 'Prepare-ChatSource.mjs', 'Build-ChatUi.ps1', 'gpu-bar.js', 'gpu-bar.css']) {
  fingerprint.update(readFileSync(new URL(file, import.meta.url)))
}

// Exclude Storybook and browser test tooling from the production build. Leave
// the source aliases, app plugins and SvelteKit static adapter intact.
function replaceOnce(source, pattern, replacement) {
  if (!pattern.test(source)) throw new Error('Review upstream chat integration for ' + pattern)
  return source.replace(pattern, replacement)
}

let vite = readFileSync('vite.config.ts', 'utf8')
vite = replaceOnce(vite, /^import .* from '@storybook\/addon-vitest\/vitest-plugin';\r?\n/m, '')
vite = replaceOnce(vite, /^import .* from '@vitest\/browser-playwright';\r?\n/m, '')
vite = replaceOnce(vite, /const browserBaseConfig: any = \{[\s\S]*?^\};/m, '')
vite = replaceOnce(vite, /,\s+test: \{\s+projects: \[[\s\S]*$/, '\n\t};\n});\n')
vite = replaceOnce(vite, /sveltekit\(\{/, "sveltekit({\n\t\t\t\tversion: { name: '" + fingerprint.digest('hex').slice(0, 16) + "' },")
writeFileSync('vite.config.ts', vite)

// Each PC's prepared index gets its own cache identity. Retain the legacy
// cleanup worker at sw.js so users transition away from the old Workbox cache.
const worker = 'src/service-worker/index.ts'
const marker = '__GPUMATES_INDEX_REVISION__'
writeFileSync(worker, replaceOnce(readFileSync(worker, 'utf8'), /llama-ui-/, 'llama-ui-' + marker + '-'))
writeFileSync('static/sw.js', '// ' + marker + '\n' + readFileSync('static/sw.js', 'utf8'))
