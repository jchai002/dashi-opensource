// International phone validation: optional +, then 7-15 digits.
// Allows spaces, dashes, dots, and parens between digits as formatting.
// Mirrors Business.valid_phone? on the Ruby side.
export function isValidPhone(value) {
  const trimmed = value.trim()
  const stripped = trimmed.replace(/[\s\-().]/g, "")
  return /^\+?\d{7,15}$/.test(stripped)
}
