# ---------------------------------------------------------------------------
# Utilitários do técnico: inventário de memória RAM, CrystalDiskInfo e CrystalDiskMark
# ---------------------------------------------------------------------------
# Os programas da Crystal Dew World (CrystalMark Inc.) vêm do Nextcloud da Snake Tech: o instalador oficial, conferido
# pela assinatura digital antes de rodar. Ficam instalados em %ProgramData%\SnakeOptimizer\tools (sem atalhos), para as
# próximas vezes; o próprio item tira do PC quando o técnico quiser.

$script:SnakeOptimizerCrystalTools = @{
    Info = @{
        Name   = "CrystalDiskInfo"
        Title  = "CrystalDiskInfo (saúde dos discos)"
        Url    = "https://nextcloud.alfredoeduardo.eti.br/index.php/s/LABdo8AZGZjYr2j/download"
        Folder = "CrystalDiskInfo"
        Exe    = @{ x64 = "DiskInfo64.exe"; x86 = "DiskInfo32.exe"; arm64 = "DiskInfoA64.exe" }
        Hint   = "Cada disco aparece com um estado: Bom (azul), Atenção (amarelo) ou Ruim (vermelho). Atenção ou Ruim: faça backup e planeje a troca."
    }
    Mark = @{
        Name   = "CrystalDiskMark"
        Title  = "CrystalDiskMark (velocidade do disco)"
        Url    = "https://nextcloud.alfredoeduardo.eti.br/index.php/s/nAHSLmmbN2oMrc3/download"
        Folder = "CrystalDiskMark"
        Exe    = @{ x64 = "DiskMark64.exe"; x86 = "DiskMark32.exe"; arm64 = "DiskMarkA64.exe" }
        Hint   = "Escolha a unidade e clique em All. Feche outros programas antes: o teste grava 1 GB no disco escolhido e apaga no fim. SEQ1M Q8T1 é a leitura e gravação em sequência (SSD NVMe: milhares de MB/s; SATA: perto de 500; HD: perto de 150)."
    }
}


# ---------------------------------------------------------------------------
# Inventário de memória RAM
# ---------------------------------------------------------------------------

# Fabricantes que o Windows às vezes mostra só pelo código JEDEC (o banco e o número no padrão JEP106).
$script:SnakeOptimizerMemoryVendors = @{
    "80CE" = "Samsung"; "CE00" = "Samsung"; "802C" = "Micron"; "2C00" = "Micron"; "80AD" = "SK hynix"; "AD00" = "SK hynix"
    "859B" = "Crucial"; "9B05" = "Crucial"; "0198" = "Kingston"; "9801" = "Kingston"; "029E" = "Corsair"; "9E02" = "Corsair"
    "04CD" = "G.Skill"; "CD04" = "G.Skill"; "04CB" = "ADATA"; "CB04" = "ADATA"; "0443" = "Ramaxel"; "4304" = "Ramaxel"
    "830B" = "Nanya"; "0B83" = "Nanya"; "8551" = "Qimonda"; "051A" = "Teamgroup"; "1A05" = "Teamgroup"; "8A45" = "XPG"
    "0A9B" = "Kingmax"; "8394" = "Mushkin"; "0215" = "Patriot"; "1502" = "Patriot"; "80B3" = "Elpida"; "02FE" = "Elpida"
}


function Get-SnakeOptimizerMemoryVendorText {
    # "Samsung", ou o código com o nome que ele representa: "80CE (Samsung)". Vazio vira "não informado".
    param ([AllowEmptyString()][string]$Manufacturer)

    $text = ([string]$Manufacturer).Trim()
    if (-not $text -or $text -match '^(Unknown|Undefined|0+)$') { return "não informado" }

    $code = ($text -replace '^0x', '').ToUpperInvariant()
    if ($code.Length -ge 4) { $code = $code.Substring(0, 4) }
    if ($script:SnakeOptimizerMemoryVendors.ContainsKey($code) -and $text -match '^(0x)?[0-9A-Fa-f]{4,}$') { return "$text ($($script:SnakeOptimizerMemoryVendors[$code]))" }

    return $text
}


function Get-SnakeOptimizerMemoryFormFactorText {
    # Win32_PhysicalMemory.FormFactor: 8 = DIMM (desktop), 12 = SODIMM (notebook). Os outros quase não aparecem mais.
    param ([int]$FormFactor)

    switch ($FormFactor) {
        8 { return "DIMM (desktop)" }
        12 { return "SODIMM (notebook)" }
        13 { return "SRIMM" }
        0 { return "não informado" }
        default { return "código $FormFactor" }
    }
}


function Get-SnakeOptimizerMemoryInventory {
    <#
    Os pentes de memória e os slots da placa-mãe: Modules (um por pente), Slots (total de slots, 0 se o Windows não
    informa), MaxBytes (a capacidade máxima que a placa declara, 0 se não informa) e TotalBytes.
    #>
    $modules = @()
    try { $modules = @(Get-CimInstance -ClassName Win32_PhysicalMemory -ErrorAction Stop) } catch { }

    $slots = 0
    $maxBytes = [int64]0
    try {
        foreach ($array in @(Get-CimInstance -ClassName Win32_PhysicalMemoryArray -ErrorAction Stop)) {
            # Use 3 = memória do sistema (as outras são cache, vídeo, etc.).
            $use = [int](Get-SnakeOptimizerJsonValue -Object $array -Name "Use" -Default 3)
            if ($use -ne 3) { continue }
            $slots += [int](Get-SnakeOptimizerJsonValue -Object $array -Name "MemoryDevices" -Default 0)
            # MaxCapacity e MaxCapacityEx vêm em KB (e não em bytes).
            $kb = [int64](Get-SnakeOptimizerJsonValue -Object $array -Name "MaxCapacityEx" -Default 0)
            if ($kb -le 0) { $kb = [int64](Get-SnakeOptimizerJsonValue -Object $array -Name "MaxCapacity" -Default 0) }
            if ($kb -gt 0) { $maxBytes += $kb * 1KB }
        }
    }
    catch { }

    $total = [int64](($modules | ForEach-Object { [int64]$_.Capacity } | Measure-Object -Sum).Sum)

    return [PSCustomObject]@{ Modules = $modules; Slots = $slots; MaxBytes = $maxBytes; TotalBytes = $total }
}


function Show-SnakeOptimizerMemoryInventory {
    # Inventário de memória RAM: cada pente (slot, fabricante, modelo, serial, tipo, velocidade) e os slots livres.
    $title = "Inventário de memória RAM"
    Enter-SnakeOptimizerAction -Title $title

    $computer = $null; $os = $null
    try { $computer = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop } catch { }
    try { $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop } catch { }

    $inventory = Get-SnakeOptimizerMemoryInventory
    $modules = @($inventory.Modules)

    if ($modules.Count -eq 0) {
        Write-SnakeOptimizerStatus -Type Warning -Message "O Windows não informou nenhum pente de memória. Em máquinas virtuais isso é normal."
        if ($computer) { Write-SnakeOptimizerKeyValue -Label "Memória total" -Value (Format-SnakeOptimizerBytes -Bytes $computer.TotalPhysicalMemory) }
        Exit-SnakeOptimizerAction -Result (New-SnakeOptimizerResult -Kind Skipped -Detail "nenhum pente informado pelo Windows")
        return
    }

    $totalGb = [Math]::Round($inventory.TotalBytes / 1GB)
    $free = $(if ($inventory.Slots -gt 0) { [Math]::Max(0, $inventory.Slots - $modules.Count) } else { -1 })

    Write-SnakeOptimizerSection -Title "Computador"
    if ($computer) {
        Write-SnakeOptimizerKeyValue -Label "Nome" -Value $computer.Name
        Write-SnakeOptimizerKeyValue -Label "Fabricante" -Value $computer.Manufacturer
        Write-SnakeOptimizerKeyValue -Label "Modelo" -Value $computer.Model
    }
    if ($os) { Write-SnakeOptimizerKeyValue -Label "Sistema" -Value $os.Caption }
    Write-SnakeOptimizerKeyValue -Label "Memória total" -Value "$totalGb GB" -Level Ok
    Write-SnakeOptimizerKeyValue -Label "Pentes" -Value $modules.Count

    Write-SnakeOptimizerSection -Title "Slots de memória"
    Write-SnakeOptimizerKeyValue -Label "Slots na placa" -Value $(if ($inventory.Slots -gt 0) { $inventory.Slots } else { "não informado" })
    Write-SnakeOptimizerKeyValue -Label "Ocupados" -Value $modules.Count
    if ($free -ge 0) { Write-SnakeOptimizerKeyValue -Label "Livres" -Value $free -Level $(if ($free -gt 0) { "Ok" } else { "Normal" }) }
    $maxText = $(if ($inventory.MaxBytes -ge 1GB) { "$([Math]::Round($inventory.MaxBytes / 1GB)) GB (o que a placa declara; confira no manual)" } else { "não informado" })
    Write-SnakeOptimizerKeyValue -Label "Capacidade máxima" -Value $maxText

    $index = 0
    foreach ($module in $modules) {
        $index++
        $locator = ([string]$module.DeviceLocator).Trim()
        Write-SnakeOptimizerSection -Title "Pente $index$(if ($locator) { " · $locator" })"

        $type = Convert-SnakeOptimizerMemoryType -Type ([int](Get-SnakeOptimizerJsonValue -Object $module -Name "SMBIOSMemoryType" -Default 0))
        $speed = [int](Get-SnakeOptimizerJsonValue -Object $module -Name "Speed" -Default 0)
        $configured = [int](Get-SnakeOptimizerJsonValue -Object $module -Name "ConfiguredClockSpeed" -Default 0)
        $voltage = [int](Get-SnakeOptimizerJsonValue -Object $module -Name "ConfiguredVoltage" -Default 0)
        $dataWidth = [int](Get-SnakeOptimizerJsonValue -Object $module -Name "DataWidth" -Default 0)
        $totalWidth = [int](Get-SnakeOptimizerJsonValue -Object $module -Name "TotalWidth" -Default 0)

        Write-SnakeOptimizerKeyValue -Label "Slot" -Value $(if ($locator) { $locator } else { "não informado" })
        if (([string]$module.BankLabel).Trim()) { Write-SnakeOptimizerKeyValue -Label "Banco" -Value ([string]$module.BankLabel).Trim() }
        Write-SnakeOptimizerKeyValue -Label "Capacidade" -Value "$([Math]::Round([int64]$module.Capacity / 1GB, 1)) GB"
        Write-SnakeOptimizerKeyValue -Label "Fabricante" -Value (Get-SnakeOptimizerMemoryVendorText -Manufacturer $module.Manufacturer)
        Write-SnakeOptimizerKeyValue -Label "Modelo (part number)" -Value $(if (([string]$module.PartNumber).Trim()) { ([string]$module.PartNumber).Trim() } else { "não informado" })
        Write-SnakeOptimizerKeyValue -Label "Número de série" -Value $(if (([string]$module.SerialNumber).Trim()) { ([string]$module.SerialNumber).Trim() } else { "não informado" })
        Write-SnakeOptimizerKeyValue -Label "Tipo" -Value $type
        Write-SnakeOptimizerKeyValue -Label "Formato" -Value (Get-SnakeOptimizerMemoryFormFactorText -FormFactor ([int](Get-SnakeOptimizerJsonValue -Object $module -Name "FormFactor" -Default 0)))
        Write-SnakeOptimizerKeyValue -Label "Velocidade do pente" -Value $(if ($speed -gt 0) { "$speed MT/s" } else { "não informado" })

        if ($configured -gt 0) {
            # Abaixo do que o pente aguenta: o limite do processador (comum em notebook), XMP/EXPO desligado no desktop ou um
            # pente mais lento puxando os outros. Não é defeito, então não pinta de amarelo.
            $slow = ($speed -gt 0 -and $configured -lt $speed)
            Write-SnakeOptimizerKeyValue -Label "Velocidade em uso" -Value "$configured MT/s$(if ($slow) { ' (abaixo do pente: limite do processador ou XMP/EXPO desligado)' })"
        }

        if ($voltage -gt 0) { Write-SnakeOptimizerKeyValue -Label "Tensão" -Value "$(Format-SnakeOptimizerNumber -Value ($voltage / 1000) -Decimals 2) V" }
        if ($dataWidth -gt 0) { Write-SnakeOptimizerKeyValue -Label "ECC" -Value $(if ($totalWidth -gt $dataWidth) { "sim ($totalWidth bits, $dataWidth de dados)" } else { "não" }) }
    }

    Write-SnakeOptimizerSection -Title "Resumo por fabricante"
    foreach ($group in ($modules | Group-Object { Get-SnakeOptimizerMemoryVendorText -Manufacturer $_.Manufacturer } | Sort-Object Name)) {
        $bytes = [int64](($group.Group | ForEach-Object { [int64]$_.Capacity } | Measure-Object -Sum).Sum)
        Write-SnakeOptimizerKeyValue -Label $group.Name -Value "$([Math]::Round($bytes / 1GB)) GB em $(Format-SnakeOptimizerCount -Count $group.Count -One 'pente' -Many 'pentes')"
    }

    # Dicas que valem para quem vai fazer upgrade.
    Write-Host ""
    $vendors = @($modules | ForEach-Object { ([string]$_.PartNumber).Trim() } | Where-Object { $_ } | Select-Object -Unique)
    if ($modules.Count -eq 1 -and $free -gt 0) {
        Write-SnakeOptimizerStatus -Type Info -Message "Um pente só: a memória trabalha em canal simples. Um segundo pente igual (mesmo tipo, tamanho e velocidade) no slot certo dobra a largura de banda."
    }
    if ($vendors.Count -gt 1) {
        Write-SnakeOptimizerStatus -Type Info -Message "Pentes de modelos diferentes: costumam funcionar, mas todos rodam na velocidade do mais lento."
    }

    $detail = "$totalGb GB em $(Format-SnakeOptimizerCount -Count $modules.Count -One 'pente' -Many 'pentes')"
    if ($free -eq 0) { $detail += "; nenhum slot livre" }
    elseif ($free -gt 0) { $detail += "; $(Format-SnakeOptimizerCount -Count $free -One 'slot livre' -Many 'slots livres')" }
    Exit-SnakeOptimizerAction -Result (New-SnakeOptimizerResult -Kind Ok -Detail $detail)
}


# ---------------------------------------------------------------------------
# CrystalDiskInfo e CrystalDiskMark
# ---------------------------------------------------------------------------

function Test-SnakeOptimizerCrystalSignature {
    # A assinatura digital é válida e é da CrystalMark Inc. (ou do autor, Noriyuki Miyazaki, nas versões antigas)?
    param ([Parameter(Mandatory)][string]$Path)

    try {
        $signature = Get-AuthenticodeSignature -FilePath $Path -ErrorAction Stop
        return ($signature.Status -eq "Valid" -and [string]$signature.SignerCertificate.Subject -match 'CN=(CrystalMark Inc\.|Noriyuki Miyazaki)')
    }
    catch {
        return $false
    }
}


function Get-SnakeOptimizerCrystalToolFolder {
    param ([Parameter(Mandatory)][ValidateSet("Info", "Mark")][string]$Tool)
    return (Join-Path $env:ProgramData "SnakeOptimizer\tools\$($script:SnakeOptimizerCrystalTools[$Tool].Folder)")
}


function Get-SnakeOptimizerCrystalToolExe {
    # O .exe já instalado (o da arquitetura deste Windows), com a assinatura conferida; vazio se não está no PC.
    param ([Parameter(Mandatory)][ValidateSet("Info", "Mark")][string]$Tool)

    $info = $script:SnakeOptimizerCrystalTools[$Tool]
    $folder = Get-SnakeOptimizerCrystalToolFolder -Tool $Tool
    $arch = $(if ($env:PROCESSOR_ARCHITECTURE -eq "ARM64" -or $env:PROCESSOR_ARCHITEW6432 -eq "ARM64") { "arm64" } elseif ([Environment]::Is64BitOperatingSystem) { "x64" } else { "x86" })

    foreach ($name in @($info.Exe[$arch], $info.Exe.x64, $info.Exe.x86) | Select-Object -Unique) {
        $path = Join-Path $folder $name
        if ((Test-Path -LiteralPath $path) -and (Test-SnakeOptimizerCrystalSignature -Path $path)) { return $path }
    }

    return ""
}


function Install-SnakeOptimizerCrystalTool {
    <#
    Baixa o instalador oficial do Nextcloud da Snake Tech, confere a assinatura e instala calado na pasta tools (sem
    atalhos na Área de Trabalho nem no Menu Iniciar). Devolve Path (o .exe, vazio se não deu) e Problem.
    #>
    param ([Parameter(Mandatory)][ValidateSet("Info", "Mark")][string]$Tool)

    $info = $script:SnakeOptimizerCrystalTools[$Tool]
    $folder = Get-SnakeOptimizerCrystalToolFolder -Tool $Tool
    $work = Join-Path ([IO.Path]::GetTempPath()) ("so-crystal-" + [Guid]::NewGuid().ToString("N"))

    try {
        [void](New-Item -Path $work -ItemType Directory -Force)
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

        $setup = Join-Path $work "$($info.Name)-setup.exe"
        $client = New-Object System.Net.WebClient
        $client.Headers.Add("User-Agent", "SnakeOptimizer")
        try { $client.DownloadFile($info.Url, $setup) } finally { $client.Dispose() }

        if (-not (Test-SnakeOptimizerCrystalSignature -Path $setup)) {
            return [PSCustomObject]@{ Path = ""; Problem = "a assinatura digital do instalador baixado não é a da CrystalMark; ele foi descartado sem rodar" }
        }

        # Inno Setup: /VERYSILENT sem janelas, /NOICONS sem atalhos, /TASKS="" sem as opções extras (ícone, iniciar com o Windows).
        $arguments = "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- /NOICONS /TASKS=`"`" /DIR=`"$folder`""
        $process = Start-Process -FilePath $setup -ArgumentList $arguments -PassThru -WindowStyle Hidden
        if (-not $process.WaitForExit(300000)) {
            try { $process.Kill() } catch { }
            return [PSCustomObject]@{ Path = ""; Problem = "o instalador não terminou em 5 minutos" }
        }
        if ($process.ExitCode -ne 0) { return [PSCustomObject]@{ Path = ""; Problem = "o instalador terminou com o código $($process.ExitCode)" } }

        $exe = Get-SnakeOptimizerCrystalToolExe -Tool $Tool
        if (-not $exe) { return [PSCustomObject]@{ Path = ""; Problem = "o instalador rodou, mas o programa não apareceu em $folder" } }

        return [PSCustomObject]@{ Path = $exe; Problem = "" }
    }
    catch {
        return [PSCustomObject]@{ Path = ""; Problem = "não foi possível baixar o $($info.Name) ($($_.Exception.Message))" }
    }
    finally {
        Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
    }
}


function Uninstall-SnakeOptimizerCrystalTool {
    # Tira o programa do PC pelo desinstalador dele (que também o tira de Programas e Recursos). Devolve Ok e Problem.
    param ([Parameter(Mandatory)][ValidateSet("Info", "Mark")][string]$Tool)

    $info = $script:SnakeOptimizerCrystalTools[$Tool]
    $folder = Get-SnakeOptimizerCrystalToolFolder -Tool $Tool
    $prefix = $folder.TrimEnd('\') + '\'

    $running = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.Path -and $_.Path.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase) })
    if ($running.Count -gt 0) { return [PSCustomObject]@{ Ok = $false; Problem = "o $($info.Name) está aberto; feche-o (também pelo ícone perto do relógio, se houver) e tente de novo" } }

    $uninstaller = @(Get-ChildItem -LiteralPath $folder -Filter "unins*.exe" -File -ErrorAction SilentlyContinue | Sort-Object Name -Descending) | Select-Object -First 1
    if ($uninstaller) {
        $process = Start-Process -FilePath $uninstaller.FullName -ArgumentList "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART" -PassThru -WindowStyle Hidden
        [void]$process.WaitForExit(120000)
        # O desinstalador do Inno se copia para a pasta temporária e termina antes de apagar tudo: espera a pasta sumir.
        for ($i = 0; $i -lt 20 -and (Test-Path -LiteralPath (Join-Path $folder $uninstaller.Name)); $i++) { Start-Sleep -Milliseconds 500 }
    }

    if (Test-Path -LiteralPath $folder) { Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction SilentlyContinue }
    if (Test-Path -LiteralPath $folder) { return [PSCustomObject]@{ Ok = $false; Problem = "sobraram arquivos em $folder" } }

    return [PSCustomObject]@{ Ok = $true; Problem = "" }
}


function Invoke-SnakeOptimizerCrystalTool {
    # Abre o CrystalDiskInfo ou o CrystalDiskMark: na primeira vez baixa e instala; depois, abre ou remove do PC.
    param ([Parameter(Mandatory)][ValidateSet("Info", "Mark")][string]$Tool)

    $info = $script:SnakeOptimizerCrystalTools[$Tool]
    Enter-SnakeOptimizerAction -Title $info.Title

    if (-not (Test-SnakeOptimizerElevation -Reason "Instalar e abrir o $($info.Name) exige privilégios de Administrador.")) {
        Exit-SnakeOptimizerAction -Result (New-SnakeOptimizerResult -Kind Failed -Detail "requer Administrador")
        return
    }

    $exe = Get-SnakeOptimizerCrystalToolExe -Tool $Tool
    $fresh = $false

    if ($exe) {
        Write-SnakeOptimizerStatus -Type Info -Notice -Message "O $($info.Name) já está neste PC (em $(Split-Path $exe -Parent))."
        $answer = Read-SnakeOptimizerChoice -Message $info.Name -DefaultKey "A" -Options @(
            @{ Key = "A"; Label = "Abrir"; Description = "Abre o $($info.Name)"; Accent = $true },
            @{ Key = "R"; Label = "Remover do PC"; Description = "Desinstala e apaga a pasta; na próxima vez ele é baixado de novo" },
            @{ Key = "X"; Label = "Fechar"; Exit = $true }
        )

        if ([string]::IsNullOrWhiteSpace($answer) -or $answer -eq "X") {
            Exit-SnakeOptimizerAction -Result (New-SnakeOptimizerResult -Kind Skipped -Detail "nada feito")
            return
        }

        if ($answer -eq "R") {
            Write-Progress -Activity $info.Title -Status "removendo"
            $removed = Uninstall-SnakeOptimizerCrystalTool -Tool $Tool
            Write-Progress -Activity $info.Title -Completed

            if ($removed.Ok) {
                Write-SnakeOptimizerStatus -Type Success -Message "$($info.Name) removido do PC."
                Exit-SnakeOptimizerAction -Result (New-SnakeOptimizerResult -Kind Ok -Detail "removido do PC")
            }
            else {
                Write-SnakeOptimizerStatus -Type Error -Message "Não foi possível remover: $($removed.Problem)."
                Exit-SnakeOptimizerAction -Result (New-SnakeOptimizerResult -Kind Failed -Detail $removed.Problem)
            }
            return
        }
    }
    else {
        Write-SnakeOptimizerStatus -Type Running -Message "Baixando o $($info.Name) (cerca de 15 MB) e instalando..."
        Write-Progress -Activity $info.Title -Status "baixando e instalando"
        $installed = Install-SnakeOptimizerCrystalTool -Tool $Tool
        Write-Progress -Activity $info.Title -Completed

        if (-not $installed.Path) {
            Write-SnakeOptimizerStatus -Type Error -Message "Não foi possível preparar o $($info.Name): $($installed.Problem)."
            Exit-SnakeOptimizerAction -Result (New-SnakeOptimizerResult -Kind Failed -Detail $installed.Problem)
            return
        }

        $exe = $installed.Path
        $fresh = $true
        Write-SnakeOptimizerStatus -Type Success -Message "$($info.Name) instalado em $(Split-Path $exe -Parent) (assinatura digital da CrystalMark conferida)."
    }

    try {
        Start-Process -FilePath $exe -WorkingDirectory (Split-Path $exe -Parent) -ErrorAction Stop | Out-Null
    }
    catch {
        Write-SnakeOptimizerStatus -Type Error -Message "O $($info.Name) não abriu: $($_.Exception.Message)."
        Exit-SnakeOptimizerAction -Result (New-SnakeOptimizerResult -Kind Failed -Detail "não abriu")
        return
    }

    Write-SnakeOptimizerStatus -Type Success -Message "$($info.Name) aberto."
    Write-SnakeOptimizerStatus -Type Info -Message $info.Hint
    if ($fresh) { Write-SnakeOptimizerStatus -Type Info -Message "Ele fica no PC para as próximas vezes. Para tirar, abra este item de novo e escolha Remover do PC." }

    Exit-SnakeOptimizerAction -Result (New-SnakeOptimizerResult -Kind Ok -Detail $(if ($fresh) { "baixado, instalado e aberto" } else { "aberto" }))
}


function Show-SnakeOptimizerCrystalDiskInfo { Invoke-SnakeOptimizerCrystalTool -Tool Info }
function Show-SnakeOptimizerCrystalDiskMark { Invoke-SnakeOptimizerCrystalTool -Tool Mark }


Export-ModuleMember -Function *
