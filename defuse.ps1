# TRACE: what happened when this ran on the infected VM (18 Dec).
# Read the [T..] numbers in order: that's the order the lines actually run.
# Values after "→" are the real values from that run.


# [T1] PowerShell reads the file top to bottom. These lines just fill variables:
$ProcessNames = @("maltrack", "mal-track")                         # → $ProcessNames = "maltrack", "mal-track"
$InstallDir   = Join-Path $env:USERPROFILE "Documents\maltrack"    # → $env:USERPROFILE = "C:\Users\user"  → $InstallDir = "C:\Users\user\Documents\maltrack"
$RunValueName = "Mal-Track"                                        # → $RunValueName = "Mal-Track"
$C2Address    = "127.0.0.1"                                        # → $C2Address = "127.0.0.1"
$C2Port       = 1010                                               # → $C2Port = 1010

$RunKeys = @(                                                      # → $RunKeys = 4 paths, visited in this order in [T6]:
    "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run",         #    turn 1
    "HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce",     #    turn 2
    "HKLM:\Software\Microsoft\Windows\CurrentVersion\Run",         #    turn 3
    "HKLM:\Software\Microsoft\Windows\CurrentVersion\RunOnce"      #    turn 4
)


# [T2] These are only DEFINED here (nothing printed yet). They get called later.
function Write-Step($text) { Write-Host "`n[*] $text" -ForegroundColor Cyan }      # Write-Step "abc" → prints blue  "[*] abc"
function Write-Ok($text)   { Write-Host "    [+] $text" -ForegroundColor Green }    # Write-Ok   "abc" → prints green "    [+] abc"
function Write-Skip($text) { Write-Host "    [-] $text" -ForegroundColor DarkGray } # Write-Skip "abc" → prints grey  "    [-] abc"
function Write-Bad($text)  { Write-Host "    [!] $text" -ForegroundColor Red }      # Write-Bad  "abc" → prints red   "    [!] abc"

function Test-IsAdmin {                                                              # called in [T4]
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()                         # → $id = DESKTOP-42C408E\user
    return ([Security.Principal.WindowsPrincipal]$id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)  # → $true (PowerShell was opened "as administrator")
}


# How to read the comments below:  what the line does → what happened 
# (brackets) = only happens on a clean VM, when the malware isn't there


function Stop-MalwareProcess {                                           # [T5]
    Write-Step "Step 1: killing the malware process"                     # print title

    $procs = Get-Process -Name $ProcessNames -ErrorAction SilentlyContinue   # find maltrack / mal-track, no error if missing → found maltrack, PID 2900
    if (-not $procs) {                                                   # found nothing? → no, skip this block
        Write-Skip "malware is not running"                              # (print "not running")
        return                                                           # (leave Step 1 early)
    }

    foreach ($p in $procs) {                                             # once per process found → 1 time, $p = maltrack
        Write-Ok "killing $($p.Name).exe (PID $($p.Id))"                # print name + PID → "killing maltrack.exe (PID 2900)"
        Stop-Process -Id $p.Id -Force -ErrorAction Stop                  # kill it, no questions → PID 2900 gone
    }

    Start-Sleep -Milliseconds 500                                        # wait 0.5 s so the .exe file unlocks
}


function Remove-Persistence {                                            # [T6]
    Write-Step "Step 2: removing persistence (Run / RunOnce keys)"       # print title

    foreach ($key in $RunKeys) {                                         # once per key → 4 times
        if (-not (Test-Path $key)) {                                     # key doesn't exist? → no, all 4 existed
            Write-Skip "$key (does not exist)"                           # (print "does not exist")
            continue                                                     # (skip to the next key)
        }

        $entries = (Get-ItemProperty -Path $key).PSObject.Properties |  # read every entry in the key...
                   Where-Object { $_.Name -notlike "PS*" }               # ...minus PowerShell's extras → HKCU\Run: OneDrive, Mal-Track

        $bad = $entries | Where-Object { $_.Name -eq $RunValueName -or "$($_.Value)" -match "maltrack" }   # keep entries named Mal-Track or pointing at maltrack → HKCU\Run: Mal-Track; other 3 keys: nothing

        if (-not $bad) {                                                 # nothing bad in this key? → true for the other 3 keys
            Write-Skip "$key is clean"                                   # print "is clean" → 3 times
            continue                                                     # skip to the next key
        }

        foreach ($entry in $bad) {                                       # once per bad entry → 1 time, $entry = Mal-Track
            Remove-ItemProperty -Path $key -Name $entry.Name -ErrorAction Stop   # delete that one entry → Mal-Track gone, OneDrive stays
            Write-Ok "removed '$($entry.Name)' -> $($entry.Value)"      # print what was removed
            Write-Ok "   from $key"                                      # print which key
        }
    }
}


function Remove-MalwareFiles {                                           # [T7]
    Write-Step "Step 3: deleting the malware files"                      # print title

    if (-not (Test-Path $InstallDir)) {                                  # folder missing? → no, it was there
        Write-Skip "$InstallDir not found"                               # (print "not found")
        return                                                           # (leave Step 3 early)
    }

    Remove-Item -Path $InstallDir -Recurse -Force -ErrorAction Stop      # delete folder + everything inside → maltrack folder gone

    if (Test-Path $InstallDir) {                                         # still there? → no
        Write-Bad "could not delete $InstallDir"                         # (print red error)
    } else {
        Write-Ok "deleted $InstallDir"                                   # print "deleted"
    }
}


function Show-AttackerIP {                                               # [T8]
    Write-Step "Step 4: attacker information"                            # print title
    Write-Host "    Attacker C2 address: $C2Address`:$C2Port" -ForegroundColor Yellow   # print the IP → "127.0.0.1:1010"
    Write-Skip "source: Procmon > Tools > Network Summary (4 connect attempts to ${C2Address}:$C2Port)"   # print where we found it
}


# ===== MAIN: everything ABOVE was setup. The real run starts HERE. =====

Write-Host "=== Defuse: Fynloski / DarkComet removal ===" -ForegroundColor Yellow     # [T3] → prints the title

if (-not (Test-IsAdmin)) {                                                           # [T4] → Test-IsAdmin returns $true → -not $true = $false → block skipped
    Write-Bad "Please run this as Administrator (needed for the HKLM keys)."         #      (if NOT admin: prints this in red and the script ends here)
    exit 1
}

try {
    Stop-MalwareProcess                                                              # [T5] → jump up to Stop-MalwareProcess
    Remove-Persistence                                                               # [T6] → jump up to Remove-Persistence
    Remove-MalwareFiles                                                              # [T7] → jump up to Remove-MalwareFiles
    Show-AttackerIP                                                                  # [T8] → jump up to Show-AttackerIP
    Write-Host "`n=== Done. Reboot and check Task Manager + regedit to confirm. ===" -ForegroundColor Yellow   # [T9] → prints "Done" → script ends
}
catch {                                                                              # never reached on 18 Dec (no errors)
    Write-Bad "Something went wrong: $($_.Exception.Message)"                        # if e.g. [T7.3] had failed → prints the error in red
    exit 1
}