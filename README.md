<p align="center"><img src="docs/cover.svg" alt="Zoom Account Guard" width="760"></p>

# Zoom Account Guard

**Two jobs, two Zoom accounts, and one Zoom app that always opens with whichever account you used last.** If you're overemployed (or a freelancer with several clients) and you join meetings from Google Calendar, Slack, or email, sooner or later you'll join one job's call signed in as the other job's account.

Zoom Account Guard sits between the meeting link and Zoom. Each time you click a Zoom link it:

1. Works out which job the meeting belongs to, using the link's domain or a list of meeting IDs it has learned.
2. Shows a large colored screen, such as **"This meeting belongs to JOB B — make sure Zoom is signed in as you@job-b.com"**.
3. Opens the meeting only after you click **Join**.

When a meeting is new to it, the guard asks **"Which account is this meeting for?"** and can remember your answer for next time, so it gets smarter as you use it.

> Windows only, for the current user. No admin rights, no internet access and no telemetry. It's a few PowerShell files plus two registry keys under `HKCU`.

## Install

```powershell
git clone https://github.com/VitorAsse/zoom-account-guard
cd zoom-account-guard
powershell -ExecutionPolicy Bypass -File .\install.ps1            # English UI
powershell -ExecutionPolicy Bypass -File .\install.ps1 -Language pt  # Portuguese UI
```

Next, edit `%APPDATA%\zoom-account-guard\config.json`:

```json
{
  "language": "en",
  "accounts": [
    { "name": "Job A", "email": "me@company-a.com", "color": "#2D8CFF",
      "domains": ["company-a.zoom.us"], "meetingIds": [] },
    { "name": "Job B", "email": "me@company-b.com", "color": "#F26B3A",
      "domains": [], "meetingIds": ["81234567890"] }
  ],
  "nextHandler": "\"C:\\Users\\you\\AppData\\Roaming\\Zoom\\bin\\Zoom.exe\" --url=\"%1\""
}
```

- **domains**: Some companies use vanity Zoom URLs (`acme.zoom.us`). Where they do, a single domain covers every meeting from that company.
- **meetingIds**: These cover recurring meetings on plain `zoom.us` links. You rarely need to type them, because the "Remember this meeting" box fills them in for you.
- **nextHandler**: The program that used to open Zoom links. The installer fills this in. If a recorder such as Fathom was registered as the handler, it keeps working.

## Uninstall

```powershell
powershell -ExecutionPolicy Bypass -File .\uninstall.ps1
```

## FAQ

**Does it switch the Zoom account for me?**
Not yet. Zoom has no supported way for another program to switch the signed-in account, so for now the guard makes sure you look before you join. To switch, use Zoom's profile menu → *Switch account*. If you stay signed in to both accounts there, switching takes one click. Automatic switching is on the roadmap.

**The guard stopped showing up.**
Zoom, or a tool such as Fathom, re-registered itself during an update. Run `install.ps1` again. Your config is kept.

**Where are the logs?**
In `%APPDATA%\zoom-account-guard\guard.log`. The log records only the meeting host and ID, never passwords.

## License

MIT. Not affiliated with Zoom Video Communications.
