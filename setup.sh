#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
revision=c2e03f26442ab2e4b9e14c3919a85eede2f86d84
export GIT_HTTP_LOW_SPEED_LIMIT=1024 GIT_HTTP_LOW_SPEED_TIME=60 GIT_TERMINAL_PROMPT=0
if [[ ! -d engine ]]; then
  git init -q engine
  git -C engine remote add origin https://github.com/dkaraush/tinyasr.git
fi
cd engine
[[ -d .git && "$(git remote get-url origin)" == https://github.com/dkaraush/tinyasr.git ]] || {
  echo "Unexpected engine checkout" >&2
  exit 1
}
if ! git rev-parse --verify --quiet HEAD >/dev/null; then
  git fetch --depth=1 --filter=blob:none origin "$revision"
fi
if [[ -n "$(git status --porcelain --untracked-files=no)" ]]; then
  echo "Local changes in engine. Preserve them before running setup." >&2
  exit 1
fi
git sparse-checkout set --no-cone /Cargo.toml /LICENSE /src/ /include/ \
  /models/pl-cs-sk.tzf.gz /models/en-ru-uk.tzf.gz /models/fr-de.tzf.gz /models/silero_vad.onnx.gz /models/tinylid.bin.gz
git checkout --detach "$revision"
