# Requires Windows PowerShell 5.1 or PowerShell with System.Data.SqlClient.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Server,
    [pscredential]$Credential,
    [string]$Publication,
    [switch]$FailOnBacklogError,
    [switch]$TrustServerCertificate
)

$ErrorActionPreference = 'Stop'
$builder = [System.Data.SqlClient.SqlConnectionStringBuilder]::new()
$builder['Data Source'] = $Server
$builder['Initial Catalog'] = 'ReplMonitor'
$builder['Encrypt'] = $true
$builder['TrustServerCertificate'] = $TrustServerCertificate.IsPresent
$builder['Integrated Security'] = $null -eq $Credential
$connection = [System.Data.SqlClient.SqlConnection]::new($builder.ConnectionString)
if ($Credential) {
    $password = $Credential.Password.Copy()
    $password.MakeReadOnly()
    $connection.Credential = [System.Data.SqlClient.SqlCredential]::new($Credential.UserName, $password)
}

function Invoke-CollectorSql {
    param([string]$Sql, [hashtable]$Values = @{}, [switch]$Read, $Transaction)
    $command = $connection.CreateCommand()
    try {
        $command.CommandText = $Sql
        if ($Transaction) { $command.Transaction = $Transaction }
        foreach ($key in $Values.Keys) {
            $value = $Values[$key]
            if ($null -eq $value -or $value -is [DBNull]) {
                $value = [DBNull]::Value
            }
            $null = $command.Parameters.AddWithValue("@$key", $value)
        }
        if ($Read) {
            $reader = $command.ExecuteReader()
            try {
                while ($reader.Read()) {
                    $row = @{}
                    for ($column = 0; $column -lt $reader.FieldCount; $column++) {
                        $row[$reader.GetName($column)] = $reader.GetValue($column)
                    }
                    $row
                }
            } finally { $reader.Dispose() }
        } else {
            $null = $command.ExecuteNonQuery()
        }
    } finally { $command.Dispose() }
}

$eventSql = @'
EXEC monitor.usp_log_event @Component=N'collect_subscriptions', @Status=@Status,
    @DurationMs=@Duration, @Parameters=@Detail, @ErrorNumber=@Number, @ErrorMessage=@Message;
'@

$started = [System.Diagnostics.Stopwatch]::StartNew()
$collectedAt = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss', [cultureinfo]::InvariantCulture)
$detail = if ($Publication) { "@Publication=$Publication" } else { '@Publication=<todas>' }
$transaction = $null
try {
    $connection.Open()
    $distributor = @(Invoke-CollectorSql -Read -Sql @'
SELECT name FROM sys.databases WHERE is_distributor = 1 AND name = COALESCE(
    (SELECT ConfigValue FROM monitor.Config WHERE ConfigKey = N'DistributionDb'),
    (SELECT CASE WHEN COUNT(*) = 1 THEN MAX(name) END FROM sys.databases WHERE is_distributor = 1));
'@)
    if ($distributor.Count -ne 1) { throw 'No se pudo determinar la base de distribucion.' }
    $distribution = '[' + $distributor[0].name.Replace(']', ']]') + ']'
    $publishers = @(Invoke-CollectorSql -Read -Sql "EXEC $distribution.dbo.sp_replmonitorhelppublisher;")
    $subscriptions = @(
        foreach ($publisher in $publishers) {
            $rows = Invoke-CollectorSql -Read -Sql "EXEC $distribution.dbo.sp_replmonitorhelpsubscription @publisher=@Publisher, @publication_type=0;" -Values @{
                Publisher = $publisher.publisher
            }
            foreach ($row in $rows) {
                if ($Publication -and $row.publication -ne $Publication) { continue }
                $row['PublisherName'] = $publisher.publisher
                $row
            }
        }
    )
    if ($Publication -and $subscriptions.Count -eq 0) {
        throw "La publicacion '$Publication' no tiene suscripciones transaccionales visibles."
    }

    $samples = @(
        foreach ($row in $subscriptions) {
            $identity = @{
                At = $collectedAt
                Publisher = $row.PublisherName
                PublisherDb = $row.publisher_db
                Publication = $row.publication
                Subscriber = $row.subscriber
                SubscriberDb = $row.subscriber_db
            }
            $backlog = $null
            $failure = $null
            if ($row.subtype -in 0, 1) {
                try {
                    $backlog = @(Invoke-CollectorSql -Read -Sql @"
EXEC $distribution.dbo.sp_replmonitorsubscriptionpendingcmds
    @publisher=@Publisher, @publisher_db=@PublisherDb, @publication=@Publication,
    @subscriber=@Subscriber, @subscriber_db=@SubscriberDb, @subscription_type=@Subtype;
"@ -Values ($identity + @{ Subtype = $row.subtype }))
                    if ($backlog.Count -ne 1) { throw 'El procedimiento de backlog no devolvio una muestra.' }
                    $backlog = $backlog[0]
                } catch {
                    $failure = $_.Exception.GetBaseException()
                    $backlog = $null
                }
            }
            @{ Identity = $identity; Subscription = $row; Backlog = $backlog; Failure = $failure }
        }
    )

    $transaction = $connection.BeginTransaction()
    $pendingCount = 0
    $failedCount = 0
    $lastFailure = $null
    $statusNames = @{ 1 = 'Started'; 2 = 'Stopped/Succeeded'; 3 = 'In progress'; 4 = 'Idle'; 5 = 'Retrying'; 6 = 'Failed' }
    foreach ($sample in $samples) {
        $row = $sample.Subscription
        $statusName = if ($row.status -is [int]) { $statusNames[$row.status] }
        Invoke-CollectorSql -Transaction $transaction -Sql @'
INSERT monitor.AgentHealth
    (CollectedAtUtc, AgentType, AgentName, Publisher, PublisherDb, Publication, Subscriber,
     SubscriberDb, Status, StatusName, Warning, MonitorRanking, LastDistSync, AgentNotRunningHours,
     AgentNotRunningThresholdHours, TimeToExpirationHours, ExpirationThresholdHours)
VALUES (@At, 'Distribution', @Agent, @Publisher, @PublisherDb, @Publication, @Subscriber,
    @SubscriberDb, @Status, @StatusName, @Warning, @Ranking, @LastSync, @NotRunning,
    @NotRunningThreshold, @Expiration, @ExpirationThreshold);
INSERT monitor.ReplicationLatency
    (CollectedAtUtc, Publisher, PublisherDb, Publication, Subscriber, SubscriberDb,
     Source, OverallLatencySec, LatencyThresholdSec)
VALUES (@At, @Publisher, @PublisherDb, @Publication, @Subscriber, @SubscriberDb,
    'monitor', @Latency, @LatencyThreshold);
'@ -Values ($sample.Identity + @{
            Agent = $row.distribution_agentname; Status = $row.status; StatusName = $statusName
            Warning = $row.warning; Ranking = $row.monitorranking; LastSync = $row.last_distsync
            NotRunning = $row.agentnotrunning; NotRunningThreshold = $row.agentnotrunningthreshold
            Expiration = $row.timetoexpiration; ExpirationThreshold = $row.expirationthreshold
            Latency = $row.latency; LatencyThreshold = $row.latencythreshold
        })

        if ($sample.Failure) {
            $failedCount++
            $lastFailure = $sample.Failure
        }
        if ($sample.Backlog) {
            Invoke-CollectorSql -Transaction $transaction -Sql @'
INSERT monitor.PendingCommands
    (CollectedAtUtc, Publisher, PublisherDb, Publication, Subscriber, SubscriberDb,
     SubscriptionType, PendingCmdCount, EstimatedProcessTimeSec)
VALUES (@At, @Publisher, @PublisherDb, @Publication, @Subscriber, @SubscriberDb,
    @Subtype, @Pending, @Estimate);
'@ -Values ($sample.Identity + @{
                Subtype = $row.subtype; Pending = $sample.Backlog.pendingcmdcount
                Estimate = $sample.Backlog.estimatedprocesstime
            })
            $pendingCount++
        }
    }

    $status = if ($failedCount) { 'WARN' } else { 'OK' }
    $detail += "; suscripciones=$($samples.Count); pendientes_ok=$pendingCount; pendientes_fallidos=$failedCount"
    Invoke-CollectorSql -Sql $eventSql -Transaction $transaction -Values @{
        Status = $status; Duration = [int]$started.ElapsedMilliseconds; Detail = $detail
        Number = $lastFailure.Number; Message = $lastFailure.Message
    }
    $transaction.Commit()
    $transaction.Dispose()
    $transaction = $null
    [pscustomobject]@{
        Status = $status
        Subscriptions = $samples.Count
        BacklogSamples = $pendingCount
        BacklogFailures = $failedCount
    }
} catch {
    $failure = $_.Exception.GetBaseException()
    if ($transaction) {
        try { $transaction.Rollback() } catch { Write-Warning 'No se pudo revertir la transaccion.' }
    }
    if ($connection.State -eq 'Open') {
        try {
            Invoke-CollectorSql -Sql $eventSql -Values @{
                Status = 'ERROR'; Duration = [int]$started.ElapsedMilliseconds; Detail = $detail
                Number = $failure.Number; Message = $failure.Message
            }
        } catch { Write-Warning 'No se pudo registrar el error en monitor.Events.' }
    }
    throw
} finally {
    if ($transaction) { $transaction.Dispose() }
    $connection.Dispose()
    if ($password) { $password.Dispose() }
}


if ($FailOnBacklogError -and $failedCount) {
    throw "La recoleccion termino con $failedCount errores de backlog. Consulte monitor.Events."
}
