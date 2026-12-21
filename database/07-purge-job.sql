/* 07-purge-job.sql - Job diario (02:00) que aplica la retencion del historial.
   Ejecutar como sysadmin en el Distribuidor. Idempotente.
   Variables: CollectorWindowsAccount */
USE [msdb];
GO
IF NOT EXISTS (SELECT 1 FROM dbo.sysjobs WHERE name = N'ReplMonitor - purge history')
BEGIN
    EXEC dbo.sp_add_job @job_name = N'ReplMonitor - purge history',
        @owner_login_name = N'$(CollectorWindowsAccount)';
    EXEC dbo.sp_add_jobstep @job_name = N'ReplMonitor - purge history', @step_name = N'Purge',
        @subsystem = N'TSQL', @database_name = N'ReplMonitor',
        @command = N'EXEC monitor.usp_purge_history;';
    EXEC dbo.sp_add_jobschedule @job_name = N'ReplMonitor - purge history',
        @name = N'ReplMonitor daily purge', @freq_type = 4, @freq_interval = 1,
        @active_start_time = 020000;
    EXEC dbo.sp_add_jobserver @job_name = N'ReplMonitor - purge history';
END
GO
