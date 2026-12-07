/* =============================================================================
   06-backlog-drain.sql  -  Reanuda el Distribution Agent para vaciar el backlog
   Estado: ESCRITO, NO EJECUTADO.
   Uso: sqlcmd -S <instancia> -E -b -i 06-backlog-drain.sql
   ============================================================================= */
:on error exit
SET NOCOUNT ON;
USE [master];
GO

DECLARE @job sysname;
SELECT TOP 1 @job = j.name
FROM msdb.dbo.sysjobs j JOIN msdb.dbo.syscategories c ON c.category_id = j.category_id
WHERE c.name = N'REPL-Distribution' AND j.name LIKE N'%ReplTestSub%';

IF @job IS NULL THROW 50012, N'No se encontró el job del Distribution Agent de ReplTestSub.', 1;

EXEC msdb.dbo.sp_start_job @job_name = @job;
PRINT CONCAT(N'Distribution Agent iniciado: ', @job, N'. La cola debería bajar a 0 en pocos minutos.');
GO
