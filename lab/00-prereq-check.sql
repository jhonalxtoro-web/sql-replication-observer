/* =============================================================================
   00-prereq-check.sql  -  Validacion de prerrequisitos del laboratorio
   Estado: ESCRITO, NO EJECUTADO. Solo lectura (no modifica nada).
   Ejecutar como sysadmin en la instancia donde se montara el laboratorio:
     sqlcmd -S <instancia> -E -i 00-prereq-check.sql
   Resultado: tabla con PASS / WARN / FAIL / INFO. No continue si hay FAIL.
   ============================================================================= */
SET NOCOUNT ON;
DECLARE @r TABLE (Id int IDENTITY(1,1), Verificacion nvarchar(60), Resultado varchar(5), Detalle nvarchar(400));
DECLARE @ver nvarchar(32) = CONVERT(nvarchar(32), SERVERPROPERTY('ProductVersion'));
DECLARE @major int = TRY_CAST(PARSENAME(@ver, 4) AS int);
DECLARE @edition nvarchar(128) = CONVERT(nvarchar(128), SERVERPROPERTY('Edition'));
DECLARE @eng int = CONVERT(int, SERVERPROPERTY('EngineEdition'));
DECLARE @agent nvarchar(60);

-- 1) Version
INSERT @r VALUES (N'Version de SQL Server',
    CASE WHEN @major >= 14 THEN 'PASS' WHEN @major = 13 THEN 'WARN' ELSE 'FAIL' END,
    CONCAT(@ver, N' (meta del proyecto: 2016 SP1+; base de prueba: 2019)'));

-- 2) Edicion: Express/Web no pueden ser Publisher ni Distributor
INSERT @r VALUES (N'Edicion compatible con Publisher/Distributor',
    CASE WHEN @eng IN (2, 3) THEN 'PASS' ELSE 'FAIL' END,
    CONCAT(@edition, N' (EngineEdition=', @eng, N'). Use Developer, Standard o Enterprise.'));

-- 3) Autenticacion mixta (se crearan logins SQL)
INSERT @r VALUES (N'Autenticacion mixta',
    CASE WHEN CONVERT(int, SERVERPROPERTY('IsIntegratedSecurityOnly')) = 0 THEN 'PASS' ELSE 'WARN' END,
    N'Se necesitan logins SQL (SQL_RepCollector, Grafana_ReadOnly). Active modo mixto si sale WARN.');

-- 4) Nombre del servidor coherente (la replicacion falla si fue renombrado)
INSERT @r VALUES (N'@@SERVERNAME = nombre real',
    CASE WHEN @@SERVERNAME = CONVERT(sysname, SERVERPROPERTY('ServerName')) THEN 'PASS' ELSE 'FAIL' END,
    CONCAT(N'@@SERVERNAME=', @@SERVERNAME, N'; ServerName=', CONVERT(sysname, SERVERPROPERTY('ServerName'))));

-- 5) SQL Server Agent en ejecucion (los agentes de replicacion son jobs del Agent)
SELECT TOP 1 @agent = status_desc FROM sys.dm_server_services WHERE servicename LIKE N'SQL Server Agent%';
INSERT @r VALUES (N'SQL Server Agent en ejecucion',
    CASE WHEN @agent = N'Running' THEN 'PASS' ELSE 'FAIL' END,
    CONCAT(N'Estado: ', ISNULL(@agent, N'servicio no encontrado'), N'. Debe estar Running y en inicio Automatico.'));

-- 6) Permisos de quien ejecuta
INSERT @r VALUES (N'Ejecutando como sysadmin',
    CASE WHEN IS_SRVROLEMEMBER(N'sysadmin') = 1 THEN 'PASS' ELSE 'FAIL' END,
    CONCAT(N'Login actual: ', SUSER_SNAME(), N'. Es la cuenta que se usara para los agentes de replicacion en el laboratorio.'));

-- 7) Componentes de replicacion (comprobacion NO concluyente si pasa)
BEGIN TRY
    EXEC sys.sp_get_distributor;   -- muestra el estado actual del Distribuidor
    INSERT @r VALUES (N'Replicacion: sp_get_distributor', 'PASS', N'El procedimiento responde. Si sp_adddistributor falla luego, reinstale con la caracteristica "SQL Server Replication".');
END TRY
BEGIN CATCH
    INSERT @r VALUES (N'Replicacion: sp_get_distributor', 'FAIL', LEFT(CONCAT(N'Error ', ERROR_NUMBER(), N': ', ERROR_MESSAGE()), 400));
END CATCH

-- 8) Estado previo (informativo)
INSERT @r VALUES (N'Distribuidor ya configurado', 'INFO',
    CASE WHEN EXISTS (SELECT 1 FROM sys.databases WHERE is_distributor = 1)
         THEN CONCAT(N'Si: ', (SELECT TOP 1 name FROM sys.databases WHERE is_distributor = 1)) ELSE N'No (se configura en 01)' END);
INSERT @r VALUES (N'Bases de laboratorio existentes', 'INFO',
    CONCAT(N'ReplTestPub=', IIF(DB_ID(N'ReplTestPub') IS NULL, N'no', N'si'), N'; ReplTestSub=', IIF(DB_ID(N'ReplTestSub') IS NULL, N'no', N'si')));

SELECT Id, Verificacion, Resultado, Detalle FROM @r ORDER BY Id;

IF EXISTS (SELECT 1 FROM @r WHERE Resultado = 'FAIL')
    PRINT N'>>> HAY FALLOS: corrija antes de continuar con 01-configure-distribution.sql';
ELSE
    PRINT N'>>> Sin fallos bloqueantes. Revise los WARN y continue con 01.';
