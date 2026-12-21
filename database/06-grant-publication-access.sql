/* 06-grant-publication-access.sql - Agrega el colector a la lista de acceso (PAL)
   de UNA publicacion. Ejecutar en el PUBLISHER como sysadmin o db_owner. Idempotente.
   Con Distribuidor remoto la cuenta debe existir en ambos servidores (use una de dominio).
   Variables: CollectorWindowsAccount, PublisherDb, Publication */
SET NOCOUNT ON;
USE [master];
GO
IF SUSER_ID(N'$(CollectorWindowsAccount)') IS NULL
    CREATE LOGIN [$(CollectorWindowsAccount)] FROM WINDOWS;
GO
USE [$(PublisherDb)];
IF NOT EXISTS (SELECT 1 FROM dbo.syspublications WHERE name = N'$(Publication)')
    THROW 50120, 'La publicacion no existe en esta base.', 1;
IF USER_ID(N'$(CollectorWindowsAccount)') IS NULL
    CREATE USER [$(CollectorWindowsAccount)] FOR LOGIN [$(CollectorWindowsAccount)];
EXEC sp_grant_publication_access @publication = N'$(Publication)', @login = N'$(CollectorWindowsAccount)';
GO
