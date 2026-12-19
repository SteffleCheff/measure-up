#!/bin/bash
# Prints found=true when the changes between two commits change what the app looks like: the images and colors in
# Assets.xcassets, or a Swift file of the app that imports SwiftUI (before or after the change). Prints found=false
# otherwise, and lists the files it counted.
# Usage: tools/ci/ui-change.sh <base commit> <head commit>
set -euo pipefail

base=$(git merge-base "$1" "$2")
head=$2
found=false
while IFS= read -r file; do
  case $file in
    MeasureUp/Assets.xcassets/*) ;;
    MeasureUp/*.swift)
      # Read into a variable first: with pipefail, `grep -q` closing the pipe early would fail the pipeline.
      contents=$(git show "$head:$file" 2>/dev/null || true; git show "$base:$file" 2>/dev/null || true)
      grep -q '^import SwiftUI' <<< "$contents" || continue ;;
    *) continue ;;
  esac
  echo "UI change: $file" >&2
  found=true
done < <(git diff --name-only "$base" "$head")
echo "found=$found"
