/* =============================================================================
   01-configure-distribution.sql  -  Distribuidor local (Publisher = Distributor)
   Estado: ESCRITO, NO EJECUTADO.   Idempotente: sí.
   Orden oficial (Microsoft Learn, "Configure publishing and distribution"):
     sp_adddistributor -> sp_adddistributiondb -> sp_adddistpublisher
   La contraseña de distributor_admin se autogenera (laboratorio local).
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
ELSE PRINT N'Base de distribución ya existe.';

IF NOT EXISTS (SELECT 1 FROM sys.servers WHERE is_publisher = 1 AND name = @server)
BEGIN
    EXEC sp_adddistpublisher @publisher = @server, @distribution_db = N'distribution', @security_mode = 1;
    PRINT N'Publisher registrado.';
END
ELSE PRINT N'Publisher ya registrado.';
GO

-- Verificación
SELECT name AS BaseDistribucion, is_distributor FROM sys.databases WHERE is_distributor = 1;
SELECT name AS Servidor, is_distributor, is_publisher FROM sys.servers WHERE is_distributor = 1 OR is_publisher = 1;
PRINT N'01: OK. Siga con 02-create-test-publication.sql';
GO
