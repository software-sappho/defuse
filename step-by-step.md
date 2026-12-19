# Defuse — Audit-Day Runbook

## Before the auditor arrives
1. VirtualBox open, `Defuse-Win10` at snapshot `07-deadline-net`
2. Script ISO ready: `~/cybersecurity/defuse/lab/defuse-script.iso`
3. Repo open: `README.md` + `defuse.ps1` visible

## The live demo
1. Start the VM (from `07-deadline-net`)
2. **Before-photo (do this BEFORE infecting):** open Autoruns (`C:\Tools\Autoruns64.exe`) → wait for "Ready" → File → Save → `C:\Lab\before.arn`
3. **Infect:** open `C:\Lab` → unzip the sample → double-click `mal-track.exe`
4. **Show it's running:** Process Explorer (`C:\Tools\procexp64.exe`), filter `mal` → `maltrack.exe`
   - point out: fake "Microsoft / Remote Service Application", running from Documents
5. **Show persistence (the before/after compare):** reopen Autoruns → File → Compare → pick `before.arn` → the new entry shows up **green**: `Mal-Track` in `HKCU\...\Run`
   - that's how you *prove* it's new, not something that was always there
6. **Insert script:** VM menu → Devices → Optical Drives → `defuse-script.iso`
7. **Run it:** search `powershell` → Run as administrator →
   `powershell -ExecutionPolicy Bypass -File D:\defuse.ps1`
8. **Show output:** 4 green steps + `Attacker C2 address: 127.0.0.1:1010`
9. **Prove it's gone:** reboot →
   - Task Manager: no `maltrack.exe` (Processes + Startup tab)
   - regedit: all 4 keys clean — HKCU\Run, HKCU\RunOnce, HKLM\Run, HKLM\RunOnce
10. **Reset:** power off → restore `07-deadline-net`

## If the script ISO is missing (rebuild it)
```
mkdir -p /tmp/script-cd
cp ~/cybersecurity/defuse/defuse.ps1 /tmp/script-cd/
genisoimage -o ~/cybersecurity/defuse/lab/defuse-script.iso -J -R /tmp/script-cd
```

## The talking part (role-play)
The 5 questions + model answers are in `Defuse audit prep.md`:
1. How did you analyse it?
2. What does your program do + in what order?
3. What damage outside a lab?
4. How to prevent it?
5. Ethical considerations?

## Quick reminders
- Key facts: process `maltrack.exe`; dropped file `C:\Users\<user>\Documents\maltrack`; persistence = registry **Run key** `Mal-Track`; C2 `127.0.0.1:1010`.
- Order of removal: **kill → remove Run key → delete files → show IP.**
- Startup *folder* ≠ registry *Run key*. This malware used the Run key.

**ADVICE screenshots folder as well**
**ALSO RUN ALL FILTERS ON PROCMON TO FIND THE IP**