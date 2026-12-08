<p align="center"><img src="docs/cover.svg" alt="Zoom Account Guard" width="760"></p>

# Zoom Account Guard

**Two jobs, two Zoom accounts, and one Zoom app that always opens with whichever account you used last.** If you're overemployed (or a freelancer with several clients) and you join meetings from Google Calendar, Slack, or email, sooner or later you'll join one job's call signed in as the other job's account.

Zoom Account Guard sits between the meeting link and Zoom. Each time you click a Zoom link it:

1. Works out which job the meeting belongs to **from where you clicked the link**: the Chrome profile window (its profile button, e.g. "You (Job A)"), the Slack workspace, or any other app. A link clicked in Slack opens in whichever Chrome profile you used last, so a small focus watcher keeps the last windows you had in front and the guard looks at the one you were in *before* the browser jumped forward. No calendars, no accounts to connect. A meeting you assigned by hand always wins; if the source says nothing (a personal profile, WhatsApp...), it asks once.
2. **Switches the Zoom app to that job's account automatically** (Zoom's own *Switch account* menu, driven with Windows' built-in OCR). If the account is already active, it does nothing.
3. Sends the link to **that job's Fathom** when you run one Fathom profile per job.
4. If the switch can't happen (you're in another meeting, Zoom changed its menu), it falls back to a large colored screen: **"This meeting belongs to JOB B — make sure Zoom is signed in as you@job-b.com"**, and joins only after you click **Join**.

When a meeting is new to it, the guard asks **"Which account is this meeting for?"** and can remember your answer for next time, so it gets smarter as you use it.

> Windows only, for the current user. No admin rights and no telemetry. It's a few PowerShell files, the protocol keys under `HKCU` and one sign-in entry for the focus watcher (about 80 MB of RAM; it only writes window titles to a local file that keeps the last 60).

## Install

```powershell
git clone https://github.com/VitorAsse/zoom-account-guard
cd zoom-account-guard
powershell -ExecutionPolicy Bypass -File .\install.ps1            # English UI
powershell -ExecutionPolicy Bypass -File .\install.ps1 -Language pt  # Portuguese UI
# add -HandleFathom to also route fathom:// links (asks which job's Fathom to use)
```

Next, edit `%APPDATA%\zoom-account-guard\config.json`:

```json
{
  "language": "en",
  "accounts": [
    { "name": "Job A", "email": "me@company-a.com", "color": "#2D8CFF",
      "sources": ["chrome-profile:Job A", "slack:Company A"],
      "domains": [], "meetingIds": [] },
    { "name": "Job B", "email": "me@company-b.com", "color": "#F26B3A",
      "domains": [], "meetingIds": ["81234567890"],
      "fathomUserDataDir": "%LOCALAPPDATA%\\FathomProfiles\\job-b" }
  ],
  "autoSwitch": true,
  "nextHandler": "\"C:\\Users\\you\\AppData\\Roaming\\Zoom\\bin\\Zoom.exe\" --url=\"%1\""
}
```

- **sources**: where each job lives on your PC. `chrome-profile:<profile name>` (the name in parentheses on Chrome's profile button), `slack:<workspace name>` (as shown in Slack's window title), or `<process>:<text in the window title>` / `<process>` for any other app (e.g. `fastmail`, `outlook:Company`).
- **Calendars (optional)**: create `%APPDATA%\zoom-account-guard\calendars.json` with one private iCal URL per account name: `{ "Job A": "https://calendar.google.com/calendar/ical/.../private-.../basic.ics" }`. In Google Calendar: *Settings → (your calendar) → Integrate calendar → Secret address in iCal format*. These URLs are secrets, which is why they live outside `config.json`. The guard looks up the meeting ID in each feed when you click, and falls back to the last downloaded copy if you're offline.
- **domains**: Only for domains that belong to a single job. A domain usually identifies who *created* the meeting (an agency, a client), not which job you're attending for, so calendars are more reliable. Some companies use vanity Zoom URLs (`acme.zoom.us`). Where they do, a single domain covers every meeting from that company.
- **meetingIds**: These cover recurring meetings on plain `zoom.us` links. You rarely need to type them, because the "Remember this meeting" box fills them in for you.
- **email**: the Zoom account to switch to. Both accounts must be signed in under Zoom's profile menu → *Switch account* (use *Add account* once).
- **autoSwitch**: `false` turns automatic switching off and always shows the reminder screen instead.
- **fathomUserDataDir** (optional): one Fathom per job. Fathom is an Electron app, so `Fathom.exe --user-data-dir="<folder>"` runs a second, independent Fathom signed in to another account. Each Zoom link is handed to the Fathom of the job it belongs to, so the right notetaker records the call. Leave it empty if you use a single Fathom.
- **nextHandler**: The program that used to open Zoom links. The installer fills this in. If a recorder such as Fathom was registered as the handler, it keeps working.

## Uninstall

```powershell
powershell -ExecutionPolicy Bypass -File .\uninstall.ps1
```

## FAQ

**How does the automatic switch work?**
Zoom has no API for switching accounts, so the guard opens Zoom's profile menu, reads it with the OCR built into Windows, and clicks *Switch account* and then your e-mail. It takes 3–8 seconds and never switches while you're in a meeting. If your Zoom window is laid out differently, adjust `-AvatarOffsetRight`/`-AvatarOffsetTop` in `switch-zoom-account.ps1`. You can test it on its own:
`powershell -File %LOCALAPPDATA%\zoom-account-guard\switch-zoom-account.ps1 -Email you@job-b.com`

**What about Google Meet?**
Meet runs in the browser, so use one Chrome profile per job. If you start Fathom recordings from `fathom://` links, install with `-HandleFathom` and the guard asks which job's Fathom should take them.

**The guard stopped showing up.**
Zoom, or a tool such as Fathom, re-registered itself during an update. Run `install.ps1` again. Your config is kept.

**Where are the logs?**
In `%APPDATA%\zoom-account-guard\guard.log`. The log records only the meeting host and ID, never passwords.

## License

MIT. Not affiliated with Zoom Video Communications.
