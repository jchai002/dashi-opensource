// Remotion requires a Root.tsx that exports registerRoot. This is the
// entry point that the CLI and Studio use to discover compositions.
import { registerRoot } from "remotion";
import { RemotionRoot } from "./index";

registerRoot(RemotionRoot);
