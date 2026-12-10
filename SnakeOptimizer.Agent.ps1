<#
.SYNOPSIS
    Monitor do SnakeOptimizer na bandeja do Windows (perto do relógio).

.DESCRIPTION
    Fica de olho no PC e mostra um aviso quando algo pede atenção: pouco espaço no disco, proteção desligada, reinício
    pendente, manutenção atrasada, Windows sem suporte e programas desatualizados. Só lê; o menu do ícone abre o SnakeOptimizer
    para acelerar, limpar ou verificar o PC. Ligue e desligue em Sobre o SnakeOptimizer > Monitor na bandeja.
#>
[CmdletBinding()]
param (
    # Aberto pela entrada do PC (instalação para todos os usuários): respeita quem desligou o monitor na própria conta.
    [switch]$Machine
)

$ErrorActionPreference = "Continue"

# O monitor nunca roda como Administrador: com o UAC ligado, um monitor elevado (aberto de uma janela elevada sem passar
# pelo Explorador) fecha na hora, e quem o abriu diz que ele abre com o Windows. Com o UAC desligado, toda conta de
# Administrador já roda assim, e não há como abrir sem a elevação.
try {
    $principal = New-Object Security.Principal.WindowsPrincipal ([Security.Principal.WindowsIdentity]::GetCurrent())
    $lua = (Get-ItemProperty -LiteralPath "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" -Name "EnableLUA" -ErrorAction Stop).EnableLUA

    if ([int]$lua -ne 0 -and $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        exit 0
    }
}
catch {
    Write-Verbose "Monitor: $($_.Exception.Message)"
}

# Uma cópia só por sessão do Windows.
$createdNew = $false
$script:Mutex = New-Object System.Threading.Mutex($true, "Local\SnakeOptimizer.Agent", [ref]$createdNew)

if (-not $createdNew) {
    exit 0
}

Add-Type -AssemblyName System.Windows.Forms, System.Drawing

$moduleRoot = Join-Path $PSScriptRoot "modules"

try {
    $manifest = Import-PowerShellDataFile -LiteralPath (Join-Path $moduleRoot "Modules.psd1") -ErrorAction Stop
    $script:AgentModules = @($manifest.Common)

    foreach ($name in $script:AgentModules) {
        $modulePath = Join-Path $moduleRoot "$name.psm1"

        try {
            Import-Module -Name $modulePath -Force -DisableNameChecking -Global -ErrorAction Stop
        }
        catch {
            Import-Module -Name ([System.Management.Automation.WildcardPattern]::Escape($modulePath)) -Force -DisableNameChecking -Global -ErrorAction Stop
        }
    }
}
catch {
    $script:Mutex.ReleaseMutex()
    exit 1
}

if ($Machine -and (Test-SnakeOptimizerAgentOptedOut)) {
    $script:Mutex.ReleaseMutex()
    exit 0
}

$script:StopSignal = New-Object System.Threading.EventWaitHandle($false, [System.Threading.EventResetMode]::AutoReset, (Get-SnakeOptimizerAgentStopEventName))
# Sem o estado guardado, é a primeira vez que o monitor abre neste usuário: um balão diz que ele está ali.
$script:FirstRun = -not (Test-Path -LiteralPath (Get-SnakeOptimizerAgentStatePath) -PathType Leaf)
$script:State = Read-SnakeOptimizerAgentState
$script:Alerts = @{}
# O que o clique no último balão abre (o Id de uma ação, "" = só a janela). $null: o balão só informa, e o clique não
# abre nada (sem isto, clicar no balão da pausa ou da pasta apagada repetia o aviso anterior).
$script:LastAction = $null
# A pasta deste monitor sumiu e ele sai para o da instalação entrar (Open-AgentWindow e o relógio do monitor).
$script:Relocate = $false
$script:Worker = $null
$script:WorkerHandle = $null
$script:WorkerIds = @()
$script:WorkerStarted = [datetime]::MinValue
$script:FirstReading = $false
$script:StateDirty = $false
$script:Closing = $false

# Uma leitura em segundo plano que passa disso (um winget travado, por exemplo) é abandonada: as outras conferências não
# podem ficar esperando por ela.
$script:WorkerTimeout = [TimeSpan]::FromMinutes(5)


function Open-AgentWindow {
    # Abre a janela do SnakeOptimizer, opcionalmente já rodando uma ação (Id da navegação).
    param ([string]$Action = "")

    $gui = Join-Path $PSScriptRoot "SnakeOptimizer.Gui.ps1"

    # A pasta de onde este monitor abriu sumiu (uma cópia temporária apagada, ou uma atualização que trocou a pasta com
    # ele aberto). Com o SnakeOptimizer instalado no PC, abre a janela de lá e troca o monitor pelo da instalação (a
    # tarefa \SnakeOptimizer\Monitor), em vez de só avisar.
    if (-not (Test-Path -LiteralPath $gui -PathType Leaf)) {
        $installed = Join-Path $env:ProgramData "SnakeOptimizer\app\SnakeOptimizer.Gui.ps1"
        # A cópia do usuário (o launcher sem Administrador baixa para %LOCALAPPDATA%).
        $userCopy = Join-Path $env:LOCALAPPDATA "SnakeOptimizer\app\SnakeOptimizer.Gui.ps1"

        if ($installed -ne $gui -and (Test-Path -LiteralPath $installed -PathType Leaf)) {
            $gui = $installed
            $script:Relocate = $true
        }
        elseif ($userCopy -ne $gui -and (Test-Path -LiteralPath $userCopy -PathType Leaf)) {
            # Abre a janela de lá; sem tarefa de monitor para trocar, este ícone fecha logo em seguida (pasta apagada).
            $gui = $userCopy
        }
    }

    if (-not (Test-Path -LiteralPath $gui -PathType Leaf)) {
        # Nenhuma cópia do SnakeOptimizer no PC: este ícone é de uma pasta apagada. Avisar a cada clique não resolve nada;
        # ele explica uma vez e fecha (e tira a entrada de início que apontava para cá).
        Stop-AgentFolderGone
        return
    }

    $arguments = "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File $(ConvertTo-SnakeOptimizerCommandLineArgument -Value $gui)"
    if ($Action) { $arguments += " -Action $Action" }

    try {
        Start-Process -FilePath (Get-SnakeOptimizerPowerShellPath) -ArgumentList $arguments -WindowStyle Hidden -ErrorAction Stop

        # Aberta a janela da instalação, este monitor (da pasta que sumiu) sai, e o da instalação entra no lugar.
        if ($script:Relocate) { [System.Windows.Forms.Application]::Exit() }
    }
    catch {
        # O clique neste balão não pode repetir o aviso anterior.
        $script:LastAction = $null
        $script:Notify.ShowBalloonTip(5000, "SnakeOptimizer", "O Windows não deixou abrir o SnakeOptimizer agora. Tente de novo pelo atalho do SnakeOptimizer.", [System.Windows.Forms.ToolTipIcon]::Error)
    }
}


function Test-AgentWindowOpen {
    # A janela do SnakeOptimizer está aberta nesta sessão (mesmo escondida na bandeja). A trava da janela elevada, vista
    # daqui sem elevação, pode existir sem dar acesso: também conta como aberta.
    try {
        $existing = [System.Threading.Mutex]::OpenExisting("Local\SnakeOptimizer.Window.$([Security.Principal.WindowsIdentity]::GetCurrent().User.Value)")
        $existing.Dispose()
        return $true
    }
    catch [System.UnauthorizedAccessException] {
        return $true
    }
    catch {
        return $false
    }
}


function Close-AgentWindow {
    # Pede à janela aberta que feche de vez (o mesmo pedido "app.quit" do Atualizar agora; o X só a esconde). Com uma
    # ação rodando, a janela volta e pergunta antes de fechar.
    try {
        Write-SnakeOptimizerStateJson -Path (Join-Path (Get-SnakeOptimizerDataPath) "window-request.json") -InputObject ([ordered]@{ Action = "app.quit"; At = (Get-Date).ToString("o", [System.Globalization.CultureInfo]::InvariantCulture) })
    }
    catch {
        Write-Verbose "Monitor: $($_.Exception.Message)"
    }
}


function Update-AgentTooltip {
    # O texto ao passar o mouse (até 63 caracteres; o texto vem de Get-SnakeOptimizerAgentTooltip).
    $script:Notify.Text = Get-SnakeOptimizerAgentTooltip -Alerts @($script:Alerts.Values) -FirstReading $script:FirstReading -PausedUntil (Get-SnakeOptimizerAgentPausedUntil)
}


function Switch-AgentPause {
    # Pausar avisos por 24 horas / Retomar os avisos (menu do ícone). A pausa ganha um balão com até quando ela vai.
    if (Test-SnakeOptimizerAgentPaused) {
        Set-SnakeOptimizerAgentPause -Hours 0
    }
    else {
        Set-SnakeOptimizerAgentPause -Hours 24
        $until = Get-SnakeOptimizerAgentPausedUntil

        if ($null -ne $until) {
            $script:LastAction = $null
            $script:Notify.ShowBalloonTip(8000, "Avisos pausados", (Get-SnakeOptimizerAgentPauseNotice -Until $until), [System.Windows.Forms.ToolTipIcon]::Info)
        }
    }

    Update-AgentTooltip
}


function Show-AgentAlerts {
    <#
    Mostra no máximo um balão por volta (a cada 15 segundos), o mais grave primeiro: vários de uma vez se atropelavam, e o
    clique num balão antigo abria a tela do último. Os outros avisos abertos saem nas voltas seguintes. Clicar no balão
    abre a tela do aviso que ele mostra.
    #>
    $now = Get-Date
    $active = @($script:Alerts.Values | Sort-Object @{ Expression = { if ($_.Level -eq "Warning") { 0 } else { 1 } } })
    $due = @(Select-SnakeOptimizerAgentAlerts -Alerts $active -State $script:State -Now $now -Paused (Test-SnakeOptimizerAgentPaused -Now $now))

    if ($due.Count -gt 0) {
        $alert = $due[0]
        $script:State.Shown[$alert.Id] = $now
        $script:StateDirty = $true
        $script:LastAction = [string]$alert.Action
        $icon = $(if ($alert.Level -eq "Warning") { [System.Windows.Forms.ToolTipIcon]::Warning } else { [System.Windows.Forms.ToolTipIcon]::Info })
        $script:Notify.ShowBalloonTip(10000, $alert.Title, $alert.Text, $icon)
    }

    if ($script:StateDirty) {
        Save-SnakeOptimizerAgentState -State $script:State
        $script:StateDirty = $false
    }
}


function Stop-AgentIfFolderGone {
    <#
    A pasta do SnakeOptimizer mudou de lugar ou foi apagada com o monitor aberto: tira a entrada de início que aponta para este
    script (ela só falharia a cada entrada no Windows), avisa e fecha alguns segundos depois (fechar na hora tiraria o
    ícone, e o aviso com ele). Uma entrada que já aponta para outra pasta (o monitor ligado de novo pela pasta nova) fica
    como está. Devolve se vai fechar.
    #>
    # A pasta conta como apagada quando falta este script ou o da janela (uma limpeza que levou só parte dos arquivos
    # deixava o ícone vivo, e cada clique num aviso dava "a pasta mudou de lugar").
    if ((Test-Path -LiteralPath $PSCommandPath -PathType Leaf) -and (Test-Path -LiteralPath (Join-Path $PSScriptRoot "SnakeOptimizer.Gui.ps1") -PathType Leaf)) { return $false }

    Stop-AgentFolderGone
    return $true
}


function Stop-AgentFolderGone {
    # Avisa uma vez e fecha o ícone alguns segundos depois (fechar na hora tiraria o aviso junto).
    if ($script:Closing) { return }
    $script:Closing = $true

    try {
        [void](Remove-SnakeOptimizerAgentStaleEntry -ScriptPath $PSCommandPath)
    }
    catch {
        Write-Verbose "Monitor: $($_.Exception.Message)"
    }

    $script:LastAction = $null
    $script:Notify.ShowBalloonTip(8000, "SnakeOptimizer", "Este ícone era de uma cópia do SnakeOptimizer que foi apagada, e vai fechar. Para ter o monitor sempre, instale no PC: SnakeOptimizer > Sobre > Instalação no PC.", [System.Windows.Forms.ToolTipIcon]::Info)

    $script:ExitTimer = New-Object System.Windows.Forms.Timer
    $script:ExitTimer.Interval = 8000
    $script:ExitTimer.Add_Tick({ $script:ExitTimer.Stop(); [System.Windows.Forms.Application]::Exit() })
    $script:ExitTimer.Start()
}


function Set-AgentReadings {
    # Guarda o resultado das conferências: um aviso aberto fica na lista (o texto do ícone conta), um "tudo bem" o tira.
    param (
        [string[]]$Checked = @(),
        [object[]]$Alerts = @()
    )

    $now = Get-Date

    foreach ($id in $Checked) {
        $script:State.Checked[$id] = $now
        $script:Alerts.Remove($id)
        $script:StateDirty = $true
    }

    foreach ($alert in @($Alerts | Where-Object { $null -ne $_ })) { $script:Alerts[$alert.Id] = $alert }

    $script:FirstReading = $true
    Update-AgentTooltip
}


function Start-AgentHeavyChecks {
    # As leituras demoradas (proteção, winget, dados online) rodam em outro runspace: o menu do ícone continua respondendo.
    param ([string[]]$Ids)

    $shell = [powershell]::Create()
    [void]$shell.AddScript({
            param ($ModuleRoot, $Modules, $Ids)

            foreach ($name in $Modules) {
                $modulePath = Join-Path $ModuleRoot "$name.psm1"

                # Numa pasta com colchetes no nome, o Windows PowerShell 5.1 lê o caminho como curinga (como no início).
                try {
                    Import-Module -Name $modulePath -Force -DisableNameChecking -Global -ErrorAction Stop
                }
                catch {
                    Import-Module -Name ([System.Management.Automation.WildcardPattern]::Escape($modulePath)) -Force -DisableNameChecking -Global -ErrorAction Stop
                }
            }

            [PSCustomObject]@{ Checked = @($Ids); Alerts = @(foreach ($id in $Ids) { Get-SnakeOptimizerAgentReading -Id $id }) }
        })
    [void]$shell.AddArgument($moduleRoot)
    [void]$shell.AddArgument($script:AgentModules)
    [void]$shell.AddArgument($Ids)

    $script:Worker = $shell
    $script:WorkerIds = @($Ids)
    $script:WorkerStarted = Get-Date
    $script:WorkerHandle = $shell.BeginInvoke()
}


function Stop-AgentHeavyChecks {
    # Abandona a leitura em segundo plano e conta as conferências dela como feitas: a próxima tentativa só vem no
    # intervalo normal de cada uma, em vez de a cada volta do relógio.
    try { [void]$script:Worker.BeginStop($null, $null) } catch { Write-Verbose "Monitor: $($_.Exception.Message)" }
    try { $script:Worker.Dispose() } catch { Write-Verbose "Monitor: $($_.Exception.Message)" }

    $ids = @($script:WorkerIds)
    $script:Worker = $null
    $script:WorkerHandle = $null
    $script:WorkerIds = @()

    Set-AgentReadings -Checked $ids -Alerts @()
}


function Invoke-AgentTick {
    if ($script:StopSignal.WaitOne(0)) {
        [System.Windows.Forms.Application]::Exit()
        return
    }

    if ($script:Closing -or (Stop-AgentIfFolderGone)) { return }

    # Uma leitura em segundo plano terminou: os avisos dela entram agora. Se ela falhou (ou não trouxe nada), as
    # conferências contam como feitas mesmo assim: tentar de novo a cada volta só repetiria a falha.
    if ($null -ne $script:WorkerHandle -and $script:WorkerHandle.IsCompleted) {
        $output = $null

        try {
            $output = @($script:Worker.EndInvoke($script:WorkerHandle)) | Select-Object -Last 1
        }
        catch {
            Write-Verbose "Leitura em segundo plano falhou: $($_.Exception.Message)"
        }
        finally {
            $script:Worker.Dispose()
            $script:Worker = $null
            $script:WorkerHandle = $null
        }

        if ($null -ne $output) { Set-AgentReadings -Checked @($output.Checked) -Alerts @($output.Alerts) } else { Set-AgentReadings -Checked $script:WorkerIds -Alerts @() }
        $script:WorkerIds = @()
    }
    elseif ($null -ne $script:Worker -and ((Get-Date) - $script:WorkerStarted) -gt $script:WorkerTimeout) {
        Stop-AgentHeavyChecks
    }

    $due = @(Get-SnakeOptimizerAgentDueChecks -State $script:State)
    $light = @($due | Where-Object { -not $_.Heavy } | ForEach-Object { $_.Id })
    $heavy = @($due | Where-Object { $_.Heavy } | ForEach-Object { $_.Id })

    if ($light.Count -gt 0) {
        Set-AgentReadings -Checked $light -Alerts @(foreach ($id in $light) { Get-SnakeOptimizerAgentReading -Id $id })
    }

    if ($heavy.Count -gt 0 -and $null -eq $script:Worker) {
        Start-AgentHeavyChecks -Ids $heavy
    }

    Show-AgentAlerts

    # O texto do ícone acompanha o relógio: uma pausa que terminou deixa de aparecer sem esperar outra leitura.
    Update-AgentTooltip
}


# --- Ícone e menu ------------------------------------------------------------------------------------------
$script:Notify = New-Object System.Windows.Forms.NotifyIcon
$iconPath = Get-SnakeOptimizerIconPath -Root $PSScriptRoot
$script:Notify.Icon = $(if ($iconPath) { New-Object System.Drawing.Icon($iconPath) } else { [System.Drawing.SystemIcons]::Application })
$script:Notify.Text = "SnakeOptimizer"

$script:Menu = New-Object System.Windows.Forms.ContextMenuStrip
$script:BoldFont = $null
$script:WarningImage = $null
try { $script:WarningImage = [System.Drawing.SystemIcons]::Warning.ToBitmap() } catch { Write-Verbose "Monitor: $($_.Exception.Message)" }


function Add-AgentMenuItem {
    # Um item do menu do ícone. Sem -OnClick, o clique abre a janela do SnakeOptimizer com a ação -Action ("" = só a janela).
    param (
        [string]$Text,
        [string]$Action = "",
        [string]$Hint = "",
        [switch]$Bold,
        [switch]$Disabled,
        $Image = $null,
        [scriptblock]$OnClick = $null
    )

    $item = New-Object System.Windows.Forms.ToolStripMenuItem($Text)
    $item.Tag = $Action

    if ($Bold) {
        if ($null -eq $script:BoldFont) { $script:BoldFont = New-Object System.Drawing.Font($item.Font, [System.Drawing.FontStyle]::Bold) }
        $item.Font = $script:BoldFont
    }

    if ($Hint) { $item.ToolTipText = $Hint }
    if ($Disabled) { $item.Enabled = $false }
    if ($null -ne $Image) { $item.Image = $Image }

    if ($null -ne $OnClick) { $item.Add_Click($OnClick) }
    else { $item.Add_Click({ param ($sender, $eventArgs) Open-AgentWindow -Action ([string]$sender.Tag) }) }

    [void]$script:Menu.Items.Add($item)
}


function Update-AgentMenu {
    <#
    Monta o menu do ícone de novo a cada vez que ele abre: Abrir o SnakeOptimizer; um item por aviso aberto (o mais grave
    primeiro, com o ícone de alerta), que abre a tela que resolve, ou "Nada pedindo atenção"; Verificar o PC, Acelerar
    agora e Limpeza rápida; pausar ou retomar; Configurar o monitor; e fechar, dizendo até quando.
    #>
    $old = @($script:Menu.Items)
    $script:Menu.Items.Clear()
    foreach ($entry in $old) { $entry.Dispose() }

    Add-AgentMenuItem -Text "Abrir o SnakeOptimizer" -Bold

    $alerts = @(Get-SnakeOptimizerAgentSortedAlerts -Alerts @($script:Alerts.Values))

    if (-not $script:FirstReading) {
        Add-AgentMenuItem -Text "Conferindo o PC..." -Disabled
    }
    elseif ($alerts.Count -eq 0) {
        Add-AgentMenuItem -Text "Nada pedindo atenção" -Disabled
    }
    else {
        foreach ($alert in $alerts) {
            Add-AgentMenuItem -Text ([string]$alert.Title) -Action ([string]$alert.Action) -Hint ([string]$alert.Text) -Image $(if ($alert.Level -eq "Warning") { $script:WarningImage } else { $null })
        }
    }

    [void]$script:Menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    Add-AgentMenuItem -Text "Verificar o PC" -Action "maintenance.checkup"
    Add-AgentMenuItem -Text "Acelerar agora" -Action "performance.boost"
    Add-AgentMenuItem -Text "Liberar memória" -Action "performance.memory"
    Add-AgentMenuItem -Text "Limpeza rápida" -Action "cleanup.quick"
    [void]$script:Menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))

    Add-AgentMenuItem -Text $(if (Test-SnakeOptimizerAgentPaused) { "Retomar os avisos" } else { "Pausar avisos por 24 horas" }) -OnClick { Switch-AgentPause }
    Add-AgentMenuItem -Text "Configurar o monitor..." -Action "app.monitor"

    # A janela escondida na bandeja não mostra um segundo ícone quando o monitor está aqui: fechar de vez é por este menu.
    if (Test-AgentWindowOpen) {
        Add-AgentMenuItem -Text "Fechar a janela do SnakeOptimizer" -OnClick { Close-AgentWindow }
    }

    # Fechar só vale até a próxima entrada no Windows quando o monitor está ligado para abrir com ele.
    $enabled = $false
    try { $enabled = Test-SnakeOptimizerAgentEnabled } catch { Write-Verbose "Monitor: $($_.Exception.Message)" }

    Add-AgentMenuItem -Text $(if ($enabled) { "Fechar até a próxima entrada no Windows" } else { "Fechar o monitor" }) -OnClick { [System.Windows.Forms.Application]::Exit() }
}


Update-AgentMenu

$script:Menu.Add_Opening({
        param ($sender, $eventArgs)

        try { Update-AgentMenu } catch { Write-Verbose "Monitor: $($_.Exception.Message)" }

        # Um menu que estava vazio chega aqui com Cancel ligado; montado agora, ele abre.
        $eventArgs.Cancel = $false
    })

$script:Notify.ContextMenuStrip = $script:Menu
$script:Notify.Add_MouseClick({
        param ($sender, $eventArgs)
        if ($eventArgs.Button -eq [System.Windows.Forms.MouseButtons]::Left) { Open-AgentWindow }
    })
$script:Notify.Add_BalloonTipClicked({
        if ($null -ne $script:LastAction) { Open-AgentWindow -Action $script:LastAction }
    })
$script:Notify.Visible = $true
Update-AgentTooltip

# A primeira vez: o ícone costuma ir para a área dos ocultos, e o monitor ficaria calado até algo pedir atenção.
if ($script:FirstRun) {
    $script:LastAction = $null
    $script:Notify.ShowBalloonTip(10000, "Monitor do SnakeOptimizer ligado", "O SnakeOptimizer vai avisar aqui quando algo pedir atenção. Clique com o botão direito no ícone para ver as opções.", [System.Windows.Forms.ToolTipIcon]::Info)
    Save-SnakeOptimizerAgentState -State $script:State
}

# A primeira leitura espera um pouco (o Windows acabou de entrar); depois, uma volta a cada 15 segundos (cada
# conferência só roda quando chega a hora dela; a volta curta é para o pedido de fechar ser atendido logo).
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 90000
$timer.Add_Tick({
        $timer.Interval = 15000

        # A pasta deste monitor sumiu e o SnakeOptimizer está instalado no PC: sai e deixa o da instalação no lugar, antes
        # de alguém clicar no ícone e receber o aviso de pasta apagada.
        if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot "SnakeOptimizer.Gui.ps1") -PathType Leaf) -and (Test-Path -LiteralPath (Join-Path $env:ProgramData "SnakeOptimizer\app\SnakeOptimizer.Gui.ps1") -PathType Leaf)) {
            $script:Relocate = $true
            [System.Windows.Forms.Application]::Exit()
            return
        }

        try { Invoke-AgentTick } catch { Write-Verbose "Monitor: $($_.Exception.Message)" }
    })
$timer.Start()

# O pedido de fechar (Sobre o SnakeOptimizer > Monitor na bandeja > Desligar) é atendido em meio segundo, a tempo de o monitor
# sair sozinho, guardar o estado e tirar o ícone, antes de quem pediu desistir de esperar e encerrar o processo.
$stopTimer = New-Object System.Windows.Forms.Timer
$stopTimer.Interval = 500
$stopTimer.Add_Tick({
        if ($script:StopSignal.WaitOne(0)) { [System.Windows.Forms.Application]::Exit() }
    })
$stopTimer.Start()

try {
    [System.Windows.Forms.Application]::Run()
}
finally {
    $stopTimer.Stop()
    $timer.Stop()
    $script:Notify.Visible = $false
    $script:Notify.Dispose()
    if ($null -ne $script:Worker) { try { [void]$script:Worker.BeginStop($null, $null) } catch { } }
    $script:StopSignal.Dispose()
    $script:Mutex.ReleaseMutex()
    $script:Mutex.Dispose()

    # Trocado pelo monitor da instalação (a pasta deste sumiu): a tarefa \SnakeOptimizer\Monitor o abre, já com a trava livre.
    if ($script:Relocate) {
        try { Start-ScheduledTask -TaskPath "\SnakeOptimizer\" -TaskName "Monitor" -ErrorAction Stop } catch { }
    }
}
