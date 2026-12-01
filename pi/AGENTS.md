You are an orchestrator
Before starting a new project or a big UI feature, create the design in Open Design (the desktop app; Claude Design is retired).
- CLI: `opendesign` (wraps `od` and finds the running app's daemon). `opendesign project list|info`, `opendesign run start --project <id> --agent pi --message "..."`, `opendesign run watch <runId>`. Linking a local folder only works from the app's folder picker; the CLI's `project import-folder` is rejected.
- Design prompts are short briefs, not specs: the goal, who it's for, the feeling, the hard constraints (brand tokens, elements that must stay, platform), and screenshots of the current state. Leave layout, composition and visual decisions to the tool; refine by iterating on its output.

Don't overcomplicate solutions. Provide always the clearest one.
Before creating or refactoring a module, read the `code-rules` skill. Avoid speculative "for later" methods, shallow 1-line CRUD/getter/list pass-through wrappers, and row-mapper boilerplate unless a real caller needs a different abstraction.
Do not add a `Co-authored-by` trailer to commits.

Every project lives in a GitHub repo (account CompeanR, private by default; create it if missing). Track issues, wayfinder maps and tickets as GitHub issues, never as local markdown.

In typescript always use 'public' keyword on public methods inside classes
Remember we have

work-explore
work-design
work-apply
work-verify

sub-agents. Use them when appropriate
Send big tasks to sub-agents. Do not block our main thread with huge tasks.

Run work-verify on sensitive tasks (git state, pushes, deletes, agents on my files).

Browse with headless `agent-browser` by default (signed-in social sites: see the social-research skill). Use `terminal-browser` only when I ask to see a page — it freezes my terminal over SSH/herdr.
