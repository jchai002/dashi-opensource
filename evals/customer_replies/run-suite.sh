#!/bin/sh
# Keep each repeated evaluation in its own local directory, including failing runs.
set -eu
cd "$(dirname "$0")/../.."
mkdir -p tmp/ai-evals
config=evals/customer_replies/suite.mjs
suite_name=suite
if [ "${1:-}" = "--booking" ]; then
  config=evals/booking/promptfooconfig.mjs
  suite_name=booking
  shift
fi
report_dir=$(mktemp -d "tmp/ai-evals/$suite_name-$(date -u +%Y%m%dT%H%M%SZ)-XXXXXX")
echo "Reports: $report_dir/results.{json,html}"

export RAILS_ENV=test DATABASE_URL=postgresql://127.0.0.1/dashi_public_ai_eval
export PGUSER="${PGUSER:-$(id -un)}"
export PROMPTFOO_DISABLE_TELEMETRY=1 PROMPTFOO_DISABLE_UPDATE=1
export PROMPTFOO_CONFIG_DIR=./tmp/promptfoo
export PROMPTFOO_PASS_RATE_THRESHOLD=100 PROMPTFOO_FAILED_TEST_EXIT_CODE=100

# exec preserves Promptfoo's exit code; each failed trial stays in its report.
exec node_modules/.bin/promptfoo eval \
  --config "$config" --env-file .env \
  --no-cache --no-share --no-write --no-table \
  --output "$report_dir/results.json" "$report_dir/results.html" "$@"
