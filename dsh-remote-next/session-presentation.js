/** Do not equate idle with a successful turn. */
export function sessionIndicator(session) {
  if (['running', 'pending', 'waiting', 'stopping', 'waiting_approval', 'blocked'].includes(session.status)) return 'running'
  if (['error', 'failed'].includes(session.status) || session.error) return 'failed'
  if (['done', 'completed', 'success'].includes(session.status) || session.lastTurnOutcome === 'success') return 'completed'
  return null
}
