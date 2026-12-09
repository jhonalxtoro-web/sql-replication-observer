<#
.SYNOPSIS
  Ejecuta el laboratorio y el despliegue del observador paso a paso con sqlcmd.
  Estado: ESCRITO, NO EJECUTADO. Solo laboratorio.

.DESCRIPTION
  Detiene la secuencia ante el primer error. Pide las contraseñas de forma segura (no se muestran)
  y las entrega a sqlcmd como variables de entorno del proceso; se eliminan al terminar.
  Requisitos: sqlcmd en el PATH, instancia con SQL Server Agent en ejecución, ejecutar como sysadmin.

.PARAMETER Server          Instancia, p. ej. ".\MIINSTANCIA" o "localhost".
.PARAMETER AgentLogin      Cuenta de Windows para los agentes de replicación (EQUIPO\usuario).
.PARAMETER Stage           Lab      = 00 validar, 01 distribuidor, 02 publicación, 03 suscripción, 04 validar réplica
                           Observer = preflight, deploy-all, test-permissions, primera recolección
                           All      = Lab + Observer
                           Backlog  = 05 (detiene el agente y genera cola)   Drain = 06 (reanuda y vacía)
.PARAMETER DistributionDb  Nombre de la base de distribución (por defecto: distribution).
.PARAMETER Rows            Filas para Stage Backlog (por defecto 5000).

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\run-lab.ps1 -Server ".\MIINSTANCIA" -AgentLogin "EQUIPO\usuario" -Stage Lab
#>
param(
    [Parameter(Mandatory)][string]$Server,
    [Parameter(Mandatory)][string]$AgentLogin,
    [ValidateSet('Lab', 'Observer', 'All', 'Backlog', 'Drain')][string]$Stage = 'Lab',
    [string]$DistributionDb = 'distribution',
    [int]$Rows = 5000
)

$ErrorActionPreference = 'Stop'
$labDir  = $PSScriptRoot
$repoDir = Split-Path -Parent $PSScriptRoot

function Read-Secret([string]$Prompt) {
    $s = Read-Host -Prompt $Prompt -AsSecureString
    $p = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)
    try { $plain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($p) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($p) }
    if ($plain -match "'") { throw "La contraseña no puede contener comillas simples (')." }
    if ([string]::IsNullOrEmpty($plain)) { throw "La contraseña no puede estar vacía." }
    return $plain
}

function Invoke-Sql([string]$Label, [string]$Dir, [string]$File, [switch]$NoBatchExit) {
    Write-Host "`n=== $Label ===" -ForegroundColor Cyan
    $sqlArgs = @('-S', $Server, '-E', '-i', $File)
    if (-not $NoBatchExit) { $sqlArgs += '-b' }   # -b: salir con error al primer fallo
    Push-Location $Dir
    try {
        & sqlcmd @sqlArgs
        if ($LASTEXITCODE -ne 0) { throw "FALLÓ: $Label (código $LASTEXITCODE). Corrija y vuelva a ejecutar; los scripts son idempotentes." }
    } finally { Pop-Location }
}

function Confirm-Continue([string]$Question) {
    $r = Read-Host "$Question (S/N)"
    if ($r -notmatch '^[sS]') { throw "Detenido por el usuario." }
}

function Get-Scalar([string]$Query) {
    $out = & sqlcmd -S $Server -E -h -1 -W -b -Q "SET NOCOUNT ON; $Query"
    if ($LASTEXITCODE -ne 0) { throw "No se pudo consultar la instancia ($Server)." }
    return ($out | Where-Object { $_ -and $_.Trim() } | Select-Object -First 1).Trim()
}

try {
    if (-not (Get-Command sqlcmd -ErrorAction SilentlyContinue)) { throw "sqlcmd no está en el PATH. Instale SSMS o las utilidades de línea de comandos." }

    $env:DistributionDb = $DistributionDb
    $env:AgentLogin     = $AgentLogin

    if ($Stage -in 'Lab', 'All') {
        $env:AgentPassword = Read-Secret "Contraseña de $AgentLogin (agentes de replicación)"

        Invoke-Sql "00 Prerrequisitos" $labDir "00-prereq-check.sql" -NoBatchExit
        Confirm-Continue "¿La tabla no muestra FAIL y desea continuar?"
        Invoke-Sql "01 Distribuidor local"      $labDir "01-configure-distribution.sql"
        Invoke-Sql "02 Publicación de prueba"   $labDir "02-create-test-publication.sql"
        Invoke-Sql "03 Suscripción de prueba"   $labDir "03-create-test-subscription.sql"
        Write-Host "`nEsperando 90 s a que el snapshot se genere y se aplique..." -ForegroundColor Yellow
        Start-Sleep -Seconds 90
        Invoke-Sql "04 Validación de la réplica" $labDir "04-validate-replication.sql" -NoBatchExit
        Write-Host "`nRevise los PASS/WARN de la validación. Si hay WARN por latencia, repita 04 en 30 s." -ForegroundColor Yellow
    }

    if ($Stage -in 'Observer', 'All') {
        $env:CollectorPassword = Read-Secret "Contraseña NUEVA para el login SQL_RepCollector"
        $env:GrafanaPassword   = Read-Secret "Contraseña NUEVA para el login Grafana_ReadOnly"

        Invoke-Sql "Preflight de columnas (revise que coincidan con lo esperado)" (Join-Path $repoDir 'scripts') "preflight-resultsets.sql" -NoBatchExit
        Confirm-Continue "¿Las columnas coinciden (5 / 30 / 2) o el script no pudo determinarlas y las revisó a mano?"
        Invoke-Sql "Despliegue del observador (deploy-all)" (Join-Path $repoDir 'database') "deploy-all.sql"

        # Valores del laboratorio para la prueba de permisos (riesgo R-1)
        $srvName = Get-Scalar "SELECT CONVERT(sysname, SERVERPROPERTY('ServerName'))"
        $env:Publisher    = $srvName
        $env:Subscriber   = $srvName
        $env:PublisherDb  = 'ReplTestPub'
        $env:Publication  = 'ReplTestPub_Pub'
        $env:SubscriberDb = 'ReplTestSub'
        Invoke-Sql "Prueba de permisos (R-1)" (Join-Path $repoDir 'scripts') "test-permissions.sql" -NoBatchExit

        Write-Host "`n=== Primera recolección manual ===" -ForegroundColor Cyan
        & sqlcmd -S $Server -E -d ReplMonitor -b -W -Q "EXEC monitor.usp_collect_all; SELECT TOP 10 EventId, EventTimeUtc, Component, Status, ErrorNumber, ErrorMessage FROM monitor.Events ORDER BY EventId DESC;"
        if ($LASTEXITCODE -ne 0) { throw "La recolección manual falló. Revise monitor.Events y el mensaje anterior." }
    }

    if ($Stage -eq 'Backlog') {
        $env:Rows = [string]$Rows
        Invoke-Sql "05 Crear backlog ($Rows filas)" $labDir "05-backlog-start.sql"
    }
    if ($Stage -eq 'Drain') {
        Invoke-Sql "06 Vaciar backlog" $labDir "06-backlog-drain.sql"
    }

    Write-Host "`nListo: etapa '$Stage' completada." -ForegroundColor Green
}
finally {
    foreach ($v in 'AgentPassword', 'CollectorPassword', 'GrafanaPassword', 'AgentLogin', 'DistributionDb',
                   'Publisher', 'Subscriber', 'PublisherDb', 'Publication', 'SubscriberDb', 'Rows') {
        Remove-Item "Env:$v" -ErrorAction SilentlyContinue
    }
}
