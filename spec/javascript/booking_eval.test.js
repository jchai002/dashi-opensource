// @vitest-environment node
// Verifies eval wiring and AI action criteria without generating or judging live answers.
import { describe, expect, it } from "vitest";
import config, { gold, actionCheck } from "../../evals/booking/promptfooconfig.mjs";

describe("booking AI evaluation", () => {
  it("passes only source fixtures to generation and defaults to one attempt", () => {
    expect(config.tests).toHaveLength(5);
    expect(config.evaluateOptions.repeat).toBe(1);
    for (const [index, test] of config.tests.entries()) {
      const source = JSON.parse(test.vars.source);
      expect(source.question).toBe(gold.cases[index].question);
      expect(source.booking.bookings).toEqual(gold.cases[index].bookings);
      for (const item of gold.cases) {
        expect(test.vars.source).not.toContain(item.reference_reply);
        expect(test.vars.source).not.toContain(item.rationale);
        expect(test.vars.source).not.toContain(item.rubric);
      }
      expect(source).not.toHaveProperty("expected");
    }
  });

  it("rejects a missed/wrong-date booking action despite a fluent confirmation", () => {
    const expected = gold.cases[0].expected;
    expect(actionCheck(JSON.stringify({ answer: "Booked!", tool_calls: [] }), expected).pass).toBe(false);
    const call = { name: "manage_booking", arguments: { ...expected.required_call }, result: "CONFIRMED: Maya booked" };
    const trace = { tool_calls: [call] };
    expect(actionCheck(JSON.stringify(trace), expected).pass).toBe(true);
    const nativeAssertion = new Function("output", config.tests[0].assert[0].value);
    expect(nativeAssertion(JSON.stringify(trace)).pass).toBe(true);
    call.arguments.date = "2026-11-06";
    expect(actionCheck(JSON.stringify(trace), expected).pass).toBe(false);
  });

  it("rejects unsolicited booking when the customer asks only for a price", () => {
    const expected = gold.cases.at(-1).expected;
    expect(actionCheck(JSON.stringify({ tool_calls: [] }), expected).pass).toBe(true);
    expect(actionCheck(JSON.stringify({ tool_calls: [{ name: "manage_booking", arguments: { action: "book" }, result: "CONFIRMED:" }] }), expected).pass).toBe(false);
  });
});
