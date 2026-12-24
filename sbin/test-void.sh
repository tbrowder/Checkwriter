#!/usr/bin/env bash

set -euo pipefail

# Run from the Checkwriter repository root.
cd "$(dirname "$0")/.."

output="HW-VOID-test.pdf"

# Remove any previous test PDF.
rm -f "$output"

# Generate a VOID check using the public Nimra font.
CHECKWRITER_TEST=True \
    raku -Ilib bin/checkwriter -a=h -m=public "$output"

# Open only if generation succeeded.
if [[ -f "$output" ]]; then
    evince "$output"
else
    echo "ERROR: Test PDF was not created." >&2
    exit 1
fi
