/* Local firmware preference only: put AI and Airport in Strategy.
 * No network requests, credentials, proxy selections, or other settings. */
(() => {
  'use strict'
  try {
    const key = 'config/proxy-folders'
    const previous = localStorage.getItem(key)
    const state = previous === null
      ? { folders: [], activeId: '__all__', seeded: false }
      : JSON.parse(previous)
    if (!state || !Array.isArray(state.folders)) return
    const strategyId = 'builtin-strategy'
    const nodesId = 'builtin-nodes'
    const makeFolder = (id, name, order, value) => ({
      id, name, order, rules: [{ type: 'auto', value }], manualIncludes: [],
    })
    if (!state.seeded && state.folders.length === 0) {
      state.folders.push(
        makeFolder(strategyId, 'folder_builtin_strategy', 0, 'hasGroup'),
        makeFolder(nodesId, 'folder_builtin_nodes', 1, 'nodeOnly'),
      )
    }
    let strategy = state.folders.find(folder => folder.id === strategyId)
    if (!strategy) {
      strategy = makeFolder(strategyId, 'folder_builtin_strategy', state.folders.length, 'hasGroup')
      state.folders.push(strategy)
    }
    if (!Array.isArray(strategy.manualIncludes)) strategy.manualIncludes = []
    const strategyNames = ['AI', '🛫 Airport']
    const nodes = state.folders.find(folder => folder.id === nodesId)
    for (const name of strategyNames) {
      if (!strategy.manualIncludes.includes(name)) strategy.manualIncludes.push(name)
      if (!nodes) continue
      if (!Array.isArray(nodes.rules)) nodes.rules = []
      const pattern = '^' + name + '$'
      if (!nodes.rules.some(rule => rule.type === 'excludeRegex' && rule.pattern === pattern)) {
        nodes.rules.push({ type: 'excludeRegex', pattern })
      }
      if (Array.isArray(nodes.manualIncludes)) {
        nodes.manualIncludes = nodes.manualIncludes.filter(value => value !== name)
      }
    }
    state.seeded = true
    const next = JSON.stringify(state)
    if (next !== previous) localStorage.setItem(key, next)
  } catch (_) {
    // Private browsing or malformed storage must not prevent opening the UI.
  }
})()
