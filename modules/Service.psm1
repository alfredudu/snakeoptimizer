# ---------------------------------------------------------------------------
# Serviço central da Snake Tech (https://otimizar.snaketech.com.br)
# ---------------------------------------------------------------------------
# O que precisa de chave fica no servidor, nunca no PC nem no GitHub:
#   - disco: o formato de um disco pelo modelo (tabela, cache e, para o que não conhece, uma pesquisa com o Claude);
#   - email: o relatório vai para o destinatário fixo do servidor (o PC não escolhe para quem);
#   - cofre: o .txt da chave do BitLocker vai para o cofre (Nextcloud) cujo link só o servidor conhece.
# O PC manda só o necessário (o modelo do disco, o relatório, o arquivo da chave). Sem internet ou com o serviço fora do
# ar, cada função cai no que existe no próprio PC (tabela local, SMTP e cofre configurados na Área técnica).

$script:SnakeOptimizerServiceUrl = "https://otimizar.snaketech.com.br/api.php"


function Get-SnakeOptimizerServiceUrl {
    # SNAKEOPTIMIZER_SERVICO troca o endereço (testes); "off" desliga o serviço neste PC.
    $custom = [string]$env:SNAKEOPTIMIZER_SERVICO
    if ($custom -eq "off") { return "" }
    if ($custom -match '^https://') { return $custom }
    return $script:SnakeOptimizerServiceUrl
}


function Invoke-SnakeOptimizerService {
    <#
    Chama uma ação do serviço central com um JSON. Devolve Ok, Data (a resposta já lida) e Problem (em português);
    nunca lança erro. Ok = $false com Problem quando o serviço respondeu que não pôde (ex.: "ainda não configurado").
    #>
    param (
        [Parameter(Mandatory)][ValidateSet("disco", "email", "cofre")][string]$Action,
        [Parameter(Mandatory)][hashtable]$Body,
        [int]$TimeoutSec = 30
    )

    $url = Get-SnakeOptimizerServiceUrl
    if (-not $url) { return [PSCustomObject]@{ Ok = $false; Data = $null; Problem = "o serviço central está desligado neste PC" } }

    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $bytes = [Text.Encoding]::UTF8.GetBytes(($Body | ConvertTo-Json -Compress -Depth 5))

        $request = [System.Net.HttpWebRequest]::Create("$url`?acao=$Action")
        $request.Method = "POST"
        $request.Timeout = $TimeoutSec * 1000
        $request.ReadWriteTimeout = $TimeoutSec * 1000
        $request.ContentType = "application/json; charset=utf-8"
        $request.UserAgent = "SnakeOptimizer/$script:SnakeOptimizerBuild"
        $request.ContentLength = $bytes.Length
        $stream = $request.GetRequestStream()
        try { $stream.Write($bytes, 0, $bytes.Length) } finally { $stream.Dispose() }

        $response = $null
        try { $response = $request.GetResponse() }
        catch [System.Net.WebException] {
            # 400/413/429: o corpo traz o motivo em JSON.
            if ($null -eq $_.Exception.Response) { throw }
            $response = $_.Exception.Response
        }

        try {
            $reader = New-Object System.IO.StreamReader($response.GetResponseStream(), [Text.Encoding]::UTF8)
            $text = $reader.ReadToEnd()
            $reader.Dispose()
        }
        finally { $response.Dispose() }

        $data = $text | ConvertFrom-Json
        $ok = [bool](Get-SnakeOptimizerJsonValue -Object $data -Name "ok" -Default $false)
        $problem = $(if ($ok) { "" } else { [string](Get-SnakeOptimizerJsonValue -Object $data -Name "erro" -Default "o serviço respondeu sem detalhes") })
        return [PSCustomObject]@{ Ok = $ok; Data = $data; Problem = $problem }
    }
    catch {
        $message = $_.Exception.Message
        if ($_.Exception.InnerException -and $_.Exception.InnerException.Message) { $message = $_.Exception.InnerException.Message }
        return [PSCustomObject]@{ Ok = $false; Data = $null; Problem = "sem conexão com o serviço central ($message)" }
    }
}


Export-ModuleMember -Function *
