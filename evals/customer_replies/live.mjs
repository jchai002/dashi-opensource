// One fresh Dashi answer, graded against the same local rubric as calibration.
import { fileURLToPath } from "node:url";
import { gold, judge, rubricFor } from "./promptfooconfig.mjs";

if (gold.history?.length !== 0) throw new Error("Only empty history is supported.");

export function configFor(cases) {
  return {
    description: "Live customer replies through Dashi Brain",
    providers: [{ id: `file://${fileURLToPath(new URL("./provider.rb", import.meta.url))}` }],
    // Only this source packet is parsed by the Ruby bridge; it ignores judge context.
    prompts: ["{{source}}"],
    tests: cases.map((test) => ({
      description: test.id,
      vars: { source: JSON.stringify({
        business: gold.business,
        question: test.question,
        current_time: gold.current_time,
        platform: gold.platform,
      }) },
      metadata: { case_id: test.id },
      assert: [{ type: "llm-rubric", value: rubricFor(test), provider: judge }],
    })),
    evaluateOptions: { cache: false, maxConcurrency: 1, timeoutMs: 120_000, maxEvalTimeMs: 300_000 },
  };
}

const test = gold.cases.find((item) => item.id === "pedicure_price_en");
if (!test) throw new Error("Missing pedicure_price_en gold case.");
export default configFor([test]);
