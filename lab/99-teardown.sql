/* =============================================================================
   99-teardown.sql  -  Elimina el laboratorio (ReplTestPub, ReplTestSub, opcionalmente el Distribuidor)
   Estado: ESCRITO, NO EJECUTADO.   *** DESTRUCTIVO: SOLO PARA EL LABORATORIO ***
   Variables sqlcmd OBLIGATORIAS:
       ConfirmLab      debe valer exactamente SI_LAB
       DropDistributor SI para eliminar tambien la base distribution y la configuracion
                       del Distribuidor; NO para conservarla
   Uso: sqlcmd -S <instancia> -E -b -i 99-teardown.sql -v ConfirmLab=SI_LAB DropDistributor=NO
   NUNCA ejecutar en una instancia con replicacion real: el script NO comprueba si existen
   otras publicaciones antes de dar de baja el Distribuidor.
   ============================================================================= */
:on error exit
SET NOCOUNT ON;
USE [master];
GO

IF N'$(ConfirmLab)' <> N'SI_LAB' THROW 50020, N'Teardown cancelado: ConfirmLab debe ser SI_LAB.', 1;
GO

DECLARE @server sysname = CONVERT(sysname, SERVERPROPERTY('ServerName'));

IF DB_ID(N'ReplTestPub') IS NOT NULL
BEGIN
    DECLARE @sql nvarchar(max) = N'USE [ReplTestPub];
    IF EXISTS (SELECT 1 FROM dbo.syspublications WHERE name = N''ReplTestPub_Pub'')
    BEGIN
        EXEC sp_dropsubscription @publication = N''ReplTestPub_Pub'', @article = N''all'', @subscriber = N''all'';
        EXEC sp_droppublication  @publication = N''ReplTestPub_Pub'';
    END
    IF EXISTS (SELECT 1 FROM sys.databases WHERE name = N''ReplTestPub'' AND is_published = 1)
        EXEC sp_replicationdboption @dbname = N''ReplTestPub'', @optname = N''publish'', @value = N''false'';';
    EXEC (@sql);   -- texto fijo, sin ninguna entrada externa
    PRINT N'Publicacion y suscripcion eliminadas.';
END
GO

IF DB_ID(N'ReplTestSub') IS NOT NULL
BEGIN
    ALTER DATABASE [ReplTestSub] SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE [ReplTestSub];
END
IF DB_ID(N'ReplTestPub') IS NOT NULL
BEGIN
    ALTER DATABASE [ReplTestPub] SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE [ReplTestPub];
END
PRINT N'Bases ReplTestSub y ReplTestPub eliminadas.';
GO

IF N'$(DropDistributor)' = N'SI'
BEGIN
    DECLARE @srv sysname = CONVERT(sysname, SERVERPROPERTY('ServerName'));
    IF EXISTS (SELECT 1 FROM sys.servers WHERE is_publisher = 1 AND name = @srv)
        EXEC sp_dropdistpublisher @publisher = @srv, @no_checks = 1;
    IF EXISTS (SELECT 1 FROM sys.databases WHERE name = N'distribution' AND is_distributor = 1)
        EXEC sp_dropdistributiondb @database = N'distribution';
    IF EXISTS (SELECT 1 FROM sys.servers WHERE is_distributor = 1)
        EXEC sp_dropdistributor @no_checks = 1;
    PRINT N'Distribuidor eliminado.';
END
ELSE PRINT N'Distribuidor conservado (DropDistributor <> SI).';
GO
