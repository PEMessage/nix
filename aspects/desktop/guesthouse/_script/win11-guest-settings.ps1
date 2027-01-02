# Configure the Guesthouse Windows 11 guest.
#
#   1. Disable Win+L workstation locking (HKLM and HKCU policies).
#   2. Disable the lock screen.
#   3. Enable Microsoft Pinyin double pinyin (Microsoft Shuangpin scheme).
#   4. Keep Ctrl+Space as the Chinese/English switch, without Shift/Ctrl tap.
#   5. Add the en-US US keyboard (keyboard layout switching stays Win+Space).
#
# Safe to run again: matching registry values are left untouched.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

function Write-Log {
    param([string]$Message)
    Write-Host $Message
}

function Write-Title {
    param([string]$Name)
    Write-Host '=========================='
    Write-Host $Name
    Write-Host '=========================='
}

function Set-RegistryDword {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][int]$Value
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        Write-Log "Creating $Path"
        New-Item -Path $Path -Force | Out-Null
    }

    $current = (Get-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction SilentlyContinue).$Name
    if ($current -eq $Value) {
        Write-Log "Already set: $Path\$Name = $Value"
        return
    }

    Write-Log "Setting: $Path\$Name = $Value"
    Set-ItemProperty -LiteralPath $Path -Name $Name -Type DWord -Value $Value
}

function Disable-LockWorkstation {
    Write-Title 'Disable-LockWorkstation'
    $paths = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
    )
    foreach ($path in $paths) {
        Set-RegistryDword -Path $path -Name 'DisableLockWorkstation' -Value 1
    }
}

function Disable-LockScreen {
    Write-Title 'Disable-LockScreen'
    Set-RegistryDword `
        -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Personalization' `
        -Name 'NoLockScreen' `
        -Value 1
}

function Enable-MicrosoftShuangpin {
    Write-Title 'Enable-MicrosoftShuangpin'
    # Scheme 0 is Microsoft Shuangpin, matching the host's double_pinyin_mspy.
    $ime = 'HKCU:\SOFTWARE\Microsoft\InputMethod\Settings\CHS'
    Set-RegistryDword -Path $ime -Name 'Enable Double Pinyin' -Value 1
    Set-RegistryDword -Path $ime -Name 'DoublePinyinScheme' -Value 0
    Set-RegistryDword -Path $ime -Name 'EnableExtraDomainType' -Value 1
    # 2 disables the single Shift/Ctrl mode switch; the system Ctrl+Space
    # hotkey stays enabled and is the only Chinese/English switch.
    Set-RegistryDword -Path $ime -Name 'English Switch Key' -Value 2
}

function Enable-EnglishKeyboard {
    Write-Title 'Enable-EnglishKeyboard'
    $languages = Get-WinUserLanguageList
    $changed = $false

    $english = $languages | Where-Object { $_.LanguageTag -eq 'en-US' }
    if ($null -eq $english) {
        Write-Log 'Adding en-US (US keyboard)'
        $new = New-WinUserLanguageList en-US
        $languages.Add($new[0])
        $changed = $true
    } elseif (-not ($english.InputMethodTips -contains '0409:00000409')) {
        Write-Log 'Adding US keyboard to en-US'
        $english.InputMethodTips.Add('0409:00000409')
        $changed = $true
    } else {
        Write-Log 'Already present: en-US (US keyboard)'
    }

    if ($changed) {
        Set-WinUserLanguageList $languages -Force
    }
}

Disable-LockWorkstation
Disable-LockScreen
Enable-MicrosoftShuangpin
Enable-EnglishKeyboard
Write-Log 'Windows guest settings applied'
