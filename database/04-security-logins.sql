/* =============================================================================
   04-security-logins.sql  -  Logins y permisos de minimo privilegio
   Proposito  : Crear SQL_RepCollector (colector) y Grafana_ReadOnly (datasource).
   Permisos   : Ejecutar con un sysadmin. NINGUN login resultante es sysadmin ni db_owner.
   Impacto    : Ninguno en rendimiento.
   Idempotente: Si.
   Variables sqlcmd OBLIGATORIAS (fallan si faltan; nunca se guardan en disco):
        CollectorPassword, GrafanaPassword, DistributionDb
   Nota       : Las contrasenas no deben contener comillas simples (').
                Requiere autenticacion mixta (SQL + Windows) en la instancia.
   Orden      : Despues de 01-schema.sql y 02-procedures.sql.
   ============================================================================= */
SET NOCOUNT ON;
GO

/* ---- Logins a nivel de servidor ------------------------------------------- */
USE [master];
GO

IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'SQL_RepCollector')
    CREATE LOGIN [SQL_RepCollector]
        WITH PASSWORD = N'$(CollectorPassword)',
             CHECK_POLICY = ON, CHECK_EXPIRATION = OFF,   -- rotacion manual documentada
             DEFAULT_DATABASE = [ReplMonitor];
GO

IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'Grafana_ReadOnly')
    CREATE LOGIN [Grafana_ReadOnly]
        WITH PASSWORD = N'$(GrafanaPassword)',
             CHECK_POLICY = ON, CHECK_EXPIRATION = OFF,
             DEFAULT_DATABASE = [ReplMonitor];
GO

/* ---- ReplMonitor: colector (lectura/escritura + EXECUTE) ------------------ */
USE [ReplMonitor];
GO

IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'SQL_RepCollector')
    CREATE USER [SQL_RepCollector] FOR LOGIN [SQL_RepCollector];
IF ISNULL(IS_ROLEMEMBER(N'db_datareader', N'SQL_RepCollector'), 0) = 0
    ALTER ROLE [db_datareader] ADD MEMBER [SQL_RepCollector];
IF ISNULL(IS_ROLEMEMBER(N'db_datawriter', N'SQL_RepCollector'), 0) = 0
    ALTER ROLE [db_datawriter] ADD MEMBER [SQL_RepCollector];
GRANT EXECUTE ON SCHEMA::[monitor] TO [SQL_RepCollector];
GO

/* ---- ReplMonitor: Grafana (SOLO lectura) ---------------------------------- */
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'Grafana_ReadOnly')
    CREATE USER [Grafana_ReadOnly] FOR LOGIN [Grafana_ReadOnly];
IF ISNULL(IS_ROLEMEMBER(N'db_datareader', N'Grafana_ReadOnly'), 0) = 0
    ALTER ROLE [db_datareader] ADD MEMBER [Grafana_ReadOnly];
GO

/* ---- Base de distribucion: colector con el rol replmonitor ---------------- */
USE [$(DistributionDb)];
GO

IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'SQL_RepCollector')
    CREATE USER [SQL_RepCollector] FOR LOGIN [SQL_RepCollector];
IF ISNULL(IS_ROLEMEMBER(N'replmonitor', N'SQL_RepCollector'), 0) = 0
    ALTER ROLE [replmonitor] ADD MEMBER [SQL_RepCollector];
GO

PRINT N'04-security-logins.sql: OK (revise scripts/test-permissions.sql)';
GO
