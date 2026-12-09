/* =============================================================================
   01-configure-distribution.sql  -  Distribuidor local (Publisher = Distributor)
   Estado: ESCRITO, NO EJECUTADO.   Idempotente: si.
   Orden oficial (Microsoft Learn, "Configure publishing and distribution"):
     sp_adddistributor -> sp_adddistributiondb -> sp_adddistpublisher
   La contrasena de distributor_admin se autogenera (laboratorio local).
   Uso:  sqlcmd -S <instancia> -E -b -i 01-configure-distribution.sql
   ============================================================================= */
SET NOCOUNT ON;
USE [master];
GO

DECLARE @server sysname = CONVERT(sysname, SERVERPROPERTY('ServerName'));

IF NOT EXISTS (SELECT 1 FROM sys.servers WHERE is_distributor = 1)
BEGIN
    EXEC sp_adddistributor @distributor = @server;
    PRINT N'Distribuidor configurado.';
END
ELSE PRINT N'Distribuidor ya configurado.';

IF NOT EXISTS (SELECT 1 FROM sys.databases WHERE is_distributor = 1)
BEGIN
    EXEC sp_adddistributiondb @database = N'distribution', @security_mode = 1;
    PRINT N'Base distribution creada.';
END
ELSE PRINT N'Base de distribucion ya existe.';

GO

-- Registrar el Publisher. En 2016 SP2, sys.servers solo muestra 'repl_distributor' (is_publisher = 0),
-- por eso no se usa para decidir: se intenta registrar y se tolera "ya definido" (idempotente).
DECLARE @server sysname = CONVERT(sysname, SERVERPROPERTY('ServerName'));
BEGIN TRY
    EXEC sp_adddistpublisher @publisher = @server, @distribution_db = N'distribution', @security_mode = 1;
    PRINT N'Publisher registrado.';
END TRY
BEGIN CATCH
    IF ERROR_MESSAGE() LIKE N'%already%' PRINT N'Publisher ya registrado.';
    ELSE THROW;
END CATCH
GO

-- Verificacion
SELECT name AS BaseDistribucion, is_distributor FROM sys.databases WHERE is_distributor = 1;
EXEC sp_helpdistpublisher;
PRINT N'01: OK. Siga con 02-create-test-publication.sql';
GO
