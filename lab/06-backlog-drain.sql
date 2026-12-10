/* =============================================================================
   06-backlog-drain.sql  -  Reanuda el Distribution Agent para vaciar el backlog
   Estado: ESCRITO, NO EJECUTADO.
   Uso: sqlcmd -S <instancia> -E -b -i 06-backlog-drain.sql
   ============================================================================= */
:on error exit
SET NOCOUNT ON;
USE [master];
GO

DECLARE @job sysname, @jobCount int;
SELECT @job=MAX(j.name), @jobCount=COUNT(*)
FROM distribution.dbo.MSdistribution_agents AS a
JOIN msdb.dbo.sysjobs AS j ON j.job_id=CONVERT(uniqueidentifier,a.job_id)
WHERE a.publisher_db=N'ReplTestPub' AND a.publication=N'ReplTestPub_Pub'
  AND a.subscriber_db=N'ReplTestSub' AND a.subscription_type=0 AND a.local_job=1;

IF @jobCount<>1 THROW 50010, N'Se esperaba un unico agente push de la suscripcion de laboratorio.', 1;

EXEC msdb.dbo.sp_start_job @job_name = @job;
PRINT CONCAT(N'Distribution Agent iniciado: ', @job, N'. La cola deberia bajar a 0 en pocos minutos.');
GO
