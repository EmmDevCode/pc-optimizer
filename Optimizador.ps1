#Requires -Version 5.1
<#
    emmdevcode PC Optimizer v2.2
    Interfaz grafica para optimizar Windows 10 / 11 en equipos con pocos recursos.
    - Todo lo que cambia se respalda en C:\ProgramData\OptimizadorPC\respaldo.json y se puede deshacer.
    - No toca Windows Update, Defender, firewall, red, audio ni drivers.
#>

# =====================================================================================
#  TU MARCA  (cambia estos datos a tu gusto)
# =====================================================================================
$Brand = @{
    Name    = 'emmdevcode'
    App     = 'PC Optimizer'
    Version = '2.2'
    Contact = ''     # tu WhatsApp / Instagram / correo: aparece en el reporte del cliente
}

# =====================================================================================
#  ADMINISTRADOR
# =====================================================================================
$Script:Snapshot = [bool]$env:OPTIMIZADOR_SNAPSHOT   # solo para pruebas: renderiza la interfaz a PNG
if (-not $Script:Snapshot) {
    $me = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
    if (-not $me.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        if ($PSCommandPath) {
            Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSCommandPath`""
        } else { Write-Host 'Abre PowerShell como Administrador y vuelve a ejecutarlo.' -ForegroundColor Red }
        return
    }
}

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

# ---------- pantalla de carga (aparece al instante mientras se arma la ventana principal)
$Script:StartClock = [Diagnostics.Stopwatch]::StartNew()
$Script:Splash = $null
if (-not $Script:Snapshot) {
    try {
        $bc = New-Object System.Windows.Media.BrushConverter
        $sp = New-Object System.Windows.Window
        $sp.WindowStyle = 'None'; $sp.ResizeMode = 'NoResize'; $sp.Width = 340; $sp.Height = 180
        $sp.WindowStartupLocation = 'CenterScreen'; $sp.Title = "$($Brand.Name) $($Brand.App)"
        $sp.Background = $bc.ConvertFromString('#0B0D12')
        $frame = New-Object System.Windows.Controls.Border
        $frame.BorderBrush = $bc.ConvertFromString('#2A3242'); $frame.BorderThickness = 1
        $stack = New-Object System.Windows.Controls.StackPanel
        $stack.VerticalAlignment = 'Center'; $stack.HorizontalAlignment = 'Center'
        $logo = New-Object System.Windows.Controls.Border
        $logo.Width = 54; $logo.Height = 54; $logo.CornerRadius = New-Object System.Windows.CornerRadius 14
        $logo.Background = New-Object System.Windows.Media.LinearGradientBrush ([System.Windows.Media.Color]::FromRgb(0x8B, 0x5C, 0xF6)), ([System.Windows.Media.Color]::FromRgb(0x3B, 0x82, 0xF6)), 45.0
        $lt = New-Object System.Windows.Controls.TextBlock
        $lt.Text = '</>'; $lt.FontFamily = New-Object System.Windows.Media.FontFamily 'Consolas'; $lt.FontSize = 19
        $lt.FontWeight = [System.Windows.FontWeights]::Bold; $lt.Foreground = [System.Windows.Media.Brushes]::White
        $lt.HorizontalAlignment = 'Center'; $lt.VerticalAlignment = 'Center'
        $logo.Child = $lt
        $t1 = New-Object System.Windows.Controls.TextBlock
        $t1.Text = $Brand.Name; $t1.FontSize = 18; $t1.FontWeight = [System.Windows.FontWeights]::Bold
        $t1.Foreground = $bc.ConvertFromString('#C4B5FD'); $t1.HorizontalAlignment = 'Center'; $t1.Margin = '0,12,0,0'
        $t2 = New-Object System.Windows.Controls.TextBlock
        $t2.Text = "Cargando $($Brand.App)..."; $t2.FontSize = 12; $t2.Foreground = $bc.ConvertFromString('#8E98A8')
        $t2.HorizontalAlignment = 'Center'; $t2.Margin = '0,4,0,0'
        [void]$stack.Children.Add($logo); [void]$stack.Children.Add($t1); [void]$stack.Children.Add($t2)
        $frame.Child = $stack
        $sp.Content = $frame
        $sp.Show()
        $sp.Dispatcher.Invoke([action] {}, [System.Windows.Threading.DispatcherPriority]::Background)
        $Script:Splash = $sp
    } catch {}
}
function Close-Splash { if ($Script:Splash) { try { $Script:Splash.Close() } catch {}; $Script:Splash = $null } }

$Sync = [hashtable]::Synchronized(@{})
$Sync.Log = New-Object 'System.Collections.Concurrent.ConcurrentQueue[string]'
$Sync.Progress = 0
$Sync.Status = ''
$Sync.Job = $null
$Sync.Tick = 0

# =====================================================================================
#  MOTOR  (se ejecuta en segundo plano para que la ventana nunca se congele)
# =====================================================================================
$Engine = {
$ErrorActionPreference = 'Continue'
$ProgressPreference    = 'SilentlyContinue'
$Script:Root       = if ($env:OPTIMIZADOR_SNAPSHOT) { Join-Path $env:OPTIMIZADOR_SNAPSHOT 'data' } else { Join-Path $env:ProgramData 'OptimizadorPC' }
$Script:BackupFile = Join-Path $Script:Root 'respaldo.json'
$Script:BackupDirty = $false
New-Item -ItemType Directory -Force -Path (Join-Path $Script:Root 'logs') | Out-Null

function LogMsg([string]$Level, [string]$Text) { if ($Sync) { $Sync.Log.Enqueue("$Level|$Text") } }
function LogOk($t)   { LogMsg 'ok'   $t }
function LogSkip($t) { LogMsg 'skip' $t }
function LogWarn($t) { LogMsg 'warn' $t }
function LogInfo($t) { LogMsg 'info' $t }
function LogHead($t) { LogMsg 'head' $t }
function Step($t)    { $Sync.Status = $t; LogHead $t }

# ---------- respaldo
function New-EmptyBackup { @{ Services = @{}; Registry = @{}; Tasks = @{}; Misc = @{} } }
function Get-Backup {
    $b = New-EmptyBackup
    if (Test-Path $Script:BackupFile) {
        try {
            $j = Get-Content $Script:BackupFile -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($k in 'Services', 'Registry', 'Tasks', 'Misc') {
                if ($j.$k) { $j.$k.PSObject.Properties | ForEach-Object { $b[$k][$_.Name] = $_.Value } }
            }
        } catch {}
    }
    return $b
}
function Save-Backup {
    if ($Script:BackupDirty) {
        $Script:Backup | ConvertTo-Json -Depth 6 | Set-Content -Path $Script:BackupFile -Encoding UTF8
        $Script:BackupDirty = $false
    }
}
$Script:Backup = Get-Backup

# ---------- registro / servicios / tareas
function Set-Reg {
    param([string]$Path, [string]$Name, $Value, [string]$Type = 'DWord')
    $key = "$Path|$Name"
    try {
        if (-not $Script:Backup.Registry.ContainsKey($key)) {
            $entry = @{ Path = $Path; Name = $Name; Exists = $false; Value = $null; Type = $null }
            if (Test-Path $Path) {
                $item = Get-Item -Path $Path
                if ($item.GetValueNames() -contains $Name) {
                    $v = $item.GetValue($Name, $null, 'DoNotExpandEnvironmentNames')
                    $entry.Exists = $true
                    $entry.Type = [string]$item.GetValueKind($Name)
                    if ($v -is [byte[]]) { $v = [Convert]::ToBase64String($v) }
                    $entry.Value = $v
                }
            }
            $Script:Backup.Registry[$key] = $entry
            $Script:BackupDirty = $true
        }
        if (-not (Test-Path $Path)) { New-Item -Path $Path -Force -ErrorAction Stop | Out-Null }
        New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType $Type -Force -ErrorAction Stop | Out-Null
    } catch { LogSkip "No se pudo cambiar $Name ($($_.Exception.Message))" }
}

function Set-Svc {
    param([string]$Name, [string]$Mode, [string]$Desc)   # Mode: Disabled | Manual
    $rp = "HKLM:\SYSTEM\CurrentControlSet\Services\$Name"
    if (-not (Test-Path $rp)) { LogSkip "$Desc no existe en este equipo"; return }
    $p = Get-ItemProperty -Path $rp
    if (-not $Script:Backup.Services.ContainsKey($Name)) {
        $Script:Backup.Services[$Name] = @{ Start = $p.Start; Delayed = $p.DelayedAutostart }
        $Script:BackupDirty = $true
    }
    $target = if ($Mode -eq 'Disabled') { 4 } else { 3 }
    try {
        if ($Mode -eq 'Disabled') { Stop-Service -Name $Name -Force -ErrorAction SilentlyContinue }
        Set-ItemProperty -Path $rp -Name Start -Value $target -Type DWord -ErrorAction Stop
        $txt = if ($Mode -eq 'Disabled') { 'deshabilitado' } else { 'manual' }
        LogOk "$Desc -> $txt"
    } catch { LogSkip "$Desc protegido por Windows, se omite" }
}

function Disable-Task([string]$Path, [string]$Name) {
    $t = Get-ScheduledTask -TaskPath $Path -TaskName $Name -ErrorAction SilentlyContinue
    if (-not $t) { return }
    $key = "$Path$Name"
    if (-not $Script:Backup.Tasks.ContainsKey($key)) {
        $Script:Backup.Tasks[$key] = @{ Path = $Path; Name = $Name; State = [string]$t.State }
        $Script:BackupDirty = $true
    }
    Disable-ScheduledTask -TaskPath $Path -TaskName $Name -ErrorAction SilentlyContinue | Out-Null
    LogOk "Tarea desactivada: $Name"
}

# ---------- hardware
function Get-HwInfo {
    # pedir solo las propiedades necesarias: Win32_Processor completo tarda ~1 s hasta en PCs rapidas
    $cs  = Get-CimInstance Win32_ComputerSystem -Property Manufacturer, Model, TotalPhysicalMemory
    $os  = Get-CimInstance Win32_OperatingSystem -Property Caption, BuildNumber
    $cpu = Get-CimInstance Win32_Processor -Property Name, NumberOfCores, NumberOfLogicalProcessors | Select-Object -First 1
    $cv  = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $ver = if ($cv.DisplayVersion) { $cv.DisplayVersion } else { $cv.ReleaseId }
    $media = 'Unspecified'
    try {
        # consulta directa a WMI: mucho mas rapido que cargar el modulo Storage (Get-PhysicalDisk)
        $ns = 'root\Microsoft\Windows\Storage'
        $dl = $env:SystemDrive.TrimEnd(':')
        $part = Get-CimInstance -Namespace $ns -ClassName MSFT_Partition -ErrorAction Stop | Where-Object { [string]$_.DriveLetter -eq $dl } | Select-Object -First 1
        $pd = Get-CimInstance -Namespace $ns -ClassName MSFT_PhysicalDisk -ErrorAction Stop | Where-Object { [string]$_.DeviceId -eq [string]$part.DiskNumber } | Select-Object -First 1
        if ($pd) { $media = switch ([int]$pd.MediaType) { 3 { 'HDD' } 4 { 'SSD' } 5 { 'SCM' } default { 'Unspecified' } } }
    } catch {}
    [pscustomobject]@{
        Modelo  = "$($cs.Manufacturer) $($cs.Model)".Trim()
        CPU     = ($cpu.Name -replace '\s+', ' ').Trim()
        Nucleos = "$($cpu.NumberOfCores) núcleos / $($cpu.NumberOfLogicalProcessors) hilos"
        RAMGB   = [math]::Round($cs.TotalPhysicalMemory / 1GB, 1)
        Disco   = $media
        EsHDD   = ($media -eq 'HDD')
        EsSSD   = ($media -eq 'SSD')
        Windows = "$(($os.Caption -replace '^Microsoft ', '').Trim()) $ver"
        Build   = [int]$os.BuildNumber
        EsWin10 = ([int]$os.BuildNumber -lt 22000)
    }
}

# ---------- activacion (solo licencias legitimas: la grabada en el BIOS o una clave propia)
function Convert-Edition([string]$s) {
    switch -Regex ($s) {
        'CoreSingleLanguage'      { return 'Home Single Language' }
        'CoreCountrySpecific'     { return 'Home China' }
        'Core'                    { return 'Home' }
        'ProfessionalWorkstation' { return 'Pro for Workstations' }
        'ProfessionalEducation'   { return 'Pro Education' }
        'Professional'            { return 'Pro' }
        'Education'               { return 'Education' }
        'Enterprise'              { return 'Enterprise' }
        default                   { return $s }
    }
}
function Get-LicInfo {
    $cv  = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $lic = Get-CimInstance SoftwareLicensingProduct -Filter "ApplicationID='55c92734-d682-4d71-983e-d6ec3f16059f' AND PartialProductKey IS NOT NULL" -ErrorAction SilentlyContinue | Select-Object -First 1
    $sls = Get-CimInstance SoftwareLicensingService -ErrorAction SilentlyContinue
    $oem = $sls.OA3xOriginalProductKey
    $ed  = Convert-Edition $cv.EditionID
    $oemEd = if ($oem) { Convert-Edition $sls.OA3xOriginalProductKeyDescription } else { $null }
    [pscustomobject]@{
        Edition    = $ed
        Licensed   = [bool]($lic -and $lic.LicenseStatus -eq 1)
        OemKey     = $oem
        OemEdition = $oemEd
        Match      = (-not $oem) -or ($oemEd -eq $ed)
    }
}
function Invoke-Activation([string]$Key) {
    $info = Get-LicInfo
    if (-not $Key) {
        if (-not $info.OemKey) { LogWarn 'Este equipo no trae licencia de Windows en el BIOS.'; return }
        if (-not $info.Match) {
            LogWarn "La licencia del equipo es para Windows $($info.OemEdition), pero tienes instalado Windows $($info.Edition)."
            LogWarn "Reinstala Windows eligiendo la edición $($info.OemEdition) y se activará solo."
            return
        }
        $Key = $info.OemKey
        LogInfo "Usando la licencia original del equipo (Windows $($info.OemEdition))"
    }
    $slmgr = Join-Path $env:SystemRoot 'System32\slmgr.vbs'
    $Sync.Status = 'Instalando clave...'
    cscript.exe //nologo $slmgr /ipk $Key 2>&1 | ForEach-Object { if ("$_".Trim()) { LogInfo "$_" } }
    $Sync.Status = 'Activando con los servidores de Microsoft...'
    cscript.exe //nologo $slmgr /ato 2>&1 | ForEach-Object { if ("$_".Trim()) { LogInfo "$_" } }
    if ((Get-LicInfo).Licensed) { LogOk 'Windows activado' }
    else { LogWarn 'Aún no aparece activado: revisa la conexión a internet e intenta de nuevo.' }
}

# ---------- ajustes (cada uno es reversible)
function Invoke-Tweak([string]$Id) {
    $fn = "T-$Id"
    if (Get-Command $fn -ErrorAction SilentlyContinue) {
        try { & $fn } catch { LogWarn "$($Id): $($_.Exception.Message)" }
    } else { LogSkip "Ajuste desconocido: $Id" }
}

function T-RestorePoint {
    Step 'Punto de restauración'
    try {
        Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction Stop
        New-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore' -Name SystemRestorePointCreationFrequency -Value 0 -PropertyType DWord -Force | Out-Null
        Checkpoint-Computer -Description 'Antes de Optimizador PC' -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
        LogOk 'Punto de restauración creado'
    } catch { LogWarn "No se pudo crear el punto de restauración: $($_.Exception.Message)" }
}

function T-Telemetry {
    Step 'Telemetría al mínimo'
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'AllowTelemetry' 0
    Set-Reg 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection' 'AllowTelemetry' 0
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'DoNotShowFeedbackNotifications' 1
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppCompat' 'AITEnable' 0
    Set-Reg 'HKCU:\Software\Microsoft\Siuf\Rules' 'NumberOfSIUFInPeriod' 0
    Set-Svc 'DiagTrack' 'Disabled' 'Telemetría (DiagTrack)'
    Set-Svc 'dmwappushservice' 'Disabled' 'Enrutamiento WAP Push'
    Set-Svc 'diagnosticshub.standardcollector.service' 'Disabled' 'Recopilador de diagnósticos'
    $tasks = @(
        @('\Microsoft\Windows\Application Experience\', 'Microsoft Compatibility Appraiser'),
        @('\Microsoft\Windows\Application Experience\', 'ProgramDataUpdater'),
        @('\Microsoft\Windows\Autochk\', 'Proxy'),
        @('\Microsoft\Windows\Customer Experience Improvement Program\', 'Consolidator'),
        @('\Microsoft\Windows\Customer Experience Improvement Program\', 'UsbCeip'),
        @('\Microsoft\Windows\Customer Experience Improvement Program\', 'KernelCeipTask'),
        @('\Microsoft\Windows\DiskDiagnostic\', 'Microsoft-Windows-DiskDiagnosticDataCollector'),
        @('\Microsoft\Windows\Feedback\Siuf\', 'DmClient'),
        @('\Microsoft\Windows\Feedback\Siuf\', 'DmClientOnScenarioDownload'),
        @('\Microsoft\Windows\Windows Error Reporting\', 'QueueReporting')
    )
    foreach ($t in $tasks) { Disable-Task $t[0] $t[1] }
}

function T-Ads {
    Step 'Anuncios, sugerencias y apps que se instalan solas'
    $cdm = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
    foreach ($v in 'ContentDeliveryAllowed', 'FeatureManagementEnabled', 'OemPreInstalledAppsEnabled', 'PreInstalledAppsEnabled',
                   'PreInstalledAppsEverEnabled', 'SilentInstalledAppsEnabled', 'SoftLandingEnabled', 'SubscribedContentEnabled',
                   'SystemPaneSuggestionsEnabled', 'RotatingLockScreenOverlayEnabled', 'SubscribedContent-310093Enabled',
                   'SubscribedContent-314563Enabled', 'SubscribedContent-338387Enabled', 'SubscribedContent-338388Enabled',
                   'SubscribedContent-338389Enabled', 'SubscribedContent-338393Enabled', 'SubscribedContent-353694Enabled',
                   'SubscribedContent-353696Enabled', 'SubscribedContent-353698Enabled') { Set-Reg $cdm $v 0 }
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' 'Enabled' 0
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AdvertisingInfo' 'DisabledByGroupPolicy' 1
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\UserProfileEngagement' 'ScoobeSystemSettingEnabled' 0
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'ShowSyncProviderNotifications' 0
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy' 'TailoredExperiencesWithDiagnosticDataEnabled' 0
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' 'DisableWindowsConsumerFeatures' 1
    LogOk 'Sin anuncios en Inicio, pantalla de bloqueo, Explorador ni Configuración'
}

function T-Activity {
    Step 'Historial de actividad'
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'EnableActivityFeed' 0
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'PublishUserActivities' 0
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'UploadUserActivities' 0
    LogOk 'Historial de actividad / Timeline desactivado'
}

function T-Search {
    Step 'Búsqueda sin Bing ni Cortana'
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'BingSearchEnabled' 0
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'CortanaConsent' 0
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings' 'IsDynamicSearchBoxEnabled' 0
    Set-Reg 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' 'DisableSearchBoxSuggestions' 1
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search' 'AllowCortana' 0
    LogOk 'La búsqueda de Inicio solo busca en el equipo'
}

function T-NewsFeed {
    Step 'Noticias e intereses'
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Feeds' 'EnableFeeds' 0
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests' 0
    LogOk 'Widget de noticias/clima quitado de la barra de tareas'
}

function T-Taskbar {
    Step 'Barra de tareas limpia'
    $adv = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
    Set-Reg 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer' 'HideSCAMeetNow' 1
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer' 'HideSCAMeetNow' 1
    Set-Reg $adv 'ShowCortanaButton' 0
    Set-Reg $adv 'ShowTaskViewButton' 0
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\People' 'PeopleBand' 0
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'SearchboxTaskbarMode' 1
    LogOk 'Meet Now, Contactos, Cortana y Vista de tareas ocultos; búsqueda como icono'
}

function T-Copilot {
    Step 'Copilot'
    Set-Reg 'HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot' 1
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot' 1
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'ShowCopilotButton' 0
    LogOk 'Copilot desactivado'
}

function T-BgApps {
    Step 'Apps en segundo plano'
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' 'GlobalUserDisabled' 1
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'BackgroundAppGlobalToggle' 0
    LogOk 'Las apps de la Tienda ya no corren en segundo plano'
}

function T-Edge {
    Step 'Edge en segundo plano'
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'StartupBoostEnabled' 0
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'BackgroundModeEnabled' 0
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'HubsSidebarEnabled' 0
    LogOk 'Edge ya no se precarga ni se queda abierto al cerrarlo'
}

function T-GameDVR {
    Step 'Game DVR'
    Set-Reg 'HKCU:\System\GameConfigStore' 'GameDVR_Enabled' 0
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' 'AppCaptureEnabled' 0
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR' 'AllowGameDVR' 0
    LogOk 'Grabación en segundo plano desactivada (el Modo Juego sigue activo)'
}

function T-DeliveryOpt {
    Step 'Optimización de distribución'
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' 'DODownloadMode' 0
    Set-Reg 'Registry::HKEY_USERS\S-1-5-20\Software\Microsoft\Windows\CurrentVersion\DeliveryOptimization\Settings' 'DownloadMode' 0
    LogOk 'Windows Update ya no usa tu internet para subir actualizaciones a otras PCs'
}

function T-Visual {
    Step 'Efectos visuales: mejor rendimiento'
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects' 'VisualFXSetting' 3
    Set-Reg 'HKCU:\Control Panel\Desktop' 'UserPreferencesMask' ([byte[]](0x90, 0x12, 0x03, 0x80, 0x10, 0x00, 0x00, 0x00)) 'Binary'
    Set-Reg 'HKCU:\Control Panel\Desktop' 'FontSmoothing' '2' 'String'
    Set-Reg 'HKCU:\Control Panel\Desktop' 'DragFullWindows' '0' 'String'
    Set-Reg 'HKCU:\Control Panel\Desktop' 'MenuShowDelay' '100' 'String'
    Set-Reg 'HKCU:\Control Panel\Desktop\WindowMetrics' 'MinAnimate' '0' 'String'
    $adv = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
    Set-Reg $adv 'TaskbarAnimations' 0
    Set-Reg $adv 'ListviewAlphaSelect' 0
    Set-Reg $adv 'ListviewShadow' 0
    Set-Reg $adv 'IconsOnly' 0
    Set-Reg 'HKCU:\Software\Microsoft\Windows\DWM' 'EnableAeroPeek' 0
    LogOk 'Animaciones y sombras quitadas (texto suave y miniaturas se conservan)'
}

function T-Transparency {
    Step 'Transparencias'
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency' 0
    LogOk 'Transparencias desactivadas'
}

function T-Power {
    Step 'Plan de energía Alto rendimiento'
    $guidRx = '[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}'
    if (-not $Script:Backup.Misc.ContainsKey('PowerScheme')) {
        $m = [regex]::Match((powercfg /getactivescheme | Out-String), $guidRx)
        if ($m.Success) { $Script:Backup.Misc['PowerScheme'] = $m.Value; $Script:BackupDirty = $true }
    }
    $hp = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
    powercfg /setactive $hp 2>$null | Out-Null
    if ($LASTEXITCODE -ne 0) {
        $g = [regex]::Match((powercfg -duplicatescheme $hp 2>$null | Out-String), $guidRx)
        if ($g.Success) { powercfg /setactive $g.Value 2>$null | Out-Null }
    }
    if ($LASTEXITCODE -eq 0) { LogOk 'Plan Alto rendimiento activo' }
    else { LogWarn 'Este equipo no permite el plan Alto rendimiento; se queda en Equilibrado.' }
}

function T-Priority {
    Step 'Prioridad a la ventana activa'
    Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' 'Win32PrioritySeparation' 38
    LogOk 'El programa en uso recibe más tiempo de procesador'
}

function T-StartupDelay {
    Step 'Inicio sin retraso'
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Serialize' 'StartupDelayInMSec' 0
    LogOk 'Sin retraso artificial al abrir programas de inicio'
}

function T-Ntfs {
    Step 'Menos escrituras al disco'
    if (-not $Script:Backup.Misc.ContainsKey('Ntfs')) {
        $m = [regex]::Match((fsutil behavior query disablelastaccess | Out-String), '=\s*(\d+)')
        $Script:Backup.Misc['Ntfs'] = if ($m.Success) { [int]$m.Groups[1].Value } else { 2 }
        $Script:BackupDirty = $true
    }
    fsutil behavior set disablelastaccess 1 | Out-Null
    LogOk 'NTFS ya no escribe la fecha de último acceso de cada archivo'
}

function T-Svchost {
    Step 'Agrupar procesos svchost'
    $kb = [int]((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1KB)
    Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control' 'SvcHostSplitThresholdInKB' $kb
    LogOk 'Servicios agrupados: menos procesos y menos RAM'
}

function T-Hibernate {
    Step 'Hibernación'
    if (-not $Script:Backup.Misc.ContainsKey('Hibernate')) {
        $Script:Backup.Misc['Hibernate'] = ((Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' -ErrorAction SilentlyContinue).HibernateEnabled -eq 1)
        $Script:BackupDirty = $true
    }
    powercfg -h off
    LogOk 'Hibernación desactivada (espacio liberado en disco)'
}

$Script:SvcSafe = @(
    @('MapsBroker', 'Disabled', 'Mapas descargados'),
    @('RetailDemo', 'Disabled', 'Modo demostración de tienda'),
    @('Fax', 'Disabled', 'Fax'),
    @('RemoteRegistry', 'Disabled', 'Registro remoto'),
    @('TrkWks', 'Disabled', 'Seguimiento de vínculos distribuidos'),
    @('WpcMonSvc', 'Disabled', 'Control parental'),
    @('wisvc', 'Disabled', 'Programa Windows Insider'),
    @('AJRouter', 'Disabled', 'Enrutador AllJoyn'),
    @('SEMgrSvc', 'Disabled', 'Pagos y NFC'),
    @('WMPNetworkSvc', 'Disabled', 'Red del Reproductor de Windows Media'),
    @('WerSvc', 'Manual', 'Informe de errores de Windows'),
    @('PcaSvc', 'Manual', 'Asistente de compatibilidad de programas'),
    @('PhoneSvc', 'Manual', 'Servicio telefónico'),
    @('icssvc', 'Manual', 'Zona con cobertura inalámbrica móvil'),
    @('edgeupdate', 'Manual', 'Actualizador de Edge'),
    @('edgeupdatem', 'Manual', 'Actualizador de Edge (2)')
)
function T-SvcSafe {
    Step 'Servicios innecesarios'
    foreach ($s in $Script:SvcSafe) { Set-Svc $s[0] $s[1] $s[2] }
    Disable-Task '\Microsoft\Windows\Maps\' 'MapsUpdateTask'
    Disable-Task '\Microsoft\Windows\Maps\' 'MapsToastTask'
}
function T-SysMain   { Step 'SysMain (Superfetch)';  Set-Svc 'SysMain' 'Disabled' 'SysMain / Superfetch' }
function T-WSearch   { Step 'Indexado de búsqueda';  Set-Svc 'WSearch' 'Disabled' 'Windows Search (indexado)' }
function T-Spooler   { Step 'Cola de impresión';     Set-Svc 'Spooler' 'Manual' 'Cola de impresión' }
function T-Bluetooth { Step 'Bluetooth';             Set-Svc 'bthserv' 'Manual' 'Soporte de Bluetooth' }
function T-Xbox {
    Step 'Servicios de Xbox'
    foreach ($s in 'XblAuthManager', 'XblGameSave', 'XboxNetApiSvc', 'XboxGipSvc') { Set-Svc $s 'Manual' "Xbox ($s)" }
}

# ---------- bloatware
$Script:BloatCatalog = @(
    @{ P = 'Microsoft.BingNews';                     N = 'Noticias';                        D = $true }
    @{ P = 'Microsoft.BingWeather';                  N = 'El tiempo';                       D = $true }
    @{ P = 'Microsoft.GetHelp';                      N = 'Obtener ayuda';                   D = $true }
    @{ P = 'Microsoft.Getstarted';                   N = 'Sugerencias (Tips)';              D = $true }
    @{ P = 'Microsoft.MicrosoftSolitaireCollection'; N = 'Solitario';                       D = $true }
    @{ P = 'Microsoft.MicrosoftOfficeHub';           N = 'Office (anuncio de Microsoft 365)'; D = $true }
    @{ P = 'Microsoft.Office.OneNote';               N = 'OneNote para Windows 10';         D = $true }
    @{ P = 'Microsoft.People';                       N = 'Contactos';                       D = $true }
    @{ P = 'Microsoft.SkypeApp';                     N = 'Skype (ya no existe)';            D = $true }
    @{ P = 'Microsoft.WindowsFeedbackHub';           N = 'Centro de opiniones';             D = $true }
    @{ P = 'Microsoft.WindowsMaps';                  N = 'Mapas';                           D = $true }
    @{ P = 'Microsoft.ZuneMusic';                    N = 'Groove Música';                   D = $true }
    @{ P = 'Microsoft.ZuneVideo';                    N = 'Películas y TV';                  D = $true }
    @{ P = 'Microsoft.Microsoft3DViewer';            N = 'Visor 3D';                        D = $true }
    @{ P = 'Microsoft.MSPaint';                      N = 'Paint 3D';                        D = $true }
    @{ P = 'Microsoft.Print3D';                      N = 'Print 3D';                        D = $true }
    @{ P = 'Microsoft.MixedReality.Portal';          N = 'Portal de Realidad Mixta';        D = $true }
    @{ P = 'Microsoft.Wallet';                       N = 'Microsoft Pay';                   D = $true }
    @{ P = 'Microsoft.Messaging';                    N = 'Mensajes';                        D = $true }
    @{ P = 'Microsoft.OneConnect';                   N = 'Planes móviles';                  D = $true }
    @{ P = 'Microsoft.windowscommunicationsapps';    N = 'Correo y Calendario (descontinuado)'; D = $true }
    @{ P = 'Microsoft.549981C3F5F10';                N = 'Cortana';                         D = $true }
    @{ P = 'Microsoft.Todos';                        N = 'Microsoft To Do';                 D = $true }
    @{ P = 'Microsoft.PowerAutomateDesktop';         N = 'Power Automate';                  D = $true }
    @{ P = 'Clipchamp.Clipchamp';                    N = 'Clipchamp';                       D = $true }
    @{ P = 'MicrosoftTeams';                         N = 'Teams (personal)';                D = $true }
    @{ P = 'MSTeams';                                N = 'Teams';                           D = $true }
    @{ P = 'Microsoft.Copilot';                      N = 'Copilot';                         D = $true }
    @{ P = 'Microsoft.XboxApp';                      N = 'Xbox Console Companion';          D = $true }
    @{ P = 'Microsoft.XboxGamingOverlay';            N = 'Xbox Game Bar';                   D = $true }
    @{ P = 'Microsoft.XboxGameOverlay';              N = 'Xbox Game Overlay';               D = $true }
    @{ P = 'Microsoft.XboxSpeechToTextOverlay';      N = 'Xbox voz a texto';                D = $true }
    @{ P = 'Microsoft.Xbox.TCUI';                    N = 'Xbox TCUI (lo usan algunos juegos)'; D = $false }
    @{ P = 'Microsoft.XboxIdentityProvider';         N = 'Xbox Identity (inicio de sesión en juegos)'; D = $false }
    @{ P = 'Microsoft.GamingApp';                    N = 'Xbox (app nueva)';                D = $false }
    @{ P = 'Microsoft.YourPhone';                    N = 'Tu teléfono / Enlace móvil';      D = $false }
    @{ P = 'Microsoft.WindowsAlarms';                N = 'Alarmas y reloj';                 D = $false }
    @{ P = 'Microsoft.WindowsSoundRecorder';         N = 'Grabadora de voz';                D = $false }
    @{ P = 'Microsoft.MicrosoftStickyNotes';         N = 'Notas rápidas';                   D = $false }
    @{ P = '*CandyCrush*';                           N = 'Candy Crush';                     D = $true }
    @{ P = '*BubbleWitch*';                          N = 'Bubble Witch';                    D = $true }
    @{ P = '*king.com*';                             N = 'Juego de King';                   D = $true }
    @{ P = '*MarchofEmpires*';                       N = 'March of Empires';                D = $true }
    @{ P = '*HiddenCity*';                           N = 'Hidden City';                     D = $true }
    @{ P = '*Asphalt*';                              N = 'Asphalt';                         D = $true }
    @{ P = '*FarmVille*';                            N = 'FarmVille';                       D = $true }
    @{ P = '*Disney*';                               N = 'Disney+';                         D = $true }
    @{ P = '*Facebook*';                             N = 'Facebook';                        D = $true }
    @{ P = '*Instagram*';                            N = 'Instagram';                       D = $true }
    @{ P = '*TikTok*';                               N = 'TikTok';                          D = $true }
    @{ P = '*Twitter*';                              N = 'Twitter / X';                     D = $true }
    @{ P = '*LinkedIn*';                             N = 'LinkedIn';                        D = $true }
    @{ P = '*PrimeVideo*';                           N = 'Prime Video';                     D = $true }
    @{ P = '*Netflix*';                              N = 'Netflix';                         D = $false }
    @{ P = '*Spotify*';                              N = 'Spotify';                         D = $false }
)
function Get-BloatInstalled {
    $pk = @(Get-AppxPackage -AllUsers -ErrorAction SilentlyContinue)
    $res = @{}
    foreach ($b in $Script:BloatCatalog) {
        foreach ($p in ($pk | Where-Object { $_.Name -like $b.P })) {
            if (-not $res.ContainsKey($p.Name)) {
                $res[$p.Name] = [pscustomobject]@{ Name = $p.Name; Friendly = $b.N; Default = $b.D }
            }
        }
    }
    return @($res.Values | Sort-Object @{ Expression = 'Default'; Descending = $true }, Friendly)
}
function Remove-Bloat([string[]]$Names) {
    if (-not $Names) { LogSkip 'No hay apps seleccionadas'; return }
    $prov = @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue)
    $i = 0
    foreach ($n in $Names) {
        $i++
        $Sync.Status = "Quitando $n ($i de $($Names.Count))"
        foreach ($p in @(Get-AppxPackage -AllUsers -Name $n -ErrorAction SilentlyContinue)) {
            try { Remove-AppxPackage -Package $p.PackageFullName -AllUsers -ErrorAction Stop; LogOk "Quitada: $n" }
            catch {
                try { Remove-AppxPackage -Package $p.PackageFullName -ErrorAction Stop; LogOk "Quitada: $n" }
                catch { LogSkip "No se pudo quitar $n" }
            }
        }
        foreach ($pp in ($prov | Where-Object { $_.DisplayName -eq $n })) {
            Remove-AppxProvisionedPackage -Online -PackageName $pp.PackageName -ErrorAction SilentlyContinue | Out-Null
        }
    }
}
function Test-OneDrive {
    (Test-Path "$env:LOCALAPPDATA\Microsoft\OneDrive\OneDrive.exe") -or (Test-Path "${env:ProgramFiles}\Microsoft OneDrive\OneDrive.exe") -or (Test-Path "${env:ProgramFiles(x86)}\Microsoft OneDrive\OneDrive.exe")
}
function Remove-OneDrive {
    Step 'Desinstalando OneDrive'
    Get-Process OneDrive -ErrorAction SilentlyContinue | Stop-Process -Force
    $setup = @("$env:SystemRoot\System32\OneDriveSetup.exe", "$env:SystemRoot\SysWOW64\OneDriveSetup.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($setup) { Start-Process $setup '/uninstall' -Wait; LogOk 'OneDrive desinstalado' }
    elseif (Ensure-Winget) { & $Script:WG uninstall --id Microsoft.OneDrive --silent --accept-source-agreements | Out-Null; LogOk 'OneDrive desinstalado' }
    else { LogSkip 'No se encontró el desinstalador de OneDrive' }
}

# ---------- winget / apps
function Ensure-Winget {
    $p = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\winget.exe'
    $found = @((Get-Command winget.exe -ErrorAction SilentlyContinue).Source, $p) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
    if ($found) { $Script:WG = $found; return $true }
    LogInfo 'winget no está disponible; intentando activarlo...'
    try { Add-AppxPackage -RegisterByFamilyName -MainPackage Microsoft.DesktopAppInstaller_8wekyb3d8bbwe -ErrorAction Stop; Start-Sleep -Seconds 3 } catch {}
    if (Test-Path $p) { $Script:WG = $p; LogOk 'winget activado'; return $true }
    LogInfo 'Descargando winget del GitHub oficial de Microsoft (puede tardar unos minutos)...'
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $tmp = Join-Path $env:TEMP 'optimizador-winget'
        New-Item -ItemType Directory -Force -Path $tmp | Out-Null
        $base = 'https://github.com/microsoft/winget-cli/releases/latest/download'
        Invoke-WebRequest "$base/DesktopAppInstaller_Dependencies.zip" -OutFile "$tmp\deps.zip" -UseBasicParsing
        Invoke-WebRequest "$base/Microsoft.DesktopAppInstaller_8wekyb3d8bbwe.msixbundle" -OutFile "$tmp\winget.msixbundle" -UseBasicParsing
        Expand-Archive "$tmp\deps.zip" -DestinationPath "$tmp\deps" -Force
        $arch = if ([Environment]::Is64BitOperatingSystem) { 'x64' } else { 'x86' }
        Get-ChildItem "$tmp\deps" -Recurse -Filter *.appx | Where-Object { $_.FullName -match "\\$arch\\" } | ForEach-Object {
            try { Add-AppxPackage -Path $_.FullName -ErrorAction Stop } catch {}
        }
        Add-AppxPackage -Path "$tmp\winget.msixbundle" -ErrorAction Stop
        Start-Sleep -Seconds 3
        if (Test-Path $p) { $Script:WG = $p; LogOk 'winget instalado'; return $true }
    } catch { LogWarn "No se pudo instalar winget: $($_.Exception.Message)" }
    LogWarn 'Abre Microsoft Store, actualiza "Instalador de aplicación" y vuelve a intentar.'
    Start-Process 'ms-windows-store://pdp/?productid=9NBLGGH4NNS1'
    return $false
}
function Install-Apps($Apps) {
    if (-not (Ensure-Winget)) { return }
    $i = 0; $n = @($Apps).Count
    foreach ($a in $Apps) {
        $i++
        $Sync.Progress = [int](($i - 1) / $n * 100)
        $Sync.Status = "Instalando $($a.Name) ($i de $n)..."
        LogInfo "Instalando $($a.Name)..."
        $wargs = @('install', '--id', $a.Id, '-e', '--accept-package-agreements', '--accept-source-agreements', '--silent', '--source', $a.Src)
        $out = & $Script:WG @wargs 2>&1 | Out-String
        $code = $LASTEXITCODE
        if ($code -eq 0) { LogOk "$($a.Name) instalado" }
        elseif ($out -match 'already installed|ya est|existing package|paquete existente|No available upgrade|No hay ninguna actualizaci') { LogSkip "$($a.Name) ya estaba instalado" }
        else {
            $last = ($out -split "`r?`n" | Where-Object { $_.Trim().Length -gt 3 -and $_ -notmatch '[█▒]' } | Select-Object -Last 1)
            LogWarn "$($a.Name): falló (código $code) $last"
        }
    }
    $Sync.Progress = 100
}
function Update-AllApps {
    if (-not (Ensure-Winget)) { return }
    Step 'Actualizando todas las apps (winget upgrade --all)'
    & $Script:WG upgrade --all --silent --accept-package-agreements --accept-source-agreements --include-unknown 2>&1 | ForEach-Object {
        $l = "$_".Trim()
        if ($l.Length -gt 3 -and $l -notmatch '[█▒]' -and $l -notmatch '^[\-\\|/ ]+$') { LogInfo $l }
    }
    LogOk 'Actualización terminada'
}

# ---------- programas de inicio
function Test-StartupEnabled([string]$Appr, [string]$Name) {
    if (-not (Test-Path $Appr)) { return $true }
    $v = (Get-Item $Appr).GetValue($Name)
    if ($v -is [byte[]] -and $v.Length -gt 0) { return (($v[0] -band 1) -eq 0) }
    return $true
}
function Get-StartupItems {
    $list = New-Object System.Collections.ArrayList
    $sa = 'Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved'
    $regs = @(
        @{ Run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run';             Appr = "HKCU:\$sa\Run";   Scope = 'Solo este usuario' },
        @{ Run = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run';             Appr = "HKLM:\$sa\Run";   Scope = 'Todos los usuarios' },
        @{ Run = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; Appr = "HKLM:\$sa\Run32"; Scope = 'Todos los usuarios (32 bits)' }
    )
    foreach ($r in $regs) {
        if (-not (Test-Path $r.Run)) { continue }
        $k = Get-Item $r.Run
        foreach ($n in $k.GetValueNames()) {
            if (-not $n) { continue }
            [void]$list.Add([pscustomobject]@{ Name = $n; Command = [string]$k.GetValue($n); Scope = $r.Scope; Appr = $r.Appr; Enabled = (Test-StartupEnabled $r.Appr $n) })
        }
    }
    $folders = @(
        @{ Dir = [Environment]::GetFolderPath('Startup');       Appr = "HKCU:\$sa\StartupFolder"; Scope = 'Carpeta Inicio (usuario)' },
        @{ Dir = [Environment]::GetFolderPath('CommonStartup'); Appr = "HKLM:\$sa\StartupFolder"; Scope = 'Carpeta Inicio (todos)' }
    )
    foreach ($f in $folders) {
        if (-not $f.Dir -or -not (Test-Path $f.Dir)) { continue }
        foreach ($file in (Get-ChildItem $f.Dir -File -ErrorAction SilentlyContinue | Where-Object Name -ne 'desktop.ini')) {
            [void]$list.Add([pscustomobject]@{ Name = $file.Name; Command = $file.FullName; Scope = $f.Scope; Appr = $f.Appr; Enabled = (Test-StartupEnabled $f.Appr $file.Name) })
        }
    }
    return $list
}
function Set-StartupItem($Item, [bool]$Enable) {
    if (-not (Test-Path $Item.Appr)) { New-Item -Path $Item.Appr -Force | Out-Null }
    $bytes = New-Object byte[] 12
    if ($Enable) { $bytes[0] = 2 }
    else { $bytes[0] = 3; [BitConverter]::GetBytes([DateTime]::Now.ToFileTime()).CopyTo($bytes, 4) }
    New-ItemProperty -Path $Item.Appr -Name $Item.Name -Value $bytes -PropertyType Binary -Force | Out-Null
}

# ---------- limpieza
function Invoke-Cleanup($o) {
    $drive = $env:SystemDrive.TrimEnd(':')
    $before = (Get-PSDrive $drive).Free
    if ($o.Temp) {
        Step 'Archivos temporales'
        foreach ($p in "$env:TEMP\*", "$env:SystemRoot\Temp\*", "$env:LOCALAPPDATA\CrashDumps\*",
                       "$env:ProgramData\Microsoft\Windows\WER\ReportArchive\*", "$env:ProgramData\Microsoft\Windows\WER\ReportQueue\*",
                       "$env:LOCALAPPDATA\Microsoft\Windows\INetCache\*") {
            Remove-Item -Path $p -Recurse -Force -ErrorAction SilentlyContinue
        }
        LogOk 'Temporales borrados'
    }
    if ($o.WU) {
        Step 'Caché de Windows Update'
        Stop-Service wuauserv, bits -Force -ErrorAction SilentlyContinue
        Remove-Item "$env:SystemRoot\SoftwareDistribution\Download\*" -Recurse -Force -ErrorAction SilentlyContinue
        Start-Service wuauserv, bits -ErrorAction SilentlyContinue
        LogOk 'Descargas viejas de Windows Update borradas'
    }
    if ($o.DO) {
        Step 'Caché de Optimización de distribución'
        try { Delete-DeliveryOptimizationCache -Force -ErrorAction Stop; LogOk 'Caché borrada' } catch { LogSkip 'No disponible en este equipo' }
    }
    if ($o.Browsers) {
        Step 'Caché de navegadores'
        if (Get-Process chrome, msedge, brave, firefox, opera -ErrorAction SilentlyContinue) {
            LogWarn 'Hay navegadores abiertos: ciérralos y vuelve a limpiar para borrar su caché.'
        } else {
            foreach ($base in "$env:LOCALAPPDATA\Google\Chrome\User Data", "$env:LOCALAPPDATA\Microsoft\Edge\User Data", "$env:LOCALAPPDATA\BraveSoftware\Brave-Browser\User Data") {
                if (-not (Test-Path $base)) { continue }
                Get-ChildItem $base -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                    foreach ($c in 'Cache', 'Code Cache', 'GPUCache') { Remove-Item (Join-Path $_.FullName "$c\*") -Recurse -Force -ErrorAction SilentlyContinue }
                }
            }
            Remove-Item "$env:LOCALAPPDATA\Mozilla\Firefox\Profiles\*\cache2\*" -Recurse -Force -ErrorAction SilentlyContinue
            LogOk 'Caché de navegadores borrada (no se borran contraseñas ni historial)'
        }
    }
    if ($o.Bin) { Step 'Papelera'; Clear-RecycleBin -Force -ErrorAction SilentlyContinue; LogOk 'Papelera vaciada' }
    if ($o.Dism) {
        Step 'Componentes viejos de Windows (DISM, 5-20 min)'
        & dism.exe /Online /Cleanup-Image /StartComponentCleanup /NoRestart | Out-Null
        LogOk 'Componentes limpiados'
    }
    $mb = [math]::Round(((Get-PSDrive $drive).Free - $before) / 1MB)
    if ($mb -gt 0) { LogOk "Espacio liberado: $mb MB" }
}

# ---------- deshacer
function Restore-All {
    if (-not (Test-Path $Script:BackupFile)) { LogWarn 'No hay respaldo: el optimizador todavía no ha cambiado nada.'; return }
    Step 'Restaurando servicios'
    foreach ($name in @($Script:Backup.Services.Keys)) {
        $s = $Script:Backup.Services[$name]
        $rp = "HKLM:\SYSTEM\CurrentControlSet\Services\$name"
        if (-not (Test-Path $rp)) { continue }
        try {
            Set-ItemProperty -Path $rp -Name Start -Value ([int]$s.Start) -Type DWord -ErrorAction Stop
            if ($null -ne $s.Delayed) { Set-ItemProperty -Path $rp -Name DelayedAutostart -Value ([int]$s.Delayed) -Type DWord }
            LogOk "Servicio restaurado: $name"
        } catch { LogWarn "No se pudo restaurar $name" }
    }
    Step 'Restaurando registro'
    foreach ($k in @($Script:Backup.Registry.Keys)) {
        $r = $Script:Backup.Registry[$k]
        try {
            if ($r.Exists) {
                $val = $r.Value
                if ($r.Type -eq 'Binary') { $val = [Convert]::FromBase64String($r.Value) }
                if (-not (Test-Path $r.Path)) { New-Item -Path $r.Path -Force | Out-Null }
                New-ItemProperty -Path $r.Path -Name $r.Name -Value $val -PropertyType $r.Type -Force | Out-Null
            } else {
                Remove-ItemProperty -Path $r.Path -Name $r.Name -ErrorAction SilentlyContinue
            }
        } catch { LogWarn "No se pudo restaurar $k" }
    }
    LogOk "$($Script:Backup.Registry.Count) valores del registro restaurados"
    Step 'Restaurando tareas y energía'
    foreach ($k in @($Script:Backup.Tasks.Keys)) {
        $t = $Script:Backup.Tasks[$k]
        if ($t.State -ne 'Disabled') { Enable-ScheduledTask -TaskPath $t.Path -TaskName $t.Name -ErrorAction SilentlyContinue | Out-Null }
    }
    $m = $Script:Backup.Misc
    if ($m.ContainsKey('PowerScheme')) { powercfg /setactive $m['PowerScheme'] 2>$null | Out-Null }
    if ($m.ContainsKey('Hibernate') -and $m['Hibernate']) { powercfg -h on }
    if ($m.ContainsKey('Ntfs')) { fsutil behavior set disablelastaccess ([int]$m['Ntfs']) | Out-Null }
    Move-Item $Script:BackupFile ('{0}.restaurado_{1:yyyyMMdd_HHmmss}' -f $Script:BackupFile, (Get-Date)) -Force
    $Script:Backup = New-EmptyBackup
    $Script:BackupDirty = $false
    LogOk 'Todo regresó a como estaba. Reinicia el equipo. Las apps quitadas se reinstalan desde Microsoft Store.'
}
}   # ---------------- fin del motor

. $Engine   # la interfaz tambien usa algunas funciones del motor (hardware, inicio)

# =====================================================================================
#  CATALOGOS
# =====================================================================================
$HW = Get-HwInfo
$recSysMain = $HW.EsHDD -or ($HW.RAMGB -lt 6 -and -not $HW.EsSSD)

# Tonos de iconos: fondo, color del icono
$Script:Tones = @{
    violet = @('#241D40', '#B79CFF'); blue  = @('#132A3D', '#7DD3FC'); amber = @('#33270F', '#FBBF24')
    green  = @('#12301F', '#4ADE80'); pink  = @('#36182C', '#F472B6'); teal  = @('#0F2F2C', '#2DD4BF')
    red    = @('#37181F', '#FB7185'); indigo = @('#1C2142', '#A5B4FC'); gray = @('#1D232C', '#8B95A5')
}
$Script:GroupInfo = @{
    'Privacidad y anuncios' = @{ Icon = 0xEA18; Tone = 'violet'; Sub = 'Menos procesos mandando datos y menos uso de disco e internet.' }
    'Barra de tareas'       = @{ Icon = 0xE71D; Tone = 'blue';   Sub = 'Widgets y botones que consumen RAM sin que los uses.' }
    'Segundo plano'         = @{ Icon = 0xE9F5; Tone = 'amber';  Sub = 'Cosas que corren aunque no las abras.' }
    'Rendimiento'           = @{ Icon = 0xE945; Tone = 'green';  Sub = 'Ajustes de sistema, energía y disco.' }
    'Servicios'             = @{ Icon = 0xE713; Tone = 'pink';   Sub = 'Servicios de Windows que no necesitas. Ninguno es crítico.' }
}

$Script:Tweaks = @(
    [pscustomobject]@{ Id = 'Telemetry';    Icon = 0xE9D9; Group = 'Privacidad y anuncios'; Rec = $true;  Name = 'Telemetría al mínimo';            Desc = 'Apaga DiagTrack y las tareas que mandan datos a Microsoft. CompatTelRunner es de lo que más satura el disco.' }
    [pscustomobject]@{ Id = 'Ads';          Icon = 0xE8EC; Group = 'Privacidad y anuncios'; Rec = $true;  Name = 'Quitar anuncios y sugerencias';   Desc = 'Sin Candy Crush instalándose solo ni "sugerencias" en Inicio, pantalla de bloqueo o Configuración.' }
    [pscustomobject]@{ Id = 'Activity';     Icon = 0xE81C; Group = 'Privacidad y anuncios'; Rec = $true;  Name = 'Historial de actividad';          Desc = 'Desactiva la Línea de tiempo y el envío del historial de actividad.' }
    [pscustomobject]@{ Id = 'Search';       Icon = 0xE721; Group = 'Privacidad y anuncios'; Rec = $true;  Name = 'Búsqueda sin Bing ni Cortana';    Desc = 'La búsqueda de Inicio solo busca en el equipo: más rápida y sin internet.' }
    [pscustomobject]@{ Id = 'NewsFeed';     Icon = 0xE774; Group = 'Barra de tareas';       Rec = $true;  Name = 'Quitar Noticias e intereses';     Desc = 'El clima y noticias de la barra corre sobre Edge WebView y usa 100-200 MB de RAM.' }
    [pscustomobject]@{ Id = 'Taskbar';      Icon = 0xE71D; Group = 'Barra de tareas';       Rec = $true;  Name = 'Barra de tareas limpia';          Desc = 'Oculta Meet Now, Contactos, Cortana y Vista de tareas. La búsqueda queda como icono.' }
    [pscustomobject]@{ Id = 'Copilot';      Icon = 0xE8BD; Group = 'Barra de tareas';       Rec = $true;  Name = 'Desactivar Copilot';              Desc = 'Quita Copilot de la barra y del sistema.' }
    [pscustomobject]@{ Id = 'BgApps';       Icon = 0xE9F5; Group = 'Segundo plano';         Rec = $true;  Name = 'Apps en segundo plano';           Desc = 'Correo, Fotos, Xbox, etc. dejan de correr ocultas. Sus notificaciones pueden llegar tarde.' }
    [pscustomobject]@{ Id = 'Edge';         Icon = 0xE909; Group = 'Segundo plano';         Rec = $true;  Name = 'Edge no se queda abierto';        Desc = 'Desactiva el "Impulso de inicio" y el modo en segundo plano de Edge.' }
    [pscustomobject]@{ Id = 'GameDVR';      Icon = 0xE7FC; Group = 'Segundo plano';         Rec = $true;  Name = 'Desactivar Game DVR';             Desc = 'Deja de grabar juegos en segundo plano (baja FPS). El Modo Juego sigue activo.' }
    [pscustomobject]@{ Id = 'DeliveryOpt';  Icon = 0xE895; Group = 'Segundo plano';         Rec = $true;  Name = 'No compartir actualizaciones';    Desc = 'Windows Update deja de usar tu internet para subir actualizaciones a otras PCs.' }
    [pscustomobject]@{ Id = 'Visual';       Icon = 0xE771; Group = 'Rendimiento';           Rec = $true;  Name = 'Efectos visuales: rendimiento';   Desc = 'Quita animaciones, sombras y desvanecidos. Conserva texto suavizado y miniaturas.' }
    [pscustomobject]@{ Id = 'Transparency'; Icon = 0xE790; Group = 'Rendimiento';           Rec = $true;  Name = 'Quitar transparencias';           Desc = 'Menos trabajo para la gráfica integrada.' }
    [pscustomobject]@{ Id = 'Power';        Icon = 0xE945; Group = 'Rendimiento';           Rec = $true;  Name = 'Plan Alto rendimiento';           Desc = 'El procesador no baja su velocidad. Ideal conectado a la corriente.' }
    [pscustomobject]@{ Id = 'Priority';     Icon = 0xE734; Group = 'Rendimiento';           Rec = $true;  Name = 'Prioridad a la ventana activa';   Desc = 'El programa que estás usando recibe más tiempo de procesador.' }
    [pscustomobject]@{ Id = 'StartupDelay'; Icon = 0xE7E8; Group = 'Rendimiento';           Rec = $true;  Name = 'Inicio sin retraso';              Desc = 'Quita la espera artificial antes de abrir los programas de inicio.' }
    [pscustomobject]@{ Id = 'Ntfs';         Icon = 0xE74E; Group = 'Rendimiento';           Rec = $true;  Name = 'Menos escrituras al disco';       Desc = 'NTFS deja de guardar la fecha de último acceso de cada archivo.' }
    [pscustomobject]@{ Id = 'Svchost';      Icon = 0xE770; Group = 'Rendimiento';           Rec = $true;  Name = 'Agrupar procesos svchost';        Desc = 'Los servicios se agrupan en menos procesos: menos RAM usada.' }
    [pscustomobject]@{ Id = 'Hibernate';    Icon = 0xE708; Group = 'Rendimiento';           Rec = $false; Name = 'Desactivar hibernación';          Desc = 'Libera en disco tanto espacio como RAM tengas, pero quita el Inicio rápido.' }
    [pscustomobject]@{ Id = 'SvcSafe';      Icon = 0xE713; Group = 'Servicios';             Rec = $true;  Name = 'Servicios innecesarios';          Desc = 'Mapas, Fax, Demo de tienda, Registro remoto, Control parental, Insider, NFC y otros.' }
    [pscustomobject]@{ Id = 'SysMain';      Icon = 0xE9D2; Group = 'Servicios';             Rec = $recSysMain; Name = 'Desactivar SysMain';        Desc = 'Principal causa del "disco al 100%" en discos mecánicos. En SSD no hace falta.' }
    [pscustomobject]@{ Id = 'WSearch';      Icon = 0xE721; Group = 'Servicios';             Rec = $HW.EsHDD; Name = 'Desactivar indexado';          Desc = 'Menos uso de disco. La búsqueda sigue funcionando, más lenta. Tip: instala Everything.' }
    [pscustomobject]@{ Id = 'Xbox';         Icon = 0xE7FC; Group = 'Servicios';             Rec = $true;  Name = 'Servicios de Xbox en manual';     Desc = 'Solo arrancan cuando abres un juego de Xbox o Game Pass.' }
    [pscustomobject]@{ Id = 'Spooler';      Icon = 0xE749; Group = 'Servicios';             Rec = $false; Name = 'Impresión en manual';             Desc = 'Márcalo solo si el cliente NO usa impresora.' }
    [pscustomobject]@{ Id = 'Bluetooth';    Icon = 0xE702; Group = 'Servicios';             Rec = $false; Name = 'Bluetooth en manual';             Desc = 'Márcalo solo si NO usa audífonos, mouse o bocinas Bluetooth.' }
)

# Logos de las apps (PNG 64x64 en base64, van dentro del script para funcionar sin internet)
$Script:AppLogos = @{
    'Microsoft.VCRedist.2015+.x64' = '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'
    'OBSProject.OBSStudio' = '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'
    'Opera.OperaGX' = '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'
    'ShareX.ShareX' = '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'
    'TheDocumentFoundation.LibreOffice' = 'iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAAAXNSR0IArs4c6QAAAARnQU1BAACxjwv8YQUAAAAJcEhZcwAADsMAAA7DAcdvqGQAAAIWSURBVHhe7do9S8NgFIbh58SCjtbJwUVwKNIW3QXp5AeOCgr+AAcXd0HFwdXB0d2lm6IOQulP0JbS0bGDYAVBhZjjkooejflomya+5976NC/Yi2aoBNA0TdPMjeTgVeGyMAEL5wSake/1JMYrgNPsSHanWqranbl4Vdxi4iMCjX4/4BGjCQtrdwt3dfnWb1ly8IpAm3378ABAGAFh+/Ht8Wy+Mp/53C0sBP7wAEDIscOrcvYq+DfgqrBPRHvuyzKAZ3FJdzHmQJhyX5Wzw9mNaqlq56/zOQtWBcC4OOEZMx/Ulmr7cv+tSADENHm7dHsvr+mm6Yvp8cxQpgJCzp0iI4QBCHwL9LvGSqNlv9slMJrutNq5HeqL9aYDpwSgJY51XWIAMCCERAFgAAiJA0DMCIkEQIwIiQVATAiJBkAMCIkHQJ8RUgGAsAiE9rfDf5QaAARAsG17lh1eGxseOxFHPUsVAHwQGiuNVm25Vv76a9Kv1AHAB0Fc6lsqAdBDhNQCoEcIqQaAB0L7pb0uLvMs9QD4iuDmkNP5x4pv/wIALoLcgvRvAKKmAHIwLQWQg2kpgBxMSwHkYFoKIAfTUgA5mJYCyMG0FEAOpqUAcjAtBZCDaSmAHExLAeRgWgogB9MyHiDS0+IgHLPDT/KaQdf5+8I8LR4GYJeIDuWexMIABL4FmLgc9Vm8OGPwAzHdyF3TNE3TfvYBssVyS6ThEIMAAAAASUVORK5CYII='
    'VideoLAN.VLC' = 'iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAAAXNSR0IArs4c6QAAAARnQU1BAACxjwv8YQUAAAAJcEhZcwAADsMAAA7DAcdvqGQAAAP8SURBVHhe7dpBaBxVHMfx739aZLfsYQ8r9LCFHvTgIRAwhwgVPVSMWLBgwYtHhUo9eCi6myJLELtbG1gKgha8efDiwYNgxEAFC1b0UKGHQHsI2EMgBXsoZjTZ+XvYSbr9ZzOZmcwbV/o+EML+5iW78983b96bGfA8z/MeX2KDMkRd3gTOIRyNoy0irgTzfGqaOld6AbTLcRVuCxzetQ2eC1rcsLlLgQ1cU+H0uJ0HQHjDRq6VXgDgVRvsUE7ZyLVSDwHtU9e/Wd+zBwA6YCq4wC2bu1JqD9CQU0k7D0DAaRu5VGoBErv/Q2naFKbUAojwu8JNmzM8AzxQWBa4are5VOoYsE071HiCJgFHVQglYFXeZ8228zzP8zzv/y3q8Z52qNh8P9qhEvX4KM/fZuF0IhRd5CkJuK3KmghXVFiWv7gpC2zZtsQ7TYVZhZeBt0RooLwkbZZt26K4LUCP8wKXRzOFB8A9IISd2d/x+HfTLpYUvghavD2aFcltAbr8JMIJm2ehyt2gzTGbF8VZAXSRBlus2zyn56XFdRsWwdlqUDeLW9fHY4ITzgqAFLquP2ODojg5BLRDTausC8WdwjTi6WCeOzY/KDc94Agni9x5AAnc9AInBVDldZsdlCrP2qwITgogcDU+3xdCYQWlbfMiuClAi+uiTCl8a7dloXBflQ9lgykXxz+uBsFR8XT4jMILKNPy8H7gLjqcHa4AN0T5hZCvZaG4njSO8wJY2qFGhQaHqDOgDkDEGgGhtFm17T3PrQMdAtElZiSitv1a2vz4aAs3oh6zosN5hgqhbPDbXkvs/eQ+C0RdvhLlV4RrCNdU6Ns2Dn2w/b4CP2uVH2yDtHIVQBdpILtmZvfMaye0w2GUxmgm8KJ+wvRolla+AmwyZy9cCJyMepwfzVzQI/THXWPQQb5nC3IVAHjNBgyLcDm+jpd8CzwH7VOPenwpyrt2W2zsZ9pP5kFQO1Tild7O4GfFd4A/lg2+yTs4bdNFGrrJWeBc0iSK4fseC1rctXmSzAWILjInAd/ZfBxV1hCWgO8ZcEv+4Y4sENp2o7RPnZBpFWbiZwVO2MNtLxrxTjDP5zZPkr0APT4TOGvztBRWgfvxz6gmSm2/bzmJwlLQ4hWbJ8legC5/iNC0+SRQCGWDJ7OsHzINgtElZiZ15xl+mxWtMmfzJJkKgOYbaUuW6TNmKwD5zrWlUuaynIZTFyDq0RTyzbbKJEKDKrM230vqAhAVd53fNc1wqKYvQJD+n/7nJP2Xleo0GF/n/zPthGQiDHhGLrBiYytVD9BqikdcJ82hdL0gVQHKfny1CKrpPnPaAuxafk66cUvmcdIWYMkGk+6g9yQ8z/O8x8G/X2INdFFqhV4AAAAASUVORK5CYII='
    '7zip.7zip' = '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'
    '9NCBCSZSJRSB' = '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'
    '9NKSQGP7F2NH' = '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'
    'Adobe.Acrobat.Reader.64-bit' = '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'
    'AnyDeskSoftwareGmbH.AnyDesk' = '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'
    'Audacity.Audacity' = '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'
    'Brave.Brave' = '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'
    'Discord.Discord' = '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'
    'EclipseAdoptium.Temurin.21.JRE' = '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'
    'EpicGames.EpicGamesLauncher' = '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'
    'Git.Git' = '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'
    'Google.Chrome' = 'iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAAAXNSR0IArs4c6QAAAARnQU1BAACxjwv8YQUAAAAJcEhZcwAADsMAAA7DAcdvqGQAAA9/SURBVHhe7VttcBXXeX7es7t3de/VBxISCFvoG0QCFvoAKkQCOBhjj+3EdY0Tm2aSxk5M3TCTdmKn/eHMxJ3OtCbuuKGTiTt229DYxHbtqU3t1MalsaEgB4EgMQQhIZAAgZCQkNDXvXf3vP2xu3f37l4JCZSETniYZc95391zzvO87zm7ZyUBN3ETN/H7DPIbZgqvbYTScKYolEiEQobIKNMJqyShVoAWAlQMwmwQRUAAMY+A0CcguhhoZaAlpGHv6LB2RtO0eNP8pvhDr8P09zETmFEBGKAj1dWRXNUsjKvyNgW0gQl3ClA5wemNQG7FLqfakzbmNhK0C6D3VVN8IqPGhcJdvxwlgJ27rhczJsC+hoZwgXm5RgBrwPR5IqohQthhc00C2BcQeAygwwDeVog+jMf1w8VNTWOeq64Z1y0AA3RqxYJqNtUHQLgHxNUE0qyBuwyvT4DkJQkCfsXAuwz1zVs/aj58vdlwXQKcrC/PMaE9TESbBGg5CDqSPGdeALIdDMQF6IApsCPB5stlHx657LljWrhmAU7UVVaAxFMEuh9EBcIz0t+0AHY7zIQ+knhLSmVr0d4DJzx3TRnXIgC1Ll+wVJjiWQBrSZAGa9jJ1n4bArj9cYJBe1WBbxfsPtQy3SkxLQEYECdrq+ok+AUiqiPykv5dCeCU+TAzNheuOXSAvgeZvP8qEH7DJKCTtVV1kvASEdX5nb97UA0RXry0p34ZTyOwUxbgaHVljcn8AgHVft+NA7HEYLzQu3pZjd8zEaYkwIm6ygpFEc8S4QaMfCqIqIYV3tqzprbS70uHqwpwsr48BxJPCeY1ft8NC6LVUlGe6r+jPsfv8mNSARggU4qHmeh+kLXa/z+BJhhfSJjikautB5MKcKJmQTUzNgFU4Pfd6GBCARE/cnH98qV+nxcTqrPmX76SUdvW9eSGQ31/Wd4TiwQeRU455VHklD2PLyJACIhwhNWSMhletZr1pXWklZSxkjNLgSKBRL/BoycYQ03Mve+SHGsXMEYAdjaA9qOd2S177WDbl2ongRgRf18V5t/S7Rj3XJDERAJQ3U//8A/IxLa7m3trHtjfp2TGpM1n6gKACEr+HM5YWiuzHvgi9OpaITRtoj4BAGzGWQ7uZ9n9EmiwiRA/73m38RL1E2bblGpn5oNQ6Zva7cbH6V6S0g6m/u17IxjRtjDjr3NHEsoT75zjxV0jiuBpCKDrrC9ZytkbN3Fk9e1CqCoBQMxgXBqWGBhhjCWs8WRohLwoYXamgG5dBpYGy97/ZD73T+ChXxDxuN26Nxs89RSR3DozJ8B4WsszttEyjNoXJZFWgLod91eA6cdEtAoMLGsbSmx+96wajUuakgDhCEfWruNZX34UekWlAAkMxxgHTydwsCuBth4DFwZNXBm3BpmVQSjMUbBgjor6Eg31pRoydQJYQo4cl7Lr78G9O4mk91NA+rRPZkPSxCDIvQlSvxpeFzvpuQEAoPgNeG2jcoshP8OgLQA0AOjN0kThQNwo7YspVxUgFOLo7et51mN/SnppmQAJtPYY+MGuUfykaQy7jsVwrNvAucsSfcPWce6yROsFA4c6EzjUlUBHr4niPAX5WQpIm02ILgYSfcyj7SCYnk7tYnJMvrPtZ6YChfDRbfea7a+/njoNAk+BBuaQBG8gQhiwVIxrRK835tMVXUz+WYoI+m01POsrj0GfX0wggQ9bY3ji3wbxavMY2i4aiBmBaZhEzGC0XzTwWvMYnvjJIH7eGgNIQETKSRT/OZCzghnCJug9HLJ+u3WQEGGA73ywCCF/nwEBEkQhJlrvZBLbc6p3lq6+0ZA/6SZDyS/g7I2PsF5upf2HrTF869UhHL9gID4JcT/iBuP4BQPf+umQK0J0kRC3foOhz2OLszfaPiHS2Vmsp5EpCCCN8RIBqrT4OwuKdfqfJblqR4Ge8N8DABACoeo6GV39OQEitPYYeGbnMC4OTarZpOi9IvHMzmG09hiWCPn3COSslCA1TbThlpPZ4NoYtGA4Hi32NA+kE4BZWcVu+C0brAUnFiJ6Y8VsGtVEIJwUjnDOg1+EUFUajjH+ec8YOvomnzFTwak+Ey/tGcNwjEFCJeXWR5lFptV/2rRHGiEIRCBdl40pjacTAJJrvfyZXSEkEY7fGlEOVERNJsdqQS0plhnVtQIADp5O4OOO+LTSfiLEDcbHHXE0n7YTL2uFgshCM4XwpELYfhCYqdZ2JBEUgHmRm/4uAUeMobCgPVXZdCFbS2EXXbWWhRaimME42JVAV//1R9/BmX4TBzvjiBkMoYRI5N8lA9GeIPW9PlJ4oadZIJ0AEpgPT9SZnSywDBKEE4UZ4kBFlOOKmwUZtfUAgEvDEm09k6/200XMYLT1mOgbtteT7JU22XRPBNseyAgCgeb72w4IQIx8eCLuKJEUAowRXaF9FZk4kxdKslSLywAAAyOMC4MzF30HFwZNDIxY3VFkob3JmyTiSZ97sM3Ni4AAII54I+4WnZSwSu2FYeVAaVQ6C6Kam0cAMJbg5BveTGI45r46Q8tVpSS74iVq15NnZ1pYdWYRtZ1JBASQ0p34LnGPGFYJEsD7n86ms7M0z0rxWwJzILrWyWcDfEI4NhcBAYhoGCnk7ah7xbCF6M/SlJ8tyZZjmmDz8oCEvbHJygh2dL3IzCCEnY1k4pIpku/eUxHCvo84sBkKCACJS8m5bxN3ou6cknVm7K2MimPzdDNx+hQAIC9qbWxmGoXZCvKiNpHx9slXfEcIh7htI9Al25BEUABCF3zpniqGqwoDiGuK2LE8F72/bmEAmJ0psGCOmtzWzgR0lbBgroLZmdZweehjT1TTkLccHpGsQ7A447ZqISAAE1rdDJiYuDUjLFt7ga78+8AhKeNx1lVCfYmG+XkzlwXz8xTUl4SgqwRpxlle+kBYpOzHoEM0Sdb3eLR9kijw47OgAMwtVsEhOjFxdjOF3s7qCx0/fywOAPWlGhrKQwjNQBaEVEJDeQjLSq1vsjx4QGK0Q0kb8TRR9x6CYHHzICCAEPy/Kemfhrjt8f6HfkqIl1rfUQzT4Eyd8LXPhlGef/1ZUJav4GufCSNTJ0hpMF/czsSj1s/PCD6STh0+ESy7ULV9diWJgADaWOwMINu8UQds8k4xWbfFYMCUEs29x5T/7txvMjOq5qp4+r5MFGQFupgyCrIEvntfJqoKVTAz4n3vG+blZgUs00QcgYhbJ6vMjJODRrzT10VQgJ7hWXGAdmGCqFu8XeKuLoy+sX7acWwntQ90mpIZa6t0PP+lbCwqVKc1HUIqoapQxfNfysbaKh2SGf1DHcbIue2gxEVftP1HGjsRGPRBjp4V83QDpPskNvTeRjm75ZwKxhfI/iTmyXTAWhVS6nDEANA72k+DsRFZNbuUs/VMUZavYWVFCHEDGI0zRmIMc4JPBLpKKMtXcefiDDx9byaWlYYgmdE9dM7sbH9B5l3ZrUaEYS+ASCWcjLbPbo1wXEA8q5w/f+x7vk9iacOy+Ed3VbBK24mo0SXrErVgF3zrBQBkKDqvL1tlfn3pQ1SRV6IIIgzHGM2nEzjYGUdbj4kLgyaGY9YNmbrzUVRBfam14GXqBMmM9v5O84Oj2+Wy8TepLjygkv0G7N2nWHDKtt07TkaTEpJfFo297e71FtIKUL19fdSIKVuY6BkCrH2vj3iKEN7+bGdIaLx07qfMTUs+z3eUrFRVxf0s3uf7LB7WCLlRQr7ns7hhGvz+qX3mm0ffRFW8CY/P6VGiCqd+FbbP1liCdgCQzAZJ/q4axw/Ehp4R25lEWgEA0KIXNzQQi38EnJ8I+4lblRTiHiUYADFxQTSX6+YuNjctvo9rCz+taooWWHe8SJgJ2dx9VL5y9G0c7P5EyZHn5fOlPagMJxRf556zI4LfDoBlC0N8U1vdvZ98H3EwiQBoeO7B8GDW6F8x5HeIEPJwm1AM15NaFxCIqBlcMqvIWFe8QtbfsgSVuSWcm5EjAKB/7DK3DXTRwe5PsPv0fnHq8lllzBgnBSb+Yl5/4qtzr2jCJuptO0DWlw2SOQ7BWzVF+RvReDbtr9VNKAAAfOrFu2pZ8jaAGt1r0z8e3br1X2rdY/PWk2Xb4jMsyhg3Xq26KMJC2lnjIZzSGHsbBsCQEkyC90nBW/RV3YEXIAeTpuOvH/2vw1JiBzP3WZ1ag7b6tusTkU862PrnrdvtuLBsnip0SH6yaJDDCturvnPAt+r7D8tPgvqY6ZVQY/dht+EgJhUABI7pGS+D+S2WcD5HpI+6zdBLNLVu2fxRd0S13XadcXfeqLEqK65aZD3E/UcaIZiRAPAfWiT0crp578XkAgDo/JO3LpNQtjJjbyDqPuIWEbvuuGDZAlG3iXrbsf4BRSHD/PrcYZGy50/7jg+PEK6fCB+ZptxKyzoGPT2mxVUFAIDj3/jZCUH4NoOPBAbsIZ5SZ9ikvcSdaZSeOBhQmPmP54xwaYZUArs6L1Gi4K7POlpMIZ7MWHuuzWUwMaYkAAAc3/xeCwOPQ8qjToQ9LJKkLfjmNJyIe2/xEHdsYCzPisl1uTGhCaSJOoJieO2MXwlJm/VVnRMuen5MWQAA3Ha+8QALelQyH3EGbHPxXjZxqrtXpBJnyxYRUj6QP44iXaa+7k6Y+rZIVrlFSDxGu0812xdMCU5r0wFVbPtcLYTYCuCzzn4hQDxQd4k6ZetkFYiBe/LGze8UD9O8UJrHHrxKu2dmTjCwh01+MrTm5LR/VXY6GeCAT27ZfYgFNjP4xxKyF8ypGR9Y8GybpYA9RE8eMHBLyJR3zY5jnu489hBMe7LXRBCs1YR6QfhXacjN+pqTh6ZLHul2g1PFwDsd/dnri/eQgksEMYuZC4lI8T/PPTGfoA6EiHlDbowfnhsjXVjLuEPUQuqZgTgRfkHANlU3n9MaO7rtC6aNa5kCflDlP6yrMdj4IyHE3QzcRkSaFXEbyUC7EU+6mFGeYcq/qxjhuixTcZ3JVPFmjEHgT5jxriS8EVp5vOVqz/mrYSYEAAAUPdcQ1tVwLRNWM/g+ALVgCqeLODzrQ4gYj98ybvxZUUzRhPUWk3oxg8HjxDgipdypCvFzIOuQaLxB/mTGB5q7dX0kU8TnGQJLiOlOKLgDjAXOBcl1wEZ5RsJ8ZfEYFYRYpESfAZbyFAgfgPg9E/KXg+N0fs7aYyPXG3UvZloAFxs3KkUNZ0KhzMwQj42XSNZWgc1aAFXMKAY4H0SRHy4cja/PMwwh0AeJsyA+QYQWU8p9oZjoYD0co7NNcXroN/NnczdxEzfx+43/AxP4rv4iOe7ZAAAAAElFTkSuQmCC'
    'Microsoft.DotNet.DesktopRuntime.8' = 'iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAAAXNSR0IArs4c6QAAAARnQU1BAACxjwv8YQUAAAAJcEhZcwAADsMAAA7DAcdvqGQAAASzSURBVHhe7dhdaNVlHAfw7/f5n7OzLVNsZkKiWZbunLPpMIJeUISgF3VupoUQagTRTagEghCEF91EF2aiN4ZdSBRbNkWsbgwVovBt7uzNiUka+MKW6dqr5/98u1iz4zO3s50zZODzgd/Fc36/5/+HL+f/cg7geZ7neZ7neZ7neZ7neZ73AKH7wUhWJlKvwKIMAEApYnC0vaSj/ujRpWl3NlN1svEdSdNI9ZkwOP5dS+LMnV55/XR7O1h3945hGPzyWGHyxPWelg1SOMVtj8aBlrLPMtdjCyCe2k1yw8BKoHjYUpsONJVddmczVcUbT5OKS7gF4eO6lrLdg73qRGqBwF/v3jEcfRIVt6eBkyJmu93RqGtKFmWuTeYiG8FGCRQOFAsFvQaq6r1FJ6PurKMAYAxgAcggsxEGofn/mFnKIgIAoGJDeqOszHNjrAG4SBZB3HqlMzLT7eVCVlcl7QDtxntVGA1/mFrU22cNt7k9QTsAdQCAoH4L7XVnQLvRPeeYLoHK+Nk9AYN3MXCSEAAJGlnV3pjevna4e0FVvLGRRELCTQAf1TUndw72KsvrK4IwcnpgxWZr8f6BlsTxjO2jsqq0abGl9pJ4ElI3wPXfNydr3TlXjt8AAcBZABcAgAZvPNI+bTWgMQU6EeQYAEHyNwI/QegCSCtsq5zX+ow7OdHlGAAgqVtGXwFqAGAJzjGR9OY18WuT3NmJLOcAACBd0N9CcKegbhJRCMvTtmO5OzeR5RVASXuJ7S/qrYO4f+ATzlAQrq+a35zTpSDpCdDurEw0HHNrZbJhV67HHUleAQDAoVPPdheaoi2CvU4ioLAYQbjm1bltMXc2GxLFhiwPwJfcIswCRjHul1feAQDAN41PXYPMJkhpkMUA1sZifc+P9akgyErqEdDlFqReG1rr7snXuAQAAOmi3gMCawVZgglKb69Ipqa7c1lcBs1WA1S6BaMtCoML7oZ8jVsAh04t6gnE7RTOAwDI1RGLl5cs+Tny33tDVoTpksXp/U1lP7tVlyo/dfBcaae7J1/jFgBAGaoJNHsE3SI4ReDmkr9KZgEM3emJYhwDAGqak/+kpTqIRwQJRIUN8SGlXnd2ohjXAACgMJG4KGofxd8JGpDrQOb00/V+GBLAB3PbYlWlDW+uSqTeWr2w7VG3n01NDcPozc7DlvZHQX0EJ4Ea683wvhkSwKWCvj005lsrfp3u6/t0TbxxhjuTTe2fL/REjb4g1AJIAEf3OJRmG9rPq0sbj9yz4qkvl8cbZ7nb8jEkABArMPBSYmhYao3N6bd+bWrBOcnskjj6OzfxEMgKGCy9V1ngORhb7G7Lx5AAjFQ78MeC7QB0gkHsymCP4BVJrZJaBVy/Fr094vMtMnnyPgEHB/cAOk/gRuaMCYPeO8fMUoQuFhD9mfsHMTDdAC5IahVxjtSogh/y1Vz29JnHo9Ho60AIG+DYwVR5G0ABQPX8+iQMZgJAGPBiRar8/DZwxLezFeX1cyJpzAOAUCYdo2mraU5eGuxXzmt5OAj6Xrxr0zDIoLM4COv3NSzscnvLyv6YGkv/XSaqGMaEEWtSNc3Jq+6c53me53me53me53me53neA+1fLMEzXs3xf3sAAAAASUVORK5CYII='
    'Microsoft.VisualStudioCode' = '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'
    'Mozilla.Firefox' = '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'
    'Notepad++.Notepad++' = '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'
    'ONLYOFFICE.DesktopEditors' = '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'
    'OpenJS.NodeJS.LTS' = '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'
    'Python.Python.3.12' = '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'
    'qBittorrent.qBittorrent' = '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'
    'Telegram.TelegramDesktop' = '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'
    'Valve.Steam' = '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'
    'Zoom.Zoom' = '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'
    'Microsoft.VCRedist.2015+.x86' = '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'
}

$Script:CatIcons = @{
    'Navegadores' = 0xE774; 'Comunicación' = 0xE8BD; 'Multimedia' = 0xE768; 'Oficina' = 0xE8A5
    'Utilidades' = 0xE90F; 'Juegos' = 0xE7FC; 'Componentes' = 0xEA86; 'Desarrollo' = 0xEC7A
}
function App($Cat, $Name, $Id, $Src, $Ess, $Color, $Mono, $Desc) {
    [pscustomobject]@{ Cat = $Cat; Name = $Name; Id = $Id; Src = $Src; Ess = $Ess; Color = $Color; Mono = $Mono; Desc = $Desc }
}
$Script:AppCatalog = @(
    App 'Navegadores'  'Brave'           'Brave.Brave'                       'winget'  $true  '#FB542B' 'B'   'Rápido, bloquea anuncios. El mejor para poca RAM.'
    App 'Navegadores'  'Google Chrome'   'Google.Chrome'                     'winget'  $false '#4285F4' 'C'   'El más usado, pero el que más RAM consume.'
    App 'Navegadores'  'Firefox'         'Mozilla.Firefox'                   'winget'  $false '#FF7139' 'F'   'Independiente y privado.'
    App 'Navegadores'  'Opera GX'        'Opera.OperaGX'                     'winget'  $false '#FA1E4E' 'GX'  'Para gamers, con límite de RAM y CPU.'
    App 'Comunicación' 'Discord'         'Discord.Discord'                   'winget'  $false '#5865F2' 'D'   'Chat de voz y texto.'
    App 'Comunicación' 'WhatsApp'        '9NKSQGP7F2NH'                      'msstore' $false '#25D366' 'W'   'App oficial (Microsoft Store).'
    App 'Comunicación' 'Telegram'        'Telegram.TelegramDesktop'          'winget'  $false '#229ED9' 'T'   'Mensajería ligera.'
    App 'Comunicación' 'Zoom'            'Zoom.Zoom'                         'winget'  $false '#2D8CFF' 'Z'   'Videollamadas.'
    App 'Multimedia'   'VLC'             'VideoLAN.VLC'                      'winget'  $true  '#FF8800' 'V'   'Reproduce cualquier video o audio.'
    App 'Multimedia'   'Spotify'         '9NCBCSZSJRSB'                      'msstore' $false '#1DB954' 'S'   'Música (Microsoft Store).'
    App 'Multimedia'   'OBS Studio'      'OBSProject.OBSStudio'              'winget'  $false '#6E56CF' 'O'   'Grabar pantalla y transmitir.'
    App 'Multimedia'   'Audacity'        'Audacity.Audacity'                 'winget'  $false '#2F5BEA' 'A'   'Editor de audio.'
    App 'Oficina'      'ONLYOFFICE'      'ONLYOFFICE.DesktopEditors'         'winget'  $true  '#FF6F3D' 'OO'  'Igual a Word, Excel y PowerPoint. Gratis.'
    App 'Oficina'      'LibreOffice'     'TheDocumentFoundation.LibreOffice' 'winget'  $false '#18A303' 'LO'  'Suite de oficina completa y gratis.'
    App 'Oficina'      'SumatraPDF'      'SumatraPDF.SumatraPDF'             'winget'  $true  '#D9A400' 'PDF' 'Lector de PDF ultraligero.'
    App 'Oficina'      'Acrobat Reader'  'Adobe.Acrobat.Reader.64-bit'       'winget'  $false '#EC1C24' 'A'   'Lector de PDF de Adobe (pesado).'
    App 'Utilidades'   '7-Zip'           '7zip.7zip'                         'winget'  $true  '#3A7D44' '7z'  'Abre ZIP, RAR y 7z.'
    App 'Utilidades'   'Everything'      'voidtools.Everything'              'winget'  $HW.EsHDD '#E8912D' 'E' 'Encuentra cualquier archivo al instante.'
    App 'Utilidades'   'Notepad++'       'Notepad++.Notepad++'               'winget'  $false '#3FA34D' 'N++' 'Editor de texto avanzado.'
    App 'Utilidades'   'ShareX'          'ShareX.ShareX'                     'winget'  $false '#2DA0F0' 'SX'  'Capturas y grabación de pantalla.'
    App 'Utilidades'   'qBittorrent'     'qBittorrent.qBittorrent'           'winget'  $false '#2F67BA' 'qB'  'Torrents sin anuncios.'
    App 'Utilidades'   'AnyDesk'         'AnyDeskSoftwareGmbH.AnyDesk'       'winget'  $false '#EF443B' 'AD'  'Soporte remoto a tus clientes.'
    App 'Utilidades'   'CrystalDiskInfo' 'CrystalDewWorld.CrystalDiskInfo'   'winget'  $false '#1E88E5' 'CD'  'Revisa la salud del disco.'
    App 'Utilidades'   'HWiNFO'          'REALiX.HWiNFO'                     'winget'  $false '#E53935' 'HW'  'Temperaturas y detalle del hardware.'
    App 'Juegos'       'Steam'           'Valve.Steam'                       'winget'  $false '#2A475E' 'S'   'Tienda de juegos de PC.'
    App 'Juegos'       'Epic Games'      'EpicGames.EpicGamesLauncher'       'winget'  $false '#4B4B4B' 'E'   'Juegos gratis cada semana.'
    App 'Componentes'  'Visual C++ x64'  'Microsoft.VCRedist.2015+.x64'      'winget'  $true  '#68217A' 'C++' 'Lo piden casi todos los programas y juegos.'
    App 'Componentes'  'Visual C++ x86'  'Microsoft.VCRedist.2015+.x86'      'winget'  $true  '#68217A' 'C++' 'Versión de 32 bits.'
    App 'Componentes'  '.NET Desktop 8'  'Microsoft.DotNet.DesktopRuntime.8' 'winget'  $false '#512BD4' '.N'  'Para algunas apps modernas.'
    App 'Componentes'  'DirectX'         'Microsoft.DirectX'                 'winget'  $false '#107C10' 'DX'  'Componentes para juegos antiguos.'
    App 'Componentes'  'Java 21'         'EclipseAdoptium.Temurin.21.JRE'    'winget'  $false '#E76F00' 'J'   'Para Minecraft Java y programas Java.'
    App 'Desarrollo'   'VS Code'         'Microsoft.VisualStudioCode'        'winget'  $false '#007ACC' '<>'  'Editor de código.'
    App 'Desarrollo'   'Git'             'Git.Git'                           'winget'  $false '#F05032' 'G'   'Control de versiones.'
    App 'Desarrollo'   'Python 3.12'     'Python.Python.3.12'                'winget'  $false '#3776AB' 'Py'  'Lenguaje de programación.'
    App 'Desarrollo'   'Node.js LTS'     'OpenJS.NodeJS.LTS'                 'winget'  $false '#5FA04E' 'JS'  'JavaScript fuera del navegador.'
)

$Script:CleanOptions = @(
    [pscustomobject]@{ Id = 'Temp';     Icon = 0xE74D; Rec = $true;  Name = 'Archivos temporales';          Desc = 'Carpetas Temp, volcados de errores e informes viejos.' }
    [pscustomobject]@{ Id = 'WU';       Icon = 0xE895; Rec = $true;  Name = 'Caché de Windows Update';       Desc = 'Descargas de actualizaciones ya instaladas.' }
    [pscustomobject]@{ Id = 'DO';       Icon = 0xE896; Rec = $true;  Name = 'Optimización de distribución';  Desc = 'Copias de actualizaciones guardadas para compartir.' }
    [pscustomobject]@{ Id = 'Browsers'; Icon = 0xE774; Rec = $true;  Name = 'Caché de navegadores';          Desc = 'Chrome, Edge, Brave y Firefox. No borra contraseñas ni historial.' }
    [pscustomobject]@{ Id = 'Bin';      Icon = 0xE74D; Rec = $true;  Name = 'Vaciar papelera';               Desc = 'Borra definitivamente lo que hay en la papelera.' }
    [pscustomobject]@{ Id = 'Dism';     Icon = 0xE90F; Rec = $false; Name = 'Componentes viejos de Windows'; Desc = 'Limpieza profunda con DISM. Tarda de 5 a 20 minutos.' }
)

$Script:MetricDefs = @(
    @{ K = 'RamGB';        N = 'RAM en uso';           U = ' GB'; Better = 'down'; F = '0.00' }
    @{ K = 'Procesos';     N = 'Procesos abiertos';    U = '';    Better = 'down'; F = '0' }
    @{ K = 'Servicios';    N = 'Servicios corriendo';  U = '';    Better = 'down'; F = '0' }
    @{ K = 'Inicio';       N = 'Programas al iniciar'; U = '';    Better = 'down'; F = '0' }
    @{ K = 'DiscoLibreGB'; N = 'Espacio libre';        U = ' GB'; Better = 'up';   F = '0.0' }
)

# =====================================================================================
#  INTERFAZ (XAML)
# =====================================================================================
[xml]$Xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="emmdevcode PC Optimizer" Width="1240" Height="820" MinWidth="1060" MinHeight="680"
        WindowStartupLocation="CenterScreen" Background="#0B0D12" Foreground="#E6EAF0"
        FontFamily="Segoe UI" FontSize="13" UseLayoutRounding="True" TextOptions.TextFormattingMode="Display">
  <WindowChrome.WindowChrome>
    <WindowChrome CaptionHeight="52" ResizeBorderThickness="6" GlassFrameThickness="0" CornerRadius="0" UseAeroCaptionButtons="False"/>
  </WindowChrome.WindowChrome>
  <Window.Resources>
    <LinearGradientBrush x:Key="BrandGrad" StartPoint="0,0" EndPoint="1,1">
      <GradientStop Color="#8B5CF6" Offset="0"/><GradientStop Color="#3B82F6" Offset="1"/>
    </LinearGradientBrush>
    <LinearGradientBrush x:Key="BrandText" StartPoint="0,0" EndPoint="1,0">
      <GradientStop Color="#C4B5FD" Offset="0"/><GradientStop Color="#93C5FD" Offset="1"/>
    </LinearGradientBrush>

    <Style x:Key="H1" TargetType="TextBlock">
      <Setter Property="FontSize" Value="26"/><Setter Property="FontWeight" Value="Bold"/><Setter Property="Foreground" Value="#FFFFFF"/>
    </Style>
    <Style x:Key="Sub" TargetType="TextBlock">
      <Setter Property="Foreground" Value="#8B95A5"/><Setter Property="TextWrapping" Value="Wrap"/><Setter Property="Margin" Value="0,5,0,0"/>
    </Style>
    <Style x:Key="Label" TargetType="TextBlock">
      <Setter Property="Foreground" Value="#7C8798"/><Setter Property="FontSize" Value="11"/><Setter Property="FontWeight" Value="Bold"/>
    </Style>
    <Style x:Key="FieldLabel" TargetType="TextBlock">
      <Setter Property="Foreground" Value="#9AA4B2"/><Setter Property="FontSize" Value="12"/><Setter Property="Margin" Value="0,12,0,6"/>
    </Style>
    <Style x:Key="NavHeader" TargetType="TextBlock">
      <Setter Property="Foreground" Value="#4A5363"/><Setter Property="FontSize" Value="10.5"/><Setter Property="FontWeight" Value="Bold"/><Setter Property="Margin" Value="28,18,0,6"/>
    </Style>
    <Style x:Key="Card" TargetType="Border">
      <Setter Property="Background" Value="#12161D"/><Setter Property="BorderBrush" Value="#1F2630"/><Setter Property="BorderThickness" Value="1"/>
      <Setter Property="CornerRadius" Value="14"/><Setter Property="Padding" Value="20,18"/>
    </Style>
    <Style x:Key="Chip" TargetType="Border">
      <Setter Property="Width" Value="36"/><Setter Property="Height" Value="36"/><Setter Property="CornerRadius" Value="10"/>
    </Style>
    <Style x:Key="ChipGlyph" TargetType="TextBlock">
      <Setter Property="FontFamily" Value="Segoe MDL2 Assets"/><Setter Property="FontSize" Value="16"/>
      <Setter Property="HorizontalAlignment" Value="Center"/><Setter Property="VerticalAlignment" Value="Center"/>
    </Style>
    <Style x:Key="Pill" TargetType="Border">
      <Setter Property="Background" Value="#1A1F2B"/><Setter Property="BorderBrush" Value="#2A3242"/><Setter Property="BorderThickness" Value="1"/>
      <Setter Property="CornerRadius" Value="12"/><Setter Property="Padding" Value="10,4"/><Setter Property="Margin" Value="0,0,8,0"/>
    </Style>

    <Style x:Key="Nav" TargetType="RadioButton">
      <Setter Property="Foreground" Value="#8E98A8"/><Setter Property="Margin" Value="14,2"/><Setter Property="Cursor" Value="Hand"/><Setter Property="GroupName" Value="nav"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="bd" Background="Transparent" CornerRadius="10" Height="42">
              <Grid>
                <Border x:Name="bar" Width="3" HorizontalAlignment="Left" Margin="0,11" CornerRadius="2" Background="{StaticResource BrandGrad}" Visibility="Collapsed"/>
                <StackPanel Orientation="Horizontal" Margin="16,0,0,0" VerticalAlignment="Center">
                  <TextBlock x:Name="ico" Text="{TemplateBinding Tag}" FontFamily="Segoe MDL2 Assets" FontSize="15" Width="30" VerticalAlignment="Center"/>
                  <ContentPresenter VerticalAlignment="Center"/>
                </StackPanel>
              </Grid>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="bd" Property="Background" Value="#141922"/><Setter Property="Foreground" Value="#E6EAF0"/>
              </Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="bd" Property="Background" Value="#1A1C30"/><Setter TargetName="bar" Property="Visibility" Value="Visible"/>
                <Setter Property="Foreground" Value="#FFFFFF"/><Setter TargetName="ico" Property="Foreground" Value="#B79CFF"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="BtnPrimary" TargetType="Button">
      <Setter Property="Foreground" Value="#FFFFFF"/><Setter Property="Background" Value="{StaticResource BrandGrad}"/><Setter Property="BorderBrush" Value="Transparent"/>
      <Setter Property="BorderThickness" Value="0"/><Setter Property="Padding" Value="18,10"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="10" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="bd" Property="Opacity" Value="0.88"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="bd" Property="Opacity" Value="0.72"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="bd" Property="Opacity" Value="0.35"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="BtnSecondary" TargetType="Button" BasedOn="{StaticResource BtnPrimary}">
      <Setter Property="Background" Value="#161B24"/><Setter Property="BorderBrush" Value="#283040"/><Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Foreground" Value="#E6EAF0"/><Setter Property="FontWeight" Value="Normal"/>
    </Style>
    <Style x:Key="BtnDanger" TargetType="Button" BasedOn="{StaticResource BtnPrimary}">
      <Setter Property="Background" Value="#D93A4A"/>
    </Style>
    <Style x:Key="BtnCaption" TargetType="Button">
      <Setter Property="Foreground" Value="#8E98A8"/><Setter Property="Background" Value="Transparent"/><Setter Property="Width" Value="48"/>
      <Setter Property="FontFamily" Value="Segoe MDL2 Assets"/><Setter Property="FontSize" Value="10"/><Setter Property="WindowChrome.IsHitTestVisibleInChrome" Value="True"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="bd" Background="{TemplateBinding Background}"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="bd" Property="Background" Value="#1C222C"/><Setter Property="Foreground" Value="#FFFFFF"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="BtnClose" TargetType="Button" BasedOn="{StaticResource BtnCaption}">
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="bd" Background="{TemplateBinding Background}"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="bd" Property="Background" Value="#E81123"/><Setter Property="Foreground" Value="#FFFFFF"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Casilla simple -->
    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="#E6EAF0"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <StackPanel Orientation="Horizontal" Background="Transparent">
              <Border x:Name="box" Width="18" Height="18" CornerRadius="5" BorderThickness="1.5" BorderBrush="#465062" Background="#0F1318" Margin="0,0,9,0" VerticalAlignment="Center">
                <Path x:Name="chk" Data="M 2.5 7.5 L 6 11 L 12.5 3.5" Stroke="#FFFFFF" StrokeThickness="2.2" Visibility="Collapsed"/>
              </Border>
              <ContentPresenter VerticalAlignment="Center"/>
            </StackPanel>
            <ControlTemplate.Triggers>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="box" Property="Background" Value="{StaticResource BrandGrad}"/><Setter TargetName="box" Property="BorderThickness" Value="0"/>
                <Setter TargetName="chk" Property="Visibility" Value="Visible"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Tarjeta seleccionable -->
    <Style x:Key="CardCheck" TargetType="CheckBox">
      <Setter Property="Foreground" Value="#E6EAF0"/><Setter Property="Cursor" Value="Hand"/><Setter Property="Margin" Value="0,0,12,12"/><Setter Property="Padding" Value="14,14"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Border x:Name="card" Background="#12161D" BorderBrush="#1F2630" BorderThickness="1" CornerRadius="14" Padding="{TemplateBinding Padding}">
              <Grid>
                <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                <ContentPresenter VerticalAlignment="Top"/>
                <Border x:Name="dot" Grid.Column="1" Width="20" Height="20" CornerRadius="10" BorderThickness="1.5" BorderBrush="#3A4454" Background="Transparent" VerticalAlignment="Top" Margin="10,0,0,0">
                  <Path x:Name="chk" Data="M 5 10 L 8.5 13.5 L 15 6.5" Stroke="#FFFFFF" StrokeThickness="2" Visibility="Collapsed"/>
                </Border>
              </Grid>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="card" Property="BorderBrush" Value="#323C50"/><Setter TargetName="card" Property="Background" Value="#151A23"/>
              </Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="card" Property="BorderBrush" Value="#6366F1"/><Setter TargetName="card" Property="Background" Value="#16182B"/>
                <Setter TargetName="dot" Property="Background" Value="{StaticResource BrandGrad}"/><Setter TargetName="dot" Property="BorderThickness" Value="0"/>
                <Setter TargetName="chk" Property="Visibility" Value="Visible"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style TargetType="ProgressBar">
      <Setter Property="Height" Value="8"/><Setter Property="Foreground" Value="{StaticResource BrandGrad}"/><Setter Property="Background" Value="#1E2430"/><Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ProgressBar">
            <Grid ClipToBounds="True">
              <Border x:Name="PART_Track" Background="{TemplateBinding Background}" CornerRadius="4"/>
              <Border x:Name="PART_Indicator" Background="{TemplateBinding Foreground}" CornerRadius="4" HorizontalAlignment="Left"/>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style TargetType="TextBox">
      <Setter Property="Background" Value="#0E1117"/><Setter Property="Foreground" Value="#E6EAF0"/><Setter Property="BorderBrush" Value="#283040"/>
      <Setter Property="BorderThickness" Value="1"/><Setter Property="Padding" Value="11,0"/><Setter Property="CaretBrush" Value="#E6EAF0"/>
      <Setter Property="Height" Value="38"/><Setter Property="VerticalContentAlignment" Value="Center"/><Setter Property="SelectionBrush" Value="#6366F1"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="TextBox">
            <Border x:Name="bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="9">
              <ScrollViewer x:Name="PART_ContentHost" Margin="{TemplateBinding Padding}" VerticalAlignment="{TemplateBinding VerticalContentAlignment}"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="bd" Property="BorderBrush" Value="#6366F1"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style TargetType="ScrollBar">
      <Setter Property="Width" Value="8"/><Setter Property="MinWidth" Value="8"/><Setter Property="Background" Value="Transparent"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ScrollBar">
            <Track x:Name="PART_Track" IsDirectionReversed="True">
              <Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType="Thumb"><Border CornerRadius="4" Background="#262E3B" Margin="1"/></ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
            </Track>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
      <Style.Triggers>
        <Trigger Property="Orientation" Value="Horizontal">
          <Setter Property="Width" Value="Auto"/><Setter Property="MinWidth" Value="0"/><Setter Property="Height" Value="8"/><Setter Property="MinHeight" Value="8"/>
          <Setter Property="Template">
            <Setter.Value>
              <ControlTemplate TargetType="ScrollBar">
                <Track x:Name="PART_Track">
                  <Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType="Thumb"><Border CornerRadius="4" Background="#262E3B" Margin="1"/></ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
                </Track>
              </ControlTemplate>
            </Setter.Value>
          </Setter>
        </Trigger>
      </Style.Triggers>
    </Style>
  </Window.Resources>

  <Border x:Name="RootBorder" BorderBrush="#1F2630" BorderThickness="1" Background="#0B0D12">
    <Grid>
      <Grid.RowDefinitions><RowDefinition Height="52"/><RowDefinition Height="*"/></Grid.RowDefinitions>
      <Grid.ColumnDefinitions><ColumnDefinition Width="244"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>

      <!-- Barra de titulo -->
      <Border Grid.ColumnSpan="2" Background="#08090D" BorderBrush="#161B23" BorderThickness="0,0,0,1">
        <Grid>
          <StackPanel Orientation="Horizontal" VerticalAlignment="Center" Margin="20,0,0,0">
            <Border Width="30" Height="30" CornerRadius="8" Background="{StaticResource BrandGrad}">
              <TextBlock Text="&lt;/&gt;" FontFamily="Consolas" FontWeight="Bold" FontSize="12" Foreground="#FFFFFF" HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <TextBlock x:Name="TitleBrand" Text="emmdevcode" FontWeight="Bold" FontSize="15" Margin="12,0,0,0" VerticalAlignment="Center" Foreground="{StaticResource BrandText}"/>
            <TextBlock x:Name="TitleApp" Text="PC Optimizer" FontSize="14" Margin="7,0,0,0" VerticalAlignment="Center" Foreground="#8E98A8"/>
            <Border Background="#1A1C30" CornerRadius="5" Padding="7,1" Margin="10,0,0,0" VerticalAlignment="Center">
              <TextBlock x:Name="TitleVersion" Text="v2.1" FontSize="11" Foreground="#B79CFF"/>
            </Border>
          </StackPanel>
          <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
            <Border x:Name="TitleLic" Style="{StaticResource Pill}" VerticalAlignment="Center" Margin="0,0,14,0">
              <StackPanel Orientation="Horizontal">
                <Ellipse x:Name="LicDot0" Width="7" Height="7" Fill="#6B7686" VerticalAlignment="Center"/>
                <TextBlock x:Name="LicText0" Text="Windows" FontSize="11.5" Foreground="#C9D1DC" Margin="7,0,0,0"/>
              </StackPanel>
            </Border>
            <Button x:Name="BtnMin" Style="{StaticResource BtnCaption}" Content="&#xE921;"/>
            <Button x:Name="BtnMax" Style="{StaticResource BtnCaption}" Content="&#xE922;"/>
            <Button x:Name="BtnClose" Style="{StaticResource BtnClose}" Content="&#xE8BB;"/>
          </StackPanel>
        </Grid>
      </Border>

      <!-- Menu lateral -->
      <Border Grid.Row="1" Background="#08090D" BorderBrush="#161B23" BorderThickness="0,0,1,0">
        <DockPanel>
          <StackPanel DockPanel.Dock="Bottom" Margin="16,0,16,16">
            <Border Background="#10131A" CornerRadius="12" Padding="14,12" BorderBrush="#1A1F29" BorderThickness="1">
              <StackPanel Orientation="Horizontal">
                <Border Width="32" Height="32" CornerRadius="9" Background="#1C2142">
                  <TextBlock Text="&#xE7F8;" FontFamily="Segoe MDL2 Assets" FontSize="15" Foreground="#A5B4FC" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                </Border>
                <StackPanel Margin="10,0,0,0" VerticalAlignment="Center" Width="150">
                  <TextBlock x:Name="SideModel" Foreground="#C9D1DC" FontSize="12" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
                  <TextBlock x:Name="SideSpecs" Foreground="#6B7686" FontSize="11" Margin="0,2,0,0" TextTrimming="CharacterEllipsis"/>
                </StackPanel>
              </StackPanel>
            </Border>
            <TextBlock x:Name="SideBrand" HorizontalAlignment="Center" Margin="0,12,0,0" FontSize="11" Foreground="#4A5363"/>
          </StackPanel>
          <StackPanel>
            <TextBlock Text="GENERAL" Style="{StaticResource NavHeader}"/>
            <RadioButton x:Name="NavHome"    Style="{StaticResource Nav}" Tag="&#xE80F;" Content="Panel" IsChecked="True"/>
            <RadioButton x:Name="NavTweaks"  Style="{StaticResource Nav}" Tag="&#xE945;" Content="Optimizar"/>
            <RadioButton x:Name="NavBloat"   Style="{StaticResource Nav}" Tag="&#xE74D;" Content="Quitar bloatware"/>
            <RadioButton x:Name="NavApps"    Style="{StaticResource Nav}" Tag="&#xE896;" Content="Instalar apps"/>
            <TextBlock Text="MANTENIMIENTO" Style="{StaticResource NavHeader}"/>
            <RadioButton x:Name="NavStartup" Style="{StaticResource Nav}" Tag="&#xE7E8;" Content="Programas de inicio"/>
            <RadioButton x:Name="NavClean"   Style="{StaticResource Nav}" Tag="&#xE90F;" Content="Limpieza"/>
            <TextBlock Text="SERVICIO" Style="{StaticResource NavHeader}"/>
            <RadioButton x:Name="NavReport"  Style="{StaticResource Nav}" Tag="&#xE8A5;" Content="Reporte al cliente"/>
            <RadioButton x:Name="NavSystem"  Style="{StaticResource Nav}" Tag="&#xE770;" Content="Windows y respaldo"/>
          </StackPanel>
        </DockPanel>
      </Border>

      <!-- Contenido -->
      <Grid Grid.Row="1" Grid.Column="1">
        <Grid.RowDefinitions><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
        <Grid Margin="32,26,18,12">

          <!-- PANEL -->
          <ScrollViewer x:Name="PageHome" VerticalScrollBarVisibility="Auto">
            <StackPanel Margin="0,0,14,0">
              <TextBlock x:Name="HomeHello" Text="Panel" Style="{StaticResource H1}"/>
              <TextBlock Text="Estado del equipo en tiempo real y optimización con un clic." Style="{StaticResource Sub}"/>

              <Border Margin="0,20,0,0" CornerRadius="16" Padding="26,24" BorderThickness="1" BorderBrush="#3B3A7A">
                <Border.Background>
                  <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                    <GradientStop Color="#2A1E5C" Offset="0"/><GradientStop Color="#16234A" Offset="0.55"/><GradientStop Color="#101622" Offset="1"/>
                  </LinearGradientBrush>
                </Border.Background>
                <Grid>
                  <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                  <StackPanel VerticalAlignment="Center">
                    <TextBlock Text="Optimización recomendada" FontSize="21" FontWeight="Bold" Foreground="#FFFFFF"/>
                    <TextBlock x:Name="RecDesc" Foreground="#B8C0D0" TextWrapping="Wrap" Margin="0,6,24,14"/>
                    <WrapPanel>
                      <Border Style="{StaticResource Pill}" Background="#1F1A40" BorderBrush="#3A3370"><StackPanel Orientation="Horizontal"><TextBlock Text="&#xE73E;" FontFamily="Segoe MDL2 Assets" FontSize="11" Foreground="#4ADE80" VerticalAlignment="Center"/><TextBlock Text="Punto de restauración" FontSize="11.5" Margin="6,0,0,0" Foreground="#D4D8E2"/></StackPanel></Border>
                      <Border Style="{StaticResource Pill}" Background="#1F1A40" BorderBrush="#3A3370"><StackPanel Orientation="Horizontal"><TextBlock Text="&#xE73E;" FontFamily="Segoe MDL2 Assets" FontSize="11" Foreground="#4ADE80" VerticalAlignment="Center"/><TextBlock Text="100% reversible" FontSize="11.5" Margin="6,0,0,0" Foreground="#D4D8E2"/></StackPanel></Border>
                      <Border Style="{StaticResource Pill}" Background="#1F1A40" BorderBrush="#3A3370"><StackPanel Orientation="Horizontal"><TextBlock Text="&#xE73E;" FontFamily="Segoe MDL2 Assets" FontSize="11" Foreground="#4ADE80" VerticalAlignment="Center"/><TextBlock Text="Sin tocar Defender ni Update" FontSize="11.5" Margin="6,0,0,0" Foreground="#D4D8E2"/></StackPanel></Border>
                    </WrapPanel>
                  </StackPanel>
                  <StackPanel Grid.Column="1" VerticalAlignment="Center">
                    <Button x:Name="BtnRecommended" Style="{StaticResource BtnPrimary}" Padding="28,14" FontSize="15">
                      <StackPanel Orientation="Horizontal">
                        <TextBlock Text="&#xE945;" FontFamily="Segoe MDL2 Assets" VerticalAlignment="Center" Margin="0,0,10,0"/>
                        <TextBlock Text="Optimizar ahora" VerticalAlignment="Center"/>
                      </StackPanel>
                    </Button>
                    <Button x:Name="BtnSeeTweaks" Style="{StaticResource BtnSecondary}" Content="Ver qué se va a hacer" Margin="0,10,0,0" Background="Transparent" BorderBrush="#3A3370"/>
                  </StackPanel>
                </Grid>
              </Border>

              <Grid Margin="0,14,0,0">
                <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="14"/><ColumnDefinition/><ColumnDefinition Width="14"/><ColumnDefinition/></Grid.ColumnDefinitions>
                <Border Style="{StaticResource Card}">
                  <StackPanel>
                    <DockPanel>
                      <Border DockPanel.Dock="Right" Style="{StaticResource Chip}" Background="#241D40"><TextBlock Text="&#xE9D2;" Style="{StaticResource ChipGlyph}" Foreground="#B79CFF"/></Border>
                      <TextBlock Text="MEMORIA RAM" Style="{StaticResource Label}" VerticalAlignment="Center"/>
                    </DockPanel>
                    <TextBlock x:Name="RamText" Text="-" FontSize="24" FontWeight="Bold" Margin="0,6,0,12"/>
                    <ProgressBar x:Name="RamBar" Maximum="100"/>
                    <TextBlock x:Name="RamSub" Foreground="#8B95A5" FontSize="12" Margin="0,10,0,0" TextWrapping="Wrap"/>
                  </StackPanel>
                </Border>
                <Border Grid.Column="2" Style="{StaticResource Card}">
                  <StackPanel>
                    <DockPanel>
                      <Border DockPanel.Dock="Right" Style="{StaticResource Chip}" Background="#132A3D"><TextBlock Text="&#xE74E;" Style="{StaticResource ChipGlyph}" Foreground="#7DD3FC"/></Border>
                      <TextBlock Text="DISCO DEL SISTEMA" Style="{StaticResource Label}" VerticalAlignment="Center"/>
                    </DockPanel>
                    <TextBlock x:Name="DiskText" Text="-" FontSize="24" FontWeight="Bold" Margin="0,6,0,12"/>
                    <ProgressBar x:Name="DiskBar" Maximum="100"/>
                    <TextBlock x:Name="DiskSub" Foreground="#8B95A5" FontSize="12" Margin="0,10,0,0" TextWrapping="Wrap"/>
                  </StackPanel>
                </Border>
                <Border Grid.Column="4" Style="{StaticResource Card}">
                  <StackPanel>
                    <DockPanel>
                      <Border DockPanel.Dock="Right" Style="{StaticResource Chip}" Background="#12301F"><TextBlock Text="&#xE770;" Style="{StaticResource ChipGlyph}" Foreground="#4ADE80"/></Border>
                      <TextBlock Text="WINDOWS" Style="{StaticResource Label}" VerticalAlignment="Center"/>
                    </DockPanel>
                    <TextBlock x:Name="WinText" Text="-" FontSize="17" FontWeight="Bold" Margin="0,8,0,12" TextWrapping="Wrap"/>
                    <StackPanel Orientation="Horizontal">
                      <Ellipse x:Name="LicDot" Width="9" Height="9" Fill="#6B7686" VerticalAlignment="Center"/>
                      <TextBlock x:Name="LicText" Text="Verificando activación..." Margin="8,0,0,0" Foreground="#C9D1DC" VerticalAlignment="Center"/>
                    </StackPanel>
                    <TextBlock x:Name="WinSub" Foreground="#8B95A5" FontSize="12" Margin="0,10,0,0" TextWrapping="Wrap"/>
                  </StackPanel>
                </Border>
              </Grid>

              <Grid Margin="0,14,0,0">
                <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="14"/><ColumnDefinition/></Grid.ColumnDefinitions>
                <Border Style="{StaticResource Card}">
                  <StackPanel>
                    <DockPanel>
                      <Border DockPanel.Dock="Right" Style="{StaticResource Chip}" Background="#1C2142"><TextBlock Text="&#xE7F8;" Style="{StaticResource ChipGlyph}" Foreground="#A5B4FC"/></Border>
                      <TextBlock Text="EQUIPO" Style="{StaticResource Label}" VerticalAlignment="Center"/>
                    </DockPanel>
                    <Grid Margin="0,10,0,0">
                      <Grid.ColumnDefinitions><ColumnDefinition Width="92"/><ColumnDefinition/></Grid.ColumnDefinitions>
                      <Grid.RowDefinitions><RowDefinition/><RowDefinition/><RowDefinition/><RowDefinition/><RowDefinition/></Grid.RowDefinitions>
                      <TextBlock Text="Modelo" Foreground="#7C8798" Margin="0,0,0,9"/>
                      <TextBlock x:Name="HwModel" Grid.Column="1" TextWrapping="Wrap" Margin="0,0,0,9"/>
                      <TextBlock Grid.Row="1" Text="Procesador" Foreground="#7C8798" Margin="0,0,0,9"/>
                      <TextBlock x:Name="HwCpu" Grid.Row="1" Grid.Column="1" TextWrapping="Wrap" Margin="0,0,0,9"/>
                      <TextBlock Grid.Row="2" Text="Memoria" Foreground="#7C8798" Margin="0,0,0,9"/>
                      <TextBlock x:Name="HwRam" Grid.Row="2" Grid.Column="1" Margin="0,0,0,9"/>
                      <TextBlock Grid.Row="3" Text="Disco" Foreground="#7C8798" Margin="0,0,0,9"/>
                      <TextBlock x:Name="HwDisk" Grid.Row="3" Grid.Column="1" Margin="0,0,0,9"/>
                      <TextBlock Grid.Row="4" Text="Sistema" Foreground="#7C8798"/>
                      <TextBlock x:Name="HwWin" Grid.Row="4" Grid.Column="1" TextWrapping="Wrap"/>
                    </Grid>
                  </StackPanel>
                </Border>
                <Border Grid.Column="2" Style="{StaticResource Card}">
                  <StackPanel>
                    <DockPanel>
                      <Border DockPanel.Dock="Right" Style="{StaticResource Chip}" Background="#33270F"><TextBlock Text="&#xE82F;" Style="{StaticResource ChipGlyph}" Foreground="#FBBF24"/></Border>
                      <TextBlock Text="RECOMENDACIONES" Style="{StaticResource Label}" VerticalAlignment="Center"/>
                    </DockPanel>
                    <StackPanel x:Name="AdviceList" Margin="0,10,0,0"/>
                  </StackPanel>
                </Border>
              </Grid>
            </StackPanel>
          </ScrollViewer>

          <!-- OPTIMIZAR -->
          <Grid x:Name="PageTweaks" Visibility="Collapsed">
            <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition/></Grid.RowDefinitions>
            <StackPanel>
              <TextBlock Text="Optimizar" Style="{StaticResource H1}"/>
              <TextBlock Text="Lo marcado como Recomendado ya está elegido según el hardware. Todo se puede deshacer desde Windows y respaldo." Style="{StaticResource Sub}"/>
              <DockPanel Margin="0,18,14,16" LastChildFill="False">
                <Button x:Name="BtnTwRec" Style="{StaticResource BtnSecondary}" Content="Marcar recomendados" Margin="0,0,8,0"/>
                <Button x:Name="BtnTwNone" Style="{StaticResource BtnSecondary}" Content="Desmarcar todo"/>
                <Button x:Name="BtnTwApply" DockPanel.Dock="Right" Style="{StaticResource BtnPrimary}" Content="Aplicar seleccionados"/>
                <CheckBox x:Name="ChkRestore" DockPanel.Dock="Right" Content="Crear punto de restauración antes" IsChecked="True" VerticalAlignment="Center" Margin="0,0,18,0"/>
              </DockPanel>
            </StackPanel>
            <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="TweaksPanel"/></ScrollViewer>
          </Grid>

          <!-- BLOATWARE -->
          <Grid x:Name="PageBloat" Visibility="Collapsed">
            <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition/></Grid.RowDefinitions>
            <StackPanel>
              <TextBlock Text="Quitar bloatware" Style="{StaticResource H1}"/>
              <TextBlock Text="Apps preinstaladas que no se necesitan. Nunca se tocan la Tienda, Calculadora, Fotos, Cámara, Recortes ni Bloc de notas." Style="{StaticResource Sub}"/>
              <DockPanel Margin="0,18,14,16" LastChildFill="False">
                <Button x:Name="BtnBloatScan" Style="{StaticResource BtnSecondary}" Content="Volver a escanear" Margin="0,0,8,0"/>
                <Button x:Name="BtnBloatAll" Style="{StaticResource BtnSecondary}" Content="Marcar todo" Margin="0,0,8,0"/>
                <Button x:Name="BtnBloatNone" Style="{StaticResource BtnSecondary}" Content="Desmarcar todo"/>
                <Button x:Name="BtnBloatRemove" DockPanel.Dock="Right" Style="{StaticResource BtnDanger}" Content="Quitar seleccionadas"/>
              </DockPanel>
            </StackPanel>
            <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="BloatPanel"/></ScrollViewer>
          </Grid>

          <!-- APPS -->
          <Grid x:Name="PageApps" Visibility="Collapsed">
            <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition/></Grid.RowDefinitions>
            <StackPanel>
              <TextBlock Text="Instalar apps" Style="{StaticResource H1}"/>
              <TextBlock Text="Descarga oficial con winget: se instalan solas, sin anuncios ni programas extra." Style="{StaticResource Sub}"/>
              <DockPanel Margin="0,18,14,16" LastChildFill="False">
                <Button x:Name="BtnAppsEssential" Style="{StaticResource BtnSecondary}" Content="Marcar esenciales" Margin="0,0,8,0"/>
                <Button x:Name="BtnAppsNone" Style="{StaticResource BtnSecondary}" Content="Desmarcar todo" Margin="0,0,8,0"/>
                <Button x:Name="BtnAppsUpgrade" Style="{StaticResource BtnSecondary}" Content="Actualizar todas las apps"/>
                <Button x:Name="BtnAppsInstall" DockPanel.Dock="Right" Style="{StaticResource BtnPrimary}" Content="Instalar seleccionadas"/>
                <TextBlock x:Name="AppsCount" DockPanel.Dock="Right" Foreground="#B79CFF" FontWeight="SemiBold" VerticalAlignment="Center" Margin="0,0,14,0"/>
              </DockPanel>
            </StackPanel>
            <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="AppsPanel"/></ScrollViewer>
          </Grid>

          <!-- INICIO -->
          <Grid x:Name="PageStartup" Visibility="Collapsed">
            <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition/></Grid.RowDefinitions>
            <StackPanel>
              <TextBlock Text="Programas de inicio" Style="{StaticResource H1}"/>
              <TextBlock Text="Desmarca lo que no necesita arrancar con Windows. Deja activos antivirus, audio (Realtek, Conexant) y touchpad (Synaptics, ELAN)." Style="{StaticResource Sub}"/>
              <DockPanel Margin="0,18,14,16" LastChildFill="False">
                <Button x:Name="BtnStReload" Style="{StaticResource BtnSecondary}" Content="Recargar" Margin="0,0,8,0"/>
                <Button x:Name="BtnTaskMgr" Style="{StaticResource BtnSecondary}" Content="Abrir Administrador de tareas"/>
                <Button x:Name="BtnStApply" DockPanel.Dock="Right" Style="{StaticResource BtnPrimary}" Content="Aplicar cambios"/>
              </DockPanel>
            </StackPanel>
            <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="StartupPanel"/></ScrollViewer>
          </Grid>

          <!-- LIMPIEZA -->
          <Grid x:Name="PageClean" Visibility="Collapsed">
            <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition/></Grid.RowDefinitions>
            <StackPanel>
              <TextBlock Text="Limpieza" Style="{StaticResource H1}"/>
              <TextBlock Text="Libera espacio borrando archivos que Windows ya no necesita." Style="{StaticResource Sub}"/>
              <DockPanel Margin="0,18,14,16" LastChildFill="False">
                <Border Style="{StaticResource Pill}" VerticalAlignment="Center">
                  <StackPanel Orientation="Horizontal">
                    <TextBlock Text="&#xE74E;" FontFamily="Segoe MDL2 Assets" Foreground="#7DD3FC" VerticalAlignment="Center"/>
                    <TextBlock x:Name="CleanFree" Margin="8,0,0,0" Foreground="#C9D1DC"/>
                  </StackPanel>
                </Border>
                <Button x:Name="BtnClean" DockPanel.Dock="Right" Style="{StaticResource BtnPrimary}" Content="Limpiar ahora"/>
              </DockPanel>
            </StackPanel>
            <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="CleanPanel"/></ScrollViewer>
          </Grid>

          <!-- REPORTE -->
          <ScrollViewer x:Name="PageReport" Visibility="Collapsed" VerticalScrollBarVisibility="Auto">
            <StackPanel Margin="0,0,14,0">
              <TextBlock Text="Reporte al cliente" Style="{StaticResource H1}"/>
              <TextBlock Text="Un reporte con tu marca: cómo estaba el equipo, qué se hizo y cómo quedó. Se guarda en el Escritorio listo para imprimir o mandar en PDF." Style="{StaticResource Sub}"/>
              <Grid Margin="0,20,0,0">
                <Grid.ColumnDefinitions><ColumnDefinition Width="5*"/><ColumnDefinition Width="14"/><ColumnDefinition Width="6*"/></Grid.ColumnDefinitions>
                <Border Style="{StaticResource Card}">
                  <StackPanel>
                    <DockPanel>
                      <Border DockPanel.Dock="Right" Style="{StaticResource Chip}" Background="#241D40"><TextBlock Text="&#xE77B;" Style="{StaticResource ChipGlyph}" Foreground="#B79CFF"/></Border>
                      <TextBlock Text="DATOS DEL SERVICIO" Style="{StaticResource Label}" VerticalAlignment="Center"/>
                    </DockPanel>
                    <TextBlock Text="Nombre del cliente" Style="{StaticResource FieldLabel}"/>
                    <TextBox x:Name="RepClient"/>
                    <Grid>
                      <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="12"/><ColumnDefinition/></Grid.ColumnDefinitions>
                      <StackPanel>
                        <TextBlock Text="Teléfono del cliente" Style="{StaticResource FieldLabel}"/>
                        <TextBox x:Name="RepPhone"/>
                      </StackPanel>
                      <StackPanel Grid.Column="2">
                        <TextBlock Text="Precio del servicio (opcional)" Style="{StaticResource FieldLabel}"/>
                        <TextBox x:Name="RepPrice"/>
                      </StackPanel>
                    </Grid>
                    <TextBlock Text="Tu contacto (WhatsApp, Instagram...)" Style="{StaticResource FieldLabel}"/>
                    <TextBox x:Name="RepContact"/>
                    <TextBlock Text="Notas para el cliente" Style="{StaticResource FieldLabel}"/>
                    <TextBox x:Name="RepNotes" Height="76" AcceptsReturn="True" TextWrapping="Wrap" VerticalContentAlignment="Top" Padding="11,9"/>
                  </StackPanel>
                </Border>
                <Border Grid.Column="2" Style="{StaticResource Card}">
                  <StackPanel>
                    <DockPanel>
                      <Border DockPanel.Dock="Right" Style="{StaticResource Chip}" Background="#12301F"><TextBlock Text="&#xE9D2;" Style="{StaticResource ChipGlyph}" Foreground="#4ADE80"/></Border>
                      <TextBlock Text="ANTES Y DESPUÉS" Style="{StaticResource Label}" VerticalAlignment="Center"/>
                    </DockPanel>
                    <TextBlock x:Name="RepBeforeInfo" Style="{StaticResource Sub}" Margin="0,8,0,12"/>
                    <StackPanel x:Name="RepCompare"/>
                    <Border Background="#141A10" BorderBrush="#2E3A1E" BorderThickness="1" CornerRadius="10" Padding="12,10" Margin="0,14,0,0">
                      <TextBlock TextWrapping="Wrap" Foreground="#C8D6A8" FontSize="12" Text="Para que la comparación sea justa: mide el 'antes' recién encendido el equipo, y genera el reporte después de reiniciar, con los programas cerrados."/>
                    </Border>
                    <WrapPanel Margin="0,14,0,0">
                      <Button x:Name="BtnMeasure" Style="{StaticResource BtnSecondary}" Content="Actualizar medición" Margin="0,0,8,0"/>
                      <Button x:Name="BtnMeasureBefore" Style="{StaticResource BtnSecondary}" Content="Medir 'antes' de nuevo"/>
                    </WrapPanel>
                  </StackPanel>
                </Border>
              </Grid>
              <Border Margin="0,14,0,0" CornerRadius="14" Padding="22,18" BorderThickness="1" BorderBrush="#3B3A7A" Background="#141530">
                <DockPanel>
                  <Button x:Name="BtnReport" DockPanel.Dock="Right" Style="{StaticResource BtnPrimary}" Padding="24,12" FontSize="14">
                    <StackPanel Orientation="Horizontal">
                      <TextBlock Text="&#xE8A5;" FontFamily="Segoe MDL2 Assets" VerticalAlignment="Center" Margin="0,0,10,0"/>
                      <TextBlock Text="Generar reporte" VerticalAlignment="Center"/>
                    </StackPanel>
                  </Button>
                  <StackPanel VerticalAlignment="Center">
                    <TextBlock Text="Reporte profesional en HTML / PDF" FontSize="15" FontWeight="SemiBold"/>
                    <TextBlock Text="Incluye datos del equipo, resultados, todo el trabajo realizado y recomendaciones de mejora." Style="{StaticResource Sub}"/>
                  </StackPanel>
                </DockPanel>
              </Border>
            </StackPanel>
          </ScrollViewer>

          <!-- SISTEMA -->
          <ScrollViewer x:Name="PageSystem" Visibility="Collapsed" VerticalScrollBarVisibility="Auto">
            <StackPanel Margin="0,0,14,0">
              <TextBlock Text="Windows y respaldo" Style="{StaticResource H1}"/>
              <TextBlock Text="Activación con la licencia original del equipo, puntos de restauración y deshacer cambios." Style="{StaticResource Sub}"/>
              <Border Style="{StaticResource Card}" Margin="0,20,0,0">
                <StackPanel>
                  <DockPanel>
                    <Border DockPanel.Dock="Right" Style="{StaticResource Chip}" Background="#12301F"><TextBlock Text="&#xE8D7;" Style="{StaticResource ChipGlyph}" Foreground="#4ADE80"/></Border>
                    <TextBlock Text="ACTIVACIÓN DE WINDOWS" Style="{StaticResource Label}" VerticalAlignment="Center"/>
                  </DockPanel>
                  <StackPanel Orientation="Horizontal" Margin="0,8,0,0">
                    <Ellipse x:Name="LicDot2" Width="10" Height="10" Fill="#6B7686" VerticalAlignment="Center"/>
                    <TextBlock x:Name="LicStatus" Text="Verificando..." FontSize="18" FontWeight="Bold" Margin="10,0,0,0"/>
                  </StackPanel>
                  <TextBlock x:Name="LicDetail" Style="{StaticResource Sub}" Margin="0,8,0,0"/>
                  <WrapPanel Margin="0,16,0,0">
                    <Button x:Name="BtnActivate" Style="{StaticResource BtnPrimary}" Content="Activar con la licencia del equipo" Margin="0,0,8,8"/>
                    <Button x:Name="BtnActCheck" Style="{StaticResource BtnSecondary}" Content="Volver a verificar" Margin="0,0,8,8"/>
                    <Button x:Name="BtnActSettings" Style="{StaticResource BtnSecondary}" Content="Abrir Configuración de activación" Margin="0,0,8,8"/>
                  </WrapPanel>
                  <TextBlock Text="¿El cliente tiene una clave propia?" Style="{StaticResource FieldLabel}"/>
                  <StackPanel Orientation="Horizontal">
                    <TextBox x:Name="KeyBox" Width="340" FontFamily="Consolas"/>
                    <Button x:Name="BtnActKey" Style="{StaticResource BtnSecondary}" Content="Activar con esta clave" Margin="8,0,0,0" Height="38" Padding="16,0"/>
                  </StackPanel>
                </StackPanel>
              </Border>
              <Grid Margin="0,14,0,0">
                <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="14"/><ColumnDefinition/></Grid.ColumnDefinitions>
                <Border Style="{StaticResource Card}">
                  <StackPanel>
                    <DockPanel>
                      <Border DockPanel.Dock="Right" Style="{StaticResource Chip}" Background="#132A3D"><TextBlock Text="&#xE777;" Style="{StaticResource ChipGlyph}" Foreground="#7DD3FC"/></Border>
                      <TextBlock Text="PUNTO DE RESTAURACIÓN" Style="{StaticResource Label}" VerticalAlignment="Center"/>
                    </DockPanel>
                    <TextBlock Text="Una foto del sistema para regresar si algo sale mal, aunque Windows no arranque bien." Style="{StaticResource Sub}" Margin="0,8,0,14"/>
                    <WrapPanel>
                      <Button x:Name="BtnRestorePoint" Style="{StaticResource BtnSecondary}" Content="Crear punto ahora" Margin="0,0,8,0"/>
                      <Button x:Name="BtnRstrui" Style="{StaticResource BtnSecondary}" Content="Abrir Restaurar sistema"/>
                    </WrapPanel>
                  </StackPanel>
                </Border>
                <Border Grid.Column="2" Style="{StaticResource Card}">
                  <StackPanel>
                    <DockPanel>
                      <Border DockPanel.Dock="Right" Style="{StaticResource Chip}" Background="#37181F"><TextBlock Text="&#xE7A7;" Style="{StaticResource ChipGlyph}" Foreground="#FB7185"/></Border>
                      <TextBlock Text="DESHACER CAMBIOS" Style="{StaticResource Label}" VerticalAlignment="Center"/>
                    </DockPanel>
                    <TextBlock Text="Regresa servicios, registro, tareas y energía exactamente como estaban antes del optimizador." Style="{StaticResource Sub}" Margin="0,8,0,14"/>
                    <Button x:Name="BtnUndo" Style="{StaticResource BtnDanger}" Content="Deshacer todos los cambios" HorizontalAlignment="Left"/>
                  </StackPanel>
                </Border>
              </Grid>
              <Border Style="{StaticResource Card}" Margin="0,14,0,0">
                <StackPanel>
                  <DockPanel>
                    <Border DockPanel.Dock="Right" Style="{StaticResource Chip}" Background="#33270F"><TextBlock Text="&#xE90F;" Style="{StaticResource ChipGlyph}" Foreground="#FBBF24"/></Border>
                    <TextBlock Text="HERRAMIENTAS" Style="{StaticResource Label}" VerticalAlignment="Center"/>
                  </DockPanel>
                  <WrapPanel Margin="0,12,0,0">
                    <Button x:Name="BtnDriversWU" Style="{StaticResource BtnSecondary}" Content="Drivers por Windows Update" Margin="0,0,8,8"/>
                    <Button x:Name="BtnDriversWeb" Style="{StaticResource BtnSecondary}" Content="Drivers del fabricante" Margin="0,0,8,8"/>
                    <Button x:Name="BtnWinUpdate" Style="{StaticResource BtnSecondary}" Content="Windows Update" Margin="0,0,8,8"/>
                    <Button x:Name="BtnLogs" Style="{StaticResource BtnSecondary}" Content="Carpeta de registros" Margin="0,0,8,8"/>
                  </WrapPanel>
                </StackPanel>
              </Border>
            </StackPanel>
          </ScrollViewer>
        </Grid>

        <!-- Registro de actividad -->
        <Border Grid.Row="1" Background="#08090D" BorderBrush="#161B23" BorderThickness="0,1,0,0" Padding="24,10,24,12">
          <Grid>
            <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="118"/></Grid.RowDefinitions>
            <DockPanel Margin="0,0,0,8">
              <ProgressBar x:Name="Progress" DockPanel.Dock="Right" Width="280" Height="6" VerticalAlignment="Center"/>
              <Border Width="22" Height="22" CornerRadius="6" Background="#1A1C30" Margin="0,0,10,0">
                <TextBlock Text="&#xE756;" FontFamily="Segoe MDL2 Assets" FontSize="11" Foreground="#B79CFF" HorizontalAlignment="Center" VerticalAlignment="Center"/>
              </Border>
              <TextBlock x:Name="StatusText" Text="Listo" Foreground="#9AA4B2" VerticalAlignment="Center"/>
            </DockPanel>
            <RichTextBox x:Name="LogBox" Grid.Row="1" Background="#08090D" BorderThickness="0" IsReadOnly="True" FontFamily="Consolas" FontSize="12"
                         Foreground="#C9D1DC" VerticalScrollBarVisibility="Auto"/>
          </Grid>
        </Border>
      </Grid>
    </Grid>
  </Border>
</Window>
'@

# =====================================================================================
#  CONSTRUCCION DE LA INTERFAZ
# =====================================================================================
try {
    $window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $Xaml))
} catch {
    Close-Splash
    [System.Windows.MessageBox]::Show("No se pudo cargar la interfaz:`n$($_.Exception.Message)", $Brand.Name, 'OK', 'Error') | Out-Null
    return
}
$ui = @{}
foreach ($n in $Xaml.SelectNodes('//*[@*[local-name()="Name"]]')) {
    $name = $n.Attributes | Where-Object { $_.LocalName -eq 'Name' } | Select-Object -First 1 -ExpandProperty Value
    $ui[$name] = $window.FindName($name)
}

$Script:BrushConv = New-Object System.Windows.Media.BrushConverter
function Brush([string]$Hex) { $Script:BrushConv.ConvertFromString($Hex) }
function TH([double]$l, [double]$t, [double]$r, [double]$b) { New-Object System.Windows.Thickness($l, $t, $r, $b) }
function Glyph([int]$Code) { [string][char]$Code }
$Script:IconFont = New-Object System.Windows.Media.FontFamily 'Segoe MDL2 Assets'
function Show-Msg([string]$Text, [string]$Buttons = 'OK', [string]$Icon = 'Information') {
    [System.Windows.MessageBox]::Show($window, $Text, "$($Brand.Name) $($Brand.App)", $Buttons, $Icon)
}

# ---------- marca
$window.Title = "$($Brand.Name) $($Brand.App)"
$ui.TitleBrand.Text = $Brand.Name
$ui.TitleApp.Text = $Brand.App
$ui.TitleVersion.Text = "v$($Brand.Version)"
$ui.SideBrand.Text = "Hecho por $($Brand.Name)  ·  v$($Brand.Version)"
$ui.RepContact.Text = $Brand.Contact

function New-LogoImage([int]$Size) {
    $b = New-Object System.Windows.Controls.Border
    $b.Width = $Size; $b.Height = $Size
    $b.CornerRadius = New-Object System.Windows.CornerRadius ($Size * 0.24)
    $b.Background = $window.FindResource('BrandGrad')
    $t = New-Object System.Windows.Controls.TextBlock
    $t.Text = '</>'; $t.FontFamily = New-Object System.Windows.Media.FontFamily 'Consolas'; $t.FontWeight = [System.Windows.FontWeights]::Bold
    $t.FontSize = $Size * 0.36; $t.Foreground = Brush '#FFFFFF'
    $t.HorizontalAlignment = 'Center'; $t.VerticalAlignment = 'Center'
    $b.Child = $t
    $b.Measure((New-Object System.Windows.Size $Size, $Size))
    $b.Arrange((New-Object System.Windows.Rect 0, 0, $Size, $Size))
    $bmp = New-Object System.Windows.Media.Imaging.RenderTargetBitmap $Size, $Size, 96, 96, ([System.Windows.Media.PixelFormats]::Pbgra32)
    $bmp.Render($b)
    return $bmp
}
try { $window.Icon = New-LogoImage 64 } catch {}

# ---------- registro de actividad
$Script:LogFile  = Join-Path $Script:Root ('logs\log_{0:yyyy-MM-dd_HH-mm-ss}.txt' -f (Get-Date))
$Script:HistFile = Join-Path $Script:Root 'historial.txt'
$Script:BeforeFile = Join-Path $Script:Root 'antes.json'
$Script:LogPara = New-Object System.Windows.Documents.Paragraph
$Script:LogPara.Margin = TH 0 0 0 0
$doc = New-Object System.Windows.Documents.FlowDocument
$doc.PagePadding = TH 0 0 0 0
[void]$doc.Blocks.Add($Script:LogPara)
$ui.LogBox.Document = $doc

function Add-LogLine([string]$Level, [string]$Text, [switch]$NoHistory) {
    $map = @{
        ok   = @('#3DDC84', '  ✔  ')
        warn = @('#F5A524', '  ⚠  ')
        skip = @('#5F6B7C', '  ·  ')
        head = @('#B79CFF', '')
        info = @('#C9D1DC', '     ')
    }
    $m = $map[$Level]; if (-not $m) { $m = $map['info'] }
    $run = New-Object System.Windows.Documents.Run ($m[1] + $Text)
    $run.Foreground = Brush $m[0]
    if ($Level -eq 'head') { $run.FontWeight = [System.Windows.FontWeights]::SemiBold }
    if ($Script:LogPara.Inlines.Count -gt 0) { $Script:LogPara.Inlines.Add((New-Object System.Windows.Documents.LineBreak)) }
    $Script:LogPara.Inlines.Add($run)
    $ui.LogBox.ScrollToEnd()
    try {
        Add-Content -Path $Script:LogFile -Value ('[{0:HH:mm:ss}] {1,-4} {2}' -f (Get-Date), $Level.ToUpper(), $Text) -Encoding UTF8
        if (-not $NoHistory) {
            if ($Level -eq 'ok') { Add-Content -Path $Script:HistFile -Value "O|$Text" -Encoding UTF8 }
            elseif ($Level -eq 'head' -and $Text -notmatch '^[▶■]') { Add-Content -Path $Script:HistFile -Value "H|$Text" -Encoding UTF8 }
        }
    } catch {}
}

# ---------- trabajos en segundo plano
function Start-Work {
    param([string]$Title, [scriptblock]$Work, [hashtable]$Params = @{}, [scriptblock]$OnDone, [switch]$Quiet)
    if ($Sync.Job) { Show-Msg 'Espera a que termine la tarea en curso.' | Out-Null; return }
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
    $rs.SessionStateProxy.SetVariable('Sync', $Sync)
    $rs.SessionStateProxy.SetVariable('Params', $Params)
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $code = $Engine.ToString() + "`n" + 'try {' + "`n" + $Work.ToString() + "`n" + '} catch { LogWarn ("Error: " + $_.Exception.Message) } finally { Save-Backup }'
    [void]$ps.AddScript($code)
    $Sync.Progress = 0
    $Sync.Status = $Title
    if (-not $Quiet) { Add-LogLine 'head' "▶ $Title" }
    $Sync.Job = @{ PS = $ps; RS = $rs; Handle = $ps.BeginInvoke(); OnDone = $OnDone; Quiet = [bool]$Quiet; Title = $Title }
    Set-Busy $true
}

$Script:ActionButtons = @('BtnRecommended', 'BtnTwApply', 'BtnBloatScan', 'BtnBloatRemove', 'BtnAppsInstall', 'BtnAppsUpgrade',
                          'BtnClean', 'BtnActivate', 'BtnActCheck', 'BtnActKey', 'BtnRestorePoint', 'BtnUndo') | ForEach-Object { $ui[$_] }
function Set-Busy([bool]$Busy) {
    foreach ($b in $Script:ActionButtons) { $b.IsEnabled = -not $Busy }
    if (-not $Busy -and $Script:LicInfo) { $ui.BtnActivate.IsEnabled = [bool]($Script:LicInfo.OemKey -and $Script:LicInfo.Match -and -not $Script:LicInfo.Licensed) }
}

# ---------- componentes visuales
$Script:LogoCache = @{}
function Get-LogoImage([string]$Id) {
    if (-not $Script:LogoCache.ContainsKey($Id)) {
        $bi = New-Object System.Windows.Media.Imaging.BitmapImage
        $bi.BeginInit()
        $bi.CacheOption = 'OnLoad'
        $bi.StreamSource = New-Object System.IO.MemoryStream (, [Convert]::FromBase64String($Script:AppLogos[$Id]))
        $bi.EndInit(); $bi.Freeze()
        $Script:LogoCache[$Id] = $bi
    }
    return $Script:LogoCache[$Id]
}
function New-IconTile {
    param([int]$Glyph, [string]$Mono, [string]$Color, [string]$Tone = 'indigo', [double]$Size = 38, [string]$Logo)
    $tile = New-Object System.Windows.Controls.Border
    $tile.Width = $Size; $tile.Height = $Size
    $tile.CornerRadius = New-Object System.Windows.CornerRadius ($Size * 0.27)
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.HorizontalAlignment = 'Center'; $tb.VerticalAlignment = 'Center'
    if ($Logo) {
        $tile.Background = Brush '#1B2029'
        $img = New-Object System.Windows.Controls.Image
        $img.Source = Get-LogoImage $Logo
        $img.Width = $Size * 0.66; $img.Height = $Size * 0.66
        $img.HorizontalAlignment = 'Center'; $img.VerticalAlignment = 'Center'
        [System.Windows.Media.RenderOptions]::SetBitmapScalingMode($img, 'HighQuality')
        $tile.Child = $img
        return $tile
    }
    if ($Mono) {
        $tile.Background = Brush $Color
        $tb.Text = $Mono; $tb.Foreground = Brush '#FFFFFF'; $tb.FontWeight = [System.Windows.FontWeights]::Bold
        $tb.FontSize = $(if ($Mono.Length -ge 3) { 11 } elseif ($Mono.Length -eq 2) { 13 } else { 16 })
    } else {
        $t = $Script:Tones[$Tone]
        $tile.Background = Brush $t[0]
        $tb.Text = Glyph $Glyph; $tb.FontFamily = $Script:IconFont; $tb.FontSize = $Size * 0.42; $tb.Foreground = Brush $t[1]
    }
    $tile.Child = $tb
    return $tile
}

function New-OptionCard {
    param([string]$Title, [string]$Desc, [string]$Badge, [string]$BadgeKind = 'rec', [bool]$Checked, $Tag,
          [double]$Width = 300, [int]$Glyph = 0, [string]$Tone = 'indigo', [string]$Mono, [string]$Color, [string]$Logo)
    $cb = New-Object System.Windows.Controls.CheckBox
    $cb.Style = $window.FindResource('CardCheck')
    $cb.IsChecked = $Checked
    $cb.Tag = $Tag
    $cb.Width = $Width
    $g = New-Object System.Windows.Controls.Grid
    $c1 = New-Object System.Windows.Controls.ColumnDefinition; $c1.Width = 'Auto'
    $c2 = New-Object System.Windows.Controls.ColumnDefinition
    $g.ColumnDefinitions.Add($c1); $g.ColumnDefinitions.Add($c2)
    if ($Glyph -or $Mono -or $Logo) {
        $tile = New-IconTile -Glyph $Glyph -Mono $Mono -Color $Color -Tone $Tone -Logo $Logo
        $tile.Margin = TH 0 0 12 0; $tile.VerticalAlignment = 'Top'
        [void]$g.Children.Add($tile)
    }
    $sp = New-Object System.Windows.Controls.StackPanel
    [System.Windows.Controls.Grid]::SetColumn($sp, 1)
    $head = New-Object System.Windows.Controls.WrapPanel
    $t = New-Object System.Windows.Controls.TextBlock
    $t.Text = $Title; $t.FontWeight = [System.Windows.FontWeights]::SemiBold; $t.FontSize = 13.5; $t.TextWrapping = 'Wrap'; $t.Margin = TH 0 0 8 0
    [void]$head.Children.Add($t)
    if ($Badge) {
        $colors = switch ($BadgeKind) { 'rec' { '#12301F', '#4ADE80' } 'warn' { '#37181F', '#FB7185' } 'info' { '#1C2142', '#A5B4FC' } default { '#33270F', '#FBBF24' } }
        $b = New-Object System.Windows.Controls.Border
        $b.CornerRadius = New-Object System.Windows.CornerRadius 5
        $b.Background = Brush $colors[0]; $b.Padding = TH 6 1 6 2; $b.VerticalAlignment = 'Center'; $b.Margin = TH 0 1 0 0
        $bt = New-Object System.Windows.Controls.TextBlock
        $bt.Text = $Badge; $bt.FontSize = 10.5; $bt.Foreground = Brush $colors[1]; $bt.FontWeight = [System.Windows.FontWeights]::SemiBold
        $b.Child = $bt
        [void]$head.Children.Add($b)
    }
    [void]$sp.Children.Add($head)
    if ($Desc) {
        $d = New-Object System.Windows.Controls.TextBlock
        $d.Text = $Desc; $d.Foreground = Brush '#8B95A5'; $d.FontSize = 12; $d.TextWrapping = 'Wrap'; $d.Margin = TH 0 4 0 0
        [void]$sp.Children.Add($d)
    }
    [void]$g.Children.Add($sp)
    $cb.Content = $g
    return $cb
}

function New-GroupHeader([string]$Text, [string]$Sub, [int]$Glyph = 0, [string]$Tone = 'indigo') {
    $g = New-Object System.Windows.Controls.Grid
    $g.Margin = TH 0 6 0 12
    $c1 = New-Object System.Windows.Controls.ColumnDefinition; $c1.Width = 'Auto'
    $c2 = New-Object System.Windows.Controls.ColumnDefinition
    $g.ColumnDefinitions.Add($c1); $g.ColumnDefinitions.Add($c2)
    if ($Glyph) {
        $tile = New-IconTile -Glyph $Glyph -Tone $Tone -Size 32
        $tile.Margin = TH 0 0 12 0; $tile.VerticalAlignment = 'Center'
        [void]$g.Children.Add($tile)
    }
    $sp = New-Object System.Windows.Controls.StackPanel
    $sp.VerticalAlignment = 'Center'
    [System.Windows.Controls.Grid]::SetColumn($sp, 1)
    $t = New-Object System.Windows.Controls.TextBlock
    $t.Text = $Text; $t.FontSize = 15.5; $t.FontWeight = [System.Windows.FontWeights]::Bold; $t.Foreground = Brush '#FFFFFF'
    [void]$sp.Children.Add($t)
    if ($Sub) {
        $s = New-Object System.Windows.Controls.TextBlock
        $s.Text = $Sub; $s.Foreground = Brush '#7C8798'; $s.FontSize = 12; $s.Margin = TH 0 1 0 0; $s.TextWrapping = 'Wrap'
        [void]$sp.Children.Add($s)
    }
    [void]$g.Children.Add($sp)
    return $g
}
function New-Wrap { $w = New-Object System.Windows.Controls.WrapPanel; $w.Margin = TH 0 0 0 10; return $w }

function Get-Checks($Panel) {
    $out = New-Object System.Collections.ArrayList
    foreach ($c in $Panel.Children) {
        if ($c -is [System.Windows.Controls.CheckBox]) { [void]$out.Add($c) }
        elseif ($c -is [System.Windows.Controls.Panel]) { foreach ($x in (Get-Checks $c)) { [void]$out.Add($x) } }
    }
    return , $out
}

# ---------- paginas
function Build-Tweaks {
    $ui.TweaksPanel.Children.Clear()
    $Script:TweakChecks = @{}
    foreach ($g in ($Script:Tweaks | Select-Object -ExpandProperty Group -Unique)) {
        $gi = $Script:GroupInfo[$g]
        [void]$ui.TweaksPanel.Children.Add((New-GroupHeader $g $gi.Sub $gi.Icon $gi.Tone))
        $wp = New-Wrap
        foreach ($t in ($Script:Tweaks | Where-Object Group -eq $g)) {
            $badge = if ($t.Rec) { 'Recomendado' } else { 'Opcional' }
            $kind  = if ($t.Rec) { 'rec' } else { 'opt' }
            $cb = New-OptionCard -Title $t.Name -Desc $t.Desc -Badge $badge -BadgeKind $kind -Checked $t.Rec -Tag $t.Id -Glyph $t.Icon -Tone $gi.Tone
            $Script:TweakChecks[$t.Id] = $cb
            [void]$wp.Children.Add($cb)
        }
        [void]$ui.TweaksPanel.Children.Add($wp)
    }
}

function Build-Apps {
    $ui.AppsPanel.Children.Clear()
    foreach ($cat in ($Script:AppCatalog | Select-Object -ExpandProperty Cat -Unique)) {
        [void]$ui.AppsPanel.Children.Add((New-GroupHeader $cat $null $Script:CatIcons[$cat] 'indigo'))
        $wp = New-Wrap
        foreach ($a in ($Script:AppCatalog | Where-Object Cat -eq $cat)) {
            $badge = if ($a.Ess) { 'Esencial' } elseif ($a.Src -eq 'msstore') { 'Store' } else { $null }
            $kind  = if ($a.Ess) { 'rec' } else { 'info' }
            $cb = New-OptionCard -Title $a.Name -Desc $a.Desc -Badge $badge -BadgeKind $kind -Checked $false -Tag $a -Width 212 -Mono $a.Mono -Color $a.Color -Logo $(if ($Script:AppLogos.ContainsKey($a.Id)) { $a.Id } else { '' })
            $cb.Add_Click({ Update-AppsCount })
            [void]$wp.Children.Add($cb)
        }
        [void]$ui.AppsPanel.Children.Add($wp)
    }
    Update-AppsCount
}
function Update-AppsCount {
    $n = @((Get-Checks $ui.AppsPanel) | Where-Object { $_.IsChecked }).Count
    $ui.AppsCount.Text = if ($n) { "$n seleccionada(s)" } else { '' }
}

function Build-Bloat {
    $ui.BloatPanel.Children.Clear()
    $items = @($Sync.BloatResult)
    $wp = New-Wrap
    foreach ($it in $items) {
        $badge = if ($it.Default) { 'Recomendado quitar' } else { 'Opcional' }
        $kind  = if ($it.Default) { 'rec' } else { 'opt' }
        $tone  = if ($it.Default) { 'red' } else { 'gray' }
        [void]$wp.Children.Add((New-OptionCard -Title $it.Friendly -Desc $it.Name -Badge $badge -BadgeKind $kind -Checked $it.Default -Tag $it.Name -Glyph 0xE71D -Tone $tone))
    }
    if (Test-OneDrive) {
        [void]$wp.Children.Add((New-OptionCard -Title 'Desinstalar OneDrive' -Desc 'Arranca con Windows y consume RAM. No lo quites si el cliente lo usa para respaldar archivos.' -Badge 'Opcional' -BadgeKind 'opt' -Checked $false -Tag 'ONEDRIVE' -Glyph 0xE753 -Tone 'blue'))
    }
    if ($wp.Children.Count -eq 0) {
        [void]$ui.BloatPanel.Children.Add((New-GroupHeader 'Todo limpio' 'No se encontraron apps basura en este equipo.' 0xE73E 'green'))
    } else {
        [void]$ui.BloatPanel.Children.Add((New-GroupHeader "$($items.Count) apps encontradas" 'Las marcadas son seguras de quitar. Cualquiera se puede reinstalar gratis desde Microsoft Store.' 0xE74D 'red'))
        [void]$ui.BloatPanel.Children.Add($wp)
    }
    $Script:BloatScanned = $true
}
function Start-BloatScan {
    $ui.BloatPanel.Children.Clear()
    [void]$ui.BloatPanel.Children.Add((New-GroupHeader 'Buscando apps instaladas...' 'Esto tarda unos segundos.' 0xE721 'indigo'))
    Start-Work -Title 'Buscando apps basura' -Quiet -Work { $Sync.BloatResult = @(Get-BloatInstalled) } -OnDone { Build-Bloat }
}

function Build-Startup {
    $ui.StartupPanel.Children.Clear()
    $items = @(Get-StartupItems)
    if (-not $items) { [void]$ui.StartupPanel.Children.Add((New-GroupHeader 'Nada que mostrar' 'No hay programas de inicio registrados.' 0xE73E 'green')); return }
    $on = @($items | Where-Object Enabled).Count
    [void]$ui.StartupPanel.Children.Add((New-GroupHeader "$on de $($items.Count) activos" 'Marcado = arranca con Windows. Las apps de la Tienda se controlan desde el Administrador de tareas.' 0xE7E8 'blue'))
    $wp = New-Wrap
    foreach ($it in ($items | Sort-Object Name)) {
        $cmd = $it.Command; if ($cmd.Length -gt 90) { $cmd = $cmd.Substring(0, 87) + '...' }
        $badge = if ($it.Enabled) { 'Activo' } else { 'Desactivado' }
        $kind  = if ($it.Enabled) { 'info' } else { 'opt' }
        $mono  = ($it.Name -replace '[^A-Za-z0-9]', '').ToUpper()
        $mono  = if ($mono) { $mono.Substring(0, [Math]::Min(2, $mono.Length)) } else { '?' }
        $palette = '#6366F1', '#0EA5E9', '#10B981', '#F59E0B', '#EC4899', '#8B5CF6', '#14B8A6', '#EF4444'
        $color = $palette[[Math]::Abs($it.Name.GetHashCode()) % $palette.Count]
        [void]$wp.Children.Add((New-OptionCard -Title $it.Name -Desc "$($it.Scope)`n$cmd" -Badge $badge -BadgeKind $kind -Checked $it.Enabled -Tag $it -Width 462 -Mono $mono -Color $color))
    }
    [void]$ui.StartupPanel.Children.Add($wp)
}

function Build-Clean {
    $ui.CleanPanel.Children.Clear()
    [void]$ui.CleanPanel.Children.Add((New-GroupHeader 'Qué limpiar' 'Nada de esto borra documentos, fotos ni programas.' 0xE90F 'teal'))
    $wp = New-Wrap
    foreach ($o in $Script:CleanOptions) {
        $badge = if ($o.Rec) { $null } else { 'Lento' }
        [void]$wp.Children.Add((New-OptionCard -Title $o.Name -Desc $o.Desc -Badge $badge -BadgeKind 'opt' -Checked $o.Rec -Tag $o.Id -Glyph $o.Icon -Tone 'teal'))
    }
    [void]$ui.CleanPanel.Children.Add($wp)
}

function Build-Home {
    $diskTxt = switch ($HW.Disco) { 'HDD' { 'HDD (mecánico)' } 'SSD' { 'SSD' } default { 'No detectado' } }
    $Script:DiskTxt = $diskTxt
    $ui.HwModel.Text = $HW.Modelo
    $ui.HwCpu.Text   = "$($HW.CPU)  ·  $($HW.Nucleos)"
    $ui.HwRam.Text   = "$($HW.RAMGB) GB"
    $ui.HwDisk.Text  = $diskTxt
    $ui.HwWin.Text   = $HW.Windows
    $ui.WinText.Text = $HW.Windows
    $ui.SideModel.Text = $HW.Modelo
    $ui.SideSpecs.Text = "$($HW.RAMGB) GB RAM  ·  $diskTxt"
    $h = (Get-Date).Hour
    $ui.HomeHello.Text = if ($h -lt 12) { 'Buenos días' } elseif ($h -lt 19) { 'Buenas tardes' } else { 'Buenas noches' }
    $rec = @($Script:Tweaks | Where-Object Rec).Count
    $ui.RecDesc.Text = "Aplica $rec ajustes elegidos para este hardware, quita las apps basura y limpia temporales. Tarda unos minutos."
    $ui.WinSub.Text = if ($HW.EsWin10) { 'Windows 10 ya no recibe parches de seguridad.' } else { '' }

    $tips = New-Object System.Collections.ArrayList
    if ($HW.EsHDD)       { [void]$tips.Add(@('amber', 0xE74E, 'Disco mecánico (HDD): cambiarlo por un SSD es la mejora más grande. Arranque y apps de 3 a 5 veces más rápidos.')) }
    if ($HW.RAMGB -lt 6) { [void]$tips.Add(@('amber', 0xE9D2, "$($HW.RAMGB) GB de RAM: ningún programa agrega RAM. Si tiene ranura libre, subir a 8 GB es la mejora número 2.")) }
    if ($HW.EsWin10)     { [void]$tips.Add(@('red', 0xEA18, 'Windows 10 sin soporte: mantén Defender activo, el navegador actualizado y evita descargas raras.')) }
    [void]$tips.Add(@('blue', 0xE896, 'Drivers: Windows Update (actualizaciones opcionales) o la página del fabricante.'))
    [void]$tips.Add(@('violet', 0xE774, 'Con poca RAM usa Brave o Edge con pocas pestañas. Chrome es el que más consume.'))
    $ui.AdviceList.Children.Clear()
    foreach ($tp in $tips) {
        $g = New-Object System.Windows.Controls.Grid
        $g.Margin = TH 0 0 0 10
        $c1 = New-Object System.Windows.Controls.ColumnDefinition; $c1.Width = 'Auto'
        $c2 = New-Object System.Windows.Controls.ColumnDefinition
        $g.ColumnDefinitions.Add($c1); $g.ColumnDefinitions.Add($c2)
        $tile = New-IconTile -Glyph $tp[1] -Tone $tp[0] -Size 26
        $tile.Margin = TH 0 0 10 0; $tile.VerticalAlignment = 'Top'
        $tb = New-Object System.Windows.Controls.TextBlock
        $tb.Text = $tp[2]; $tb.TextWrapping = 'Wrap'; $tb.Foreground = Brush '#C9D1DC'; $tb.VerticalAlignment = 'Center'
        [System.Windows.Controls.Grid]::SetColumn($tb, 1)
        [void]$g.Children.Add($tile); [void]$g.Children.Add($tb)
        [void]$ui.AdviceList.Children.Add($g)
    }
}

function Update-Stats {
    try {
        $os = Get-CimInstance Win32_OperatingSystem -Property TotalVisibleMemorySize, FreePhysicalMemory
        $tot = $os.TotalVisibleMemorySize / 1MB
        $used = ($os.TotalVisibleMemorySize - $os.FreePhysicalMemory) / 1MB
        $pct = [math]::Round($used / $tot * 100)
        $ui.RamText.Text = '{0:N1} / {1:N1} GB' -f $used, $tot
        $ui.RamBar.Value = $pct
        $ui.RamBar.Foreground = $(if ($pct -ge 85) { Brush '#EF4444' } elseif ($pct -ge 70) { Brush '#F5A524' } else { $window.FindResource('BrandGrad') })
        $ui.RamSub.Text = "$pct% en uso  ·  $((Get-Process).Count) procesos  ·  $(@(Get-Service | Where-Object Status -eq 'Running').Count) servicios"
        $d = Get-PSDrive ($env:SystemDrive.TrimEnd(':'))
        $totD = ($d.Used + $d.Free) / 1GB
        $freeD = $d.Free / 1GB
        $dp = [math]::Round(($totD - $freeD) / $totD * 100)
        $ui.DiskText.Text = '{0:N0} GB libres' -f $freeD
        $ui.DiskBar.Value = $dp
        $ui.DiskBar.Foreground = $(if ($dp -ge 90) { Brush '#EF4444' } elseif ($dp -ge 80) { Brush '#F5A524' } else { $window.FindResource('BrandGrad') })
        $ui.DiskSub.Text = '{0}% usado de {1:N0} GB  ·  {2}' -f $dp, $totD, $Script:DiskTxt
        $ui.CleanFree.Text = 'Espacio libre en {0}  {1:N1} GB' -f $env:SystemDrive, $freeD
    } catch {}
}

function Update-LicUI($Info) {
    $Script:LicInfo = $Info
    if (-not $Info) { return }
    if ($Info.Licensed) { $color = '#3DDC84'; $txt = 'Activado' } else { $color = '#F5A524'; $txt = 'Sin activar' }
    foreach ($d in $ui.LicDot, $ui.LicDot2, $ui.LicDot0) { $d.Fill = Brush $color }
    $ui.LicText.Text = "$txt  ·  Windows $($Info.Edition)"
    $ui.LicText0.Text = "Windows $txt"
    $ui.LicStatus.Text = "Windows $($Info.Edition): $($txt.ToLower())"
    $det = if ($Info.OemKey) {
        $last = $Info.OemKey.Substring($Info.OemKey.Length - 5)
        $s = "Este equipo trae licencia original en el BIOS: Windows $($Info.OemEdition) (clave terminada en $last)."
        if (-not $Info.Match) { $s += " No coincide con la edición instalada (Windows $($Info.Edition)): reinstala Windows $($Info.OemEdition) para activarlo gratis." }
        elseif (-not $Info.Licensed) { $s += ' Presiona "Activar con la licencia del equipo".' }
        $s
    } else {
        'Este equipo no trae licencia de Windows en el BIOS. Si el cliente tiene una clave, escríbela abajo.'
    }
    if ($Info.Licensed) { $det = 'Todo en orden. ' + $det }
    $ui.LicDetail.Text = $det
    $ui.BtnActivate.IsEnabled = [bool]($Info.OemKey -and $Info.Match -and -not $Info.Licensed) -and -not $Sync.Job
}

# ---------- mediciones y reporte
function Get-Metrics {
    $os = Get-CimInstance Win32_OperatingSystem -Property TotalVisibleMemorySize, FreePhysicalMemory
    $d = Get-PSDrive ($env:SystemDrive.TrimEnd(':'))
    [pscustomobject]@{
        Fecha        = (Get-Date).ToString('dd/MM/yyyy HH:mm')
        RamGB        = [math]::Round(($os.TotalVisibleMemorySize - $os.FreePhysicalMemory) / 1MB, 2)
        Procesos     = (Get-Process).Count
        Servicios    = @(Get-Service | Where-Object Status -eq 'Running').Count
        Inicio       = @(Get-StartupItems | Where-Object Enabled).Count
        DiscoLibreGB = [math]::Round($d.Free / 1GB, 1)
    }
}
function Get-BeforeMetrics {
    if (Test-Path $Script:BeforeFile) { try { return (Get-Content $Script:BeforeFile -Raw -Encoding UTF8 | ConvertFrom-Json) } catch {} }
    return $null
}
function Save-BeforeMetrics {
    Get-Metrics | ConvertTo-Json | Set-Content -Path $Script:BeforeFile -Encoding UTF8
}
function Get-Delta($Def, $Before, $Now) {
    $b = [double]$Before.($Def.K); $n = [double]$Now.($Def.K)
    $d = $n - $b
    $pct = if ($b -ne 0) { [math]::Round($d / $b * 100) } else { 0 }
    $improved = if ($Def.Better -eq 'down') { $d -lt 0 } else { $d -gt 0 }
    $sign = if ($d -gt 0) { '+' } else { '' }
    [pscustomobject]@{
        Text     = "$sign$($d.ToString($Def.F))$($Def.U)"
        Pct      = $pct
        Improved = $improved
        Same     = ([math]::Abs($d) -lt 0.005)
    }
}
function Build-Compare {
    $ui.RepCompare.Children.Clear()
    $before = Get-BeforeMetrics
    $now = Get-Metrics
    $Script:NowMetrics = $now
    $ui.RepBeforeInfo.Text = if ($before) { "Antes: medido el $($before.Fecha)   ·   Ahora: $($now.Fecha)" } else { 'Todavía no hay medición de "antes".' }
    $hdr = New-Object System.Windows.Controls.Grid
    foreach ($w in 160, 90, 90, 0) { $cd = New-Object System.Windows.Controls.ColumnDefinition; if ($w) { $cd.Width = New-Object System.Windows.GridLength $w }; $hdr.ColumnDefinitions.Add($cd) }
    $i = 0
    foreach ($txt in '', 'ANTES', 'AHORA', 'CAMBIO') {
        $t = New-Object System.Windows.Controls.TextBlock
        $t.Text = $txt; $t.FontSize = 10.5; $t.FontWeight = [System.Windows.FontWeights]::Bold; $t.Foreground = Brush '#6B7686'
        [System.Windows.Controls.Grid]::SetColumn($t, $i); $i++
        [void]$hdr.Children.Add($t)
    }
    $hdr.Margin = TH 0 0 0 6
    [void]$ui.RepCompare.Children.Add($hdr)
    foreach ($def in $Script:MetricDefs) {
        $row = New-Object System.Windows.Controls.Grid
        $row.Margin = TH 0 0 0 0
        foreach ($w in 160, 90, 90, 0) { $cd = New-Object System.Windows.Controls.ColumnDefinition; if ($w) { $cd.Width = New-Object System.Windows.GridLength $w }; $row.ColumnDefinitions.Add($cd) }
        $border = New-Object System.Windows.Controls.Border
        $border.BorderBrush = Brush '#1C222C'; $border.BorderThickness = TH 0 1 0 0; $border.Padding = TH 0 8 0 8
        $vals = @(
            @($def.N, '#C9D1DC'),
            @($(if ($before) { "$(([double]$before.($def.K)).ToString($def.F))$($def.U)" } else { '-' }), '#8B95A5'),
            @("$(([double]$now.($def.K)).ToString($def.F))$($def.U)", '#FFFFFF')
        )
        if ($before) {
            $dl = Get-Delta $def $before $now
            $col = if ($dl.Same) { '#8B95A5' } elseif ($dl.Improved) { '#4ADE80' } else { '#FB7185' }
            $vals += , @("$($dl.Text)  ($($dl.Pct)%)", $col)
        } else { $vals += , @('', '#8B95A5') }
        for ($c = 0; $c -lt 4; $c++) {
            $t = New-Object System.Windows.Controls.TextBlock
            $t.Text = $vals[$c][0]; $t.Foreground = Brush $vals[$c][1]
            if ($c -eq 2) { $t.FontWeight = [System.Windows.FontWeights]::SemiBold }
            [System.Windows.Controls.Grid]::SetColumn($t, $c)
            [void]$row.Children.Add($t)
        }
        $border.Child = $row
        [void]$ui.RepCompare.Children.Add($border)
    }
}

function HtmlEnc([string]$s) { [System.Net.WebUtility]::HtmlEncode($s) }
function New-ServiceReport {
    $client  = $ui.RepClient.Text.Trim()
    $phone   = $ui.RepPhone.Text.Trim()
    $price   = $ui.RepPrice.Text.Trim()
    $contact = $ui.RepContact.Text.Trim()
    $notes   = $ui.RepNotes.Text.Trim()
    $before  = Get-BeforeMetrics
    $now     = Get-Metrics
    $folio   = (Get-Date).ToString('yyMMdd-HHmm')
    $fecha   = (Get-Date).ToString('dd/MM/yyyy HH:mm')
    $lic     = $Script:LicInfo
    $licTxt  = if ($lic) { if ($lic.Licensed) { "Activado (Windows $($lic.Edition))" } else { "Sin activar (Windows $($lic.Edition))" } } else { 'No verificado' }

    # resultados
    $rows = ''; $hl = ''
    foreach ($def in $Script:MetricDefs) {
        $nv = "$(([double]$now.($def.K)).ToString($def.F))$($def.U)"
        if ($before) {
            $bv = "$(([double]$before.($def.K)).ToString($def.F))$($def.U)"
            $dl = Get-Delta $def $before $now
            $cls = if ($dl.Same) { 'neu' } elseif ($dl.Improved) { 'good' } else { 'bad' }
            $rows += "<tr><td>$(HtmlEnc $def.N)</td><td>$bv</td><td><b>$nv</b></td><td class='$cls'>$($dl.Text) ($($dl.Pct)%)</td></tr>"
            if ($def.K -in 'RamGB', 'Procesos', 'Inicio' -and $dl.Improved -and -not $dl.Same) {
                $lbl = @{ RamGB = 'menos RAM en uso'; Procesos = 'menos procesos abiertos'; Inicio = 'menos programas al iniciar' }[$def.K]
                $hl += "<div class='hcard'><b>$([math]::Abs($dl.Pct))%</b><span>$lbl</span></div>"
            }
        } else {
            $rows += "<tr><td>$(HtmlEnc $def.N)</td><td>-</td><td><b>$nv</b></td><td class='neu'>-</td></tr>"
        }
    }
    if ($hl) { $hl = "<div class='hl'>$hl</div>" }
    $measNote = if ($before) { "Antes: medido el $($before.Fecha). Después: medido el $($now.Fecha)." } else { "Medición tomada el $($now.Fecha)." }

    # trabajo realizado
    $sections = [ordered]@{}
    $cur = 'Ajustes generales'
    if (Test-Path $Script:HistFile) {
        foreach ($line in (Get-Content $Script:HistFile -Encoding UTF8)) {
            if ($line.StartsWith('H|')) { $cur = $line.Substring(2) }
            elseif ($line.StartsWith('O|')) {
                if (-not $sections.Contains($cur)) { $sections[$cur] = New-Object System.Collections.ArrayList }
                $txt = $line.Substring(2)
                if (-not $sections[$cur].Contains($txt)) { [void]$sections[$cur].Add($txt) }
            }
        }
    }
    $work = ''
    $totalOk = 0
    foreach ($k in $sections.Keys) {
        $items = $sections[$k]; $totalOk += $items.Count
        $lis = ($items | ForEach-Object { "<li>$(HtmlEnc $_)</li>" }) -join ''
        $work += "<div class='sec'><h4>$(HtmlEnc $k)<span>$($items.Count)</span></h4><ul>$lis</ul></div>"
    }
    if (-not $work) { $work = "<p class='muted'>Todavía no se ha aplicado ninguna optimización con esta herramienta.</p>" }

    # recomendaciones
    $recs = @()
    if ($HW.EsHDD)       { $recs += '<b>Cambiar el disco mecánico por un SSD.</b> Es la mejora con más impacto: el equipo arranca y abre programas de 3 a 5 veces más rápido.' }
    if ($HW.RAMGB -lt 6) { $recs += "<b>Ampliar la memoria RAM a 8 GB.</b> Con $($HW.RAMGB) GB el equipo se queda corto para navegar con varias pestañas." }
    if ($HW.EsWin10)     { $recs += '<b>Windows 10 ya no recibe parches de seguridad.</b> Mantener Defender activo, el navegador actualizado y evitar descargas de sitios desconocidos.' }
    $recs += 'Evitar instalar "optimizadores", "limpiadores de RAM" o programas de sitios no oficiales.'
    $recs += 'Reiniciar el equipo al menos una vez por semana y mantener al menos 15% del disco libre.'
    $recHtml = ($recs | ForEach-Object { "<li>$_</li>" }) -join ''

    $clientHtml = "<div class='kv'><span>Cliente</span><b>$(HtmlEnc $(if ($client) { $client } else { '-' }))</b></div>"
    if ($phone) { $clientHtml += "<div class='kv'><span>Teléfono</span><b>$(HtmlEnc $phone)</b></div>" }
    $clientHtml += "<div class='kv'><span>Fecha</span><b>$fecha</b></div><div class='kv'><span>Técnico</span><b>$(HtmlEnc $Brand.Name)</b></div>"
    if ($contact) { $clientHtml += "<div class='kv'><span>Contacto</span><b>$(HtmlEnc $contact)</b></div>" }

    $diskTxt = HtmlEnc $Script:DiskTxt
    $eqHtml = "<div class='kv'><span>Modelo</span><b>$(HtmlEnc $HW.Modelo)</b></div><div class='kv'><span>Procesador</span><b>$(HtmlEnc $HW.CPU)</b></div>" +
              "<div class='kv'><span>Memoria</span><b>$($HW.RAMGB) GB</b></div><div class='kv'><span>Disco</span><b>$diskTxt</b></div>" +
              "<div class='kv'><span>Sistema</span><b>$(HtmlEnc $HW.Windows)</b></div><div class='kv'><span>Licencia</span><b>$(HtmlEnc $licTxt)</b></div>"

    $notesHtml = if ($notes) { "<h2>Notas</h2><div class='box notes'>$((HtmlEnc $notes) -replace "`r?`n", '<br>')</div>" } else { '' }
    $priceHtml = if ($price) { "<div class='total'><span>Total del servicio</span><b>$(HtmlEnc $price)</b></div>" } else { '' }
    $footContact = if ($contact) { " · $(HtmlEnc $contact)" } else { '' }
    $brandName = HtmlEnc $Brand.Name

    $html = @"
<!DOCTYPE html>
<html lang="es"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Reporte de servicio $folio · $brandName</title>
<style>
*{box-sizing:border-box}
body{margin:0;background:#eceef5;font-family:'Segoe UI',system-ui,-apple-system,sans-serif;color:#1f2430}
.page{max-width:920px;margin:32px auto;background:#fff;border-radius:18px;overflow:hidden;box-shadow:0 12px 48px rgba(30,30,80,.14)}
.top{background:linear-gradient(135deg,#8B5CF6,#3B82F6);color:#fff;padding:34px 42px;display:flex;justify-content:space-between;align-items:center}
.logo{display:flex;align-items:center;gap:16px}
.mark{width:56px;height:56px;border-radius:14px;background:rgba(255,255,255,.18);border:1px solid rgba(255,255,255,.3);display:flex;align-items:center;justify-content:center;font:700 19px Consolas,monospace}
.brand{font-size:26px;font-weight:700;letter-spacing:.2px}
.tag{opacity:.88;font-size:13.5px;margin-top:2px}
.meta{text-align:right;font-size:13px;opacity:.95}.meta b{font-size:19px;display:block;margin-bottom:2px}
.body{padding:30px 42px 36px}
h2{font-size:12.5px;text-transform:uppercase;letter-spacing:1.4px;color:#7b8194;margin:30px 0 12px}
.grid{display:grid;grid-template-columns:1fr 1fr;gap:16px}
.box{border:1px solid #e6e8f0;border-radius:14px;padding:16px 20px}
.box h3{margin:0 0 8px;font-size:12px;text-transform:uppercase;letter-spacing:1.2px;color:#7b8194}
.kv{display:flex;justify-content:space-between;gap:16px;padding:6px 0;font-size:14px;border-bottom:1px dashed #eceef4}.kv:last-child{border:0}
.kv span{color:#7b8194;white-space:nowrap}.kv b{font-weight:600;text-align:right}
.hl{display:grid;grid-template-columns:repeat(3,1fr);gap:14px;margin-bottom:16px}
.hcard{border-radius:14px;padding:18px 20px;background:linear-gradient(135deg,#f1ecff,#e7f0ff)}
.hcard b{font-size:30px;color:#5b3fd6;display:block;line-height:1.1}.hcard span{font-size:13px;color:#4b5563}
table{width:100%;border-collapse:collapse;font-size:14px}
th{text-align:left;color:#7b8194;font-weight:600;font-size:11.5px;text-transform:uppercase;letter-spacing:.8px;padding:10px 12px;border-bottom:2px solid #eceef4}
td{padding:11px 12px;border-bottom:1px solid #f1f2f7}
.good{color:#059669;font-weight:600}.bad{color:#dc2626;font-weight:600}.neu{color:#7b8194}
.small{font-size:12px;color:#7b8194;margin-top:8px}
.sec{border:1px solid #eef0f6;border-radius:12px;padding:12px 16px;margin-bottom:10px}
.sec h4{margin:0 0 6px;font-size:14px;display:flex;align-items:center;gap:8px}
.sec h4 span{background:#eef0ff;color:#4f46e5;border-radius:10px;padding:1px 9px;font-size:11.5px}
.sec ul{margin:0;padding-left:18px;columns:2;column-gap:30px;font-size:12.5px;color:#4b5563}.sec li{margin:2px 0;break-inside:avoid}
.rec{padding-left:20px}.rec li{margin:8px 0;font-size:14px;line-height:1.45}
.notes{font-size:14px;line-height:1.5}
.total{display:flex;justify-content:space-between;align-items:center;background:linear-gradient(135deg,#1e1b4b,#111827);color:#fff;border-radius:14px;padding:20px 24px;margin-top:28px}
.total span{opacity:.85}.total b{font-size:26px}
.muted{color:#7b8194}
.foot{padding:22px 42px;background:#f6f7fb;color:#7b8194;font-size:13px;display:flex;justify-content:space-between;border-top:1px solid #eceef4}
.foot b{color:#5b3fd6}
.btn{position:fixed;right:26px;bottom:26px;background:linear-gradient(135deg,#8B5CF6,#3B82F6);color:#fff;border:0;border-radius:12px;padding:13px 20px;font:600 14px 'Segoe UI',sans-serif;cursor:pointer;box-shadow:0 8px 24px rgba(99,102,241,.45)}
@media print{body{background:#fff}.page{margin:0;box-shadow:none;border-radius:0;max-width:none}.btn{display:none}
 .top,.hcard,.total,.sec h4 span{-webkit-print-color-adjust:exact;print-color-adjust:exact}}
</style></head>
<body>
<button class="btn" onclick="window.print()">Guardar PDF / Imprimir</button>
<div class="page">
  <div class="top">
    <div class="logo"><div class="mark">&lt;/&gt;</div><div><div class="brand">$brandName</div><div class="tag">Reporte de optimización de equipo</div></div></div>
    <div class="meta"><b>Folio $folio</b>$fecha</div>
  </div>
  <div class="body">
    <div class="grid">
      <div class="box"><h3>Servicio</h3>$clientHtml</div>
      <div class="box"><h3>Equipo</h3>$eqHtml</div>
    </div>
    <h2>Resultados</h2>
    $hl
    <table><tr><th>Medición</th><th>Antes</th><th>Después</th><th>Cambio</th></tr>$rows</table>
    <div class="small">$measNote</div>
    <h2>Trabajo realizado · $totalOk acciones</h2>
    $work
    <h2>Recomendaciones</h2>
    <ul class="rec">$recHtml</ul>
    $notesHtml
    $priceHtml
  </div>
  <div class="foot"><span>Gracias por tu confianza.</span><span><b>$brandName</b>$footContact</span></div>
</div>
</body></html>
"@
    $desk = [Environment]::GetFolderPath('Desktop')
    $safe = if ($client) { $client -replace '[^\w\-]+', '_' } else { 'cliente' }
    $file = Join-Path $desk ('Reporte_{0}_{1:yyyy-MM-dd_HHmm}.html' -f $safe, (Get-Date))
    [IO.File]::WriteAllText($file, $html, (New-Object System.Text.UTF8Encoding $true))
    return $file
}

# =====================================================================================
#  EVENTOS
# =====================================================================================
$Script:PageNames = 'Home', 'Tweaks', 'Bloat', 'Apps', 'Startup', 'Clean', 'Report', 'System'
foreach ($p in $Script:PageNames) {
    $ui["Nav$p"].Add_Checked({
        $target = $this.Name.Substring(3)
        foreach ($q in $Script:PageNames) { $ui["Page$q"].Visibility = $(if ($q -eq $target) { 'Visible' } else { 'Collapsed' }) }
        if ($target -eq 'Tweaks' -and -not $Script:TweaksBuilt) { Build-Tweaks; $Script:TweaksBuilt = $true }
        if ($target -eq 'Apps' -and -not $Script:AppsBuilt) { Build-Apps; $Script:AppsBuilt = $true }
        if ($target -eq 'Clean' -and -not $Script:CleanBuilt) { Build-Clean; $Script:CleanBuilt = $true }
        if ($target -eq 'Startup') { Build-Startup }
        if ($target -eq 'Report') { Build-Compare }
        if ($target -eq 'Bloat' -and -not $Script:BloatScanned -and -not $Sync.Job) { Start-BloatScan }
    })
}

$ui.BtnMin.Add_Click({ $window.WindowState = 'Minimized' })
$ui.BtnMax.Add_Click({ $window.WindowState = $(if ($window.WindowState -eq 'Maximized') { 'Normal' } else { 'Maximized' }) })
$ui.BtnClose.Add_Click({ $window.Close() })
$window.Add_StateChanged({
    if ($window.WindowState -eq 'Maximized') { $ui.RootBorder.Margin = TH 7 7 7 7; $ui.BtnMax.Content = Glyph 0xE923 }
    else { $ui.RootBorder.Margin = TH 0 0 0 0; $ui.BtnMax.Content = Glyph 0xE922 }
})

# --- Panel
$ui.BtnSeeTweaks.Add_Click({ $ui.NavTweaks.IsChecked = $true })
$ui.BtnRecommended.Add_Click({
    $ids = @($Script:Tweaks | Where-Object Rec | ForEach-Object Id)
    $msg = "Se va a aplicar:`n`n  •  Punto de restauración`n  •  $($ids.Count) optimizaciones recomendadas`n  •  Quitar apps basura (las recomendadas)`n  •  Limpieza de temporales`n`nTarda unos minutos y todo se puede deshacer. ¿Continuar?"
    if ((Show-Msg $msg 'YesNo' 'Question') -ne 'Yes') { return }
    if (-not (Test-Path $Script:BeforeFile)) { Save-BeforeMetrics }
    Start-Work -Title 'Optimización recomendada' -Params @{ Ids = $ids } -Work {
        $total = $Params.Ids.Count + 3; $n = 0
        T-RestorePoint; $n++; $Sync.Progress = [int]($n / $total * 100)
        foreach ($id in $Params.Ids) { Invoke-Tweak $id; $n++; $Sync.Progress = [int]($n / $total * 100) }
        Step 'Quitando apps basura'
        Remove-Bloat @(Get-BloatInstalled | Where-Object Default | ForEach-Object Name)
        $n++; $Sync.Progress = [int]($n / $total * 100)
        Invoke-Cleanup @{ Temp = $true; WU = $true; DO = $true; Bin = $true }
        $Sync.BloatResult = @(Get-BloatInstalled)
    } -OnDone {
        Build-Bloat
        if ((Show-Msg "¡Listo! Reinicia el equipo para que todos los cambios surtan efecto.`n`nDespués de reiniciar, abre el optimizador y ve a 'Reporte al cliente' para generar el reporte.`n`n¿Reiniciar ahora?" 'YesNo' 'Information') -eq 'Yes') { Restart-Computer -Force }
    }
})

# --- Optimizar
$ui.BtnTwRec.Add_Click({ foreach ($t in $Script:Tweaks) { $Script:TweakChecks[$t.Id].IsChecked = $t.Rec } })
$ui.BtnTwNone.Add_Click({ foreach ($c in $Script:TweakChecks.Values) { $c.IsChecked = $false } })
$ui.BtnTwApply.Add_Click({
    $ids = @($Script:Tweaks | Where-Object { $Script:TweakChecks[$_.Id].IsChecked } | ForEach-Object Id)
    if (-not $ids) { Show-Msg 'No hay nada seleccionado.' | Out-Null; return }
    if (-not (Test-Path $Script:BeforeFile)) { Save-BeforeMetrics }
    Start-Work -Title "Aplicando $($ids.Count) optimizaciones" -Params @{ Ids = $ids; Restore = [bool]$ui.ChkRestore.IsChecked } -Work {
        $total = $Params.Ids.Count + 1; $n = 0
        if ($Params.Restore) { T-RestorePoint }
        $n++; $Sync.Progress = [int]($n / $total * 100)
        foreach ($id in $Params.Ids) { Invoke-Tweak $id; $n++; $Sync.Progress = [int]($n / $total * 100) }
        LogInfo 'Reinicia el equipo para aplicar todos los cambios.'
    }
})

# --- Bloatware
$ui.BtnBloatScan.Add_Click({ Start-BloatScan })
$ui.BtnBloatAll.Add_Click({ foreach ($c in (Get-Checks $ui.BloatPanel)) { $c.IsChecked = $true } })
$ui.BtnBloatNone.Add_Click({ foreach ($c in (Get-Checks $ui.BloatPanel)) { $c.IsChecked = $false } })
$ui.BtnBloatRemove.Add_Click({
    $sel = @((Get-Checks $ui.BloatPanel) | Where-Object { $_.IsChecked } | ForEach-Object { [string]$_.Tag })
    if (-not $sel) { Show-Msg 'No hay apps seleccionadas.' | Out-Null; return }
    if ((Show-Msg "¿Quitar $($sel.Count) app(s)?`n`nSe pueden reinstalar gratis desde Microsoft Store." 'YesNo' 'Question') -ne 'Yes') { return }
    if (-not (Test-Path $Script:BeforeFile)) { Save-BeforeMetrics }
    $names = @($sel | Where-Object { $_ -ne 'ONEDRIVE' })
    Start-Work -Title "Quitando $($sel.Count) apps" -Params @{ Names = $names; OneDrive = ($sel -contains 'ONEDRIVE') } -Work {
        Step 'Apps basura quitadas'
        Remove-Bloat $Params.Names
        if ($Params.OneDrive) { Remove-OneDrive }
        $Sync.BloatResult = @(Get-BloatInstalled)
    } -OnDone { Build-Bloat }
})

# --- Apps
$ui.BtnAppsEssential.Add_Click({ foreach ($c in (Get-Checks $ui.AppsPanel)) { $c.IsChecked = [bool]$c.Tag.Ess }; Update-AppsCount })
$ui.BtnAppsNone.Add_Click({ foreach ($c in (Get-Checks $ui.AppsPanel)) { $c.IsChecked = $false }; Update-AppsCount })
$ui.BtnAppsInstall.Add_Click({
    $apps = @((Get-Checks $ui.AppsPanel) | Where-Object { $_.IsChecked } | ForEach-Object { @{ Id = $_.Tag.Id; Name = $_.Tag.Name; Src = $_.Tag.Src } })
    if (-not $apps) { Show-Msg 'No hay apps seleccionadas.' | Out-Null; return }
    Start-Work -Title "Instalando $($apps.Count) app(s)" -Params @{ Apps = $apps } -Work { Step 'Apps instaladas'; Install-Apps $Params.Apps }
})
$ui.BtnAppsUpgrade.Add_Click({ Start-Work -Title 'Actualizando apps' -Work { Update-AllApps } })

# --- Inicio
$ui.BtnStReload.Add_Click({ Build-Startup })
$ui.BtnTaskMgr.Add_Click({ Start-Process taskmgr.exe -ArgumentList '/0 /startup' })
$ui.BtnStApply.Add_Click({
    $changed = 0
    foreach ($c in (Get-Checks $ui.StartupPanel)) {
        $want = [bool]$c.IsChecked
        if ($want -ne [bool]$c.Tag.Enabled) {
            if ($changed -eq 0) {
                if (-not (Test-Path $Script:BeforeFile)) { Save-BeforeMetrics }
                Add-LogLine 'head' 'Programas de inicio'
            }
            try {
                Set-StartupItem $c.Tag $want
                $changed++
                Add-LogLine 'ok' ('{0}: {1}' -f $c.Tag.Name, $(if ($want) { 'activado al inicio' } else { 'ya no arranca con Windows' }))
            } catch { Add-LogLine 'warn' "No se pudo cambiar $($c.Tag.Name)" }
        }
    }
    if (-not $changed) { Add-LogLine 'skip' 'Sin cambios en programas de inicio' -NoHistory }
    Build-Startup
})

# --- Limpieza
$ui.BtnClean.Add_Click({
    $o = @{}
    foreach ($c in (Get-Checks $ui.CleanPanel)) { $o[[string]$c.Tag] = [bool]$c.IsChecked }
    Start-Work -Title 'Limpieza' -Params @{ O = $o } -Work { Invoke-Cleanup $Params.O } -OnDone { Update-Stats }
})

# --- Reporte
$ui.BtnMeasure.Add_Click({ Build-Compare })
$ui.BtnMeasureBefore.Add_Click({
    if ((Show-Msg "¿Reemplazar la medición de 'antes' por la de este momento?`n`nHazlo solo al empezar con un equipo nuevo, antes de optimizar." 'YesNo' 'Question') -ne 'Yes') { return }
    Save-BeforeMetrics
    if (Test-Path $Script:HistFile) {
        if ((Show-Msg '¿Empezar también un historial de trabajo nuevo? (para un cliente nuevo)' 'YesNo' 'Question') -eq 'Yes') { Remove-Item $Script:HistFile -Force }
    }
    Build-Compare
    Add-LogLine 'ok' "Medición de 'antes' guardada" -NoHistory
})
$ui.BtnReport.Add_Click({
    try {
        $file = New-ServiceReport
        Add-LogLine 'ok' "Reporte guardado en el Escritorio: $(Split-Path $file -Leaf)" -NoHistory
        Start-Process $file
    } catch { Add-LogLine 'warn' "No se pudo generar el reporte: $($_.Exception.Message)" -NoHistory }
})

# --- Sistema
$ui.BtnActCheck.Add_Click({ Start-Work -Title 'Verificando activación' -Quiet -Work { $Sync.LicInfo = Get-LicInfo } -OnDone { Update-LicUI $Sync.LicInfo } })
$ui.BtnActivate.Add_Click({
    Start-Work -Title 'Activando Windows' -Work { Step 'Activación de Windows'; Invoke-Activation; $Sync.LicInfo = Get-LicInfo } -OnDone { Update-LicUI $Sync.LicInfo }
})
$ui.BtnActKey.Add_Click({
    $k = $ui.KeyBox.Text.Trim().ToUpper()
    if ($k -notmatch '^[A-Z0-9]{5}(-[A-Z0-9]{5}){4}$') { Show-Msg 'La clave debe tener el formato XXXXX-XXXXX-XXXXX-XXXXX-XXXXX' 'OK' 'Warning' | Out-Null; return }
    Start-Work -Title 'Activando con clave' -Params @{ Key = $k } -Work { Step 'Activación de Windows'; Invoke-Activation -Key $Params.Key; $Sync.LicInfo = Get-LicInfo } -OnDone { Update-LicUI $Sync.LicInfo }
})
$ui.BtnActSettings.Add_Click({ Start-Process 'ms-settings:activation' })
$ui.BtnRestorePoint.Add_Click({ Start-Work -Title 'Creando punto de restauración' -Work { T-RestorePoint } })
$ui.BtnRstrui.Add_Click({ Start-Process rstrui.exe })
$ui.BtnUndo.Add_Click({
    if ((Show-Msg "¿Regresar servicios, registro, tareas y energía a como estaban antes del optimizador?`n`n(Las apps quitadas no regresan solas: se reinstalan desde Microsoft Store.)" 'YesNo' 'Warning') -ne 'Yes') { return }
    Start-Work -Title 'Deshaciendo cambios' -Work { Restore-All }
})
$ui.BtnDriversWU.Add_Click({ Start-Process 'ms-settings:windowsupdate-optionalupdates' })
$ui.BtnWinUpdate.Add_Click({ Start-Process 'ms-settings:windowsupdate' })
$ui.BtnLogs.Add_Click({ Start-Process explorer.exe (Join-Path $Script:Root 'logs') })
$ui.BtnDriversWeb.Add_Click({
    $url = switch -Regex ($HW.Modelo) {
        'HP|Hewlett' { 'https://support.hp.com/mx-es/drivers' }
        'Lenovo'     { 'https://pcsupport.lenovo.com/mx/es' }
        'Dell'       { 'https://www.dell.com/support/home/es-mx' }
        'ASUS'       { 'https://www.asus.com/mx/support/download-center/' }
        'Acer'       { 'https://www.acer.com/mx-es/support/drivers-and-manuals' }
        default      { 'https://www.bing.com/search?q=' + [uri]::EscapeDataString("$($HW.Modelo) drivers") }
    }
    Start-Process $url
})

# --- cierre
$window.Add_Closing({
    param($s, $e)
    if ($Sync.Job) {
        if ((Show-Msg 'Hay una tarea en curso. Si cierras ahora puede quedar a medias. ¿Salir de todos modos?' 'YesNo' 'Warning') -ne 'Yes') { $e.Cancel = $true; return }
        try { $Sync.Job.PS.Stop() } catch {}
    }
    $Script:Timer.Stop()
})

# ---------- temporizador: pasa el registro del motor a la ventana y actualiza la RAM
$Script:Timer = New-Object System.Windows.Threading.DispatcherTimer
$Script:Timer.Interval = [TimeSpan]::FromMilliseconds(150)
$Script:Timer.Add_Tick({
    $line = $null
    while ($Sync.Log.TryDequeue([ref]$line)) { $parts = $line.Split([char]'|', 2); Add-LogLine $parts[0] $parts[1] }
    $job = $Sync.Job
    if ($job) {
        $ui.StatusText.Text = $Sync.Status
        if ($Sync.Progress -gt 0) { $ui.Progress.IsIndeterminate = $false; $ui.Progress.Value = $Sync.Progress }
        else { $ui.Progress.IsIndeterminate = $true }
        if ($job.Handle.IsCompleted) {
            try { [void]$job.PS.EndInvoke($job.Handle) } catch { Add-LogLine 'warn' $_.Exception.Message -NoHistory }
            foreach ($er in @($job.PS.Streams.Error)) { try { Add-Content -Path $Script:LogFile -Value "[detalle] $er" -Encoding UTF8 } catch {} }
            $job.PS.Dispose(); $job.RS.Close(); $job.RS.Dispose()
            while ($Sync.Log.TryDequeue([ref]$line)) { $parts = $line.Split([char]'|', 2); Add-LogLine $parts[0] $parts[1] }
            $Sync.Job = $null
            $ui.Progress.IsIndeterminate = $false
            $ui.Progress.Value = 0
            $ui.StatusText.Text = 'Listo'
            if (-not $job.Quiet) { Add-LogLine 'head' "■ Terminado: $($job.Title)" }
            Set-Busy $false
            if ($job.OnDone) { & $job.OnDone }
        }
    }
    $Sync.Tick++
    if ($Sync.Tick % 33 -eq 0) { Update-Stats }
})

# =====================================================================================
#  ARRANQUE
# =====================================================================================
Build-Home
Add-LogLine 'head' "$($Brand.Name) $($Brand.App) v$($Brand.Version) listo" -NoHistory
Add-LogLine 'info' "$($HW.Modelo)  ·  $($HW.RAMGB) GB RAM  ·  disco $($Script:DiskTxt)  ·  $($HW.Windows)" -NoHistory
Add-LogLine 'info' 'Empieza por "Optimizar ahora" en el Panel, o revisa cada sección del menú.' -NoHistory

if ($Script:Snapshot) {
    # Modo de prueba: dibuja cada pagina a PNG sin aplicar nada
    $Sync.BloatResult = @(
        [pscustomobject]@{ Name = 'Microsoft.BingNews'; Friendly = 'Noticias'; Default = $true },
        [pscustomobject]@{ Name = 'Microsoft.ZuneVideo'; Friendly = 'Películas y TV'; Default = $true },
        [pscustomobject]@{ Name = 'Microsoft.YourPhone'; Friendly = 'Tu teléfono / Enlace móvil'; Default = $false })
    Build-Bloat
    Update-Stats
    Update-LicUI ([pscustomobject]@{ Edition = 'Home'; Licensed = $true; OemKey = 'XXXXX-XXXXX-XXXXX-XXXXX-ABCDE'; OemEdition = 'Home'; Match = $true })
    $ui.RepClient.Text = 'Juan Pérez'; $ui.RepPrice.Text = '$350 MXN'
    $window.WindowStartupLocation = 'Manual'; $window.Left = -5000; $window.Top = 0; $window.ShowActivated = $false
    $window.Show()
    foreach ($p in $Script:PageNames) {
        $ui["Nav$p"].IsChecked = $true
        $window.UpdateLayout()
        $window.Dispatcher.Invoke([action] {}, [System.Windows.Threading.DispatcherPriority]::Render)
        $root = $ui.RootBorder
        $bmp = New-Object System.Windows.Media.Imaging.RenderTargetBitmap ([int]$root.ActualWidth), ([int]$root.ActualHeight), 96, 96, ([System.Windows.Media.PixelFormats]::Pbgra32)
        $bmp.Render($root)
        $enc = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
        $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($bmp))
        $fs = [System.IO.File]::Create((Join-Path $env:OPTIMIZADOR_SNAPSHOT "page_$p.png"))
        $enc.Save($fs); $fs.Close()
    }
    $rep = New-ServiceReport
    Move-Item $rep (Join-Path $env:OPTIMIZADOR_SNAPSHOT 'reporte.html') -Force
    $window.Close()
    return
}

$window.Add_ContentRendered({
    Close-Splash
    $window.Activate() | Out-Null
    $window.Dispatcher.BeginInvoke([action] {
        Update-Stats
        if (-not (Test-Path $Script:BeforeFile)) { try { Save-BeforeMetrics } catch {} }
        Add-LogLine 'skip' ('Abierto en {0:N1} s' -f $Script:StartClock.Elapsed.TotalSeconds) -NoHistory
    }, [System.Windows.Threading.DispatcherPriority]::Background) | Out-Null
    Start-Work -Title 'Verificando activación' -Quiet -Work { $Sync.LicInfo = Get-LicInfo } -OnDone { Update-LicUI $Sync.LicInfo }
})
$Script:Timer.Start()
[void]$window.ShowDialog()
