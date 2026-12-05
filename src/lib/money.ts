export const formatTZS = (minorUnits: number) =>
  `TZS ${new Intl.NumberFormat('en-TZ', { maximumFractionDigits: 0 }).format(minorUnits / 100)}`
