[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Server,
    [Parameter(Mandatory)][string]$Proxy,
    [Parameter(Mandatory)][string]$Owner,
    [ValidateRange(1, 60)][int]$IntervalMinutes = 5,
    [switch]$TrustServerCertificate,
    [switch]$StartNow
)

$ErrorActionPreference = 'Stop'
$collector = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\collector\collect.ps1')).ProviderPath
$powershell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
foreach ($argument in @($powershell, $collector, $Server)) {
    if ($argument -match '["%!&|<>\x00-\x1f]' -or $argument.Contains('$(')) {
        throw 'El servidor o la ruta contienen caracteres incompatibles con el paso CmdExec.'
    }
}

$step = '"{0}" -NoLogo -NoProfile -NonInteractive -File "{1}" -Server "{2}" -FailOnBacklogError' -f $powershell, $collector, $Server
if ($TrustServerCertificate) { $step += ' -TrustServerCertificate' }

$builder = [System.Data.SqlClient.SqlConnectionStringBuilder]::new()
$builder['Data Source'] = $Server
$builder['Initial Catalog'] = 'msdb'
$builder['Integrated Security'] = $true
$builder['Encrypt'] = $true
$builder['TrustServerCertificate'] = $TrustServerCertificate.IsPresent

$connection = [System.Data.SqlClient.SqlConnection]::new($builder.ConnectionString)
try {
    $connection.Open()
    $command = $connection.CreateCommand()
    try {
        $command.CommandText = @'
SET NOCOUNT ON;
SET XACT_ABORT ON;
DECLARE @job sysname = N'ReplMonitor - PowerShell collector';
DECLARE @description nvarchar(512) = N'ReplMonitor collector installed by scripts/install-collector-job.ps1';
DECLARE @id uniqueidentifier;

IF SUSER_ID(@Owner) IS NULL OR ISNULL(IS_SRVROLEMEMBER(N'sysadmin', @Owner), 1) <> 0
    THROW 50010, 'El propietario debe ser un login existente sin sysadmin.', 1;
IF NOT EXISTS (
    SELECT 1 FROM dbo.sysproxies AS p
    JOIN dbo.sysproxysubsystem AS s ON s.proxy_id = p.proxy_id
    WHERE p.name = @Proxy AND p.enabled = 1 AND s.subsystem_id = 3
)
    THROW 50011, 'El proxy debe estar habilitado para CmdExec.', 1;

BEGIN TRANSACTION;
SELECT @id = job_id FROM dbo.sysjobs WITH (UPDLOCK, HOLDLOCK) WHERE name = @job;
IF @id IS NULL
BEGIN
    EXEC dbo.sp_add_job @job_name=@job, @description=@description, @owner_login_name=@Owner, @job_id=@id OUTPUT;
    EXEC dbo.sp_add_jobstep @job_id=@id, @step_name=N'Run collector', @subsystem=N'CmdExec',
        @command=@Step, @proxy_name=@Proxy, @flags=4, @retry_attempts=0;
    EXEC dbo.sp_add_jobschedule @job_id=@id, @name=N'ReplMonitor collector interval',
        @freq_type=4, @freq_interval=1, @freq_subday_type=4, @freq_subday_interval=@Minutes;
    EXEC dbo.sp_add_jobserver @job_id=@id;
END
ELSE
BEGIN
    IF NOT EXISTS (SELECT 1 FROM dbo.sysjobs WHERE job_id=@id AND description=@description)
        THROW 50012, 'Ya existe un job con ese nombre que no pertenece a este instalador.', 1;
    DECLARE @scheduleId int;
    SELECT @scheduleId = s.schedule_id FROM dbo.sysjobschedules AS js
    JOIN dbo.sysschedules AS s ON s.schedule_id=js.schedule_id
    WHERE js.job_id=@id AND s.name=N'ReplMonitor collector interval';
    IF @scheduleId IS NULL OR EXISTS (SELECT 1 FROM dbo.sysjobschedules WHERE schedule_id=@scheduleId AND job_id<>@id)
        THROW 50013, 'El horario del colector falta o esta compartido con otro job.', 1;
    EXEC dbo.sp_update_job @job_id=@id, @owner_login_name=@Owner, @enabled=1;
    EXEC dbo.sp_update_jobstep @job_id=@id, @step_id=1, @command=@Step, @proxy_name=@Proxy;
    EXEC dbo.sp_update_schedule @schedule_id=@scheduleId, @enabled=1, @freq_subday_interval=@Minutes;
END
COMMIT TRANSACTION;

IF @StartNow = 1
    EXEC dbo.sp_start_job @job_id=@id;
'@
        $null = $command.Parameters.AddWithValue('@Owner', $Owner)
        $null = $command.Parameters.AddWithValue('@Proxy', $Proxy)
        $null = $command.Parameters.AddWithValue('@Step', $step)
        $null = $command.Parameters.AddWithValue('@Minutes', $IntervalMinutes)
        $null = $command.Parameters.AddWithValue('@StartNow', $StartNow.IsPresent)
        $null = $command.ExecuteNonQuery()
        Write-Output "Job ReplMonitor instalado. Intervalo: $IntervalMinutes minutos."
    } finally { $command.Dispose() }
} finally { $connection.Dispose() }
