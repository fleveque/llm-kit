#!/usr/bin/env bash
# Symlink the runners into ~/.local/bin. Re-run after moving the kit.
set -euo pipefail

KIT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEST="${DEST:-$HOME/.local/bin}"
mkdir -p "$DEST"

for f in "$KIT"/bin/*; do
  ln -sfn "$f" "$DEST/$(basename "$f")"
  echo "linked $DEST/$(basename "$f") -> $f"
done

command -v llama-cli >/dev/null || echo "NOTE: llama-cli is not on PATH (Arch: pacman -S llama.cpp-vulkan)"

cat <<'TXT'

The older run-* scripts in ~/.local/bin are superseded but untouched — they
are yours. When you are happy with llm-chat / llm-serve:

  rm ~/.local/bin/run-gemma4* ~/.local/bin/run-qwen3*
TXT
