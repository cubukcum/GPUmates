import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { test } from 'node:test'

const read = path => readFileSync(new URL('../' + path, import.meta.url), 'utf8')
const lock = JSON.parse(read('package-lock.json'))
const pkg = JSON.parse(read('package.json'))
const manifest = JSON.parse(read('static/gpumates-build.json'))
const assets = new Set(manifest.files.map(file => file.path))

test('chat production build uses pinned inputs and integrity-checked registry packages', () => {
  assert.equal(lock.lockfileVersion, 3)
  assert.deepEqual(lock.packages[''].devDependencies, pkg.devDependencies)
  for (const [name, version] of Object.entries(pkg.devDependencies)) {
    assert.equal(lock.packages['node_modules/' + name].version, version, name)
  }
  for (const [name, descriptor] of Object.entries(lock.packages)) {
    if (!name) continue
    // npm bundles some optional WASM helpers inside the parent package tarball.
    if (descriptor.inBundle) {
      const parent = name.slice(0, name.lastIndexOf('/node_modules/'))
      assert.ok(lock.packages[parent]?.integrity, 'Missing bundle digest for ' + name)
      continue
    }
    assert.equal(new URL(descriptor.resolved).origin, 'https://registry.npmjs.org', name)
    assert.match(descriptor.integrity, /^sha512-[A-Za-z0-9+/]{86}==$/, name)
  }
})

test('the chat shell loads only current, packaged modules', () => {
  const index = read('static/index.html')
  const imports = [...index.matchAll(/"\.\/(_app\/immutable\/[^"]+\.js)"/g)]
  assert.ok(imports.length > 0)
  for (const [, file] of imports) assert.ok(assets.has(file), file)
  const version = JSON.parse(read('static/_app/version.json')).version
  assert.ok(index.includes(version))
  assert.equal(JSON.parse(read('static/build.json')).version, 'b' + manifest.llamaBuild)
})

test('both service workers can be rekeyed and all offline assets ship in the same bundle', () => {
  const worker = read('static/service-worker.js')
  for (const source of [worker, read('static/sw.js')]) {
    assert.equal(source.split('__GPUMATES_INDEX_REVISION__').length, 2)
  }
  const cached = [...worker.matchAll(/\{path:`([^`]+)`\}/g)].map(match => match[1])
  assert.ok(cached.some(name => name.startsWith('_app/immutable/entry/')))
  for (const file of cached) assert.ok(assets.has(file), file)
  assert.ok(worker.includes(JSON.parse(read('static/_app/version.json')).version))
})
