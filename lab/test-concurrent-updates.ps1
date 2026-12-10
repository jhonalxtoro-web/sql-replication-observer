[CmdletBinding()]
param(
    [string]$Server = 'tcp:127.0.0.1,1433',
    [ValidateRange(2, 5000)][int]$Transactions = 12,
    [ValidateRange(2, 48)][int]$Workers = 12,
    [ValidateRange(0, 120)][int]$ReplicationDelaySeconds = 0,
    [ValidateRange(15, 300)][int]$TimeoutSeconds = 90,
    [switch]$MultiArticle,
    [switch]$TrustServerCertificate
)
$ErrorActionPreference = 'Stop'
$builder = [System.Data.SqlClient.SqlConnectionStringBuilder]::new()
$builder['Data Source'] = $Server
$builder['Initial Catalog'] = 'ReplMonitor'
$builder['Integrated Security'] = $true
$builder['Encrypt'] = $true
$builder['TrustServerCertificate'] = $TrustServerCertificate.IsPresent
$builder['Connect Timeout'] = 10

function New-LabCommand {
    param($Connection, [string]$Sql, [hashtable]$Values = @{})
    $command = $Connection.CreateCommand()
    $command.CommandText = $Sql
    foreach ($key in $Values.Keys) {
        $null = $command.Parameters.AddWithValue("@$key", $Values[$key])
    }
    $command
}

function Invoke-LabScalar {
    param([string]$Sql, [hashtable]$Values = @{})
    $command = New-LabCommand $control $Sql $Values
    try { $command.ExecuteScalar() } finally { $command.Dispose() }
}

$control = [System.Data.SqlClient.SqlConnection]::new($builder.ConnectionString)
$workerSessions = [System.Collections.Generic.List[object]]::new()
$runId = [guid]::NewGuid()
$workerCount = [Math]::Min($Transactions, $Workers)
$agentStopped = $false
$job = $null
$collector = Join-Path (Split-Path -Parent $PSScriptRoot) 'collector\collect.ps1'
$jobActiveSql = 'SELECT COUNT(*) FROM msdb.dbo.sysjobactivity WHERE session_id=(SELECT MAX(session_id) FROM msdb.dbo.syssessions) AND job_id=@Job AND start_execution_date IS NOT NULL AND stop_execution_date IS NULL;'
try {
    $control.Open()
    $subscriberRows = "SELECT Id,Monto,N'Pedidos' AS Article FROM ReplTestSub.dbo.Pedidos"
    if ($MultiArticle) {
        $articleSql = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '10-add-load-articles.sql'))
        $command = New-LabCommand $control $articleSql
        try {
            $command.CommandTimeout = $TimeoutSeconds
            $null = $command.ExecuteNonQuery()
        } finally { $command.Dispose() }
        $control.ChangeDatabase('ReplMonitor')
        $wait = [Diagnostics.Stopwatch]::StartNew()
        while ((Invoke-LabScalar ("SELECT CASE WHEN OBJECT_ID(N'ReplTestSub.dbo.PagosLab',N'U') IS NOT NULL " +
            "AND OBJECT_ID(N'ReplTestSub.dbo.FacturasLab',N'U') IS NOT NULL THEN 1 ELSE 0 END;")) -ne 1) {
            if ($wait.Elapsed.TotalSeconds -ge $TimeoutSeconds) { throw 'El suscriptor no aplicó los artículos nuevos dentro del plazo.' }
            Start-Sleep -Seconds 1
        }
        $subscriberRows += " UNION ALL SELECT Id,Monto,N'PagosLab' FROM ReplTestSub.dbo.PagosLab" +
            " UNION ALL SELECT Id,Monto,N'FacturasLab' FROM ReplTestSub.dbo.FacturasLab"
        Write-Host 'Artículos listos en el suscriptor: Pedidos, PagosLab y FacturasLab.'
    }
    $null = Invoke-LabScalar @'
SET NOCOUNT ON;
IF OBJECT_ID(N'ReplTestPub.dbo.Pedidos', N'U') IS NULL
   OR OBJECT_ID(N'ReplTestSub.dbo.Pedidos', N'U') IS NULL
    THROW 50100, 'Se requiere el laboratorio de replicacion ReplTestPub -> ReplTestSub.', 1;
BEGIN TRANSACTION;
DECLARE @lock int;
EXEC @lock = sys.sp_getapplock @Resource=N'ReplMonitor.LabUpdateTransactions.Schema',
    @LockMode='Exclusive', @LockOwner='Transaction', @LockTimeout=5000;
IF @lock < 0
BEGIN
    ROLLBACK;
    THROW 50101, 'No se pudo preparar la tabla de resultados del laboratorio.', 1;
END
IF OBJECT_ID(N'monitor.LabUpdateTransactions', N'U') IS NULL
BEGIN
    CREATE TABLE monitor.LabUpdateTransactions (
        RunId uniqueidentifier NOT NULL,
        PedidoId int NOT NULL,
        StartedAtUtc datetime2(3) NULL,
        CommitObservedAtUtc datetime2(3) NULL,
        SubscriberObservedAtUtc datetime2(3) NULL,
        PreviousAmount decimal(10,2) NOT NULL,
        ExpectedAmount decimal(10,2) NOT NULL,
        SubscriberAmount decimal(10,2) NULL,
        ErrorNumber int NULL,
        CONSTRAINT PK_LabUpdateTransactions PRIMARY KEY (RunId, PedidoId)
    );
END
IF COL_LENGTH(N'monitor.LabUpdateTransactions',N'Article') IS NULL
    ALTER TABLE monitor.LabUpdateTransactions ADD Article sysname NOT NULL
        CONSTRAINT DF_LabUpdateTransactions_Article DEFAULT N'Pedidos';
COMMIT;
'@

    $seedSql = @'
SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRANSACTION;
DECLARE @seed TABLE (PedidoId int);
INSERT ReplTestPub.dbo.Pedidos (Cliente, Monto)
OUTPUT inserted.Id INTO @seed(PedidoId)
SELECT TOP (@Count) CONCAT(N'concurrencia ', CONVERT(char(36), @RunId)), 10.00
FROM sys.all_objects AS a CROSS JOIN sys.all_objects AS b;
INSERT monitor.LabUpdateTransactions (RunId, PedidoId, PreviousAmount, ExpectedAmount, Article)
SELECT @RunId, PedidoId, 10.00, 11.00,
       CASE WHEN @MultiArticle=1 THEN CHOOSE(CONVERT(int,(ROW_NUMBER() OVER (ORDER BY PedidoId)-1)%3)+1,
             N'Pedidos',N'PagosLab',N'FacturasLab') ELSE N'Pedidos' END
FROM @seed;
-- SEED_OTHER_ARTICLES
COMMIT;
SELECT PedidoId FROM @seed ORDER BY PedidoId;
'@
    if ($MultiArticle) {
        $seedSql = $seedSql.Replace('-- SEED_OTHER_ARTICLES', @'
INSERT ReplTestPub.dbo.PagosLab (Id,Monto)
SELECT PedidoId,PreviousAmount FROM monitor.LabUpdateTransactions WHERE RunId=@RunId AND Article=N'PagosLab';
INSERT ReplTestPub.dbo.FacturasLab (Id,Monto)
SELECT PedidoId,PreviousAmount FROM monitor.LabUpdateTransactions WHERE RunId=@RunId AND Article=N'FacturasLab';
'@)
    }
    $command = New-LabCommand $control $seedSql @{ Count = $Transactions; RunId = $runId; MultiArticle = $MultiArticle.IsPresent }
    try {
        $reader = $command.ExecuteReader()
        try { $ids = @(while ($reader.Read()) { $reader.GetInt32(0) }) } finally { $reader.Dispose() }
    } finally { $command.Dispose() }

    Write-Host "Corrida $runId | $Transactions transacciones UPDATE | $workerCount conexiones"
    $wait = [Diagnostics.Stopwatch]::StartNew()
    $seedVisibleSql = @"
SELECT COUNT(*) FROM monitor.LabUpdateTransactions AS t
JOIN ($subscriberRows) AS s ON s.Article=t.Article AND s.Id=t.PedidoId AND s.Monto=t.PreviousAmount
WHERE t.RunId=@RunId;
"@
    do {
        $seedVisible = Invoke-LabScalar $seedVisibleSql @{ RunId = $runId }
        if ($seedVisible -eq $Transactions) { break }
        if ($wait.Elapsed.TotalSeconds -ge $TimeoutSeconds) { throw 'Las filas de prueba no llegaron al suscriptor a tiempo.' }
        Start-Sleep -Milliseconds 250
    } while ($true)

    $null = Invoke-LabScalar 'UPDATE monitor.LabUpdateTransactions SET SubscriberAmount=PreviousAmount WHERE RunId=@RunId;' @{ RunId = $runId }
    $updateSql = @'
SET NOCOUNT ON;
SET XACT_ABORT ON;
DECLARE @Id int;
DECLARE pedidos CURSOR LOCAL FAST_FORWARD FOR
    SELECT PedidoId FROM (
        SELECT PedidoId, ROW_NUMBER() OVER (ORDER BY PedidoId) AS rn
        FROM monitor.LabUpdateTransactions WHERE RunId=@RunId
    ) AS ids WHERE (rn - 1) % @Workers=@Worker;
WAITFOR TIME @StartAt;
OPEN pedidos;
FETCH NEXT FROM pedidos INTO @Id;
WHILE @@FETCH_STATUS=0
BEGIN
BEGIN TRY
    DECLARE @started datetime2(3)=SYSUTCDATETIME();
    UPDATE monitor.LabUpdateTransactions SET StartedAtUtc=@started WHERE RunId=@RunId AND PedidoId=@Id;
    BEGIN TRANSACTION;
    -- UPDATE_ARTICLE
    IF @@ROWCOUNT <> 1 THROW 50102, 'No se actualizo la fila esperada.', 1;
    WAITFOR DELAY '00:00:00.075';
    COMMIT;
    UPDATE monitor.LabUpdateTransactions SET CommitObservedAtUtc=SYSUTCDATETIME() WHERE RunId=@RunId AND PedidoId=@Id;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK;
    UPDATE monitor.LabUpdateTransactions SET ErrorNumber=ERROR_NUMBER() WHERE RunId=@RunId AND PedidoId=@Id;
END CATCH;
    FETCH NEXT FROM pedidos INTO @Id;
END
CLOSE pedidos;
DEALLOCATE pedidos;
'@
    $updateStatement = 'UPDATE ReplTestPub.dbo.Pedidos SET Monto=11.00 WHERE Id=@Id AND Monto=10.00;'
    if ($MultiArticle) {
        $updateStatement = @'
    DECLARE @article sysname;
    SELECT @article=Article FROM monitor.LabUpdateTransactions WHERE RunId=@RunId AND PedidoId=@Id;
    IF @article=N'PagosLab'
        UPDATE ReplTestPub.dbo.PagosLab SET Monto=11.00 WHERE Id=@Id AND Monto=10.00;
    ELSE IF @article=N'FacturasLab'
        UPDATE ReplTestPub.dbo.FacturasLab SET Monto=11.00 WHERE Id=@Id AND Monto=10.00;
    ELSE
        UPDATE ReplTestPub.dbo.Pedidos SET Monto=11.00 WHERE Id=@Id AND Monto=10.00;
'@
    }
    $updateSql = $updateSql.Replace('-- UPDATE_ARTICLE', $updateStatement)
    if ($ids.Count -ne $Transactions) { throw 'No se generaron todas las filas de la corrida.' }
    for ($workerIndex = 0; $workerIndex -lt $workerCount; $workerIndex++) {
        $connection = [System.Data.SqlClient.SqlConnection]::new($builder.ConnectionString)
        $worker = @{ Connection = $connection; Command = $null; Task = $null; Index = $workerIndex }
        $workerSessions.Add($worker)
        $connection.Open()
    }
    if ($ReplicationDelaySeconds) {
        $job = Invoke-LabScalar "
SELECT CASE WHEN COUNT(*)=1 THEN CONVERT(uniqueidentifier,MAX(CONVERT(char(36),j.job_id))) END
FROM distribution.dbo.MSdistribution_agents AS a
JOIN msdb.dbo.sysjobs AS j ON j.job_id=CONVERT(uniqueidentifier,a.job_id)
WHERE a.publisher_db=N'ReplTestPub' AND a.publication=N'ReplTestPub_Pub'
  AND a.subscriber_db=N'ReplTestSub' AND a.subscription_type=0 AND a.local_job=1;"
        if ($job -isnot [guid] -or (Invoke-LabScalar $jobActiveSql @{ Job = $job }) -ne 1) {
            throw 'Se necesita exactamente un agente push activo para el laboratorio.'
        }
        $null = Invoke-LabScalar 'EXEC msdb.dbo.sp_stop_job @job_id=@Job;' @{ Job = $job }
        $agentStopped = $true
        $stopTimer = [Diagnostics.Stopwatch]::StartNew()
        while ((Invoke-LabScalar $jobActiveSql @{ Job = $job }) -ne 0) {
            if ($stopTimer.Elapsed.TotalSeconds -ge 30) { throw 'El agente no se detuvo dentro del plazo.' }
            Start-Sleep -Milliseconds 250
        }
    }

    $start = [string](Invoke-LabScalar 'SELECT CONVERT(char(8), DATEADD(second, 3, SYSDATETIME()), 108);')
    foreach ($worker in $workerSessions) {
        $worker.Command = New-LabCommand $worker.Connection $updateSql @{ StartAt = $start; RunId = $runId; Worker = $worker.Index; Workers = $workerCount }
        $worker.Command.CommandTimeout = $TimeoutSeconds
        $worker.Task = $worker.Command.ExecuteNonQueryAsync()
    }

    if ($agentStopped) {
        foreach ($worker in $workerSessions) { $null = $worker.Task.GetAwaiter().GetResult() }
        Write-Host "Carga confirmada. Reteniendo la entrega durante $ReplicationDelaySeconds s."
        & $collector -Server $Server -Publication ReplTestPub_Pub -TrustServerCertificate:$TrustServerCertificate | Out-Host
        Start-Sleep -Seconds $ReplicationDelaySeconds
        $null = Invoke-LabScalar 'EXEC msdb.dbo.sp_start_job @job_id=@Job;' @{ Job = $job }
        $agentStopped = $false
        Write-Host 'Agente reanudado. Midiendo la llegada al suscriptor.'
    }

    $wait.Restart()
    $observeSql = @"
SET NOCOUNT ON;
UPDATE t SET SubscriberObservedAtUtc=SYSUTCDATETIME(), SubscriberAmount=s.Monto
FROM monitor.LabUpdateTransactions AS t
JOIN ($subscriberRows) AS s ON s.Article=t.Article AND s.Id=t.PedidoId AND s.Monto=t.ExpectedAmount
WHERE t.RunId=@RunId AND t.CommitObservedAtUtc IS NOT NULL AND t.SubscriberObservedAtUtc IS NULL;
SELECT COUNT(*) FROM monitor.LabUpdateTransactions
WHERE RunId=@RunId AND SubscriberObservedAtUtc IS NOT NULL;
"@
    do {
        $observed = Invoke-LabScalar $observeSql @{ RunId = $runId }
        if ($observed -eq $Transactions) { break }
        Start-Sleep -Milliseconds 250
    } while ($wait.Elapsed.TotalSeconds -lt $TimeoutSeconds)
    foreach ($worker in $workerSessions) {
        $null = $worker.Task.GetAwaiter().GetResult()
    }

    $resultsSql = @"
SELECT t.Article, t.PedidoId, t.CommitObservedAtUtc, t.SubscriberObservedAtUtc,
       DATEDIFF(millisecond,t.CommitObservedAtUtc,t.SubscriberObservedAtUtc) AS LatenciaObservadaMs,
       t.ExpectedAmount AS MontoEsperado, s.Monto AS MontoSuscriptor,
       t.ExpectedAmount-s.Monto AS Diferencia
FROM monitor.LabUpdateTransactions AS t
LEFT JOIN ($subscriberRows) AS s ON s.Article=t.Article AND s.Id=t.PedidoId
WHERE t.RunId=@RunId ORDER BY t.PedidoId;
"@
    $command = New-LabCommand $control $resultsSql @{ RunId = $runId }
    try {
        $results = [System.Data.DataTable]::new()
        $reader = $command.ExecuteReader()
        try { $results.Load($reader) } finally { $reader.Dispose() }
        if ($Transactions -le 20) { $results.Rows }
        $latencies = @($results.Rows | Where-Object { $_.LatenciaObservadaMs -isnot [DBNull] } |
            ForEach-Object { [int]$_.LatenciaObservadaMs } | Sort-Object)
        [pscustomobject]@{
            Corrida = $runId
            Conexiones = $workerCount
            Transacciones = $Transactions
            Replicadas = $latencies.Count
            P95Ms = if ($latencies.Count) { $latencies[[int][Math]::Ceiling($latencies.Count * 0.95) - 1] }
            MaxMs = if ($latencies.Count) { $latencies[-1] }
            Diferencias = @($results.Rows | Where-Object { $_.Diferencia -is [DBNull] -or $_.Diferencia -ne 0 }).Count
        }
        if ($MultiArticle) {
            foreach ($group in ($results.Rows | Group-Object Article)) {
                $times = @($group.Group | Where-Object { $_.LatenciaObservadaMs -isnot [DBNull] } |
                    ForEach-Object { [int]$_.LatenciaObservadaMs } | Sort-Object)
                [pscustomobject]@{
                    Tabla = 'ReplTestPub.dbo.' + $group.Name
                    Transacciones = $group.Count
                    Replicadas = $times.Count
                    P95Ms = if ($times.Count) { $times[[int][Math]::Ceiling($times.Count * 0.95) - 1] }
                    Diferencias = @($group.Group | Where-Object { $_.Diferencia -is [DBNull] -or $_.Diferencia -ne 0 }).Count
                }
            }
        }
    } finally { $command.Dispose() }

    if ($observed -ne $Transactions) {
        throw "Solo se vieron $observed de $Transactions transacciones en el suscriptor antes del plazo. Corrida: $runId."
    }
    if ($ReplicationDelaySeconds) {
        & $collector -Server $Server -Publication ReplTestPub_Pub -TrustServerCertificate:$TrustServerCertificate | Out-Host
    }
} finally {
    if ($agentStopped) {
        try {
            if ((Invoke-LabScalar $jobActiveSql @{ Job = $job }) -eq 0) {
                $null = Invoke-LabScalar 'EXEC msdb.dbo.sp_start_job @job_id=@Job;' @{ Job = $job }
            }
        } catch { Write-Warning "No se pudo reanudar el job $job. Inicielo en SQL Server Agent." }
    }
    foreach ($worker in $workerSessions) {
        if ($worker.Command) { $worker.Command.Dispose() }
        $worker.Connection.Dispose()
    }
    $control.Dispose()
}
