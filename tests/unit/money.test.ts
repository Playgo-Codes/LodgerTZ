import { describe, expect, it } from 'vitest'
import { formatTZS } from '../../src/lib/money'

describe('TZS formatting', () => {
  it('formats integer minor units without floating-point currency arithmetic', () => {
    expect(formatTZS(4500000)).toBe('TZS 45,000')
  })
})
