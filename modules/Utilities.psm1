# ---------------------------------------------------------------------------
# Utilitários do técnico: inventário de memória RAM, identificação dos discos, CrystalDiskInfo, CrystalDiskMark e TreeSize
# ---------------------------------------------------------------------------
# Os programas de terceiros (CrystalMark, JAM Software) vêm do Nextcloud da Snake Tech: o instalador oficial, conferido
# pela assinatura digital antes de rodar, instalado do jeito normal (Arquivos de Programas e Menu Iniciar); o próprio
# item tira do PC quando o técnico quiser.

$script:SnakeOptimizerCrystalTools = @{
    Info = @{
        Name   = "CrystalDiskInfo"
        Title  = "CrystalDiskInfo (saúde dos discos)"
        Url    = "https://nextcloud.alfredoeduardo.eti.br/index.php/s/LABdo8AZGZjYr2j/download"
        Folder = "CrystalDiskInfo"
        Match  = '^CrystalDiskInfo'
        Stem   = "DiskInfo"
        Defaults = @("CrystalDiskInfo")
        Exe    = @{ x64 = "DiskInfo64.exe"; x86 = "DiskInfo32.exe"; arm64 = "DiskInfoA64.exe" }
        Signer = 'CN=(CrystalMark Inc\.|Noriyuki Miyazaki)'
        Publisher = "CrystalMark"
        Hint   = "Cada disco aparece com um estado: Bom (azul), Atenção (amarelo) ou Ruim (vermelho). Atenção ou Ruim: faça backup e planeje a troca."
    }
    Mark = @{
        Name   = "CrystalDiskMark"
        Title  = "CrystalDiskMark (velocidade do disco)"
        Url    = "https://nextcloud.alfredoeduardo.eti.br/index.php/s/nAHSLmmbN2oMrc3/download"
        Folder = "CrystalDiskMark"
        Match  = '^CrystalDiskMark'
        Stem   = "DiskMark"
        Defaults = @("CrystalDiskMark9", "CrystalDiskMark8", "CrystalDiskMark")
        Exe    = @{ x64 = "DiskMark64.exe"; x86 = "DiskMark32.exe"; arm64 = "DiskMarkA64.exe" }
        Signer = 'CN=(CrystalMark Inc\.|Noriyuki Miyazaki)'
        Publisher = "CrystalMark"
        Hint   = "Escolha a unidade e clique em All. Feche outros programas antes: o teste grava 1 GB no disco escolhido e apaga no fim. SEQ1M Q8T1 é a leitura e gravação em sequência (SSD NVMe: milhares de MB/s; SATA: perto de 500; HD: perto de 150)."
    }
    TreeSize = @{
        Name      = "TreeSize Free"
        Title     = "TreeSize (o que ocupa o disco)"
        Url       = "https://nextcloud.alfredoeduardo.eti.br/index.php/s/2YkiBoqgReKPEej/download"
        Folder    = "TreeSizeFree"
        # O instalador do TreeSize Free instala só para o usuário logado, a menos que receba /ALLUSERS.
        ExtraArgs = "/ALLUSERS"
        Match     = '^TreeSize'
        Stem      = "TreeSize"
        Defaults  = @("JAM Software\TreeSize Free", "JAM Software\TreeSize")
        Exe       = @{ x64 = "TreeSizeFree.exe"; x86 = "TreeSizeFree.exe"; arm64 = "TreeSizeFree.exe" }
        Signer    = 'CN=JAM Software GmbH'
        Publisher = "JAM Software"
        Hint      = "Escolha a unidade (C:) no alto: as pastas aparecem da maior para a menor; abra as maiores para achar o que ocupa espaço. Botão direito > Abrir no Explorador. Cuidado ao apagar por ali: pode ir direto, sem passar pela Lixeira."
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
# Identificar os discos (formato físico, vida restante e o que comprar para trocar)
# ---------------------------------------------------------------------------
# O Windows diz o barramento (NVMe, SATA) e o tipo (SSD, HD), mas não o tamanho físico (2230, 2280, 2,5", 3,5"). Quem
# diz é o modelo: primeiro a tabela config\discos-regras.json (a mesma do serviço central), depois o serviço central
# (que guarda o que já pesquisou e, para modelo novo, pesquisa na web com o Claude). As respostas do serviço ficam
# guardadas neste PC também, para a próxima vez não precisar da internet.

$script:SnakeOptimizerDiskRules = $null


function Get-SnakeOptimizerDiskRules {
    if ($null -ne $script:SnakeOptimizerDiskRules) { return $script:SnakeOptimizerDiskRules }

    $script:SnakeOptimizerDiskRules = @()
    try {
        $path = Join-Path (Split-Path -Parent $PSScriptRoot) "config\discos-regras.json"
        $document = [IO.File]::ReadAllText($path, [Text.Encoding]::UTF8) | ConvertFrom-Json
        $script:SnakeOptimizerDiskRules = @($document.regras)
    }
    catch { Write-Verbose "Tabela de discos: $($_.Exception.Message)" }

    return $script:SnakeOptimizerDiskRules
}


function ConvertTo-SnakeOptimizerDiskModelKey {
    # O modelo como o serviço aceita: até 60 caracteres, só letras, números, espaço e . _ - / ( ) + , #, em maiúsculas.
    param ([AllowEmptyString()][string]$Model)

    $text = (([string]$Model) -replace '[^A-Za-z0-9 ._\-/()+,#]', ' ' -replace '\s+', ' ').Trim().ToUpperInvariant()
    if ($text.Length -gt 60) { $text = $text.Substring(0, 60).Trim() }
    return $text
}


function Find-SnakeOptimizerDiskRule {
    param ([Parameter(Mandatory)][string]$Model)

    foreach ($rule in @(Get-SnakeOptimizerDiskRules)) {
        $pattern = [string]$rule.padrao
        if (-not $pattern) { continue }
        try {
            if ([regex]::IsMatch($Model, $pattern, [Text.RegularExpressions.RegexOptions]::IgnoreCase)) {
                return [PSCustomObject]@{
                    Format = [string]$rule.formato; Interface = [string]$rule.interface; Generation = [string]$rule.geracao
                    Confidence = [string]$rule.confianca; Note = [string]$rule.obs; Source = ""; Origin = "tabela do app"
                }
            }
        }
        catch { }
    }
    return $null
}


function Get-SnakeOptimizerDiskCachePath {
    $root = Join-Path $env:ProgramData "SnakeOptimizer"
    return (Join-Path $root "discos-identificados.json")
}


function Get-SnakeOptimizerDiskLookup {
    <#
    O formato de um disco pelo modelo: Format, Interface, Generation, Confidence (alta/media/baixa), Note, Source (link)
    e Origin (de onde veio). $null com Problem quando ninguém soube dizer.
    #>
    param (
        [Parameter(Mandatory)][string]$Model,
        [string]$Bus = "",
        [string]$Media = "",
        [int]$SizeGb = 0,
        [string]$PcModel = ""
    )

    $key = ConvertTo-SnakeOptimizerDiskModelKey -Model $Model
    $pcKey = ConvertTo-SnakeOptimizerDiskModelKey -Model $PcModel
    if ($key.Length -lt 2) { return [PSCustomObject]@{ Result = $null; Problem = "o Windows não informou o modelo" } }

    $rule = Find-SnakeOptimizerDiskRule -Model $key
    if ($rule) { return [PSCustomObject]@{ Result = $rule; Problem = "" } }

    $cachePath = Get-SnakeOptimizerDiskCachePath
    $cache = @{}
    try {
        if (Test-Path -LiteralPath $cachePath) {
            $saved = [IO.File]::ReadAllText($cachePath, [Text.Encoding]::UTF8) | ConvertFrom-Json
            foreach ($property in $saved.PSObject.Properties) { $cache[$property.Name] = $property.Value }
        }
    }
    catch { }

    $cacheKey = $(if ($pcKey) { "$key|$pcKey" } else { $key })
    if ($cache.ContainsKey($cacheKey)) {
        $item = $cache[$cacheKey]
        return [PSCustomObject]@{ Result = [PSCustomObject]@{ Format = [string]$item.Format; Interface = [string]$item.Interface; Generation = [string]$item.Generation; Confidence = [string]$item.Confidence; Note = [string]$item.Note; Source = [string]$item.Source; Slot = [string]$item.Slot; Origin = "pesquisa guardada neste PC" }; Problem = "" }
    }

    $busText = $(if ($Bus -in @("NVMe", "SATA", "SAS", "USB", "RAID", "ATA", "SCSI", "SD", "MMC")) { $Bus } else { "" })
    $mediaText = $(if ($Media -in @("SSD", "HDD", "SCM")) { $Media } else { "" })
    $answer = Invoke-SnakeOptimizerService -Action disco -Body @{ modelo = $key; barramento = $busText; midia = $mediaText; tamanho_gb = $SizeGb; pc_modelo = $pcKey } -TimeoutSec 180
    if (-not $answer.Ok) { return [PSCustomObject]@{ Result = $null; Problem = $answer.Problem } }

    $data = $answer.Data
    $origin = switch ([string]$data.origem) { "tabela" { "tabela do serviço central" } "cache" { "pesquisa já feita (serviço central)" } default { "pesquisa na web (serviço central)" } }
    $result = [PSCustomObject]@{
        Format = [string]$data.formato; Interface = [string]$data.interface; Generation = [string]$data.geracao
        Confidence = [string]$data.confianca; Note = [string]$data.observacao; Source = [string]$data.fonte; Slot = [string](Get-SnakeOptimizerJsonValue -Object $data -Name "slot_do_pc" -Default ""); Origin = $origin
    }

    if ([string]$data.origem -ne "tabela" -and (($result.Format -and $result.Format -ne "desconhecido") -or $result.Slot)) {
        try {
            $cache[$cacheKey] = [PSCustomObject]@{ Format = $result.Format; Interface = $result.Interface; Generation = $result.Generation; Confidence = $result.Confidence; Note = $result.Note; Source = $result.Source; Slot = $result.Slot }
            [IO.File]::WriteAllText($cachePath, ([PSCustomObject]$cache | ConvertTo-Json -Depth 4), (New-Object Text.UTF8Encoding $false))
        }
        catch { }
    }

    return [PSCustomObject]@{ Result = $result; Problem = "" }
}


function Get-SnakeOptimizerPcModelText {
    # "DELL INC. DELL G15 5520": fabricante e modelo do PC, para a pesquisa achar que disco cabe nele. Na Lenovo o Model
    # é um código (20XW...); o nome comercial vem em Win32_ComputerSystemProduct.Version (ThinkPad E14 Gen 2).
    $text = ""
    try {
        $computer = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop | Select-Object -First 1
        $maker = ([string]$computer.Manufacturer).Trim()
        $model = ([string]$computer.Model).Trim()
        if ($maker -match '(?i)lenovo') {
            $version = ""
            try { $version = ([string](Get-CimInstance -ClassName Win32_ComputerSystemProduct -ErrorAction Stop | Select-Object -First 1).Version).Trim() } catch { }
            if ($version -and $version -notmatch '(?i)^(none|default)') { $model = "$version $model" }
        }
        $text = $(if ($model -like "*$maker*") { $model } else { "$maker $model" })
    }
    catch { }

    if ($text -match '(?i)to be filled|system product name|default string|system manufacturer') { return "" }
    return $text.Trim()
}


function Get-SnakeOptimizerDellServiceTag {
    <#
    Nos Dell, a Service Tag é o número de série gravado na BIOS (não precisa de programa da Dell). Devolve $null fora
    dos Dell; nos Dell, Tag (vazia quando a BIOS não trouxe um código válido) e Url (a página da máquina no suporte da
    Dell, com a configuração de fábrica).
    #>
    try {
        $maker = [string](Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop | Select-Object -First 1).Manufacturer
        if ($maker -notmatch '(?i)\bdell\b|alienware') { return $null }
        $serial = ([string](Get-CimInstance -ClassName Win32_BIOS -ErrorAction Stop | Select-Object -First 1).SerialNumber).Trim().ToUpperInvariant()
    }
    catch { return $null }

    if ($serial -notmatch '^[A-Z0-9]{5,7}$') { return [PSCustomObject]@{ Tag = ""; Url = "" } }
    return [PSCustomObject]@{ Tag = $serial; Url = "https://www.dell.com/support/home/pt-br/product-support/servicetag/$serial/overview" }
}


function Get-SnakeOptimizerDiskGuess {
    # Sem identificação pelo modelo: o que dá para dizer pelo barramento, pelo tipo e pelo gabinete.
    param ([string]$Bus, [string]$Media, [bool]$Laptop)

    if ($Bus -eq "NVMe") { return "M.2 NVMe (comprimento não identificado: 2230, 2242 ou 2280; confira a etiqueta)" }
    if ($Media -eq "HDD") { return $(if ($Laptop) { '2,5" (provável: HD de notebook)' } else { '3,5" (provável: HD de desktop)' }) }
    if ($Media -eq "SSD" -and $Bus -eq "SATA") { return 'SSD SATA: 2,5" ou M.2 SATA (confira no PC)' }
    return "não identificado"
}


function Get-SnakeOptimizerDiskReplacementTip {
    param ([string]$Format, [string]$Interface, [string]$Media)

    if ($Format -like "BGA*") { return "Soldado na placa: não tem troca. Para mais espaço, veja se a placa tem outro slot M.2 livre ou use um SSD externo." }
    if ($Format -match '^M\.2 (\d+)$') {
        $size = $Matches[1]
        if ($Interface -eq "SATA") { return "SSD M.2 SATA $size (chave B+M). Um NVMe só serve se o slot aceitar NVMe (confira no manual: nem todo slot M.2 aceita os dois)." }
        $tip = "SSD NVMe M.2 $size (chave M). Pode ser de geração mais nova (PCIe 4.0 numa placa 3.0): funciona, na velocidade da placa."
        if ($size -ne "2280") { $tip += " Confira o comprimento: um 2280 não cabe no lugar de um $size." }
        return $tip
    }
    if ($Format -eq "mSATA") { return "SSD mSATA (formato antigo e raro: procure exatamente por 'SSD mSATA')." }
    if ($Format -eq '2,5"') {
        if ($Media -eq "HDD") { return 'Troque por um SSD SATA 2,5" (7 mm serve em qualquer notebook): o ganho de velocidade é enorme.' }
        return 'SSD SATA 2,5" (7 mm serve em qualquer notebook).'
    }
    if ($Format -eq '3,5"') { return 'Para o Windows, use um SSD (SATA 2,5" com adaptador de 3,5", ou NVMe se a placa tiver M.2). Para guardar arquivos, um HD 3,5" SATA.' }
    if ($Format -like "externo*") { return "Disco externo (USB): troca por outro externo; não precisa abrir o PC." }
    return "Confira a etiqueta do disco antes de comprar a peça."
}


function Show-SnakeOptimizerDiskIdentification {
    # Cada disco: modelo, formato físico (2230, 2280, 2,5", 3,5"...), interface, vida restante e o que comprar para trocar.
    $title = "Identificar os discos"
    Enter-SnakeOptimizerAction -Title $title

    $disks = @()
    try { $disks = @(Get-PhysicalDisk -ErrorAction Stop | Sort-Object { [int]$_.DeviceId }) } catch { }

    if ($disks.Count -eq 0) {
        Write-SnakeOptimizerStatus -Type Warning -Message "O Windows não listou nenhum disco."
        Exit-SnakeOptimizerAction -Result (New-SnakeOptimizerResult -Kind Skipped -Detail "nenhum disco listado")
        return
    }

    $pcModel = Get-SnakeOptimizerPcModelText
    $dell = Get-SnakeOptimizerDellServiceTag
    $laptop = $false
    try { $laptop = [bool](Test-SnakeOptimizerLaptop) } catch { }
    $admin = Test-SnakeOptimizerElevation
    $worn = 0
    $unknown = 0

    Write-SnakeOptimizerStatus -Type Running -Message "Identificando $(Format-SnakeOptimizerCount -Count $disks.Count -One 'disco' -Many 'discos') (o modelo que a tabela não conhece é pesquisado no serviço central; pode levar até um minuto)..."

    if ($pcModel -or $dell) {
        Write-SnakeOptimizerSection -Title "Computador"
        if ($pcModel) { Write-SnakeOptimizerKeyValue -Label "Modelo" -Value $pcModel }
        if ($dell) {
            if ($dell.Tag) {
                Write-SnakeOptimizerKeyValue -Label "Service Tag (Dell)" -Value $dell.Tag -Level Ok
                Write-SnakeOptimizerKeyValue -Label "Página da Dell" -Value $dell.Url
            }
            else { Write-SnakeOptimizerKeyValue -Label "Service Tag (Dell)" -Value "a BIOS não informou; está na etiqueta embaixo do notebook ou atrás do gabinete" -Level Warn }
        }
    }
    $openDell = $false

    foreach ($disk in $disks) {
        $model = ([string]$disk.Model).Trim()
        if (-not $model) { $model = ([string]$disk.FriendlyName).Trim() }
        $bus = [string]$disk.BusType
        $media = [string]$disk.MediaType
        $sizeGb = [int]([int64]$disk.Size / 1GB)

        $system = $false
        try { $system = [bool](Get-Disk -Number ([int]$disk.DeviceId) -ErrorAction Stop | Where-Object { $_.IsBoot -or $_.IsSystem }) } catch { }

        Write-SnakeOptimizerSection -Title "Disco $($disk.DeviceId) · $(if ($model) { $model } else { 'sem modelo' })"
        Write-SnakeOptimizerKeyValue -Label "Capacidade" -Value (Format-SnakeOptimizerBytes -Bytes ([int64]$disk.Size))
        Write-SnakeOptimizerKeyValue -Label "Tipo" -Value $(switch ($media) { "SSD" { "SSD" } "HDD" { "HD (disco mecânico)" } "SCM" { "memória persistente" } default { "não informado" } })
        Write-SnakeOptimizerKeyValue -Label "Barramento" -Value $(if ($bus) { $bus } else { "não informado" })
        if ($system) { Write-SnakeOptimizerKeyValue -Label "Uso" -Value "disco do Windows" }
        if (([string]$disk.SerialNumber).Trim()) { Write-SnakeOptimizerKeyValue -Label "Número de série" -Value ([string]$disk.SerialNumber).Trim() }
        if (([string]$disk.FirmwareVersion).Trim()) { Write-SnakeOptimizerKeyValue -Label "Firmware" -Value ([string]$disk.FirmwareVersion).Trim() }

        # Formato físico.
        $format = ""
        $slotTip = ""
        $interface = $(if ($bus -in @("NVMe", "SATA", "SAS")) { $bus } else { "" })
        if ($bus -eq "USB") {
            $format = "externo (USB)"
            Write-SnakeOptimizerKeyValue -Label "Formato" -Value $format
        }
        elseif ($bus -in @("Virtual", "File Backed Virtual", "Storage Spaces", "iSCSI")) {
            Write-SnakeOptimizerKeyValue -Label "Formato" -Value "disco virtual ($bus)"
            $format = "virtual"
        }
        else {
            $lookup = Get-SnakeOptimizerDiskLookup -Model $model -Bus $bus -Media $media -SizeGb $sizeGb -PcModel $(if ($bus -ne "USB") { $pcModel } else { "" })
            $found = $lookup.Result
            if ($found -and $found.Format -and $found.Format -ne "desconhecido") {
                $format = $found.Format
                if ($found.Interface -and $found.Interface -ne "desconhecido") { $interface = $found.Interface }
                $confidence = switch ($found.Confidence) { "alta" { "certeza alta" } "media" { "o normal desse modelo; confira a etiqueta" } default { "incerto; confira a etiqueta" } }
                Write-SnakeOptimizerKeyValue -Label "Formato" -Value "$format ($confidence)" -Level $(if ($found.Confidence -eq "baixa") { "Warn" } else { "Ok" })
                Write-SnakeOptimizerKeyValue -Label "Interface" -Value $(if ($interface) { $interface } else { "não informada" })
                if ($found.Generation) { Write-SnakeOptimizerKeyValue -Label "Geração" -Value $found.Generation }
                if ($found.Note) { Write-SnakeOptimizerKeyValue -Label "Observação" -Value $found.Note }
                Write-SnakeOptimizerKeyValue -Label "Identificado por" -Value $found.Origin
                if ($found.Source) { Write-SnakeOptimizerKeyValue -Label "Fonte" -Value $found.Source }
            }
            else {
                $unknown++
                Write-SnakeOptimizerKeyValue -Label "Formato" -Value (Get-SnakeOptimizerDiskGuess -Bus $bus -Media $media -Laptop $laptop) -Level Warn
                if ($found) {
                    if ($found.Interface -and $found.Interface -ne "desconhecido") { $interface = $found.Interface; Write-SnakeOptimizerKeyValue -Label "Interface" -Value $interface }
                    if ($found.Generation) { Write-SnakeOptimizerKeyValue -Label "Geração" -Value $found.Generation }
                    if ($found.Slot) { Write-SnakeOptimizerKeyValue -Label "O slot deste PC aceita" -Value $found.Slot -Level Ok }
                    if ($found.Note) { Write-SnakeOptimizerKeyValue -Label "Observação" -Value $found.Note }
                    if ($found.Source) { Write-SnakeOptimizerKeyValue -Label "Fonte" -Value $found.Source }
                    if ($found.Slot) { $slotTip = $found.Slot }
                }
                if ($dell -and $dell.Tag) {
                    Write-SnakeOptimizerKeyValue -Label "Na Dell" -Value "a página desta Service Tag ($($dell.Tag)) lista o SSD de fábrica, em geral com o tamanho (Especificações / Configuração original). Vale se o disco não foi trocado."
                    $openDell = $true
                }
                if ($lookup.Problem) { Write-SnakeOptimizerKeyValue -Label "Pesquisa" -Value $lookup.Problem }
            }
        }

        # Saúde e vida restante (o desgaste vem do próprio disco; exige Administrador).
        Write-SnakeOptimizerKeyValue -Label "Saúde (Windows)" -Value $(switch ([string]$disk.HealthStatus) { "Healthy" { "boa" } "Warning" { "atenção" } "Unhealthy" { "ruim" } default { "não informada" } }) `
            -Level $(switch ([string]$disk.HealthStatus) { "Healthy" { "Ok" } "Warning" { "Warn" } "Unhealthy" { "Bad" } default { "Normal" } })

        $counter = $null
        if ($admin) { try { $counter = $disk | Get-StorageReliabilityCounter -ErrorAction Stop } catch { } }
        if ($counter) {
            $wear = Get-SnakeOptimizerJsonValue -Object $counter -Name "Wear"
            if ($null -ne $wear -and $media -eq "SSD" -and $bus -ne "USB" -and [int]$wear -ge 0 -and [int]$wear -le 100) {
                $left = 100 - [int]$wear
                if ($left -le 20) { $worn++ }
                Write-SnakeOptimizerKeyValue -Label "Vida restante" -Value "$left% (usado: $([int]$wear)%)" -Level $(if ($left -le 10) { "Bad" } elseif ($left -le 30) { "Warn" } else { "Ok" })
            }
            $hours = Get-SnakeOptimizerJsonValue -Object $counter -Name "PowerOnHours"
            if ($null -ne $hours -and [int64]$hours -gt 0) { Write-SnakeOptimizerKeyValue -Label "Horas ligado" -Value "$(Format-SnakeOptimizerNumber -Value ([int64]$hours) -Decimals 0) h (~$(Format-SnakeOptimizerNumber -Value ([int64]$hours / 24 / 365) -Decimals 1) anos)" }
            $temperature = Get-SnakeOptimizerJsonValue -Object $counter -Name "Temperature"
            if ($null -ne $temperature -and [int]$temperature -gt 0) { Write-SnakeOptimizerKeyValue -Label "Temperatura" -Value "$([int]$temperature) °C" -Level $(if ([int]$temperature -ge 70) { "Warn" } else { "Normal" }) }
            $errors = Get-SnakeOptimizerJsonValue -Object $counter -Name "ReadErrorsUncorrected"
            if ($null -ne $errors -and [int64]$errors -gt 0) { Write-SnakeOptimizerKeyValue -Label "Erros de leitura" -Value "$([int64]$errors) não corrigidos" -Level Bad }
        }
        elseif (-not $admin) { Write-SnakeOptimizerKeyValue -Label "Vida restante" -Value "abra como Administrador para ler" }

        if ($slotTip) { Write-SnakeOptimizerKeyValue -Label "Para trocar" -Value "Um disco que caiba no slot deste PC: $slotTip. Quando aceita mais de um comprimento, o 2280 tem mais opções e costuma sair mais barato (o 2230 precisa do parafuso na posição do 2230)." }
        elseif ($format -ne "virtual") { Write-SnakeOptimizerKeyValue -Label "Para trocar" -Value (Get-SnakeOptimizerDiskReplacementTip -Format $format -Interface $interface -Media $media) }
    }

    Write-Host ""
    if ($worn -gt 0) { Write-SnakeOptimizerStatus -Type Warning -Message "$(Format-SnakeOptimizerCount -Count $worn -One 'disco está' -Many 'discos estão') com pouca vida: faça backup e planeje a troca." }
    Write-SnakeOptimizerStatus -Type Info -Message "Slots M.2 ou SATA livres o Windows não informa: confira no manual da placa ou do notebook$(if ($pcModel) { " ($pcModel)" })."

    if ($dell -and $dell.Tag) {
        $options = @(
            @{ Key = "D"; Label = "Abrir a página da Dell"; Description = "Suporte da Dell desta Service Tag ($($dell.Tag)): configuração de fábrica, garantia e drivers"; Accent = $openDell },
            @{ Key = "X"; Label = "Fechar"; Exit = $true }
        )
        $answer = Read-SnakeOptimizerChoice -Message "Página da Dell" -Options $options -DefaultKey "X"
        if ($answer -eq "D") {
            try { Start-Process $dell.Url; Write-SnakeOptimizerStatus -Type Info -Message "Página da Dell aberta no navegador." }
            catch { Write-SnakeOptimizerStatus -Type Warning -Message "Não deu para abrir o navegador: $($_.Exception.Message). Endereço: $($dell.Url)" }
        }
    }

    $detail = Format-SnakeOptimizerCount -Count $disks.Count -One 'disco' -Many 'discos'
    if ($worn -gt 0) { $detail += "; $(Format-SnakeOptimizerCount -Count $worn -One 'com pouca vida' -Many 'com pouca vida')" }
    if ($unknown -gt 0) { $detail += "; $(Format-SnakeOptimizerCount -Count $unknown -One 'sem formato identificado' -Many 'sem formato identificado')" }
    Exit-SnakeOptimizerAction -Result (New-SnakeOptimizerResult -Kind $(if ($worn -gt 0) { "Warning" } else { "Ok" }) -Detail $detail)
}


# ---------------------------------------------------------------------------
# CrystalDiskInfo, CrystalDiskMark e TreeSize Free (instaladores Inno Setup, mesmo esquema)
# ---------------------------------------------------------------------------
# Instalação normal: em Arquivos de Programas, com atalho no Menu Iniciar, aparecendo em Aplicativos instalados. Antes
# de baixar, procura o que já está no PC (instalado à mão, ou a versão paga do TreeSize) e abre esse. As versões até a
# 1.9.27 instalavam escondido numa pasta interna (%ProgramData%\SnakeOptimizer\tools): o item tira essa cópia e instala
# do jeito normal.

function Test-SnakeOptimizerCrystalSignature {
    # A assinatura digital é válida e é de quem publica a ferramenta (CrystalMark, JAM Software)?
    param ([Parameter(Mandatory)][string]$Path, [string]$Signer = 'CN=(CrystalMark Inc\.|Noriyuki Miyazaki)')

    try {
        $signature = Get-AuthenticodeSignature -FilePath $Path -ErrorAction Stop
        return ($signature.Status -eq "Valid" -and [string]$signature.SignerCertificate.Subject -match $Signer)
    }
    catch {
        return $false
    }
}


function Get-SnakeOptimizerCrystalLegacyFolder {
    # A pasta interna onde as versões até a 1.9.27 instalavam (sem atalho nem registro em Aplicativos instalados).
    param ([Parameter(Mandatory)][ValidateSet("Info", "Mark", "TreeSize")][string]$Tool)
    return (Join-Path $env:ProgramData "SnakeOptimizer\tools\$($script:SnakeOptimizerCrystalTools[$Tool].Folder)")
}


function Find-SnakeOptimizerToolExeIn {
    # O .exe da ferramenta numa pasta (o da arquitetura deste Windows primeiro), com a assinatura conferida; vazio se não há.
    param ([AllowEmptyString()][string]$Folder, [Parameter(Mandatory)]$Info)

    if (-not $Folder -or -not (Test-Path -LiteralPath $Folder -PathType Container)) { return "" }
    $arch = $(if ($env:PROCESSOR_ARCHITECTURE -eq "ARM64" -or $env:PROCESSOR_ARCHITEW6432 -eq "ARM64") { "arm64" } elseif ([Environment]::Is64BitOperatingSystem) { "x64" } else { "x86" })

    foreach ($name in @($Info.Exe[$arch], $Info.Exe.x64, $Info.Exe.x86) | Select-Object -Unique) {
        $path = Join-Path $Folder $name
        if ((Test-Path -LiteralPath $path) -and (Test-SnakeOptimizerCrystalSignature -Path $path -Signer $Info.Signer)) { return $path }
    }

    # O nome muda entre versões (e o TreeSize pago é TreeSize.exe): o primeiro .exe com o mesmo começo, do mesmo autor.
    foreach ($candidate in @(Get-ChildItem -LiteralPath $Folder -Filter "$($Info.Stem)*.exe" -File -ErrorAction SilentlyContinue | Sort-Object Name)) {
        if (Test-SnakeOptimizerCrystalSignature -Path $candidate.FullName -Signer $Info.Signer) { return $candidate.FullName }
    }

    return ""
}


function Get-SnakeOptimizerInstalledToolFolders {
    # Onde o programa está instalado, pelo registro de Aplicativos instalados (64 e 32 bits) e pelas pastas de costume.
    param ([Parameter(Mandatory)]$Info)

    $folders = @()
    foreach ($key in @("HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*", "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*", "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*")) {
        foreach ($entry in @(Get-ItemProperty -Path $key -ErrorAction SilentlyContinue | Where-Object { [string]$_.DisplayName -match $Info.Match })) {
            $location = ([string]$entry.InstallLocation).Trim().Trim('"')
            if (-not $location -and $entry.DisplayIcon) {
                $icon = ([string]$entry.DisplayIcon).Trim().Trim('"') -replace ',\s*-?\d+$', ''
                if ($icon) { $location = Split-Path -Parent $icon }
            }
            if ($location) { $folders += $location }
        }
    }

    foreach ($base in @($env:ProgramFiles, ${env:ProgramFiles(x86)}) | Where-Object { $_ }) {
        foreach ($name in @($Info.Defaults)) { $folders += (Join-Path $base $name) }
    }

    return @($folders | Select-Object -Unique)
}


function Get-SnakeOptimizerCrystalToolExe {
    # O .exe já instalado neste PC (do jeito normal), com a assinatura conferida; vazio se não está.
    param ([Parameter(Mandatory)][ValidateSet("Info", "Mark", "TreeSize")][string]$Tool)

    $info = $script:SnakeOptimizerCrystalTools[$Tool]
    foreach ($folder in @(Get-SnakeOptimizerInstalledToolFolders -Info $info)) {
        $exe = Find-SnakeOptimizerToolExeIn -Folder $folder -Info $info
        if ($exe) { return $exe }
    }
    return ""
}


function Install-SnakeOptimizerCrystalTool {
    <#
    Baixa o instalador oficial do Nextcloud da Snake Tech, confere a assinatura e instala calado, do jeito normal
    (Arquivos de Programas e atalho no Menu Iniciar, sem ícone na Área de Trabalho). Devolve Path (o .exe, vazio se não
    deu) e Problem.
    #>
    param ([Parameter(Mandatory)][ValidateSet("Info", "Mark", "TreeSize")][string]$Tool)

    $info = $script:SnakeOptimizerCrystalTools[$Tool]
    $work = Join-Path ([IO.Path]::GetTempPath()) ("so-tool-" + [Guid]::NewGuid().ToString("N"))

    try {
        [void](New-Item -Path $work -ItemType Directory -Force)
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

        $setup = Join-Path $work "$($info.Folder)-setup.exe"
        $client = New-Object System.Net.WebClient
        $client.Headers.Add("User-Agent", "SnakeOptimizer")
        try { $client.DownloadFile($info.Url, $setup) } finally { $client.Dispose() }

        if (-not (Test-SnakeOptimizerCrystalSignature -Path $setup -Signer $info.Signer)) {
            return [PSCustomObject]@{ Path = ""; Problem = "a assinatura digital do instalador baixado não é a da $($info.Publisher); ele foi descartado sem rodar" }
        }

        # Inno Setup: /VERYSILENT sem janelas e /TASKS="" sem as opções extras (ícone na Área de Trabalho, iniciar com o
        # Windows). A pasta e o atalho do Menu Iniciar ficam os de costume do programa.
        $arguments = "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- /TASKS=`"`""
        if ($info.ExtraArgs) { $arguments += " $($info.ExtraArgs)" }
        $process = Start-Process -FilePath $setup -ArgumentList $arguments -PassThru -WindowStyle Hidden
        if (-not $process.WaitForExit(300000)) {
            try { $process.Kill() } catch { }
            return [PSCustomObject]@{ Path = ""; Problem = "o instalador não terminou em 5 minutos" }
        }
        if ($process.ExitCode -ne 0) { return [PSCustomObject]@{ Path = ""; Problem = "o instalador terminou com o código $($process.ExitCode)" } }

        $exe = Get-SnakeOptimizerCrystalToolExe -Tool $Tool
        if (-not $exe) { return [PSCustomObject]@{ Path = ""; Problem = "o instalador rodou, mas o programa não apareceu em Aplicativos instalados" } }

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
    <#
    Tira o programa do PC pelo desinstalador dele (unins000.exe, que também o tira de Aplicativos instalados). -Folder:
    a pasta onde ele está. A pasta interna antiga é apagada mesmo se sobrar algo; uma pasta de Arquivos de Programas, não
    (o desinstalador é quem cuida dela). Devolve Ok e Problem.
    #>
    param (
        [Parameter(Mandatory)][ValidateSet("Info", "Mark", "TreeSize")][string]$Tool,
        [Parameter(Mandatory)][string]$Folder
    )

    $info = $script:SnakeOptimizerCrystalTools[$Tool]
    $legacy = ($Folder.TrimEnd('\') -eq (Get-SnakeOptimizerCrystalLegacyFolder -Tool $Tool).TrimEnd('\'))
    $prefix = $Folder.TrimEnd('\') + '\'

    $running = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.Path -and $_.Path.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase) })
    if ($running.Count -gt 0) { return [PSCustomObject]@{ Ok = $false; Problem = "o $($info.Name) está aberto; feche-o (também pelo ícone perto do relógio, se houver) e tente de novo" } }

    $uninstaller = @(Get-ChildItem -LiteralPath $Folder -Filter "unins*.exe" -File -ErrorAction SilentlyContinue | Sort-Object Name -Descending) | Select-Object -First 1
    if ($uninstaller) {
        $process = Start-Process -FilePath $uninstaller.FullName -ArgumentList "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART" -PassThru -WindowStyle Hidden
        [void]$process.WaitForExit(120000)
        # O desinstalador do Inno se copia para a pasta temporária e termina antes de apagar tudo: espera ele sumir.
        for ($i = 0; $i -lt 30 -and (Test-Path -LiteralPath (Join-Path $Folder $uninstaller.Name)); $i++) { Start-Sleep -Milliseconds 500 }
    }
    elseif (-not $legacy) {
        return [PSCustomObject]@{ Ok = $false; Problem = "não achei o desinstalador em $Folder; remova por Configurações > Aplicativos" }
    }

    if ($legacy -and (Test-Path -LiteralPath $Folder)) { Remove-Item -LiteralPath $Folder -Recurse -Force -ErrorAction SilentlyContinue }

    if (Find-SnakeOptimizerToolExeIn -Folder $Folder -Info $info) { return [PSCustomObject]@{ Ok = $false; Problem = "o programa continua em $Folder" } }
    return [PSCustomObject]@{ Ok = $true; Problem = "" }
}


function Invoke-SnakeOptimizerCrystalTool {
    # Abre o CrystalDiskInfo, o CrystalDiskMark ou o TreeSize: se não está no PC, baixa e instala; se está, abre ou remove.
    param ([Parameter(Mandatory)][ValidateSet("Info", "Mark", "TreeSize")][string]$Tool)

    $info = $script:SnakeOptimizerCrystalTools[$Tool]
    Enter-SnakeOptimizerAction -Title $info.Title

    if (-not (Test-SnakeOptimizerElevation -Reason "Instalar e abrir o $($info.Name) exige privilégios de Administrador.")) {
        Exit-SnakeOptimizerAction -Result (New-SnakeOptimizerResult -Kind Failed -Detail "requer Administrador" -Data @{ NotCleanup = $true })
        return
    }

    # A cópia escondida das versões antigas sai antes: o programa passa a ficar instalado do jeito normal.
    $legacy = Get-SnakeOptimizerCrystalLegacyFolder -Tool $Tool
    if (Test-Path -LiteralPath $legacy) {
        Write-SnakeOptimizerStatus -Type Running -Message "Tirando a cópia antiga do $($info.Name) da pasta interna do SnakeOptimizer..."
        $old = Uninstall-SnakeOptimizerCrystalTool -Tool $Tool -Folder $legacy
        if (-not $old.Ok) { Write-SnakeOptimizerStatus -Type Warning -Message "A cópia antiga não saiu toda: $($old.Problem)." }
    }

    $exe = Get-SnakeOptimizerCrystalToolExe -Tool $Tool
    $fresh = $false

    if ($exe) {
        Write-SnakeOptimizerStatus -Type Info -Notice -Message "O $($info.Name) já está instalado neste PC (em $(Split-Path $exe -Parent))."
        $answer = Read-SnakeOptimizerChoice -Message $info.Name -DefaultKey "A" -Options @(
            @{ Key = "A"; Label = "Abrir"; Description = "Abre o $($info.Name)"; Accent = $true },
            @{ Key = "R"; Label = "Remover do PC"; Description = "Desinstala (sai de Aplicativos instalados); na próxima vez ele é baixado de novo" },
            @{ Key = "X"; Label = "Fechar"; Exit = $true }
        )

        if ([string]::IsNullOrWhiteSpace($answer) -or $answer -eq "X") {
            Exit-SnakeOptimizerAction -Result (New-SnakeOptimizerResult -Kind Skipped -Detail "nada feito" -Data @{ NotCleanup = $true })
            return
        }

        if ($answer -eq "R") {
            Write-Progress -Activity $info.Title -Status "removendo"
            $removed = Uninstall-SnakeOptimizerCrystalTool -Tool $Tool -Folder (Split-Path $exe -Parent)
            Write-Progress -Activity $info.Title -Completed

            if ($removed.Ok) {
                Write-SnakeOptimizerStatus -Type Success -Message "$($info.Name) removido do PC."
                Exit-SnakeOptimizerAction -Result (New-SnakeOptimizerResult -Kind Ok -Detail "removido do PC" -Data @{ NotCleanup = $true })
            }
            else {
                Write-SnakeOptimizerStatus -Type Error -Message "Não foi possível remover: $($removed.Problem)."
                Exit-SnakeOptimizerAction -Result (New-SnakeOptimizerResult -Kind Failed -Detail $removed.Problem -Data @{ NotCleanup = $true })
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
            Write-SnakeOptimizerStatus -Type Error -Message "Não foi possível instalar o $($info.Name): $($installed.Problem)."
            Exit-SnakeOptimizerAction -Result (New-SnakeOptimizerResult -Kind Failed -Detail $installed.Problem -Data @{ NotCleanup = $true })
            return
        }

        $exe = $installed.Path
        $fresh = $true
        Write-SnakeOptimizerStatus -Type Success -Message "$($info.Name) instalado em $(Split-Path $exe -Parent), com atalho no Menu Iniciar (assinatura digital da $($info.Publisher) conferida)."
    }

    try {
        Start-Process -FilePath $exe -WorkingDirectory (Split-Path $exe -Parent) -ErrorAction Stop | Out-Null
    }
    catch {
        Write-SnakeOptimizerStatus -Type Error -Message "O $($info.Name) não abriu: $($_.Exception.Message)."
        Exit-SnakeOptimizerAction -Result (New-SnakeOptimizerResult -Kind Failed -Detail "não abriu" -Data @{ NotCleanup = $true })
        return
    }

    Write-SnakeOptimizerStatus -Type Success -Message "$($info.Name) aberto."
    Write-SnakeOptimizerStatus -Type Info -Message $info.Hint
    if ($fresh) { Write-SnakeOptimizerStatus -Type Info -Message "Ele fica instalado (aparece em Aplicativos instalados e no Menu Iniciar). Para tirar, abra este item de novo e escolha Remover do PC." }

    Exit-SnakeOptimizerAction -Result (New-SnakeOptimizerResult -Kind Ok -Detail $(if ($fresh) { "baixado, instalado e aberto" } else { "aberto" }) -Data @{ NotCleanup = $true })
}


function Show-SnakeOptimizerCrystalDiskInfo { Invoke-SnakeOptimizerCrystalTool -Tool Info }
function Show-SnakeOptimizerCrystalDiskMark { Invoke-SnakeOptimizerCrystalTool -Tool Mark }
function Show-SnakeOptimizerTreeSize { Invoke-SnakeOptimizerCrystalTool -Tool TreeSize }


Export-ModuleMember -Function *
