export function lmsrProb(qValues: number[], optionIndex: number, b: number): number {
  const max = Math.max(...qValues)
  const exps = qValues.map(q => Math.exp((q - max) / b))
  const total = exps.reduce((a, v) => a + v, 0)
  return exps[optionIndex] / total
}

export function newQValues(qValues: number[], optionIndex: number, amount: number): number[] {
  return qValues.map((q, i) => (i === optionIndex ? q + amount : q))
}

export function lmsrCost(qValues: number[], b: number): number {
  const max = Math.max(...qValues)
  return max + b * Math.log(qValues.reduce((sum, q) => sum + Math.exp((q - max) / b), 0))
}

export function formatProbability(prob: number): string {
  return `${(prob * 100).toFixed(1)}%`
}

// Convert desired probabilities to initial q_values.
// Maps uniform (p_i = 1/n) → q_i = b/2 (matching the original 50/50 default).
export function probsToQValues(probs: number[], b: number): number[] {
  const n = probs.length
  return probs.map(p => b * Math.log(p * n) + b / 2)
}

// Principal rounding mirrors prediction-accounting.sql.
export function predictionBuyCost(q: number[], index: number, b: number, shares: number): number {
  return Math.max(1, Math.ceil(lmsrCost(newQValues(q, index, shares), b) - lmsrCost(q, b)))
}

export function predictionSellValue(q: number[], index: number, b: number, shares: number): number {
  return Math.max(0, Math.floor(lmsrCost(q, b) - lmsrCost(newQValues(q, index, -shares), b)))
}
