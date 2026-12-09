/* =============================================================================
   03-create-test-subscription.sql  -  Base ReplTestSub y suscripcion push
   Estado: ESCRITO, NO EJECUTADO tras el cambio.   Idempotente: si.
   Suscriptor = la misma instancia. sp_addsubscription crea de forma implicita el job del
   Distribution Agent, que corre con la cuenta del servicio SQL Server Agent (SQL Server lo avisa
   con un Warning). No se pasan contrasenas.
   Uso: sqlcmd -S <instancia> -E -b -i 03-create-test-subscription.sql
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
GO

PRINT N'03: OK. Espere 1-2 minutos a que el snapshot se aplique y ejecute 04-validate-replication.sql';
GO
