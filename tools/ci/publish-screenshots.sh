#!/bin/bash
# Keeps the screenshots on the `pr-screenshots` branch and shows them in a section of the pull request's description,
# which the next run replaces.
# Needs GH_TOKEN, REPO (owner/name), PR (number) and SHA (the pull request's head commit).
# Usage: tools/ci/publish-screenshots.sh <folder with iphone-*.png and ipad-*.png>
set -euo pipefail

shots=$(cd "$1" && pwd)
branch=pr-screenshots
folder=pr-$PR/${SHA:0:7}

work=$(mktemp -d)
cd "$work"
git init -q
git remote add origin "https://x-access-token:$GH_TOKEN@github.com/$REPO.git"
if git fetch -q --depth 1 origin "$branch"; then
  git checkout -q -b "$branch" FETCH_HEAD
else
  git checkout -q --orphan "$branch"
fi
mkdir -p "$folder"
cp "$shots"/*.png "$folder/"
git add "$folder"
git -c user.name="github-actions[bot]" -c user.email="41898315+github-actions[bot]@users.noreply.github.com" \
  commit -q -m "Screenshots of #$PR at ${SHA:0:7}"
# Another pull request may have pushed in the meantime: each run adds only its own folder, so a rebase never conflicts.
for attempt in 1 2 3 4; do
  git push -q origin "HEAD:$branch" && break
  test "$attempt" -lt 4
  git pull -q --rebase origin "$branch"
done

gh api "repos/$REPO/pulls/$PR" --jq '.body // ""' > body.md
base="https://raw.githubusercontent.com/$REPO/$branch/$folder"
python3 -I - "$shots" "$base" body.md <<'PY'
import os, sys
shots, base, path = sys.argv[1:]
sha = os.environ["SHA"]
order = ["home", "songs", "path", "games", "song-setup", "song-practice", "onboarding-instrument", "onboarding-heard"]
names = sorted({f.split("-", 1)[1][:-4] for f in os.listdir(shots) if f.endswith(".png")},
               key=lambda name: (order.index(name) if name in order else len(order), name))


def image(device, name, width):
    file = f"{device}-{name}.png"
    return f'<img src="{base}/{file}" width="{width}">' if os.path.exists(os.path.join(shots, file)) else "not taken"


rows = "\n".join(f'| {name} | {image("iphone", name, 250)} | {image("ipad", name, 400)} |' for name in names)
section = (f"<!-- screenshots:start -->\n## Screenshots\n\n"
           f"Taken by CI on {sha[:7]}, light mode. They update with every push.\n\n"
           f"| Screen | iPhone | iPad |\n|---|---|---|\n{rows}\n<!-- screenshots:end -->")
body = open(path).read().rstrip("\n")
start, end = "<!-- screenshots:start -->", "<!-- screenshots:end -->"
if start in body and end in body:
    body = body[:body.index(start)] + section + body[body.index(end) + len(end):]
else:
    body = (body + "\n\n" if body else "") + section
open(path, "w").write(body + "\n")
PY
gh api -X PATCH "repos/$REPO/pulls/$PR" -F body=@body.md --jq .html_url
