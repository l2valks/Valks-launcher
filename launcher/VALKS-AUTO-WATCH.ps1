param([string]$Root, [string]$ProfileName)
# VALKS Auto watcher: samples L2.exe load during the session.
# Sustained single-core saturation (crowd/mass PvP) -> next Auto launch uses one lighter profile.
# Clean long session -> back to hardware profile. Never touches the game process.
$stateFile = Join-Path $Root 'VALKS-AUTO-STATE.txt'
$logFile = Join-Path $Root 'VALKS-AUTO-LOG.txt'
function Write-State([int]$Downgrade, [string]$Reason) {
    $lines = @("downgrade=$Downgrade", "profile=$ProfileName", "reason=$Reason", "time=$((Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))")
    Set-Content -Path $stateFile -Value $lines -Encoding ASCII
    Add-Content -Path $logFile -Value "$((Get-Date).ToString('HH:mm:ss')) $Reason downgrade=$Downgrade" -Encoding ASCII
}
$proc = $null
for ($i = 0; $i -lt 60; $i++) {
    $proc = Get-Process -Name 'L2' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($proc) { break }
    Start-Sleep -Seconds 2
}
if (-not $proc) { exit }
$start = Get-Date
$lastCpu = $proc.TotalProcessorTime.TotalSeconds
$lastTime = Get-Date
$hot = 0
$saturated = $false
while ($true) {
    Start-Sleep -Seconds 5
    $proc = Get-Process -Id $proc.Id -ErrorAction SilentlyContinue
    if (-not $proc) { break }
    $now = Get-Date
    $cpu = $proc.TotalProcessorTime.TotalSeconds
    $elapsed = ($now - $lastTime).TotalSeconds
    if ($elapsed -gt 0) {
        $coreUse = ($cpu - $lastCpu) / $elapsed
        if ($coreUse -gt 0.92 -or (-not $proc.Responding)) { $hot++ } else { $hot = 0 }
        if ($hot -ge 12 -and -not $saturated) {
            $saturated = $true
            Write-State 1 'sustained-load-crowd'
        }
    }
    $lastCpu = $cpu
    $lastTime = $now
}
$minutes = ((Get-Date) - $start).TotalMinutes
if (-not $saturated -and $minutes -ge 10) { Write-State 0 'clean-session' }
