<#
.SYNOPSIS
  Quita los jobs. Con -DropData borra tambien la base ReplMonitor y su historial.
#>
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
param(
    [Parameter(Mandatory)][string]$Server,
    [switch]$DropData
)
$ErrorActionPreference = 'Stop'
if ($PSCmdlet.ShouldProcess($Server, "Desinstalar (borrar datos: $DropData)")) {
    $env:DropData = if ($DropData) { 'YES' } else { 'NO' }
    try {
        & sqlcmd -S $Server -E -b -i (Join-Path $PSScriptRoot 'database\uninstall.sql')
        if ($LASTEXITCODE -ne 0) { throw 'Fallo la desinstalacion.' }
    } finally { Remove-Item Env:DropData -ErrorAction SilentlyContinue }
}
