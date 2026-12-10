/* Access limited to the local publication used by the lab. */
USE [ReplTestPub];
SET NOCOUNT ON;
IF NOT EXISTS (SELECT 1 FROM dbo.syspublications WHERE name=N'ReplTestPub_Pub')
    THROW 50120, 'No existe la publicacion de laboratorio.', 1;
IF SUSER_ID(N'SQL_RepCollector') IS NULL
    THROW 50121, 'Despliegue antes el login del colector.', 1;
IF USER_ID(N'SQL_RepCollector') IS NULL
    CREATE USER [SQL_RepCollector] FOR LOGIN [SQL_RepCollector];
EXEC dbo.sp_grant_publication_access
    @publication=N'ReplTestPub_Pub', @login=N'SQL_RepCollector';
