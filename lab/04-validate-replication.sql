/* =============================================================================
   04-validate-replication.sql  -  ¿Está replicando de verdad el laboratorio?
   Estado: ESCRITO, NO EJECUTADO. No modifica la configuración; inserta UNA fila de
   prueba en ReplTestPub.dbo.Pedidos y espera 15 s a que llegue al suscriptor.
   Uso: sqlcmd -S <instancia> -E -i 04-validate-replication.sql
   Resultado: PASS / WARN / FAIL por prueba.
   ============================================================================= */
SET NOCOUNT ON;
USE [master];
GO

DECLARE @server sysname = CONVERT(sysname, SERVERPROPERTY('ServerName'));

/* 1) Los tres agentes existen y su estado reciente (msdb) */
PRINT N'--- 1) Jobs de replicación ---';
SELECT c.name AS Categoria, j.name AS Job, j.enabled AS Habilitado
FROM msdb.dbo.sysjobs j JOIN msdb.dbo.syscategories c ON c.category_id = j.category_id
WHERE c.name IN (N'REPL-Snapshot', N'REPL-LogReader', N'REPL-Distribution') AND j.name LIKE N'%ReplTest%'
ORDER BY c.name;

/* 2) Estado según el monitor oficial de replicación (misma fuente que usará el colector) */
PRINT N'--- 2) sp_replmonitorhelpsubscription ---';
BEGIN TRY
    EXEC distribution..sp_replmonitorhelpsubscription @publisher = @server, @publication_type = 0;
END TRY
BEGIN CATCH
    PRINT CONCAT(N'FALLO ', ERROR_NUMBER(), N': ', ERROR_MESSAGE());
END CATCH

/* 3) Comandos pendientes (mismo procedimiento que usa el colector) */
PRINT N'--- 3) sp_replmonitorsubscriptionpendingcmds ---';
BEGIN TRY
    EXEC distribution..sp_replmonitorsubscriptionpendingcmds
         @publisher = @server, @publisher_db = N'ReplTestPub', @publication = N'ReplTestPub_Pub',
         @subscriber = @server, @subscriber_db = N'ReplTestSub', @subscription_type = 0;
END TRY
BEGIN CATCH
    PRINT CONCAT(N'FALLO ', ERROR_NUMBER(), N': ', ERROR_MESSAGE());
END CATCH
GO

/* 4) Prueba de extremo a extremo: ¿llega una fila nueva al suscriptor? */
PRINT N'--- 4) Fila de prueba ---';
IF OBJECT_ID(N'ReplTestSub.dbo.Pedidos', N'U') IS NULL
BEGIN
    PRINT N'WARN: ReplTestSub.dbo.Pedidos aún no existe (snapshot sin aplicar). Espere y repita; revise el Snapshot Agent y el Distribution Agent.';
END
ELSE
BEGIN
    INSERT ReplTestPub.dbo.Pedidos (Cliente, Monto) VALUES (CONCAT(N'validacion ', CONVERT(nvarchar(30), SYSUTCDATETIME(), 126)), 1.00);
    WAITFOR DELAY '00:00:15';

    DECLARE @pub int = (SELECT COUNT(*) FROM ReplTestPub.dbo.Pedidos);
    DECLARE @sub int = (SELECT COUNT(*) FROM ReplTestSub.dbo.Pedidos);
    IF @pub = @sub PRINT CONCAT(N'PASS: publicador=', @pub, N' suscriptor=', @sub, N' (iguales)');
    ELSE           PRINT CONCAT(N'WARN: publicador=', @pub, N' suscriptor=', @sub, N'. Puede ser latencia; repita en 30 s. Si persiste, revise el Distribution Agent.');
END
GO

/* 5) OPCIONAL: tracer token (latencia por segmento). Sintaxis de memoria: verifique contra
      la documentación de sp_posttracertoken / sp_helptracertokenhistory si falla. */
PRINT N'--- 5) Tracer token (opcional) ---';
USE [ReplTestPub];
BEGIN TRY
    DECLARE @tok int;
    EXEC sp_posttracertoken @publication = N'ReplTestPub_Pub', @tracer_token_id = @tok OUTPUT;
    WAITFOR DELAY '00:00:10';
    EXEC sp_helptracertokenhistory @publication = N'ReplTestPub_Pub', @tracer_id = @tok;
END TRY
BEGIN CATCH
    PRINT CONCAT(N'Tracer token no disponible (', ERROR_NUMBER(), N'): ', ERROR_MESSAGE());
END CATCH
GO
