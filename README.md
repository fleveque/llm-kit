# llm-kit

Run local models with llama.cpp from any repo, with a system prompt chosen by
where you are standing.

```bash
./install.sh          # symlinks the three commands into ~/.local/bin
llm-chat              # chat, prompt auto-detected from the current repo
llm-serve             # OpenAI + Anthropic API on :8080 for opencode et al.
llm-ollama 27b        # build an Ollama model carrying this repo's prompt
llm-chat list         # models, sizes, overrides
```

Requires [llama.cpp](https://github.com/ggml-org/llama.cpp) on PATH
(`llama-cli`, `llama-server`); Arch: `pacman -S llama.cpp-vulkan`. `llm-ollama`
additionally needs [Ollama](https://ollama.com).

## The idea

The runner is generic; only the prompt is project-specific. So one pair of
scripts serves every repo, and the prompt is resolved from context:

| # | Source | Wins when |
|---|---|---|
| 1 | `PROMPT=none` | you want a bare model |
| 2 | `PROMPT=<file>` | you point at one |
| 3 | `PROMPT=<name>` | `prompts/<name>.md` exists |
| 4 | `<repo>/.ai/system-prompt.md` | the repo keeps its own |
| 5 | `prompts/<stack>.md` | marker file detected |
| 6 | `prompts/default.md` | nothing else matched |

**Rule 4 is the useful one.** A repo that maintains its own prompt — Quantic
does, in `.ai/system-prompt.md` — is picked up automatically. `cd` into it and
you get that project's context; `cd` into a Rails app and you get `rails.md`.
No configuration, no per-repo setup, nothing to remember.

Detection is by marker file: `mix.exs` → elixir, `config/application.rb` or
`Gemfile` → rails, `go.mod` → go, `package.json` → javascript. `AGENTS.md` at the repo root
is also honoured, so repos that already describe themselves for agents get it
for free.

Adding a stack is one file: drop `prompts/python.md` in and add a line to
`detect_stack` in `prompt.sh`.

## Models

| Name | Model | Default quant | Size |
|---|---|---|---|
| `qwen3.8` | Qwen3.8-27B (dense, flagship) | `UD-Q3_K_XL` | 13.1 GB |
| `qwen3.6` | Qwen3.6-27B (dense) | `Q4_K_M` | 16.8 GB |
| `moe` | Qwen3.6-35B-A3B (MoE) | `Q3_K_M` | 16.6 GB |
| `coder` | Qwen3-Coder-30B-A3B | `UD-Q4_K_XL` | 17.7 GB |
| `gemma` | Gemma 4 12B | `Q4_K_M` | 7.4 GB |

Overrides: `QUANT=` `CTX=` `PORT=` `PROMPT=`.

**Pick by what is free, not by what is best.** The Vulkan heap is ~23.7 GB
*shared with system RAM*, so weights + KV cache must fit in what is free at
launch:

```bash
llama-server --list-devices     # "(23720 MiB, N MiB free)"
```

Measured: `qwen3.8` at `UD-Q3_K_XL` with only ~9 GB free (against 13.1 GB of
weights) generates at **3.7 t/s** because layers spill to CPU. Full offload
wants ~17 GB free. When the machine is busy, `gemma` at 7.4 GB is worth more
than a bigger model that does not fit.

**No Qwen3.8 MoE.** That generation's MoEs are Flash-Next — 72.5 GB at
`UD-IQ1_S`, its most brutal 1-bit quant — and 2.4T-A95B. Neither is a laptop
model, so `moe` still points at the 3.6-era 35B-A3B.

## Thinking models

Qwen3.x reasons before answering, and the reasoning spends the token budget
first: a short `-n` gets consumed entirely by thinking and looks like a broken
setup. Give it room, or turn it off:

```bash
llm-chat qwen3.8 --reasoning-budget 0 -st -p "..."
llm-serve qwen3.8 --reasoning-budget 0        # do this for agent use
```

For an agent the cost lands on *every* tool call, so at laptop speeds this is
the difference between usable and unbearable.

## Clients

`llm-serve` exposes both API shapes on the same port:

- `POST /v1/chat/completions` — OpenAI-style. opencode, Aider, Continue,
  Cline, Zed.
- `POST /v1/messages` — genuine Anthropic Messages API, verified including a
  clean tool round-trip (`stop_reason: tool_use`). Claude Code can use this
  via `ANTHROPIC_BASE_URL`, though it is a blunt instrument: the environment
  is read once at process start, so nothing switches mid-session, and every
  config scope redirects more than you want. opencode holds both cloud and
  local providers at once and switches with `/models` inside a session, which
  is the better fit for "offline, or out of quota".

opencode provider block (merge into `~/.config/opencode/opencode.json`):

```json
{
  "provider": {
    "llamacpp": {
      "npm": "@ai-sdk/openai-compatible",
      "name": "llama.cpp (local)",
      "options": { "baseURL": "http://localhost:8080/v1" },
      "models": { "local": { "name": "local GGUF" } }
    }
  }
}
```

The model id is literally `local`: llama-server serves whichever single model
you launched it with.

Expect a local 27B to be markedly weaker at agentic work than a frontier
model — these harnesses send a large system prompt and many tool definitions,
so loops are slower and tool calls go wrong more often. For agents, 32k
context is the floor and 64k comfortable; the default sits at the floor
because KV cache competes with weights for the same heap.

## Ollama

`llm-chat` and `llm-serve` drive llama.cpp. `llm-ollama` is the odd one out:
it builds an Ollama model with the current project's prompt **baked in**,
named after the repo you are standing in — `quantic-27b` in Quantic,
`<app>-27b` in a Rails app.

```bash
ollama pull qwen3.6:27b     # the base
llm-ollama list             # variants and per-profile settings
llm-ollama 27b              # -> <project>-27b, laptop profile
llm-ollama 27b pc           # desktop profile
ollama run quantic-27b
```

Why bother, when llama.cpp is faster on an iGPU? Because of the one real
asymmetry between the runtimes: **Ollama bakes the prompt into the model**, so
every client that connects inherits it. llama.cpp's server cannot — `llama-cli`
takes `-sysf`, but `llama-server` has no system-prompt flag at all, which is
correct for a server whose clients each send their own system message. If you
want the project context to follow the model everywhere, Ollama is the way.

Ollama has no include directive, so the prompt must be inlined into a
Modelfile. Generating it is what stops the copy-paste: the same prompt had
been pasted into eight Modelfiles in one repo, two of them describing the
wrong model entirely.

## Intel Vulkan

`-fa`, `-ub` and `--cache-reuse` crash the Intel driver on Lunar Lake. The
launch flags are deliberately plain; do not add them back without testing.
