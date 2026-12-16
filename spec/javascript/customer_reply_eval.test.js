// @vitest-environment node
// Protect case coverage and the boundary between generation sources and judging gold.
import { describe, expect, it } from "vitest";
import suite from "../../evals/customer_replies/suite.mjs";
import live from "../../evals/customer_replies/live.mjs";
import { gold } from "../../evals/customer_replies/promptfooconfig.mjs";

describe("customer reply evaluations", () => {
  it("covers all gold cases three times while preserving the one-case smoke config", () => {
    expect(suite.tests.map((test) => test.metadata.case_id)).toEqual(gold.cases.map((test) => test.id));
    expect(suite.evaluateOptions.repeat).toBe(3);
    expect(suite.evaluateOptions.cache).toBe(false);
    expect(live.tests.map((test) => test.metadata.case_id)).toEqual(["pedicure_price_en"]);
  });

  it("keeps references, examples, and rubrics outside each generation packet", () => {
    for (const [index, test] of suite.tests.entries()) {
      const source = JSON.parse(test.vars.source);
      expect(Object.keys(source).sort()).toEqual(["business", "current_time", "platform", "question"]);
      expect(source.question).toBe(gold.cases[index].question);
      for (const goldCase of gold.cases) {
        for (const field of ["reference_reply", "acceptable_paraphrase", "reject_example", "rubric"]) {
          expect(test.vars.source).not.toContain(goldCase[field]);
        }
      }
      expect(test.vars.source).not.toContain(gold.common_rubric);
      expect(test.assert[0].value).toContain(gold.cases[index].rubric);
    }
  });
});
