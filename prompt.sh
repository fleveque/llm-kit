#!/usr/bin/env bash
# System-prompt discovery: the whole point of the kit.
#
# The runner scripts are generic; only the prompt is project-specific. So the
# prompt is resolved from where you are, in this order:
#
#   1. PROMPT=none            no system prompt at all
#   2. PROMPT=<file>          that file
#   3. PROMPT=<name>          prompts/<name>.md from the kit
#   4. <repo>/.ai/system-prompt.md    the project's own, if it has one
#   5. prompts/<stack>.md     detected from the repo's marker files
#   6. prompts/default.md     general purpose
#
# Step 4 is why a repo that keeps its own prompt — like Quantic — just works
# here with no configuration: cd into it and the project's context is used
# instead of the generic stack one.

project_root() {
  git rev-parse --show-toplevel 2>/dev/null || pwd
}

detect_stack() {
  local r="$1"
  [[ -f "$r/mix.exs" ]]                              && { echo elixir;     return; }
  [[ -f "$r/config/application.rb" ]]                && { echo rails;      return; }
  [[ -f "$r/Gemfile" ]]                              && { echo rails;      return; }
  [[ -f "$r/go.mod" ]]                               && { echo go;         return; }
  [[ -f "$r/package.json" ]]                         && { echo javascript; return; }
  echo ""
}

resolve_prompt() {
  local kit="$1" root prompt stack
  root="$(project_root)"

  case "${PROMPT:-}" in
    none) echo ""; return ;;
    "")   ;;
    *)
      if   [[ -f "$PROMPT" ]];                 then echo "$PROMPT"; return
      elif [[ -f "$kit/prompts/$PROMPT.md" ]]; then echo "$kit/prompts/$PROMPT.md"; return
      else
        echo "No such prompt: '$PROMPT'. Available:" >&2
        ls "$kit/prompts" | sed 's/\.md$//; s/^/  /' >&2
        exit 1
      fi
      ;;
  esac

  for candidate in "$root/.ai/system-prompt.md" "$root/.ai/prompt.md" "$root/AGENTS.md"; do
    [[ -f "$candidate" ]] && { echo "$candidate"; return; }
  done

  stack="$(detect_stack "$root")"
  [[ -n "$stack" && -f "$kit/prompts/$stack.md" ]] && { echo "$kit/prompts/$stack.md"; return; }

  echo "$kit/prompts/default.md"
}

# A short label for the banner: "quantic/.ai/system-prompt.md" or "rails".
prompt_label() {
  local p="$1" kit="$2"
  [[ -z "$p" ]] && { echo "none"; return; }
  case "$p" in
    "$kit"/prompts/*) basename "$p" .md ;;
    *) echo "${p#"$(project_root)"/}" ;;
  esac
}
