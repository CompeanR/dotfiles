---
name: visual-lesson
description: Build an interactive isometric visual lesson as a single self-contained HTML simulator in the byte-sized-algorithms style. Use when the user asks for an interactive visual explanation, animated diagram, visual lesson, or says a system or concept still does not click.
---

# Visual Lesson

Build a single self-contained HTML interactive simulator (zero external runtime dependencies) that teaches a system, architecture, or algorithm through hands-on manipulation in the dark isometric `byte-sized-algorithms` aesthetic.

Read [`DESIGN-SYSTEM.md`](DESIGN-SYSTEM.md) before writing HTML/CSS/SVG — it holds the exact palette, layout geometry, isometric SVG helpers (`isoBox`, auto-clamped `callout`, hatch patterns), and animation primitives.

## Workflow

### 1. Plan a 5–7 step causal arc

Break the topic into 5–7 ordered steps that build one mental model layer at a time:

1. **Boundary / big picture** — what lives where (e.g., process vs disk vs network; stack vs heap).
2. **Initialization / structure** — how pieces wire together on boot or setup.
3. **Core happy path** — trace one real operation end-to-end.
4. **Edge case or concurrency** — show what happens under contention, missing config, or branching.
5. **Failure & recovery (when relevant)** — let the user break it and watch what survives.
6. **Sandbox / synthesis** — combine all actions in one free-play final step.

Ground every step in the **user's actual codebase files, types, and state shapes** when working inside a repo; fall back to minimal pseudocode only for pure CS concepts.

_Done when:_ every step has a one-line takeaway, a concrete state delta, and a planned user interaction.

### 2. Enforce hands-on interaction on every step

A Next/Back slideshow fails the lesson. Every single step MUST let the user **drive the simulation** and observe synchronized updates across three surfaces at once: the **3D isometric stage**, the **highlighted code panel**, and the **live state/data inspector**.

- **No opaque cubes:** every newly introduced or named concept block on the 3D canvas MUST be clickable (and echoed by quick buttons in the toolbar) to reveal its concrete contents — actual JSON, table rows, lookup map, or file path — in the live inspector card.
- **Concrete controls per step type:**
  - *Architecture / anatomy* → clickable blocks with live inspection + highlighted import/code lines.
  - *Multi-stage flow (boot, pipeline)* → `▶ Next Stage` step-through + `Run All` + option toggles (e.g., switch model/strategy).
  - *Input / mutation* → live text input or preset trigger (`Send →`) + repeat-click edge case (e.g., busy queue / cache hit).
  - *Failure / recovery* → user-triggered `💥 Kill / Fault` button mid-animation + `⚡ Reboot / Recover` + config-fault toggle.
  - *Final step* → multi-action playground combining the earlier mechanics.

_Done when:_ zero steps rely solely on `Next` / `Back` to show their concept.

### 3. Build the self-contained HTML artifact

Follow [`DESIGN-SYSTEM.md`](DESIGN-SYSTEM.md) for the exact tokens, 3-column zero-scroll `1440×900` layout, SVG `isoBox` + `callout` primitives, and CSS animations.

- Default output path inside a repo: `.scratch/<topic-slug>-lesson.html` (or the path the user requested).
- All CSS, SVG, and JS live inline in one `.html` file so it opens offline from `file://` or any static server.
- Keep `white-space: pre-wrap; word-break: break-word` on all code and `<pre>` inspector blocks so lines never clip horizontally.

_Done when:_ the HTML file is written and `node --check` passes on its extracted `<script>` block with zero syntax errors.

### 4. Verify visually and interactively in headless browser

Never deliver an uninspected visual artifact.

1. Run headless `agent-browser` at `1440×900` against `file://<abs-path>`.
2. Exercise the interactive controls via `agent-browser eval` across at least 4 distinct steps (including inspecting a clicked block, triggering a mutation/input, triggering a failure/edge state, and the final sandbox).
3. Capture screenshots to `/tmp/vlesson-*.png` and inspect every screenshot with `read`.
4. Fix any clipped callout pills, overlapping isometric face labels, truncated code/JSON lines, or vertical overflow at `1440×900`, then re-verify.
5. Delete `/tmp/vlesson-*.png` when clean.

_Done when:_ every inspected screenshot shows zero clipped labels, zero overlapping text, working interactive states, and clean single-viewport framing.

### 5. Deliver with working browser access

Check `$SSH_CONNECTION` before suggesting how to open the file:

- **Over SSH / Tailscale:** report the file path AND the exact Tailscale IP one-liner (`python3 -m http.server 8765 -d <dir>` → `http://<tailscale-ip>:8765/<file>`). Never run `open` on a remote host or invoke `terminal-browser` unless explicitly asked.
- **Local session:** report the file path and `open <path>`.

Summarize the interactive controls per step in 1 short bullet each.
