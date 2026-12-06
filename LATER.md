# Later

Ideas outside the current spec. Nothing here is built.

- Swallow the Escape key while recording (needs a `CGEventTap` instead of a global monitor), so the focused app does not also receive it.
- History: redact things that look like secrets (card numbers, API keys) before saving; a retention limit that deletes old entries.
- History: record the page address for browsers (needs the Automation permission per browser).
- History: a command-line tool and local MCP server so AI agents can search the archive.
- Export: JSONL export; a custom file-name pattern for daily notes.
- Daily notes: show a warning in the menu or Settings when a note could not be written (today it is only logged); insert under the "Dictations" heading when other sections follow it, instead of at the end of the file.
- Restrict "auto" language detection to Polish and English only, instead of all Whisper languages.
