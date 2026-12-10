/* =============================================================================
   05-backlog-start.sql  -  Crea backlog artificial para probar colector y dashboards
   Estado: ESCRITO, NO EJECUTADO.
   Detiene el Distribution Agent de ReplTestSub y genera N inserciones en el publicador:
   los comandos quedan pendientes (visible en sp_replmonitorsubscriptionpendingcmds).
   Para reanudar y vaciar la cola: 06-backlog-drain.sql
   Variable sqlcmd OBLIGATORIA: Rows (p. ej. 5000)
   Uso: sqlcmd -S <instancia> -E -b -i 05-backlog-start.sql -v Rows=5000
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

BEGIN TRY
    EXEC msdb.dbo.sp_stop_job @job_name = @job;
    PRINT CONCAT(N'Distribution Agent detenido: ', @job);
END TRY
BEGIN CATCH
    PRINT CONCAT(N'Aviso al detener el job (puede que ya estuviera detenido): ', ERROR_MESSAGE());
END CATCH
GO

DECLARE @n int = $(Rows);
IF @n < 1 OR @n > 200000 THROW 50011, N'Rows debe estar entre 1 y 200000.', 1;

INSERT ReplTestPub.dbo.Pedidos (Cliente, Monto)
SELECT TOP (@n) CONCAT(N'backlog ', ROW_NUMBER() OVER (ORDER BY (SELECT NULL))), 1.00
FROM sys.all_objects a CROSS JOIN sys.all_objects b CROSS JOIN sys.all_objects c;

PRINT CONCAT(N'Insertadas ', @n, N' filas. Espere 1 minuto y ejecute collector/collect.ps1 o consulte el dashboard.');
GO
