/* =============================================================================
   07-diagnose.sql  -  Diagnostico de por que no replica (SOLO LECTURA)
   Diagnostico de laboratorio. La salida puede incluir rutas y nombres locales.
   Uso: sqlcmd -S <instancia> -E -W -i 07-diagnose.sql      (-W recorta espacios en la salida)
   runstatus: 1 inicio, 2 exito, 3 en curso, 4 inactivo, 5 reintentando, 6 fallo
   ============================================================================= */
SET NOCOUNT ON;
USE [master];
GO
PRINT N'--- A) Cuentas de servicio (el Distribution Agent usa la cuenta de SQL Server Agent) ---';
SELECT servicename, service_account, status_desc FROM sys.dm_server_services;
PRINT N'--- B) Publisher y carpeta de trabajo de snapshots ---';
SELECT name AS Publisher, distribution_db, working_directory, active FROM msdb.dbo.MSdistpublishers;
GO

USE [distribution];
GO
PRINT N'--- C) Ultimos errores de replicacion (MSrepl_errors) ---';
SELECT TOP 10 [time], error_code, CONVERT(nvarchar(400), error_text) AS error_text
FROM dbo.MSrepl_errors ORDER BY [time] DESC;

PRINT N'--- D) Historial del Distribution Agent ---';
SELECT TOP 5 [time], runstatus, CONVERT(nvarchar(400), comments) AS comments
FROM dbo.MSdistribution_history ORDER BY [time] DESC;

PRINT N'--- E) Historial del Snapshot Agent ---';
SELECT TOP 5 [time], runstatus, CONVERT(nvarchar(400), comments) AS comments
FROM dbo.MSsnapshot_history ORDER BY [time] DESC;

PRINT N'--- F) Historial del Log Reader Agent ---';
SELECT TOP 5 [time], runstatus, CONVERT(nvarchar(400), comments) AS comments
FROM dbo.MSlogreader_history ORDER BY [time] DESC;
GO

USE [msdb];
GO
PRINT N'--- G) Ultimos mensajes de los jobs de replicacion (msdb) ---';
SELECT TOP 10 j.name AS job, h.run_status, h.run_date, h.run_time, LEFT(h.message, 400) AS message
FROM dbo.sysjobhistory h JOIN dbo.sysjobs j ON j.job_id = h.job_id
WHERE j.name LIKE N'%ReplTest%' AND h.step_id > 0
ORDER BY h.instance_id DESC;
GO

USE [master];
GO
PRINT N'--- H) Tabla en el suscriptor ---';
SELECT IIF(OBJECT_ID(N'ReplTestSub.dbo.Pedidos', N'U') IS NULL, N'NO existe', N'existe') AS Pedidos_en_suscriptor;
GO
