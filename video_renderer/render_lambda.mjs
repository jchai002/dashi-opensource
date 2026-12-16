// Bridge script: invoked from Ruby to render via Remotion Lambda.
// Usage: node render_lambda.mjs render <props_json_path>
//        node render_lambda.mjs still <props_json_path>
// Outputs JSON result to stdout.
import { renderMediaOnLambda, renderStillOnLambda, getRenderProgress } from "@remotion/lambda/client";
import { readFileSync } from "fs";

const FUNCTION_NAME = process.env.REMOTION_FUNCTION_NAME || "remotion-render-4-0-441-mem3008mb-disk2048mb-240sec";
const REGION = process.env.AWS_REGION || "us-east-1";
const SITE_NAME = "dashi-video";
const POLL_INTERVAL = 3000;

async function renderVideo(propsPath) {
  const props = JSON.parse(readFileSync(propsPath, "utf-8"));

  const { renderId, bucketName } = await renderMediaOnLambda({
    region: REGION,
    functionName: FUNCTION_NAME,
    serveUrl: SITE_NAME,
    composition: "Slideshow",
    codec: "h264",
    crf: 28,
    inputProps: props,
    privacy: "no-acl",
    concurrency: 3,
    maxRetries: 1,
    logLevel: "warn",
    outName: "output.mp4",
    forceWidth: props.width || 1080,
    forceHeight: props.height || 1920,
  });

  // Poll for completion
  let progress;
  while (true) {
    progress = await getRenderProgress({
      renderId,
      bucketName,
      functionName: FUNCTION_NAME,
      region: REGION,
    });

    if (progress.done) {
      console.log(JSON.stringify({ success: true, outputFile: progress.outputFile, renderId }));
      return;
    }

    if (progress.fatalErrorEncountered) {
      const err = progress.errors?.[0]?.message || "Unknown error";
      console.log(JSON.stringify({ success: false, error: err, renderId }));
      process.exit(1);
    }

    await new Promise((r) => setTimeout(r, POLL_INTERVAL));
  }
}

async function renderStill(propsPath) {
  const props = JSON.parse(readFileSync(propsPath, "utf-8"));

  const result = await renderStillOnLambda({
    region: REGION,
    functionName: FUNCTION_NAME,
    serveUrl: SITE_NAME,
    composition: "PhotoStill",
    inputProps: props,
    privacy: "no-acl",
    imageFormat: "jpeg",
    jpegQuality: 92,
    logLevel: "warn",
    outName: "still.jpeg",
    forceWidth: props.width || 1080,
    forceHeight: props.height || 1920,
  });

  console.log(JSON.stringify({ success: true, outputFile: result.url }));
}

const [action, propsPath] = process.argv.slice(2);

if (!action || !propsPath) {
  console.error("Usage: node render_lambda.mjs <render|still> <props_json_path>");
  process.exit(1);
}

try {
  if (action === "render") await renderVideo(propsPath);
  else if (action === "still") await renderStill(propsPath);
  else throw new Error(`Unknown action: ${action}`);
} catch (e) {
  console.log(JSON.stringify({ success: false, error: e.message }));
  process.exit(1);
}
