# Disable Win+L workstation locking and the lock screen.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$policies = @(
  'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
  'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
)
foreach ($path in $policies) {
  if (-not (Test-Path -LiteralPath $path)) {
    New-Item -Path $path -Force | Out-Null
  }
  Set-ItemProperty -LiteralPath $path -Name DisableLockWorkstation -Type DWord -Value 1
}

$personalization = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Personalization'
if (-not (Test-Path -LiteralPath $personalization)) {
  New-Item -Path $personalization -Force | Out-Null
}
Set-ItemProperty -LiteralPath $personalization -Name NoLockScreen -Type DWord -Value 1
