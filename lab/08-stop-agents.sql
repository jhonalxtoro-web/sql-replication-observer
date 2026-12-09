/* =============================================================================
   08-stop-agents.sql  -  Detiene y deshabilita los agentes de replicacion del laboratorio
   Estado: ESCRITO, NO EJECUTADO.   Uso de emergencia: agentes que reintentan con credenciales
   invalidas pueden bloquear la cuenta de Windows usada.
   Tambien lista los proxies/credenciales de SQL Server Agent para revision manual
   (NO elimina nada).
   Uso: sqlcmd -S <instancia> -E -W -i 08-stop-agents.sql
   ============================================================================= */
SET NOCOUNT ON;
USE [msdb];
GO

DECLARE @name sysname;
DECLARE c CURSOR LOCAL FAST_FORWARD FOR
    SELECT j.name
    FROM dbo.sysjobs j JOIN dbo.syscategories cat ON cat.category_id = j.category_id
    WHERE cat.name IN (N'REPL-Snapshot', N'REPL-LogReader', N'REPL-Distribution')
      AND j.name LIKE N'%ReplTest%';
OPEN c;
FETCH NEXT FROM c INTO @name;
WHILE @@FETCH_STATUS = 0
BEGIN
    BEGIN TRY
        EXEC dbo.sp_stop_job @job_name = @name;
    END TRY
    BEGIN CATCH
        PRINT CONCAT(N'(info) ', @name, N': ', ERROR_MESSAGE());
    END CATCH
    EXEC dbo.sp_update_job @job_name = @name, @enabled = 0;
    PRINT CONCAT(N'Deshabilitado: ', @name);
    FETCH NEXT FROM c INTO @name;
END
CLOSE c; DEALLOCATE c;
GO

PRINT N'--- Proxies de SQL Server Agent y la cuenta de Windows que usan ---';
SELECT p.proxy_id, p.name AS proxy, p.enabled, c.credential_identity AS cuenta_windows
FROM dbo.sysproxies p JOIN sys.credentials c ON c.credential_id = p.credential_id;
PRINT N'--- Credenciales del servidor ---';
SELECT name, credential_identity FROM sys.credentials;
GO
