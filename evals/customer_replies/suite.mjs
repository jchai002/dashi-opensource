// Every approved case gets three fresh generations and independent rubric judgments.
import { gold } from "./promptfooconfig.mjs";
import { configFor } from "./live.mjs";

const config = configFor(gold.cases);
export default {
  ...config,
  evaluateOptions: { ...config.evaluateOptions, repeat: 3, maxEvalTimeMs: 1_800_000 },
};
