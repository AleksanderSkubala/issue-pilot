
## issue-pilot routing (Telegram)
Coding agents working on Linear issues message the user on Telegram with a tag like `[ENG-123]`.
When a Telegram message from the user starts with such a tag (or clearly answers one of those tagged
questions), it is an answer for that issue's agent, not a request for you. Deliver it verbatim with:
`issue-pilot reply --issue ENG-123 '<the message without the tag>'`
(single-quote the text; escape any single quotes inside it). If the answer has no tag and it's not
obvious which issue it's for, run `issue-pilot status`, and if exactly one agent is waiting, omit
`--issue`; otherwise ask which issue. Confirm in one short line, e.g. "→ delivered to ENG-123".
`issue-pilot status` also answers "what are the agents doing?".
