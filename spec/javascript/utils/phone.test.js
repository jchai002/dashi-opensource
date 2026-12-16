import { describe, it, expect } from "vitest"
import { isValidPhone } from "utils/phone"

describe("isValidPhone", () => {
  it("accepts a plain 10-digit number", () => {
    expect(isValidPhone("4155551234")).toBe(true)
  })

  it("accepts a number with country code", () => {
    expect(isValidPhone("+14155551234")).toBe(true)
  })

  it("accepts formatted numbers with dashes", () => {
    expect(isValidPhone("415-555-1234")).toBe(true)
  })

  it("accepts formatted numbers with parens and spaces", () => {
    expect(isValidPhone("(415) 555-1234")).toBe(true)
  })

  it("accepts parens after leading digit", () => {
    expect(isValidPhone("1(415)555-1234")).toBe(true)
  })

  it("accepts 7-digit numbers (minimum)", () => {
    expect(isValidPhone("5551234")).toBe(true)
  })

  it("accepts 15-digit numbers (maximum)", () => {
    expect(isValidPhone("123456789012345")).toBe(true)
  })

  it("rejects numbers shorter than 7 digits", () => {
    expect(isValidPhone("123456")).toBe(false)
  })

  it("rejects numbers longer than 15 digits", () => {
    expect(isValidPhone("1234567890123456")).toBe(false)
  })

  it("rejects empty string", () => {
    expect(isValidPhone("")).toBe(false)
  })

  it("rejects letters", () => {
    expect(isValidPhone("abc1234567")).toBe(false)
  })

  it("accepts leading dash (stripped as formatting)", () => {
    expect(isValidPhone("-4155551234")).toBe(true)
  })

  it("rejects pure punctuation", () => {
    expect(isValidPhone("---")).toBe(false)
  })

  it("trims whitespace", () => {
    expect(isValidPhone("  +14155551234  ")).toBe(true)
  })
})
