/* Replicacion transaccional de prueba en UNA instancia Linux, con autenticacion SQL.
   Usa sa: solo valido en este entorno desechable. Variable: SA_PASSWORD */
:on error exit
SET NOCOUNT ON;
USE [master];
GO
IF NOT EXISTS (SELECT 1 FROM sys.databases WHERE is_distributor = 1)
BEGIN
    EXEC sp_adddistributor @distributor = @@SERVERNAME;
    EXEC sp_adddistributiondb @database = N'distribution';
    EXEC sp_adddistpublisher @publisher = @@SERVERNAME, @distribution_db = N'distribution',
        @security_mode = 0, @login = N'sa', @password = N'$(SA_PASSWORD)',
        @working_directory = N'/var/opt/mssql/data/ReplData';
END
GO
IF DB_ID(N'ReplTestPub') IS NULL CREATE DATABASE ReplTestPub;
IF DB_ID(N'ReplTestSub') IS NULL CREATE DATABASE ReplTestSub;
GO
USE ReplTestPub;
GO
IF OBJECT_ID(N'dbo.Pedidos') IS NULL
    CREATE TABLE dbo.Pedidos (Id int IDENTITY PRIMARY KEY, Cliente nvarchar(50) NOT NULL,
        Monto decimal(10,2) NOT NULL, Creado datetime2(0) NOT NULL DEFAULT SYSUTCDATETIME());
GO
IF NOT EXISTS (SELECT 1 FROM sys.databases WHERE name = N'ReplTestPub' AND is_published = 1)
BEGIN
    EXEC sp_replicationdboption @dbname = N'ReplTestPub', @optname = N'publish', @value = N'true';
    EXEC sp_addlogreader_agent @publisher_security_mode = 0,
        @publisher_login = N'sa', @publisher_password = N'$(SA_PASSWORD)';
    EXEC sp_addpublication @publication = N'ReplTestPub_Pub', @repl_freq = N'continuous',
        @sync_method = N'concurrent', @status = N'active', @independent_agent = N'true';
    EXEC sp_addpublication_snapshot @publication = N'ReplTestPub_Pub',
        @publisher_security_mode = 0, @publisher_login = N'sa', @publisher_password = N'$(SA_PASSWORD)';
    EXEC sp_addarticle @publication = N'ReplTestPub_Pub', @article = N'Pedidos',
        @source_owner = N'dbo', @source_object = N'Pedidos';
    EXEC sp_addsubscription @publication = N'ReplTestPub_Pub', @subscriber = @@SERVERNAME,
        @destination_db = N'ReplTestSub', @subscription_type = N'push';
    EXEC sp_addpushsubscription_agent @publication = N'ReplTestPub_Pub', @subscriber = @@SERVERNAME,
        @subscriber_db = N'ReplTestSub', @subscriber_security_mode = 0,
        @subscriber_login = N'sa', @subscriber_password = N'$(SA_PASSWORD)';
    EXEC sp_startpublication_snapshot @publication = N'ReplTestPub_Pub';
END
GO
