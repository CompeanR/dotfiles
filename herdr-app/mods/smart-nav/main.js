import { View, div } from "gpui-kit";
import { panes, run, hc, exec, home, nextCommand } from "herdr";

// ctrl+h/j/k/l: Vim/Neovim gets the key (it hands back via `herdr-app do pane.go`
// at a split edge); every other pane moves herdr's focus. Mirrors vim-herdr-navigation.
//
// `hc keys` intentionally waits ~3s after any human keystroke before injecting keys.
// For Neovim, nvim/lua/plugins/tmux-navigator.lua listens on
// ~/.cache/herdr-nvim/<HC_TERMINAL_ID>.sock so we send keys over RPC directly (~15ms),
// falling back to `hc keys` for plain vim or sessions without that socket.
const HC_KEYS = { left: "ctrl+h", down: "ctrl+j", up: "ctrl+k", right: "ctrl+l" };
const NVIM_KEYS = { left: "<C-h>", down: "<C-j>", up: "<C-k>", right: "<C-l>" };
const VIM = /^g?(view|l?n?vim?x?)(diff)?$/;
const LOCAL_NVIM_BINS = ["nvim", "/opt/homebrew/bin/nvim", "/usr/local/bin/nvim"];

let resolvedNvim = null;

async function sendViaNvimRpc(terminal, key) {
  const slash = terminal.indexOf("/");
  if (slash !== -1) {
    const machine = terminal.slice(0, slash);
    const tid = terminal.slice(slash + 1);
    const res = await exec(
      "sh",
      ["-c", 'exec nvim --server "$HOME/.cache/herdr-nvim/$1.sock" --remote-send "$2"', "_", tid, key],
      { on: machine, timeout: 2000 },
    ).catch(() => null);
    return res?.code === 0;
  }

  const sock = `${home()}/.cache/herdr-nvim/${terminal}.sock`;
  const args = ["--server", sock, "--remote-send", key];
  const candidates = resolvedNvim ? [resolvedNvim] : LOCAL_NVIM_BINS;
  for (const bin of candidates) {
    try {
      const res = await exec(bin, args, { timeout: 2000 });
      resolvedNvim = bin;
      return res.code === 0;
    } catch {
      // Binary not at this path; try the next candidate.
    }
  }
  return false;
}

async function sendToVim(terminal, dir) {
  if (await sendViaNvimRpc(terminal, NVIM_KEYS[dir])) return;
  await hc(["keys", terminal, HC_KEYS[dir]]);
}

export default class SmartNav extends View {
  init(_props, cx) {
    cx.spawn(async () => {
      for (;;) {
        const dir = await nextCommand();
        if (!HC_KEYS[dir]) continue;
        const pane = panes().find((p) => p.focused);
        const program = pane?.program;
        if (pane?.terminal && (program?.key === "nvim" || VIM.test(program?.name?.toLowerCase() ?? ""))) {
          // Not awaited: held/repeated keys (picker ctrl+j/k) would queue behind each round trip.
          sendToVim(pane.terminal, dir).catch(() => {});
        } else {
          run("pane.go", { direction: dir });
        }
      }
    });
  }

  render() {
    return div();
  }
}
