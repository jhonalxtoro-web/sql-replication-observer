<#
.SYNOPSIS
  Instala SQL Replication Observer. Ejecutar en el servidor Distribuidor como sysadmin.
.EXAMPLE
  .\install.ps1 -Check     # solo valida, no cambia nada
  .\install.ps1
#>
[CmdletBinding()]
param(
    [string]$Config = (Join-Path $PSScriptRoot 'install.config.psd1'),
    [switch]$Check
)
$ErrorActionPreference = 'Stop'

if (-not (Get-Command sqlcmd -ErrorAction SilentlyContinue)) { throw 'sqlcmd no esta en el PATH.' }
if (-not (Test-Path -LiteralPath $Config)) { throw "No existe $Config. Copie config.example.psd1 como install.config.psd1." }
$c = Import-PowerShellDataFile -LiteralPath $Config
foreach ($key in 'Distributor', 'DistributionDb', 'CollectorWindowsAccount', 'JobProxy', 'IntervalMinutes', 'Publications') {
    if (-not $c[$key]) { throw "Falta '$key' en la configuracion." }
}
# Los valores se insertan en T-SQL: se rechazan caracteres que rompan el literal o el identificador
$texts = @($c.DistributionDb, $c.CollectorWindowsAccount, $c.JobProxy)
foreach ($p in $c.Publications) { $texts += $p.Database, $p.Publication }
foreach ($t in $texts) {
    if (-not $t -or $t -match '[''\[\]";]' -or $t.Contains('$(')) { throw "Valor no permitido en la configuracion: '$t'" }
}

function Invoke-SqlFile([string]$Server, [string]$Folder, [string]$File, [hashtable]$Vars) {
    Write-Host "-> $File en $Server" -ForegroundColor Cyan
    Push-Location (Join-Path $PSScriptRoot $Folder)
    try {
        foreach ($k in $Vars.Keys) { Set-Item "Env:$k" $Vars[$k] }
        & sqlcmd -S $Server -E -b -i $File
        if ($LASTEXITCODE -ne 0) { throw "Fallo $File (codigo $LASTEXITCODE)." }
    } finally {
        foreach ($k in $Vars.Keys) { Remove-Item "Env:$k" -ErrorAction SilentlyContinue }
        Pop-Location
    }
}

function Test-Sql([string]$Server, [string]$Label, [string]$Condition) {
    $out = & sqlcmd -S $Server -E -h -1 -W -b -Q "SET NOCOUNT ON; SELECT CASE WHEN $Condition THEN 'OK' ELSE 'FALLO' END"
    $ok = $LASTEXITCODE -eq 0 -and ($out -join '').Trim() -eq 'OK'
    Write-Host ('{0,-6} {1}' -f $(if ($ok) { 'OK' } else { 'FALLO' }), $Label)
    if (-not $ok) { $script:failed++ }
}

$script:failed = 0
$d = $c.Distributor
Test-Sql $d 'Sesion con rol sysadmin' "IS_SRVROLEMEMBER('sysadmin') = 1"
Test-Sql $d 'Base de distribucion' "EXISTS (SELECT 1 FROM sys.databases WHERE name = N'$($c.DistributionDb)' AND is_distributor = 1)"
Test-Sql $d 'Autenticacion mixta (usuario de Grafana)' "SERVERPROPERTY('IsIntegratedSecurityOnly') = 0"
Test-Sql $d 'Proxy CmdExec habilitado' "EXISTS (SELECT 1 FROM msdb.dbo.sysproxies p JOIN msdb.dbo.sysproxysubsystem s ON s.proxy_id = p.proxy_id WHERE p.name = N'$($c.JobProxy)' AND p.enabled = 1 AND s.subsystem_id = 3)"
Test-Sql $d 'La cuenta del colector no es sysadmin' "ISNULL(IS_SRVROLEMEMBER('sysadmin', N'$($c.CollectorWindowsAccount)'), 0) = 0"
foreach ($p in $c.Publications) {
    Test-Sql $p.Publisher "Publicacion $($p.Publication)" "OBJECT_ID(N'[$($p.Database)].dbo.syspublications') IS NOT NULL"
}
if ($script:failed) { throw "Hay $($script:failed) comprobaciones fallidas. No se cambio nada." }
if ($Check) { Write-Host 'Comprobaciones correctas.' -ForegroundColor Green; return }

function Read-Secret([string]$Prompt) {
    $plain = [System.Net.NetworkCredential]::new('', (Read-Host $Prompt -AsSecureString)).Password
    if (-not $plain -or $plain -match "['$]") { throw "Contrasena vacia o con caracteres no admitidos (' o $)." }
    $plain
}

$common = @{ CollectorWindowsAccount = $c.CollectorWindowsAccount; JobProxy = $c.JobProxy; DistributionDb = $c.DistributionDb }
Invoke-SqlFile $d 'database' 'deploy-all.sql' @{
    CollectorPassword = Read-Secret 'Contrasena para el login SQL_RepCollector'
    GrafanaPassword   = Read-Secret 'Contrasena para el login Grafana_ReadOnly'
    DistributionDb    = $c.DistributionDb
}
Invoke-SqlFile $d 'database' '05-windows-collector.sql' $common
foreach ($p in $c.Publications) {
    Invoke-SqlFile $p.Publisher 'database' '06-grant-publication-access.sql' @{
        CollectorWindowsAccount = $c.CollectorWindowsAccount; PublisherDb = $p.Database; Publication = $p.Publication
    }
}
Invoke-SqlFile $d 'database' '07-purge-job.sql' $common
& (Join-Path $PSScriptRoot 'scripts\install-collector-job.ps1') -Server $d -Proxy $c.JobProxy `
    -Owner $c.CollectorWindowsAccount -IntervalMinutes $c.IntervalMinutes `
    -TrustServerCertificate:([bool]$c.TrustServerCertificate) -StartNow
Write-Host 'Instalacion terminada. Siga con Grafana (docs/instalacion.md).' -ForegroundColor Green
