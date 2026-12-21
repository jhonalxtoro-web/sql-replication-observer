/* 05-windows-collector.sql - Cuenta Windows con la que corre el job del colector.
   Ejecutar como sysadmin en el Distribuidor, despues de deploy-all.sql. Idempotente.
   Variables: CollectorWindowsAccount, JobProxy, DistributionDb */
SET NOCOUNT ON;
USE [master];
GO
IF SUSER_ID(N'$(CollectorWindowsAccount)') IS NULL
    CREATE LOGIN [$(CollectorWindowsAccount)] FROM WINDOWS;
GO
USE [ReplMonitor];
IF USER_ID(N'$(CollectorWindowsAccount)') IS NULL
    CREATE USER [$(CollectorWindowsAccount)] FOR LOGIN [$(CollectorWindowsAccount)];
ALTER ROLE [db_datareader] ADD MEMBER [$(CollectorWindowsAccount)];
ALTER ROLE [db_datawriter] ADD MEMBER [$(CollectorWindowsAccount)];
GRANT EXECUTE ON SCHEMA::[monitor] TO [$(CollectorWindowsAccount)];
GO
USE [$(DistributionDb)];
IF USER_ID(N'$(CollectorWindowsAccount)') IS NULL
    CREATE USER [$(CollectorWindowsAccount)] FOR LOGIN [$(CollectorWindowsAccount)];
ALTER ROLE [replmonitor] ADD MEMBER [$(CollectorWindowsAccount)];
GO
USE [msdb];
IF USER_ID(N'$(CollectorWindowsAccount)') IS NULL
    CREATE USER [$(CollectorWindowsAccount)] FOR LOGIN [$(CollectorWindowsAccount)];
ALTER ROLE [SQLAgentUserRole] ADD MEMBER [$(CollectorWindowsAccount)];
IF NOT EXISTS (SELECT 1 FROM dbo.sysproxylogin AS l
    JOIN dbo.sysproxies AS p ON p.proxy_id = l.proxy_id
    WHERE p.name = N'$(JobProxy)' AND l.sid = SUSER_SID(N'$(CollectorWindowsAccount)'))
    EXEC dbo.sp_grant_login_to_proxy @login_name = N'$(CollectorWindowsAccount)', @proxy_name = N'$(JobProxy)';
GO
