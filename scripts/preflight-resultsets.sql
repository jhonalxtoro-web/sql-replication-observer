/* =============================================================================
   preflight-resultsets.sql  -  Verifica el contrato de INSERT ... EXEC
   Estado: ESCRITO, NO EJECUTADO. Ejecutar como sysadmin en el Distribuidor.
   Propósito: 02-procedures.sql usa INSERT ... EXEC, que exige el mismo número,
   orden y tipo de columnas que devuelve la versión instalada. Este script
   muestra las columnas reales para compararlas con lo esperado.

   Esperado (documentación Microsoft, SQL Server 2017+):
     sp_replmonitorhelppublisher     : 5 columnas
        publisher, distribution_db, status, warning, publicationcount
     sp_replmonitorhelpsubscription  : 30 columnas
        status, warning, subscriber, subscriber_db, publisher_db, publication,
        publication_type, subtype, latency, latencythreshold, agentnotrunning,
        agentnotrunningthreshold, timetoexpiration, expirationthreshold,
        last_distsync, distribution_agentname, mergeagentname,
        mergesubscriptionfriendlyname, mergeagentlocation, mergeconnectiontype,
        mergePerformance, mergerunspeed, mergerunduration, monitorranking,
        distributionagentjobid, mergeagentjobid, distributionagentid,
        distributionagentprofileid, mergeagentid, mergeagentprofileid
     sp_replmonitorsubscriptionpendingcmds : 2 columnas
        pendingcmdcount, estimatedprocesstime

   Si sp_describe_first_result_set no puede determinar el resultado (es posible
   con estos procedimientos), ejecute cada uno en SSMS con "Resultados en
   cuadrícula" y compare a mano. Si las columnas difieren, avíseme y ajusto
   las tablas temporales de 02-procedures.sql.
   Uso: sqlcmd -S <distribuidor> -E -i preflight-resultsets.sql -v DistributionDb="distribution"
   ============================================================================= */
SET NOCOUNT ON;
USE [$(DistributionDb)];
GO

BEGIN TRY
    PRINT N'--- sp_replmonitorhelppublisher ---';
    EXEC sys.sp_describe_first_result_set
         @tsql = N'EXEC sp_replmonitorhelppublisher';
END TRY
BEGIN CATCH
    PRINT CONCAT(N'No determinable (', ERROR_NUMBER(), N'): ', ERROR_MESSAGE(), N' -> compare manualmente en SSMS.');
END CATCH
GO

BEGIN TRY
    PRINT N'--- sp_replmonitorhelpsubscription ---';
    EXEC sys.sp_describe_first_result_set
         @tsql = N'EXEC sp_replmonitorhelpsubscription @publication_type = 0';
END TRY
BEGIN CATCH
    PRINT CONCAT(N'No determinable (', ERROR_NUMBER(), N'): ', ERROR_MESSAGE(), N' -> compare manualmente en SSMS.');
END CATCH
GO
