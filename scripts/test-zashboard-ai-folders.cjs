const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const vm = require('node:vm')
const source = fs.readFileSync(path.join(__dirname, 'zashboard-ai-folders.js'), 'utf8')
function apply(initial) {
  const storage = new Map(Object.entries(initial))
  vm.runInNewContext(source, {
    localStorage: { getItem: key => storage.get(key) ?? null, setItem: (key, value) => storage.set(key, value) },
  })
  return Object.fromEntries(storage)
}
const key = 'config/proxy-folders'
const airport = '🛫 Airport'
const others = 'Others'
const otherNames = ['Airport', '🛫 Airport Backup', 'Other 🛫 Airport', 'Others Backup', 'Other Others', 'US-AI']
let saved = apply({ 'unrelated-setting': 'preserve' })
let state = JSON.parse(saved[key])
function assertStrategyPlacement(state) {
  const strategy = state.folders.find(folder => folder.id === 'builtin-strategy')
  const nodes = state.folders.find(folder => folder.id === 'builtin-nodes')
  const exclusions = nodes.rules
    .filter(rule => rule.type === 'excludeRegex')
    .map(rule => new RegExp(rule.pattern))
  assert(nodes.rules.some(rule => rule.pattern === '^AI$'))
  assert(!strategy.manualIncludes.includes(airport))
  assert(!nodes.manualIncludes.includes(airport))
  assert(!exclusions.some(pattern => pattern.test(airport)))
  for (const name of ['AI', others]) {
    assert.equal(strategy.manualIncludes.filter(group => group === name).length, 1)
    assert(!nodes.manualIncludes.includes(name))
    assert.equal(exclusions.filter(pattern => pattern.test(name)).length, 1)
  }
  for (const name of otherNames) {
    assert(!strategy.manualIncludes.includes(name))
    assert(!exclusions.some(pattern => pattern.test(name)))
  }
}
assertStrategyPlacement(state)
assert.equal(saved['unrelated-setting'], 'preserve')
assert.deepEqual(apply(saved), saved, 'policy must be idempotent')
const unchangedRule = { type: 'excludeRegex', pattern: '^Airport.*$' }
const previousExclusion = { type: 'excludeRegex', pattern: '^🛫 Airport$' }
const othersExclusion = { type: 'excludeRegex', pattern: '^Others$' }
const custom = {
  id: 'custom-folder',
  name: 'Personal',
  rules: [unchangedRule, previousExclusion],
  manualIncludes: ['Netflix', airport, 'US-AI'],
}
const initial = {
  folders: [
    { id: 'builtin-strategy', manualIncludes: ['Google', airport, others], rules: [{ type: 'auto', value: 'hasGroup' }] },
    {
      id: 'builtin-nodes',
      manualIncludes: ['AI', 'US', airport, others, ...otherNames],
      rules: [
        { type: 'auto', value: 'nodeOnly' },
        { type: 'excludeRegex', pattern: '^Legacy$' },
        previousExclusion,
        othersExclusion,
      ],
    },
    custom,
  ], activeId: 'custom-folder', seeded: true,
}
saved = apply({ [key]: JSON.stringify(initial), 'config/secret': 'unchanged' })
state = JSON.parse(saved[key])
assert.equal(state.activeId, 'custom-folder')
assert.deepEqual(state.folders.find(folder => folder.id === 'custom-folder'), {
  ...custom,
  rules: [unchangedRule, othersExclusion],
  manualIncludes: ['Netflix', others, 'US-AI'],
})
assertStrategyPlacement(state)
assert.deepEqual(state.folders.find(folder => folder.id === 'builtin-strategy').manualIncludes, ['Google', others, 'AI'])
const nodes = state.folders.find(folder => folder.id === 'builtin-nodes')
assert.deepEqual(nodes.manualIncludes, ['US', ...otherNames])
assert.deepEqual(nodes.rules, [
  ...initial.folders[1].rules.filter(rule => rule !== previousExclusion),
  { type: 'excludeRegex', pattern: '^AI$' },
])
assert.equal(saved['config/secret'], 'unchanged')
assert.deepEqual(apply(saved), saved, 'existing folders must remain idempotent')
assert.deepEqual(apply({ [key]: 'bad-json' }), { [key]: 'bad-json' })
vm.runInNewContext(source, { localStorage: { getItem: () => { throw Error('blocked') } } })
console.log('Zashboard AI and Others folder tests passed: exact migration, placement, idempotence and preservation')
