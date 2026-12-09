/* =============================================================================
   01-schema.sql  -  Esquema y tablas de ReplMonitor
   Fase: F2   |   Estado: ESCRITO, NO EJECUTADO (pendiente de prueba local)
   Proposito  : Crear la base ReplMonitor, el esquema [monitor] y las tablas de
                historial. Solo contadores y metadatos; NUNCA payload de comandos.
   Permisos   : Ejecutar con un sysadmin (crea la base de datos).
   Impacto    : Bajo. Crea objetos pequenos; sin carga sobre el Distribuidor.
   Idempotente: Si (se puede ejecutar varias veces).
   Requisitos : SQL Server 2016 SP1 o superior (CREATE OR ALTER se usa en 02).
   ============================================================================= */
SET NOCOUNT ON;
GO

IF DB_ID(N'ReplMonitor') IS NULL
BEGIN
    CREATE DATABASE [ReplMonitor];
    -- Historial de metricas: no requiere recuperacion a un punto en el tiempo.
    ALTER DATABASE [ReplMonitor] SET RECOVERY SIMPLE;
END
GO

USE [ReplMonitor];
GO

IF SCHEMA_ID(N'monitor') IS NULL
    EXEC (N'CREATE SCHEMA [monitor] AUTHORIZATION [dbo];');
GO

/* ---- Configuracion (clave/valor) ------------------------------------------ */
IF OBJECT_ID(N'monitor.Config', N'U') IS NULL
BEGIN
    CREATE TABLE monitor.Config
    (
        ConfigKey    sysname       NOT NULL CONSTRAINT PK_monitor_Config PRIMARY KEY,
        ConfigValue  nvarchar(256) NULL,
        Description  nvarchar(400) NULL
    );
END
GO

IF NOT EXISTS (SELECT 1 FROM monitor.Config WHERE ConfigKey = N'DistributionDb')
    INSERT monitor.Config (ConfigKey, ConfigValue, Description)
    VALUES (N'DistributionDb', NULL,
            N'Nombre de la base de distribucion. NULL = autodetectar (is_distributor = 1).');
IF NOT EXISTS (SELECT 1 FROM monitor.Config WHERE ConfigKey = N'RetentionDaysShort')
    INSERT monitor.Config (ConfigKey, ConfigValue, Description)
    VALUES (N'RetentionDaysShort', N'30', N'Dias de retencion: PendingCommands y ReplicationLatency.');
IF NOT EXISTS (SELECT 1 FROM monitor.Config WHERE ConfigKey = N'RetentionDaysLong')
    INSERT monitor.Config (ConfigKey, ConfigValue, Description)
    VALUES (N'RetentionDaysLong', N'90', N'Dias de retencion: AgentHealth y Events.');
GO

/* ---- Events: trazabilidad del propio colector (retencion larga) ------------ */
IF OBJECT_ID(N'monitor.Events', N'U') IS NULL
BEGIN
    CREATE TABLE monitor.Events
    (
        EventId       bigint        IDENTITY(1,1) NOT NULL CONSTRAINT PK_monitor_Events PRIMARY KEY CLUSTERED,
        EventTimeUtc  datetime2(0)  NOT NULL CONSTRAINT DF_monitor_Events_Time DEFAULT (SYSUTCDATETIME()),
        Component     sysname       NOT NULL,
        Status        varchar(10)   NOT NULL CONSTRAINT CK_monitor_Events_Status CHECK (Status IN ('OK','WARN','ERROR','INFO')),
        DurationMs    int           NULL,
        ExecutedBy    sysname       NOT NULL CONSTRAINT DF_monitor_Events_By DEFAULT (SUSER_SNAME()),
        Parameters    nvarchar(400) NULL,
        ErrorNumber   int           NULL,
        ErrorMessage  nvarchar(400) NULL,   -- ya depurado (scrubbing) por monitor.usp_log_event
        INDEX IX_monitor_Events_Time (EventTimeUtc)
    );
END
GO

/* ---- PendingCommands: backlog por suscripcion (retencion corta) ------------ */
IF OBJECT_ID(N'monitor.PendingCommands', N'U') IS NULL
BEGIN
    CREATE TABLE monitor.PendingCommands
    (
        PendingId                bigint       IDENTITY(1,1) NOT NULL CONSTRAINT PK_monitor_PendingCommands PRIMARY KEY CLUSTERED,
        CollectedAtUtc           datetime2(0) NOT NULL,
        Publisher                sysname      NOT NULL,
        PublisherDb              sysname      NOT NULL,
        Publication              sysname      NOT NULL,
        Subscriber               sysname      NOT NULL,
        SubscriberDb             sysname      NOT NULL,
        SubscriptionType         tinyint      NOT NULL,   -- 0 = push, 1 = pull
        PendingCmdCount          int          NULL,
        EstimatedProcessTimeSec  int          NULL,
        INDEX IX_monitor_Pending_Time (CollectedAtUtc),
        INDEX IX_monitor_Pending_Sub  (Publication, Subscriber, SubscriberDb, CollectedAtUtc)
    );
END
GO

/* ---- ReplicationLatency (retencion corta) ---------------------------------- */
IF OBJECT_ID(N'monitor.ReplicationLatency', N'U') IS NULL
BEGIN
    CREATE TABLE monitor.ReplicationLatency
    (
        LatencyId                  bigint       IDENTITY(1,1) NOT NULL CONSTRAINT PK_monitor_ReplicationLatency PRIMARY KEY CLUSTERED,
        CollectedAtUtc             datetime2(0) NOT NULL,
        Publisher                  sysname      NOT NULL,
        PublisherDb                sysname      NOT NULL,
        Publication                sysname      NOT NULL,
        Subscriber                 sysname      NOT NULL,
        SubscriberDb               sysname      NOT NULL,
        Source                     varchar(10)  NOT NULL CONSTRAINT CK_monitor_Latency_Source CHECK (Source IN ('monitor','tracer')),
        PublisherToDistributorSec  int          NULL,   -- solo Source = 'tracer'
        DistributorToSubscriberSec int          NULL,   -- solo Source = 'tracer'
        OverallLatencySec          int          NULL,   -- 'monitor': columna latency de sp_replmonitorhelpsubscription
        LatencyThresholdSec        int          NULL,
        INDEX IX_monitor_Latency_Time (CollectedAtUtc),
        INDEX IX_monitor_Latency_Sub  (Publication, Subscriber, SubscriberDb, CollectedAtUtc)
    );
END
GO

/* ---- AgentHealth (retencion larga) ----------------------------------------- */
IF OBJECT_ID(N'monitor.AgentHealth', N'U') IS NULL
BEGIN
    CREATE TABLE monitor.AgentHealth
    (
        HealthId                       bigint        IDENTITY(1,1) NOT NULL CONSTRAINT PK_monitor_AgentHealth PRIMARY KEY CLUSTERED,
        CollectedAtUtc                 datetime2(0)  NOT NULL,
        AgentType                      varchar(30)   NOT NULL,   -- 'Distribution' (otros agentes: F3)
        AgentName                      sysname       NULL,
        Publisher                      sysname       NOT NULL,
        PublisherDb                    sysname       NOT NULL,
        Publication                    sysname       NOT NULL,
        Subscriber                     sysname       NOT NULL,
        SubscriberDb                   sysname       NOT NULL,
        Status                         int           NULL,       -- valor numerico original
        StatusName                     varchar(20)   NULL,
        Warning                        int           NULL,       -- mascara de bits
        MonitorRanking                 int           NULL,
        LastDistSync                   datetime      NULL,       -- tal como lo devuelve SQL Server (hora del servidor)
        AgentNotRunningHours           int           NULL,
        AgentNotRunningThresholdHours  int           NULL,
        TimeToExpirationHours          int           NULL,
        ExpirationThresholdHours       int           NULL,
        INDEX IX_monitor_Health_Time (CollectedAtUtc),
        INDEX IX_monitor_Health_Sub  (Publication, Subscriber, SubscriberDb, CollectedAtUtc)
    );
END
GO

PRINT N'01-schema.sql: OK';
GO
