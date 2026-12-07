/* =============================================================================
   03-create-test-subscription.sql  -  Base ReplTestSub y suscripción push
   Estado: ESCRITO, NO EJECUTADO.   Idempotente: sí.
   Suscriptor = la misma instancia (laboratorio mínimo). Distribution Agent continuo.
   Variables sqlcmd OBLIGATORIAS: AgentLogin, AgentPassword (igual que en 02).
   Uso: sqlcmd -S <instancia> -E -b -i 03-create-test-subscription.sql ^
              -v AgentLogin="MIEQUIPO\miusuario" AgentPassword="..."
   ============================================================================= */
:on error exit
SET NOCOUNT ON;
USE [master];
GO

IF DB_ID(N'ReplTestSub') IS NULL
BEGIN
    CREATE DATABASE [ReplTestSub];
    PRINT N'Base ReplTestSub creada.';
END
GO

USE [ReplTestPub];
GO

DECLARE @server sysname = CONVERT(sysname, SERVERPROPERTY('ServerName'));

IF NOT EXISTS (SELECT 1 FROM dbo.syssubscriptions WHERE dest_db = N'ReplTestSub')
    EXEC sp_addsubscription @publication = N'ReplTestPub_Pub', @subscriber = @server,
         @destination_db = N'ReplTestSub', @subscription_type = N'push';

IF NOT EXISTS (SELECT 1 FROM msdb.dbo.sysjobs j JOIN msdb.dbo.syscategories c ON c.category_id = j.category_id
               WHERE c.name = N'REPL-Distribution' AND j.name LIKE N'%ReplTestSub%')
    EXEC sp_addpushsubscription_agent @publication = N'ReplTestPub_Pub', @subscriber = @server,
         @subscriber_db = N'ReplTestSub',
         @job_login = N'$(AgentLogin)', @job_password = N'$(AgentPassword)',
         @subscriber_security_mode = 1;
GO

PRINT N'03: OK. Espere 1-2 minutos a que el snapshot se aplique y ejecute 04-validate-replication.sql';
GO
