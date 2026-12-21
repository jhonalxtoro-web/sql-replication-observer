/* uninstall.sql - Quita los jobs. Con DropData=YES borra tambien la base ReplMonitor
   (se pierde el historial). Los logins y accesos a publicaciones no se tocan.
   Variables: DropData (YES | NO) */
USE [msdb];
GO
IF EXISTS (SELECT 1 FROM dbo.sysjobs WHERE name = N'ReplMonitor - PowerShell collector')
    EXEC dbo.sp_delete_job @job_name = N'ReplMonitor - PowerShell collector';
IF EXISTS (SELECT 1 FROM dbo.sysjobs WHERE name = N'ReplMonitor - purge history')
    EXEC dbo.sp_delete_job @job_name = N'ReplMonitor - purge history';
GO
USE [master];
GO
IF N'$(DropData)' = N'YES' AND DB_ID(N'ReplMonitor') IS NOT NULL
BEGIN
    ALTER DATABASE [ReplMonitor] SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE [ReplMonitor];
END
GO
