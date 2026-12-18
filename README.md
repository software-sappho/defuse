# Defuse — Fynloski (DarkComet) Analysis & Removal

Zone01 Athens · Cybersecurity · Malware analysis project

This project analyses the **Fynloski / DarkComet** sample provided by Zone01 inside an isolated Windows virtual machine, and provides a PowerShell program, `defuse.ps1`, that removes it and displays the attacker's IP address.

---

## Contents

1. [Summary of findings](#1-summary-of-findings)
2. [Program explanation](#2-program-explanation)
3. [How to run](#3-how-to-run)
4. [Walkthrough: analysis and removal](#4-walkthrough-analysis-and-removal)
5. [Remediation: preventing similar infections](#5-remediation-preventing-similar-infections)
6. [Malware mitigation report email](#6-malware-mitigation-report-email)
7. [Ethical hacking report](#7-ethical-hacking-report)
8. [Challenges and how I solved them](#8-challenges-and-how-i-solved-them)

---

## 1. Summary of findings

**Fynloski** is Microsoft's name for **DarkComet**, a **Remote Access Trojan (RAT)**: a program that hides on a victim's computer and lets an attacker control it remotely through a **command-and-control (C2)** server.

| Indicator | Value |
|---|---|
| Malware family | Fynloski / DarkComet RAT (Microsoft Defender: `Backdoor:Win32/Fynloski.A`) |
| Sample archive SHA256 | `56dc8f5a9da57e9cdf09fa066ce6ddfc999129b2ba4356ffb3ee45689481c1c6` |
| Installer | `mal-track.exe` (runs for about 1 second, then exits) |
| Running process | `maltrack.exe`, disguised as "Remote Service Application" / "Microsoft Corp." (signature not verified) |
| Dropped file | `C:\Users\<user>\Documents\maltrack\maltrack.exe` |
| Persistence | Registry `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`, value **`Mal-Track`** |
| C2 (attacker) | **`127.0.0.1`**, port **1010** |

---

## 2. Program explanation

`defuse.ps1` is a **PowerShell** script (`.ps1` is the PowerShell script extension). PowerShell is built into every Windows installation, so nothing needs to be installed to run it.

The program runs **four steps, in this order**:

| Step | Function | What it does |
|---|---|---|
| 0 | `Test-IsAdmin` | Stops immediately if not run as Administrator. The machine-wide (HKLM) registry keys can only be changed by an admin, and stopping early avoids a half-cleaned system. |
| 1 | `Stop-MalwareProcess` | Finds any running `maltrack` / `mal-track` process and kills it, then waits 0.5 s so Windows releases the lock on the file. |
| 2 | `Remove-Persistence` | Checks the four startup keys the audit verifies (HKCU and HKLM, `Run` and `RunOnce`). Deletes any entry named `Mal-Track` **or** whose command contains `maltrack`, so a renamed entry is still caught. Legitimate entries (e.g. OneDrive) are left alone. |
| 3 | `Remove-MalwareFiles` | Deletes the `Documents\maltrack` folder and the copy inside it, then checks that it is really gone. |
| 4 | `Show-AttackerIP` | Displays the attacker's C2 address: **`127.0.0.1:1010`**. |

**Why this order matters:**
- The process must be killed **first**. While a program is running, Windows marks its `.exe` file as **in use** (locked), just as you can't delete a Word document while it's open in Word. Trying to delete `maltrack.exe` while it runs fails with a "file is in use" error. A live RAT could also write its persistence back.
- After killing it, the script **waits 0.5 seconds** so Windows fully releases the lock before the file is deleted in step 3.
- Persistence is removed **before** the files, so even if the file deletion failed, the malware would no longer start at the next login.

**About the IP address:** DarkComet stores its settings (including the C2 address) **encrypted** inside the executable, so the address does not appear as plain text in the file or in memory. It was found by **dynamic analysis**: watching the malware's connection attempts with Process Monitor (see section 4.7). The program displays this address together with its source.

**Error handling:** the four steps run inside a `try / catch` block. If any step fails (e.g. a file is locked), the error is printed in red and the script exits with an error code, instead of failing silently.

**Example output** (infected VM, 18 Dec 2026):

```
=== Defuse: Fynloski / DarkComet removal ===

[*] Step 1: killing the malware process
    [+] killing maltrack.exe (PID 2900)

[*] Step 2: removing persistence (Run / RunOnce keys)
    [+] removed 'Mal-Track' -> C:\Users\user\Documents\maltrack\maltrack.exe
    [+]    from HKCU:\Software\Microsoft\Windows\CurrentVersion\Run
    [-] HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce is clean
    [-] HKLM:\Software\Microsoft\Windows\CurrentVersion\Run is clean
    [-] HKLM:\Software\Microsoft\Windows\CurrentVersion\RunOnce is clean

[*] Step 3: deleting the malware files
    [+] deleted C:\Users\user\Documents\maltrack

[*] Step 4: attacker information
    Attacker C2 address: 127.0.0.1:1010
    [-] source: Procmon > Tools > Network Summary (4 connect attempts to 127.0.0.1:1010)

=== Done. Reboot and check Task Manager + regedit to confirm. ===
```

---

## 3. How to run

### 3.1 Verify the sample (optional)

A **SHA256 hash** is a fingerprint of a file's contents: the same file always gives the same 64-character code, and changing even one byte gives a completely different one. Moving or renaming the file does not change it. To confirm you are testing the exact sample this project analysed, compare its hash with:

`56dc8f5a9da57e9cdf09fa066ce6ddfc999129b2ba4356ffb3ee45689481c1c6`

- **Linux:**
  ```bash
  sha256sum Fynloski_ON_VM_ONLY.zip
  ```
- **Windows (PowerShell):**
  ```powershell
  Get-FileHash .\Fynloski_ON_VM_ONLY.zip -Algorithm SHA256
  ```

(Windows prints the hash in capital letters; that is the same value.)

### 3.2 Run the removal program

Inside the infected Windows VM:

1. Copy `defuse.ps1` into the VM (I used a read-only ISO, see section 4.3).
2. Open PowerShell **as Administrator**: search `powershell` → right-click **Windows PowerShell** → **Run as administrator**.
3. Run:
   ```powershell
   powershell -ExecutionPolicy Bypass -File D:\defuse.ps1
   ```
   (Replace `D:\` with wherever the script is. `-ExecutionPolicy Bypass` allows this one script to run without changing the system's script policy.)
4. Reboot and verify:
   - Task Manager → no `maltrack.exe`; Startup tab → no Mal-Track entry
   - `regedit` → the four Run / RunOnce keys contain no `Mal-Track` entry
   - `C:\Users\<user>\Documents\maltrack` no longer exists

---

## 4. Walkthrough: analysis and removal

### 4.1 Building an isolated lab

- **Host:** Pop!_OS (Linux). **Hypervisor:** Oracle VirtualBox. **Guest:** Windows 10 22H2 Pro (8 GB RAM, 4 CPUs, 60 GB disk), installed offline with a local account.
- **Analysis tools** (downloaded *before* the sample was brought in, then the network was disconnected):
  - **Sysinternals Suite**: Process Explorer, Process Monitor, Autoruns, TCPView
  - **7-Zip**
- **Snapshots** were taken at every stage so the VM could be reset to a clean state after each run.

### 4.2 Closing every path between the VM and the host

| Path | Setting |
|---|---|
| Network | Adapter disabled. Later: VirtualBox **Internal Network** with no other machines on it (see 4.7) |
| Shared clipboard | Disabled |
| Drag-and-drop | Disabled |
| Shared folders | None |
| USB | No USB devices passed to the VM |
| VirtualBox Remote Desktop server | Disabled (VirtualBox default, checked on the VM's Details page) |

**Proof of isolation** (inside the VM): `ipconfig` showed no network adapter, and `ping 8.8.8.8` returned 100% loss.

### 4.3 Getting the sample in safely

- The sample was downloaded on the Linux host and **never extracted there**. It is a Windows executable and cannot run on Linux.
- Its SHA256 was recorded (see section 1) so the exact sample can be identified.
- It was packed into a **read-only ISO image** (`genisoimage`) and attached to the VM's CD drive. An ISO is one-way: the VM can read it, but nothing can be written back to the host through it.
- Inside the VM, the zip was copied to `C:\Lab`, and the ISO was then **removed** from the VM.
- The same method was used later to bring `defuse.ps1` into the VM.

### 4.4 Disabling Windows Defender

The audit requires adding the sample to antivirus exceptions. In practice this was not enough:

1. **First attempt:** turned off real-time, cloud-delivered and automatic sample submission protection, and added an exclusion for `C:\Lab`. On the first run, Defender **still caught the malware**: real-time protection switches itself back on, and the malware copies itself **outside** the excluded folder.
2. **Useful side effect:** Defender's Protection history gave the first clues: the name `Backdoor:Win32/Fynloski.A`, the dropped file in `Documents\maltrack`, and the `Mal-Track` Run key.
3. **Final fix:** turned off Tamper Protection, then disabled Defender through **Group Policy** (`gpedit.msc` → Microsoft Defender Antivirus → *Turn off Microsoft Defender Antivirus* → Enabled). After a restart, `sc query WinDefend` showed the service **STOPPED**.

### 4.5 Running the sample and finding the process

- Before running it, I saved an **Autoruns** snapshot of everything that starts automatically (`before.arn`), and started **Process Monitor** with a filter on process names containing `mal`.
- The zip had no password and contained `mal-track\mal-track.exe` (659 KB).
- Running it showed **no window at all**. A RAT is designed to be invisible.
- **Process Explorer** (filtered on `mal`) showed a new process **`maltrack.exe`**, describing itself as *"Remote Service Application"* by *"Microsoft Corp."* with a OneDrive-like icon. The signature was **not verified**, and a genuine Microsoft program would not run from a user's Documents folder. This is the "Trojan" disguise.
- Process Monitor showed the installer's behaviour: `mal-track.exe` started, ran for about **one second**, and exited:

```
mal-track.exe (installer)
   ├─ copies itself  →  Documents\maltrack\maltrack.exe
   ├─ writes Run key "Mal-Track" = that copy
   ├─ starts the copy (maltrack.exe keeps running)
   └─ exits
```

### 4.6 Finding the persistence

- **Autoruns → Compare** with `before.arn` showed exactly **one new entry**:
  `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` → **`Mal-Track`** → `C:\Users\user\Documents\maltrack\maltrack.exe`
- No startup-folder, service or scheduled-task entries were added.
- **Reboot test:** I killed `maltrack.exe` and restarted the VM. After login it was running again, as a **child of `explorer.exe`** in Process Explorer's tree, with a **new PID** (6288 → 6252). Windows had started it from the Run key. This proves that killing the process alone is not enough: the persistence must also be removed.

### 4.7 Finding the attacker's IP

1. **With no network adapter**, the malware made no visible connection attempts at all, because Windows had no route to send anything.
2. **Process Explorer → Strings** (Image and Memory): no readable C2 configuration. The only `127.0.0.1` in the file was inside `ping 127.0.0.1 -n 4 > NUL &&`, a standard DarkComet "wait a few seconds" trick, **not** the C2 address. Strings such as `GetDrives`, `RunPrompt`, `GETMONITORS` and `CloseServer` correspond to DarkComet's remote commands. Conclusion: the configuration is **encrypted**.
3. **Dead-end network:** I attached the VM to a VirtualBox **Internal Network** (`defuse-deadline`) with no other machines on it, and gave Windows a static IP `10.10.10.2/24` with a non-existent gateway and DNS `10.10.10.1`. This lets Windows *attempt* connections without reaching anything (`ping 8.8.8.8` still failed).
4. Re-ran the sample with Process Monitor recording, then opened **Tools → Network Summary**. It showed **4 connection attempts** to `DESKTOP-…:1010`. After turning off name resolution (Ctrl+N), the address was **`127.0.0.1:1010`**.
5. TCPView did not show these attempts: a connection to a closed port on the same machine is refused instantly.

**127.0.0.1** is the *loopback* address, meaning "this computer". This training sample was built to call only the machine it runs on, so it can never reach a real attacker.

### 4.8 Removal and verification

- Ran `defuse.ps1` as Administrator on the infected VM: all four steps succeeded (see the example output in section 2).
- Verified after the run: `Mal-Track` gone from `HKCU\...\Run` (only OneDrive remained), the `Documents\maltrack` folder deleted, and no `maltrack.exe` process after reboot.
- Finally, restored the VM to its clean snapshot.

---

## 5. Remediation: preventing similar infections

| Measure | Why it helps against this malware |
|---|---|
| **Keep antivirus on, with real-time and tamper protection** | Defender detected this sample immediately (`Backdoor:Win32/Fynloski.A`). It only ran because we disabled it on purpose. |
| **Don't run unknown executables / attachments** | The infection needs the victim to run `mal-track.exe` once. |
| **Show file extensions** in Windows Explorer | Malware often hides `.exe` behind a fake name like `invoice.pdf.exe`. |
| **Standard (non-admin) user accounts** | Limits what a RAT can change; machine-wide persistence (HKLM) needs admin rights. |
| **Application allow-listing** (AppLocker / Windows Defender Application Control) | Blocks executables from running in user folders like `Documents` or `AppData`, where this malware installs itself. |
| **Monitor startup locations** | Regularly check Run / RunOnce keys (e.g. with Autoruns); a new unsigned entry pointing into a user folder is a red flag. |
| **Outbound firewall rules / network monitoring** | A RAT has to call its C2. Blocking unknown outbound connections or alerting on unusual ports (like 1010) cuts the attacker off. |
| **Keep Windows and software updated** | Reduces other ways malware gets in. |
| **User awareness training** | Most RATs arrive through phishing emails or fake downloads. |

---

## 6. Malware mitigation report email

> **To:** security@zone01athens.com
> **Subject:** Malware Analysis Report: Mitigation of Fynloski (DarkComet RAT)
>
> Dear Security Team,
>
> I am writing to report the successful analysis and mitigation of **Fynloski (DarkComet RAT)**, identified during an educational malware analysis exercise in an isolated Windows 10 virtual machine. Below are the details.
>
> **Summary:**
> The sample (`mal-track.exe`) is a Remote Access Trojan. When run, it silently copies itself to `C:\Users\<user>\Documents\maltrack\maltrack.exe`, starts that copy, and exits. The running process `maltrack.exe` disguises itself as a Microsoft "Remote Service Application". For persistence, it adds the value `Mal-Track` to `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`, so it restarts at every login. It repeatedly attempts to connect to its command-and-control server. If it reached a real C2, an attacker could remotely control the machine: access files, log keystrokes, capture the screen and webcam, and run commands.
>
> **Proof of Mitigation:**
> My removal program (`defuse.ps1`) was run as Administrator on the infected machine and:
> - terminated the `maltrack.exe` process (PID 2900);
> - removed the `Mal-Track` entry from `HKCU\...\Run`, and confirmed that HKCU RunOnce, HKLM Run and HKLM RunOnce contain no malicious entries;
> - deleted the `Documents\maltrack` folder and the malware copy inside it.
>
> After a reboot, the process did not reappear, the Run key no longer contained the entry, and the folder was gone.
>
> **Attacker Information:**
> The malware communicated with the following IP address: **`127.0.0.1`** (port **1010**), observed as four connection attempts in Process Monitor. Sample archive SHA256: `56dc8f5a9da57e9cdf09fa066ce6ddfc999129b2ba4356ffb3ee45689481c1c6`.
>
> Please feel free to reach out for further clarification or additional details.
>
> Best regards,
> Andy
> Zone01 Athens

---

## 7. Ethical hacking report

### 7.1 The importance of a controlled environment

Malware analysis means deliberately running malicious code, so the environment must make sure it can do no harm outside the test:

- **Virtual machine:** the malware runs on a separate, virtual Windows system. Damage stays inside the VM.
- **Snapshots:** the VM can be reset to a known clean state after every run, so no infection is carried forward and every test is repeatable.
- **Network isolation:** no internet access. Even when a network was needed to observe connection attempts, it was an internal network that leads nowhere. The malware could never reach a real C2 or other machines.
- **No shared channels:** clipboard, drag-and-drop, shared folders and USB passthrough were all disabled, so nothing could cross from the VM to the host.
- **One-way transfers:** files entered the VM only through read-only ISO images, and nothing was ever copied back out.
- **Sample handling:** the sample was never extracted on the host, and it is not included in this repository.

### 7.2 Legal and ethical boundaries

- **Authorisation:** the sample was provided by Zone01 for this exercise, and it was run only on a machine I own and control. Running malware on, or against, systems without the owner's permission is illegal (in Greece and the EU, under computer misuse and cybercrime laws).
- **Purpose:** analysis was done only to understand the malware and to build a **removal** tool. The sample was not modified, reused, improved or deployed.
- **No distribution:** the sample is not shared or uploaded anywhere, including this repository, and automatic sample submission was turned off.
- **Responsible disclosure:** findings are reported as indicators of compromise (hashes, file paths, registry keys, network addresses), so defenders can detect the malware without needing the sample itself.
- **Privacy:** a real RAT can capture personal data (keystrokes, files, webcam). In a real investigation, any such data must be handled confidentially and only as needed.

### 7.3 Risks of running malware outside an isolated environment

If this sample were run on a normal computer:

- **Full remote control:** with a reachable C2, an attacker could access files, log keystrokes (including passwords), take screenshots, use the webcam and microphone, and run commands.
- **Persistence:** it restarts at every login through the Run key, so the infection survives reboots until it is removed properly.
- **Data theft and financial loss:** stolen credentials can lead to account takeover, fraud and identity theft.
- **Spread:** on a shared network, an attacker could use the infected machine to attack other devices.
- **Legal and professional consequences:** infecting systems you don't own, even by accident, can have legal consequences and damage trust.
- **Hard to detect:** the process disguises itself as a Microsoft program, so a normal user would not notice it in Task Manager.

---

## 8. Challenges and how I solved them

| Challenge | Solution |
|---|---|
| The Windows 10 ISO link returned 404 | The URL needed a language part (`/en-us/`). |
| The `\` key typed `#` inside the VM | The VM had a UK keyboard layout; switched to US (QWERTY). |
| Disabling USB broke the VM's mouse | Kept the USB controller on, with the rule never to pass a USB device to the VM. |
| A storage controller was removed by mistake and saved into a snapshot | Restored an earlier snapshot and re-applied the isolation settings. Lesson: check settings before taking a snapshot. |
| The sample link showed "gibberish" in the browser | It was the raw zip data; saved it with Ctrl+S and verified it with `file`. |
| Defender turned itself back on and caught the malware | Used its Protection history as a clue, then disabled Defender through Group Policy. |
| No connection attempts were visible | With no network adapter, the malware couldn't even try. Added a dead-end internal network with a fake gateway. |
| Process Monitor showed a computer name instead of an IP | Turned off name resolution (Ctrl+N). |
| `127.0.0.1` in the file's strings looked like the C2 | It was a `ping` delay trick; the real configuration is encrypted, so the C2 was confirmed by observing the network behaviour. |

---

*Educational project. The malware sample is not included in this repository. Do not run malware outside an isolated environment.*