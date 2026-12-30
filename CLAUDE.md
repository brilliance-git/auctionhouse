# Instructions for Claude

Read `README.md` first. It has three parts:
1. **Price checking from any chat.** Run `scripts/item_report.py "<item>"` (in cloud
   sessions, prefix the command with `WOW_API_KEY=proxy-injected`). Answer with the verdict
   (vendor, or list at about X) and a small table, following the rules of thumb in that section.
   **Horde AH only:** never check the neutral house (`/v1/neutral/...`).
   The API changed on 2026-11-23; if anything looks off, compare with `/openapi.json`.
2. **Gold farming.** The plan, the character level and the docs. Read them; don't redo the
   research. Add measured runs to `docs/farm-log.md`.
3. **General.** API reference, data quirks, security and conventions.

**The game is WoW: Forever, never WoW Classic.** Don't assume Classic mechanics, tables or numbers
(disenchanting, AH deposits, drop rates, durations). Use Forever sources: Wowhead's Forever
pages, the API, or the user's in-game screenshots. If a number isn't confirmed for Forever, say so
and ask the user to check it in game or on Wowhead before building on it.

**Always express value as gold per hour (g/h).** Farms, crafting, shuffles and flips are all
compared in g/h of the player's time; see Conventions in the README.

**After every KiwiFarm addon update is merged to main,** send the install to the user's "Addon
Installer" session (it runs on their PC; find it with `list_sessions`) with `send_message`: the repo,
the merge commit, `addon/KiwiFarm`, the new `## Version`, what changed, and "leave SavedVariables
untouched". Then tell the user to /reload.
Threads in the Gold Farming project can't message that session. They install it themselves: request
access to the `Interface/AddOns/KiwiFarm` folder on the user's PC, copy every file of `addon/KiwiFarm`
at the merge commit there, read them back to check, and never touch `WTF` (SavedVariables).

Never commit or print the API key. Commit as `Claude <noreply@anthropic.com>`, SSH-signed, so GitHub
shows the commit as Verified. Keep personal email addresses and names out of commits and docs.
