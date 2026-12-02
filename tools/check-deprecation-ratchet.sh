#!/usr/bin/env bash
# check-deprecation-ratchet.sh — fails if deprecated_member_use count exceeds tools/deprecation-ratchet.ceiling.
# Temporarily swaps deprecated_member_use: ignore -> info in analysis_options.yaml under a trap EXIT
# and counts |DEPRECATED_MEMBER_USE| via `dart analyze --format=machine`.
# Pass `--print-count` to output only the measured integer count (for initializing/lowering the ceiling).
set -euo pipefail
cd "$(dirname "$0")/.."

CEILING_FILE="tools/deprecation-ratchet.ceiling"
OPTIONS_FILE="analysis_options.yaml"
PRINT_ONLY=0
if [ "${1:-}" = "--print-count" ]; then
  PRINT_ONLY=1
fi

if [ ! -f "$OPTIONS_FILE" ]; then
  echo "ERROR: $OPTIONS_FILE not found" >&2
  exit 2
fi

BACKUP="$(mktemp)"
cp "$OPTIONS_FILE" "$BACKUP"
restore() {
  cp "$BACKUP" "$OPTIONS_FILE"
  rm -f "$BACKUP"
}
trap restore EXIT INT TERM

sed 's/deprecated_member_use:[[:space:]]*ignore/deprecated_member_use: info/' "$BACKUP" > "$OPTIONS_FILE"

OUTPUT="$(dart analyze --format=machine 2>&1 || true)"
# Exclude Flutter 3.50 material_ui/cupertino_ui import & localization migration noise
# (tracked separately under flutter-3.50-material-ui-migration) so new widgets/tests
# importing package:flutter/material.dart do not falsely trip the ratchet while all
# real API deprecations remain strictly capped.
COUNT="$(printf '%s\n' "$OUTPUT" \
  | grep '|DEPRECATED_MEMBER_USE|' \
  | grep -Ev "package:flutter/(material|cupertino)\.dart|Global(Material|Cupertino)Localizations" \
  | wc -l | tr -d '[:space:]')"

restore
trap - EXIT INT TERM

if [ "$PRINT_ONLY" = 1 ]; then
  echo "$COUNT"
  exit 0
fi

if [ ! -f "$CEILING_FILE" ]; then
  echo "ERROR: $CEILING_FILE not found (measured count: $COUNT)" >&2
  exit 2
fi

CEILING="$(tr -d '[:space:]' < "$CEILING_FILE")"
echo "[ratchet] deprecated_member_use: $COUNT (ceiling: $CEILING)"
if [ "$COUNT" -gt "$CEILING" ]; then
  echo "ERROR: deprecated_member_use count ($COUNT) exceeds ceiling ($CEILING)." >&2
  exit 1
fi
if [ "$COUNT" -lt "$CEILING" ]; then
  echo "[ratchet] NOTE: count dropped below ceiling; consider lowering $CEILING_FILE to $COUNT."
fi
