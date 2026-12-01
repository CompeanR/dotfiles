# Visual Lesson Design System

Exact visual tokens, layout structure, and SVG primitives for [`visual-lesson`](SKILL.md), modeled on the dark obsidian + coral-hatched isometric style of `byte-sized-algorithms`.

## Color Semantics (keep consistent across every lesson)

| Role | Token | Meaning in every diagram |
|---|---|---|
| Canvas / App BG | `#0c0d10` | Obsidian background |
| Cards / Surfaces | `#13151a`, `#181b21`, `#20242e` | Layered panels (`1px solid #252932` / `#363c4a`) |
| Primary Accent | `#f06a50` (coral) | Active step, primary action, highlighted code bar, disk/durable hatch |
| Neutral / Ephemeral | `#f5efe6` (cream) + `#22252e` (charcoal) | In-memory / RAM / transient state |
| Durable / Active Hatch | `url(#coralHatch)` (`#f06a50` stripes on `#f5efe6`) | Persisted state / primary mechanism |
| Success / Committed | `#53c79b` (mint) + `url(#mintHatch)` | Committed, recovered, verified, or user-owned store |
| External / Network | `#6aa9ff` (blue) + `url(#blueHatch)` | External API, client, cloud, or input stream |
| Warning / Queued | `#efb44f` (amber) + `url(#amberHatch)` | Pending, queued, scheduled, or lookup table |
| Blocked / Parked | `#a78bfa` (purple) + `url(#purpleHatch)` | Safely blocked, paused, or disabled branch |

Always include a compact **Legend** in the left sidebar explaining the 4 active color meanings for the lesson.

## 3-Column Zero-Scroll Desktop Layout (`1440×900`)

Target: **stage + interactive controls + code + live state + explanation + inspector** all visible together at `1440×900`.

- **Top bar (`50px`):** brand badge (`Lab` coral pill), lesson subtitle, keyboard hint (`←` `→` to navigate).
- **Left sidebar (`224px`):** `IN THIS LESSON (X / N)` numbered step buttons (completed steps show mint `✓`), progress bar, color legend.
- **Center column (`minmax(0, 1fr)`):**
  1. **Stage card:** title + subtitle + milestone chip, isometric SVG frame (`height: 410px`, radial `#171a22 → #0d0e12` backdrop), and the **Interactive Toolbar** directly beneath the SVG (`[TAG]` + clickable buttons/inputs + live status pill).
  2. **Bottom split grid (`1fr 1fr`, directly under the stage):**
     - Left: **Actual Code** (monospace, line numbers, `.code-line.hl` coral left border highlighting lines matching the *current interactive state*, `white-space: pre-wrap; word-break: break-word`).
     - Right: **Live State Inspector** (SQLite tables, memory slots, queue contents, or call stack — changed rows flash with coral tint and status pill badges).
- **Right rail (`340px`):**
  1. **Step Card:** `STEP X / N` + uppercase category tag, bold headline, 2 short paragraphs explaining concept + *"Try it:"* prompt, coral-tinted `NOTICE` box for the key insight, `← Back` + coral `Next: ... →` buttons.
  2. **Live Concept Inspector Card:** dynamically updates whenever the user clicks a 3D block or fires an action — shows the concrete data (JSON doc, lookup table, row contents, or event log) inside a wrapped `<pre>` or structured body.

Stack to 1 column cleanly at `@media (max-width: 1180px)`.

## Isometric SVG Primitives (Zero Clipping / Zero Misaligned Labels)

Use `viewBox="-40 0 900 575"` with an isometric diamond grid `<pattern id="isoGrid" width="52" height="30">` behind the scene.

### `isoBox(cx, cy, w, d, h, opts)`

Renders a crisp 3-face isometric box with bold `#0c0d10` outlines (`stroke-width: 2`, `stroke-linejoin="round"`):

```js
function isoBox(cx, cy, w, d, h, opts = {}) {
  const cos = 0.866, sin = 0.5;
  const top = [cx, cy];
  const right = [cx + w * cos, cy + w * sin];
  const left = [cx - d * cos, cy + d * sin];
  const bottom = [cx + (w - d) * cos, cy + (w + d) * sin];
  const leftBot = [left[0], left[1] + h];
  const bottomBot = [bottom[0], bottom[1] + h];
  const rightBot = [right[0], right[1] + h];
  // Top face center for topLabel:
  const topMidX = cx + (w - d) * cos * 0.5;
  const topMidY = cy + (w + d) * sin * 0.5;
  // Left face anchor for leftLabel — ALWAYS use translate(lx, ly) skewY(30),
  // NEVER raw skewY() with non-zero x/y attributes (SVG skewY shifts y by x * tan(angle)!):
  const lx = left[0] + 14;
  const ly = left[1] + 8 + h * 0.56;
  // ...
}
```

- **Clickable blocks:** give interactive cubes `class="clickable"` (`cursor: pointer; transition: filter 0.15s`, subtle brightness lift on hover) and `selected: true` highlighting (`stroke: #f06a50; stroke-width: 2.8; filter: drop-shadow(0 0 8px rgba(240,106,80,0.45))`).
- **Ground shadows:** place a soft black `<ellipse fill="rgba(0,0,0,0.48)"/>` under every base slab to anchor depth.

### Auto-Clamped `callout(px, py, tx, ty, label, variant)`

Every callout draws a leader line from pin `(px, py)` (small circle with `#0c0d10` ring) to a rounded pill near `(tx, ty)`. **Always clamp pill coordinates inside the viewBox** so no label can ever clip an edge:

```js
const w = Math.max(76, label.length * 6.9 + 24);
const h = 27;
const rawRx = tx >= px ? tx : tx - w;
const rx = Math.max(-24, Math.min(844 - w, rawRx));
const ry = Math.max(12, Math.min(535, ty - h / 2));
```

### Diagonal Hatch Patterns & Motion Classes

Define reusable `<pattern>` fills rotated `45deg` (`width="9" height="9"`): `coralHatch`, `blueHatch`, `mintHatch`, `amberHatch`, `purpleHatch`, and `ghostHatch` (transparent background + faint coral stripes for crashed/killed RAM slabs).

Standard CSS motion classes:
- `.flow-dash` / `.flow-dash-rev`: animated `stroke-dashoffset` dashed conduits (`0.85s linear infinite`) for live data flow.
- `.drop-in`: `translateY(-22px) → 0` (`0.38s cubic-bezier(.22,1,.36,1)`) when newly committed blocks land on disk.
- `.float-soft`: gentle `4px` hover bob for active engines.
- `.shake-once`: brief impact shake when the user triggers a crash/fault.
- `.row-flash`: coral highlight fade when a row changes in the Live State Inspector.

## Common Pitfalls to Avoid

- **Raw `skewY(28)` on `<text x="..." y="...">`**: shifts `y` downward by `x * tan(28°)` and sends labels crashing into lower slabs. Always use `transform="translate(lx, ly) skewY(30)"` with `x="0" y="0"`.
- **Literal markdown backticks in `.textContent` titles**: keep plain text in titles and reserve `<code>` for `.innerHTML` body/inspector fields.
- **Unwrapped `<pre>` or `.code-line`**: always apply `white-space: pre-wrap; word-break: break-word` so narrow columns never clip code or JSON.
- **Unclickable concept cubes**: if a diagram introduces a term (e.g., `Registry`, `WAL`, `Index`), make that cube clickable so the user can peek inside it immediately.
