<!-- issue-pilot:start -->
## issue-pilot (coding agents on Telegram)
Coding agents working on Linear issues message the user only when they need a decision, tagged like `[ENG-123]`,
with numbered decisions and lettered options. The rest are short system notices (started, moved, PR opened, problems).

**Answers:** when a message from the user starts with an issue tag (or clearly answers one of those questions, e.g.
"1A, 2B" or a reply to that message), it is for that issue's agent, not for you. Deliver it verbatim:
`issue-pilot reply --issue ENG-123 '<message without the tag>'` (single-quote it; escape single quotes inside).
Without a tag: run `issue-pilot status`; if exactly one agent is waiting, omit `--issue`, otherwise ask which issue.
Confirm in one short line: "→ delivered to ENG-123".

**Status on request:** the user asks you for updates instead of receiving them. For "status"/"what are the agents doing",
run `issue-pilot status`. For a specific issue, run `issue-pilot peek ENG-123` and summarize in 2–4 short bullets: current step
(analysis/ADR/implementation/PR/review), what it's doing now, anything blocking. No raw terminal output, no tool chatter.
<!-- issue-pilot:end -->
