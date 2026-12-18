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


function Stop-MalwareProcess {                                                       # called in [T5]
    Write-Step "Step 1: killing the malware process"                                 # [T5.1] → prints "[*] Step 1: killing the malware process"

    $procs = Get-Process -Name $ProcessNames -ErrorAction SilentlyContinue           # [T5.2] → $procs = 1 process: maltrack, PID 2900   (mal-track had already quit → just not in the list, no error)
    if (-not $procs) {                                                               # [T5.3] → $procs is NOT empty → this block is skipped
        Write-Skip "malware is not running"
        return
    }

    foreach ($p in $procs) {                                                         # [T5.4] → 1 turn only: $p = maltrack (2900)
        Write-Ok "killing $($p.Name).exe (PID $($p.Id))"                            #        → prints "[+] killing maltrack.exe (PID 2900)"
        Stop-Process -Id $p.Id -Force -ErrorAction Stop                              #        → PID 2900 dies (gone from Process Explorer)
    }

    Start-Sleep -Milliseconds 500                                                    # [T5.5] → waits 0.5 s → Windows unlocks maltrack.exe → back to MAIN
}


function Remove-Persistence {                                                        # called in [T6]
    Write-Step "Step 2: removing persistence (Run / RunOnce keys)"                   # [T6.1] → prints "[*] Step 2: ..."

    foreach ($key in $RunKeys) {                                                     # [T6.2] → 4 turns, $key = each path from [T1]
        if (-not (Test-Path $key)) {                                                 #        → all 4 keys existed on this VM → never entered
            Write-Skip "$key (does not exist)"
            continue
        }

        $entries = (Get-ItemProperty -Path $key).PSObject.Properties |              #        turn 1 (HKCU\Run) → $entries = OneDrive, Mal-Track
                   Where-Object { $_.Name -notlike "PS*" }                           #        → PSPath, PSDrive... thrown away, real entries kept

        $bad = $entries | Where-Object { $_.Name -eq $RunValueName -or "$($_.Value)" -match "maltrack" }
                                                                                     #        turn 1: $_ = OneDrive  → name ≠ Mal-Track, value has no "maltrack" → NOT kept
                                                                                     #                $_ = Mal-Track → name matches → KEPT
                                                                                     #        → $bad = Mal-Track
                                                                                     #        turns 2-4: nothing matches → $bad = empty

        if (-not $bad) {                                                             #        turns 2-4 → enter here
            Write-Skip "$key is clean"                                               #        → prints "[-] HKCU:\...\RunOnce is clean" (and HKLM Run, HKLM RunOnce)
            continue                                                                 #        → jump to the next turn
        }

        foreach ($entry in $bad) {                                                   #        turn 1 only → $entry = Mal-Track
            Remove-ItemProperty -Path $key -Name $entry.Name -ErrorAction Stop       #        → the Mal-Track line is deleted from HKCU\Run (OneDrive untouched)
            Write-Ok "removed '$($entry.Name)' -> $($entry.Value)"                  #        → prints "[+] removed 'Mal-Track' -> C:\Users\user\Documents\maltrack\maltrack.exe"
            Write-Ok "   from $key"                                                  #        → prints "[+]    from HKCU:\Software\Microsoft\Windows\CurrentVersion\Run"
        }
    }                                                                                # [T6.3] → after turn 4 → back to MAIN
}


function Remove-MalwareFiles {                                                       # called in [T7]
    Write-Step "Step 3: deleting the malware files"                                  # [T7.1] → prints "[*] Step 3: ..."

    if (-not (Test-Path $InstallDir)) {                                              # [T7.2] → C:\Users\user\Documents\maltrack exists → block skipped
        Write-Skip "$InstallDir not found"
        return
    }

    Remove-Item -Path $InstallDir -Recurse -Force -ErrorAction Stop                  # [T7.3] → folder + maltrack.exe inside it deleted (works because [T5.5] unlocked it)

    if (Test-Path $InstallDir) {                                                     # [T7.4] → folder no longer exists → else branch
        Write-Bad "could not delete $InstallDir"
    } else {
        Write-Ok "deleted $InstallDir"                                               #        → prints "[+] deleted C:\Users\user\Documents\maltrack"
    }
}


function Show-AttackerIP {                                                           # called in [T8]
    Write-Step "Step 4: attacker information"                                        # [T8.1] → prints "[*] Step 4: attacker information"
    Write-Host "    Attacker C2 address: $C2Address`:$C2Port" -ForegroundColor Yellow    # [T8.2] → prints "Attacker C2 address: 127.0.0.1:1010" (yellow)
    Write-Skip "source: Procmon > Tools > Network Summary (4 connect attempts to ${C2Address}:$C2Port)"   # [T8.3] → prints where the IP came from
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