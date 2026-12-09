/* =============================================================================
   09-fix-job-owner.sql  -  Cambia el propietario de los jobs de replicacion a 'sa' y los arranca
   Estado: ESCRITO, NO EJECUTADO.   Idempotente: si.
   Motivo: los jobs creados por replicacion quedan a nombre de quien ejecuto los scripts (una cuenta
   de dominio). Si el dominio no es alcanzable (error 15404 / 0x54b: sin VPN o red corporativa), el Agent
   no puede validar al propietario y el job falla antes de ejecutar ningun paso. Un login SQL (sa) no
   depende del dominio. 'sa' puede estar deshabilitado: los jobs a su nombre se ejecutan igual.
   Uso: sqlcmd -S <instancia> -E -W -i 09-fix-job-owner.sql
   ============================================================================= */
SET NOCOUNT ON;
USE [msdb];
GO

DECLARE @sa sysname = SUSER_SNAME(0x01);
DECLARE @n sysname;

PRINT N'--- Propietarios actuales de los jobs de replicacion ---';
SELECT j.name, SUSER_SNAME(j.owner_sid) AS propietario, j.enabled
FROM dbo.sysjobs j JOIN dbo.syscategories k ON k.category_id = j.category_id
WHERE k.name LIKE N'REPL-%' ORDER BY j.name;

DECLARE cj CURSOR LOCAL FAST_FORWARD FOR
    SELECT j.name FROM dbo.sysjobs j JOIN dbo.syscategories k ON k.category_id = j.category_id
    WHERE k.name LIKE N'REPL-%' AND j.owner_sid <> 0x01;
OPEN cj; FETCH NEXT FROM cj INTO @n;
WHILE @@FETCH_STATUS = 0
BEGIN
    EXEC dbo.sp_update_job @job_name = @n, @owner_login_name = @sa;
    PRINT CONCAT(N'Propietario cambiado a ', @sa, N': ', @n);
    FETCH NEXT FROM cj INTO @n;
END
CLOSE cj; DEALLOCATE cj;

-- Habilitar y arrancar los tres agentes del laboratorio (Log Reader, Snapshot, Distribution)
DECLARE ca CURSOR LOCAL FAST_FORWARD FOR
    SELECT j.name FROM dbo.sysjobs j JOIN dbo.syscategories k ON k.category_id = j.category_id
    WHERE k.name IN (N'REPL-LogReader', N'REPL-Snapshot', N'REPL-Distribution') AND j.name LIKE N'%ReplTest%'
    ORDER BY CASE k.name WHEN N'REPL-LogReader' THEN 1 WHEN N'REPL-Snapshot' THEN 2 ELSE 3 END;
OPEN ca; FETCH NEXT FROM ca INTO @n;
WHILE @@FETCH_STATUS = 0
BEGIN
    EXEC dbo.sp_update_job @job_name = @n, @enabled = 1;
    BEGIN TRY
        EXEC dbo.sp_start_job @job_name = @n;
        PRINT CONCAT(N'Iniciado: ', @n);
    END TRY
    BEGIN CATCH
        PRINT CONCAT(N'(info) ', @n, N': ', ERROR_MESSAGE());
    END CATCH
    FETCH NEXT FROM ca INTO @n;
END
CLOSE ca; DEALLOCATE ca;
GO
