/* Local firmware preference only: put AI and Others in Strategy.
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
    const previousAirport = '🛫 Airport'
    const others = 'Others'
    const previousExclusion = '^' + previousAirport + '$'
    const othersExclusion = '^' + others + '$'
    const hasExclusion = (rule, pattern) => rule?.type === 'excludeRegex' && rule.pattern === pattern
    const makeFolder = (id, name, order, value) => ({
      id, name, order, rules: [{ type: 'auto', value }], manualIncludes: [],
    })
    if (!state.seeded && state.folders.length === 0) {
      state.folders.push(
        makeFolder(strategyId, 'folder_builtin_strategy', 0, 'hasGroup'),
        makeFolder(nodesId, 'folder_builtin_nodes', 1, 'nodeOnly'),
      )
    }
    for (const folder of state.folders) {
      if (Array.isArray(folder?.manualIncludes) && folder.manualIncludes.includes(previousAirport)) {
        folder.manualIncludes = folder.manualIncludes
          .map(value => value === previousAirport ? others : value)
          .filter((value, index, names) => value !== others || names.indexOf(others) === index)
      }
      if (Array.isArray(folder?.rules) && folder.rules.some(rule => hasExclusion(rule, previousExclusion))) {
        let hasOthersExclusion = folder.rules.some(rule => hasExclusion(rule, othersExclusion))
        folder.rules = folder.rules.flatMap(rule => {
          if (!hasExclusion(rule, previousExclusion)) return [rule]
          if (hasOthersExclusion) return []
          hasOthersExclusion = true
          return [{ ...rule, pattern: othersExclusion }]
        })
      }
    }
    let strategy = state.folders.find(folder => folder.id === strategyId)
    if (!strategy) {
      strategy = makeFolder(strategyId, 'folder_builtin_strategy', state.folders.length, 'hasGroup')
      state.folders.push(strategy)
    }
    if (!Array.isArray(strategy.manualIncludes)) strategy.manualIncludes = []
    const strategyNames = ['AI', others]
    const nodes = state.folders.find(folder => folder.id === nodesId)
    for (const name of strategyNames) {
      if (!strategy.manualIncludes.includes(name)) strategy.manualIncludes.push(name)
      if (!nodes) continue
      if (!Array.isArray(nodes.rules)) nodes.rules = []
      const pattern = '^' + name + '$'
      if (!nodes.rules.some(rule => hasExclusion(rule, pattern))) {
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
