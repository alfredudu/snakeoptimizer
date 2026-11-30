<#
.SYNOPSIS
    Compila o código C# dos módulos numa DLL só (native\SnakeOptimizer.Native.dll).

.DESCRIPTION
    Os módulos guardam pedaços de C# (a ponte da janela com as ações, o SMTP, a leitura do NVMe, chamadas do Windows) e
    os compilavam na hora com Add-Type, que chama o csc.exe. Antivírus com EDR (o Kaspersky Next EDR, por exemplo)
    barram "PowerShell chamando compilador" por comportamento, e a ação não começava. Com a DLL pronta, o Core.psm1 a
    carrega antes de tudo; cada Add-Type confere se o tipo já existe e não compila nada.

    O C# continua nos módulos (um lugar só para editar). Este script acha cada Add-Type -TypeDefinition/-MemberDefinition
    pelo analisador do PowerShell, junta tudo, compila com o csc do .NET Framework 4 (C# 5, o mesmo do Add-Type do
    Windows PowerShell 5.1) e grava no Core.psm1 o SHA-256 da DLL (que o Core confere antes de carregar) e o dos fontes.

    Rode depois de mudar qualquer C# dos módulos. -Check só confere se a DLL está em dia com os fontes (sai com 1 se não).
#>
param (
    [string]$Root = (Split-Path -Parent $PSScriptRoot),
    [switch]$Check
)

$ErrorActionPreference = "Stop"

$files = @((Join-Path $Root "SnakeOptimizer.Gui.ps1")) + @(Get-ChildItem -LiteralPath (Join-Path $Root "modules") -Filter "*.psm1" | Sort-Object Name | ForEach-Object { $_.FullName })
$units = New-Object System.Collections.Generic.List[object]
$references = New-Object System.Collections.Generic.SortedSet[string]


function Get-StringValue {
    # O texto de uma string do script: constante, ou entre aspas duplas sem nenhuma variável dentro.
    param ($Ast, [string]$Where)

    if ($Ast -is [System.Management.Automation.Language.StringConstantExpressionAst]) { return $Ast.Value }

    if ($Ast -is [System.Management.Automation.Language.ExpandableStringExpressionAst]) {
        if ($Ast.NestedExpressions.Count -gt 0) { throw "${Where}: o C# entre aspas duplas tem variáveis; use @' '@." }
        return $Ast.Value
    }

    throw "${Where}: o C# não é uma string que dê para ler sem rodar o módulo."
}


foreach ($file in $files) {
    $tokens = $null
    $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($file, [ref]$tokens, [ref]$errors)
    if ($errors.Count -gt 0) { throw "$file não abriu no analisador: $($errors[0].Message)" }

    $name = Split-Path -Leaf $file

    # As variáveis $script:...Source com o C#.
    $sources = @{}
    foreach ($assign in $ast.FindAll({ param ($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] }, $true)) {
        if ($assign.Left -is [System.Management.Automation.Language.VariableExpressionAst] -and $assign.Right -is [System.Management.Automation.Language.CommandExpressionAst]) {
            $expr = $assign.Right.Expression
            if ($expr -is [System.Management.Automation.Language.StringConstantExpressionAst] -or $expr -is [System.Management.Automation.Language.ExpandableStringExpressionAst]) {
                $sources[$assign.Left.VariablePath.UserPath.ToLowerInvariant()] = $expr
            }
        }
    }

    foreach ($command in $ast.FindAll({ param ($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq "Add-Type" }, $true)) {
        $parameters = @{}
        $elements = $command.CommandElements

        for ($i = 1; $i -lt $elements.Count; $i++) {
            $element = $elements[$i]
            if ($element -isnot [System.Management.Automation.Language.CommandParameterAst]) { continue }

            $parameterName = $element.ParameterName.ToLowerInvariant()

            if ($null -ne $element.Argument) {
                $parameters[$parameterName] = $element.Argument
            }
            elseif ($i + 1 -lt $elements.Count -and $elements[$i + 1] -isnot [System.Management.Automation.Language.CommandParameterAst]) {
                $parameters[$parameterName] = $elements[$i + 1]
                $i++
            }
            else {
                $parameters[$parameterName] = $null
            }
        }

        $kind = $(if ($parameters.ContainsKey("typedefinition")) { "typedefinition" } elseif ($parameters.ContainsKey("memberdefinition")) { "memberdefinition" } else { $null })
        if ($null -eq $kind) { continue }

        $where = "${name}:$($command.Extent.StartLineNumber)"
        $valueAst = $parameters[$kind]

        if ($valueAst -is [System.Management.Automation.Language.VariableExpressionAst]) {
            $key = $valueAst.VariablePath.UserPath.ToLowerInvariant()
            if (-not $sources.ContainsKey($key)) { throw "${where}: não achei a variável $($valueAst.VariablePath.UserPath)." }
            $valueAst = $sources[$key]
        }

        $code = Get-StringValue -Ast $valueAst -Where $where

        if ($kind -eq "memberdefinition") {
            # O mesmo que o Add-Type -MemberDefinition monta.
            $ns = Get-StringValue -Ast $parameters["namespace"] -Where $where
            $type = Get-StringValue -Ast $parameters["name"] -Where $where
            $code = "using System;`r`nusing System.Runtime.InteropServices;`r`nnamespace $ns`r`n{`r`npublic class $type`r`n{`r`n$code`r`n}`r`n}`r`n"
        }

        if ($parameters.ContainsKey("referencedassemblies")) {
            $refAst = $parameters["referencedassemblies"]
            $refNames = @()
            if ($refAst -is [System.Management.Automation.Language.ArrayLiteralAst]) { $refNames = @($refAst.Elements | ForEach-Object { Get-StringValue -Ast $_ -Where $where }) }
            elseif ($refAst -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $refNames = @($refAst.Value) }
            # A referência ao System.Management.Automation (a ponte da janela) entra sempre, abaixo.
            foreach ($ref in $refNames) { [void]$references.Add("$ref.dll") }
        }

        # Duas variantes do mesmo fonte (a ponte da janela no PowerShell 5.1 e no 7) entram uma vez só.
        if (-not @($units | Where-Object { $_.Code -eq $code })) {
            $units.Add([PSCustomObject]@{ Where = $where; Code = $code })
        }
    }
}

if ($units.Count -eq 0) { throw "Nenhum Add-Type com C# encontrado." }

$sha = [System.Security.Cryptography.SHA256]::Create()
$joined = ($units | ForEach-Object { $_.Code.Replace("`r`n", "`n") }) -join "`n//----`n"
$sourceHash = ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($joined)))).Replace("-", "")

$corePath = Join-Path $Root "modules\Core.psm1"
$core = [IO.File]::ReadAllText($corePath)
$recorded = [regex]::Match($core, '\$script:SnakeOptimizerNativeSourceSha256 = "([0-9A-F]*)"').Groups[1].Value

if ($Check) {
    if ($recorded -ne $sourceHash) {
        Write-Output "DLL DESATUALIZADA: o C# dos módulos mudou. Rode tools\Build-Native.ps1."
        exit 1
    }
    Write-Output "DLL em dia ($($units.Count) fontes)."
    exit 0
}

$csc = Join-Path $env:WINDIR "Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if (-not (Test-Path -LiteralPath $csc)) { $csc = Join-Path $env:WINDIR "Microsoft.NET\Framework\v4.0.30319\csc.exe" }

$work = Join-Path ([IO.Path]::GetTempPath()) ("so-native-" + [guid]::NewGuid().ToString("N").Substring(0, 8))
[void](New-Item -ItemType Directory -Path $work)

try {
    $list = @()
    $n = 0
    foreach ($unit in $units) {
        $n++
        $cs = Join-Path $work ("{0:00}.cs" -f $n)
        [IO.File]::WriteAllText($cs, "// $($unit.Where)`r`n" + $unit.Code, (New-Object Text.UTF8Encoding $false))
        $list += $cs
    }

    $outDir = Join-Path $Root "native"
    if (-not (Test-Path -LiteralPath $outDir)) { [void](New-Item -ItemType Directory -Path $outDir) }
    $out = Join-Path $outDir "SnakeOptimizer.Native.dll"
    $tmpOut = Join-Path $work "SnakeOptimizer.Native.dll"

    # As referências padrão do Add-Type no Windows PowerShell 5.1, mais as que os fontes pedem.
    $sma = [System.Management.Automation.PSObject].Assembly.Location
    $refArgs = @("/r:System.dll", "/r:System.Core.dll", "/r:`"$sma`"") + @($references | ForEach-Object { "/r:$_" })

    $output = & $csc /nologo /target:library /optimize+ /warn:0 "/out:$tmpOut" @refArgs @list
    if ($LASTEXITCODE -ne 0) { throw "O csc falhou:`n$($output -join "`n")" }

    Copy-Item -LiteralPath $tmpOut -Destination $out -Force

    $dllHash = (Get-FileHash -LiteralPath $out -Algorithm SHA256).Hash
    $core = [regex]::Replace($core, '\$script:SnakeOptimizerNativeSha256 = "[0-9A-F]*"', "`$script:SnakeOptimizerNativeSha256 = `"$dllHash`"")
    $core = [regex]::Replace($core, '\$script:SnakeOptimizerNativeSourceSha256 = "[0-9A-F]*"', "`$script:SnakeOptimizerNativeSourceSha256 = `"$sourceHash`"")
    [IO.File]::WriteAllText($corePath, $core, (New-Object Text.UTF8Encoding $true))

    Write-Output "DLL: $out"
    Write-Output "Fontes: $($units.Count) ($(@($units | ForEach-Object { $_.Where }) -join ', '))"
    Write-Output "SHA-256: $dllHash"
}
finally {
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}
