import { test } from 'node:test'
import assert from 'node:assert/strict'
import { sessionIndicator } from '../session-presentation.js'

test('idle without a turn result has no status mark', () => {
  assert.equal(sessionIndicator({ status: 'idle' }), null)
  assert.equal(sessionIndicator({ status: 'idle', latestTurnEndSeq: 0 }), null)
})

test('running, failure and completion have distinct marks', () => {
  assert.equal(sessionIndicator({ status: 'running', latestTurnEndSeq: 8 }), 'running')
  assert.equal(sessionIndicator({ status: 'error', latestTurnEndSeq: 8 }), 'failed')
  assert.equal(sessionIndicator({ status: 'idle', latestTurnEndSeq: 8 }), null)
  assert.equal(sessionIndicator({ status: 'idle', lastTurnOutcome: 'success' }), 'completed')
})
