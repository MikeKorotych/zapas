#!/bin/bash
# Writes the prices that go with the app into Sources/ZapasCore/Usage/PriceTable.swift. Source: https://models.dev (MIT).
# Usage: Tools/make-prices.sh [a saved api.json]
set -euo pipefail
cd "$(dirname "$0")/.."
if [ -n "${1:-}" ]; then file="$1"; else file="$(mktemp)"; curl -fsS --max-time 60 https://models.dev/api.json -o "$file"; fi
python3 -I - "$file" > Sources/ZapasCore/Usage/PriceTable.swift <<'PY'
import datetime, json, sys
catalogue = json.load(open(sys.argv[1]))
# The makers whose models the four tools run, the first one wins when two have a model of the same name.
# Keep in step with `Prices.makers`.
makers = ["anthropic", "openai", "google", "xai", "moonshotai", "zai", "deepseek", "minimax", "alibaba"]
def number(value): return "-" if value is None else format(value, ".12g")
lines, seen = [], set()
for maker in makers:
    for name, model in sorted(catalogue[maker]["models"].items()):
        cost = model.get("cost") or {}
        if name in seen or not cost.get("input") or cost.get("output") is None: continue
        seen.add(name)
        def four(prices): return " ".join(number(prices.get(key)) for key in ("input", "output", "cache_read", "cache_write"))
        tiers = [tier for tier in cost.get("tiers") or [] if (tier.get("tier") or {}).get("type") == "context"]
        lines.append(" ".join([name, four(cost)] + [f"> {tier['tier']['size']} {four(tier)}" for tier in sorted(tiers, key=lambda tier: tier["tier"]["size"])]))
print("// Made by Tools/make-prices.sh from https://models.dev (MIT). Do not edit by hand.")
print("extension Prices {")
print(f'    static let bundledOn = "{datetime.date.today().isoformat()}"')
print("    /// Dollars for a million tokens: input, output, cache read, cache write, then the same for prompts longer than so many tokens.")
print('    static let table = """')
for line in lines: print("    " + line)
print('    """')
print("}")
PY
grep -c '' Sources/ZapasCore/Usage/PriceTable.swift
