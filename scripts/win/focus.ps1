# Usage: focus.ps1 [-StartPid <pid to search upwards from>]
# Prints one word: focused | unfocused | headless | unknown.

param([int]$StartPid = 0)

$ErrorActionPreference = 'Stop'
try {
    Add-Type -Namespace YoNudge -Name Win32 -MemberDefinition @'
[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr windowHandle, out uint processId);
'@

    $foregroundWindow = [YoNudge.Win32]::GetForegroundWindow()
    if ($foregroundWindow -eq [IntPtr]::Zero) { Write-Output 'unknown'; exit 0 }

    [uint32]$foregroundPid = 0
    [void][YoNudge.Win32]::GetWindowThreadProcessId($foregroundWindow, [ref]$foregroundPid)
    if ($foregroundPid -eq 0) { Write-Output 'unknown'; exit 0 }

    $parentPids = @{}
    $processNames = @{}
    $startTimes = @{}
    Get-CimInstance -ClassName Win32_Process -Property ProcessId, ParentProcessId, Name, CreationDate | ForEach-Object {
        $parentPids[[int]$_.ProcessId] = [int]$_.ParentProcessId
        $processNames[[int]$_.ProcessId] = [string]$_.Name
        $startTimes[[int]$_.ProcessId] = $_.CreationDate
    }

    $foregroundName = $processNames[[int]$foregroundPid]
    $claudeNames = @('claude.exe', 'node.exe')
    $shellNames = @('bash.exe', 'cmd.exe', 'powershell.exe', 'pwsh.exe')
    $currentPid = if ($StartPid -gt 0) { $StartPid } else { [int]$PID }
    $visitedPids = @{}
    $foundClaude = $false
    $foundUserSession = $false

    while ($processNames.ContainsKey($currentPid) -and -not $visitedPids.ContainsKey($currentPid)) {
        $currentName = $processNames[$currentPid]

        # Explorer launches nearly every app, so it means "a person started this", not "this window is ours".
        if ($currentName -eq 'explorer.exe') { $foundUserSession = $true; break }
        if ($currentPid -eq [int]$foregroundPid) { Write-Output 'focused'; exit 0 }

        # The hook runs under a helper; the window you are looking at is Cursor.exe.
        if ($currentName -eq 'Cursor.exe') {
            $foundUserSession = $true
            if ($currentName -eq $foregroundName) { Write-Output 'focused'; exit 0 }
        }

        # Only a shell above Claude counts; the ones below it belong to this hook.
        if ($foundClaude -and $shellNames -contains $currentName) { $foundUserSession = $true }
        if ($claudeNames -contains $currentName) { $foundClaude = $true }

        $process = Get-Process -Id $currentPid -ErrorAction SilentlyContinue
        if ($process -and $process.MainWindowHandle -ne [IntPtr]::Zero) {
            $foundUserSession = $true
            # Some terminals run one process per window; any window of the same app counts as focused.
            if ($foundClaude -and $currentName -eq $foregroundName) { Write-Output 'focused'; exit 0 }
        }

        $visitedPids[$currentPid] = $true
        $childStartTime = $startTimes[$currentPid]
        $currentPid = $parentPids[$currentPid]

        # Windows reuses PIDs, so a "parent" that started after its child is an unrelated process.
        $parentStartTime = $startTimes[$currentPid]
        if ($childStartTime -and $parentStartTime -and $parentStartTime -gt $childStartTime) { break }
    }

    if ($foundUserSession) { Write-Output 'unfocused' }
    elseif ($foundClaude) { Write-Output 'headless' }
    else { Write-Output 'unknown' }
}
catch {
    Write-Output 'unknown'
}
exit 0
