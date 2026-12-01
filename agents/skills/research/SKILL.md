---
name: research
description: Investigate a question against high-trust primary sources and capture the findings as a cited Markdown file. Use when the user wants a topic researched, docs, API, tool or pricing facts gathered, options compared, or reading legwork delegated to a background agent.
---

Research runs in a **background agent** with a fresh context, so the main session keeps working while it reads.

## 1. Brief

Write a self-contained brief; the agent knows nothing of this conversation. It holds:

- **Question and why**: the decision the findings feed, and the user's level (a beginner needs the vocabulary explained).
- **Sub-questions**: split the question into the distinct things to answer. Each one gets its own section in the output.
- **Known claims to check**: anything already said in the conversation, so the agent confirms or corrects it instead of repeating it.
- **Output path and shape** (step 3).

Complete when every sub-question is written down and the brief reads correctly with no conversation history.

## 2. Investigate

The agent's rules:

- **Primary sources first**: official docs, release notes, source code, READMEs, specs, pricing and license pages. Follow every claim back to the source that owns it.
- **Practitioners second**: GitHub issues, forums, Reddit, YouTube talks (see the `social-research` skill when blocked). They show real failure modes the docs omit. Label them as experience, not fact.
- **Secondary write-ups last**, labeled as such, and never the only source for a claim.
- **Search wide**: two to four query angles per sub-question; read the pages, not just the snippets.
- **Date anything fast-moving** (versions, prices, model rankings, AI tools) with the version or the date it was checked.
- **Conflicts stay visible**: when sources disagree, show both and say which is more trustworthy and why.

Complete when every sub-question is answered or marked unresolved with what was tried, and every claim carries a URL.

## 3. Write

One Markdown file:

1. **TL;DR**: the answer to the question in a few lines.
2. **Recommendation** for the decision named in the brief.
3. **Findings**, one section per sub-question, each claim cited inline.
4. **Open questions and risks**: unresolved items, uncertain or fast-changing facts.
5. **Sources**: URL, type (primary / practitioner / secondary), date checked.

Save it where the repo keeps such notes. With no convention, use `docs/research/<topic>.md`; outside a repo, pick a sensible place and say where.

A read-only agent (pi's `work-explore`) cannot write files: have it return the full document and write it from the main session.

## 4. Report

Tell the user the file path and a short summary: the TL;DR, the recommendation, and anything that corrected earlier claims. Don't paste the whole document.

For a large question that needs claims independently verified, the registered `research` workflow fans out and cross-checks; use it only when the user opts into workflows.
