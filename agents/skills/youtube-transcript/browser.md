# Transcript through the headless browser

The fallback for when YouTube blocks the script. It uses headless `agent-browser` with the signed-in profile from the `social-research` skill; never `terminal-browser`, which freezes the user's terminal.

```bash
AB="agent-browser --session social --profile $HOME/.agent-browser/profiles/social"
```

## Steps

1. **Open** the watch URL: `$AB open "<url>"`.
2. **Load** the transcript. This waits for the page, pauses the video, leaves theater mode, clicks "Show transcript" and polls until the segments render:

   ```bash
   $AB eval --stdin <<'JS'
   (async () => {
   const sleep = ms => new Promise(r => setTimeout(r, ms));
   await sleep(2500);
   document.querySelector('video')?.pause();
   const flexy = document.querySelector('ytd-watch-flexy');
   if (flexy?.hasAttribute('theater')) { document.querySelector('.ytp-size-button')?.click(); await sleep(1500); }
   document.querySelector('#description-inline-expander #expand, tp-yt-paper-button#expand')?.click();
   await sleep(800);
   const btn = [...document.querySelectorAll('button')].find(b => /show transcript/i.test(b.innerText || b.getAttribute('aria-label') || ''));
   btn?.click();
   let segs = [];
   for (let i = 0; i < 20 && !segs.length; i++) { await sleep(750); segs = [...document.querySelectorAll('ytd-transcript-segment-renderer, transcript-segment-view-model')]; }
   window.__tr = [...new Set(segs.map(s => s.innerText.replace(/\s+/g, ' ').trim()))];
   return JSON.stringify({ button: !!btn, lines: window.__tr.length });
   })()
   JS
   ```

   Done when `lines` is above zero. If it stays zero, run `$AB screenshot /tmp/yt.png` and read it: the video may have no captions, or "Show transcript" may sit under a different label.
3. **Read** the text. `eval` prints a JSON string, so decode it:

   ```bash
   $AB eval "window.__tr.join('\n')" | python3 -c 'import json,sys; print(json.load(sys.stdin))'
   ```

   For a long video, read it in slices (`window.__tr.slice(0, 450)`, then the next range) until every line is read.
4. **Close**: `$AB close`.

## Why this route

Each of these failed on Oct 13, 2026; skip them:

- The caption `baseUrl` from the player response returns an empty body (YouTube now wants a PO token).
- `POST /youtubei/v1/get_transcript` from the page returns 400.
- In theater mode the transcript panel stays `HIDDEN` even after the click.
- `innerHTML` throws on YouTube (TrustedHTML), so build nodes with `textContent`.
- The panel renders every segment twice, so the snippet de-duplicates lines.
