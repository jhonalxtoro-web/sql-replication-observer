/* =============================================================================
   02-procedures.sql  -  Procedimientos de recoleccion (esquema [monitor])
   Fase: F2   |   Estado: ESCRITO, NO EJECUTADO (pendiente de prueba local)
   Proposito  : Recolectar estado de suscripciones, latencia reportada, salud del
                Distribution Agent y comandos pendientes usando SOLO los
                procedimientos oficiales sp_replmonitor* del Distribuidor.
   Permisos   : Se ejecuta como SQL_RepCollector (rol replmonitor en la base de
                distribucion; db_datareader/db_datawriter + EXECUTE en ReplMonitor).
   Impacto    : Bajo: una llamada a helppublisher, una por publisher a
                helpsubscription y una por suscripcion a pendingcmds.
   Idempotente: Si (CREATE OR ALTER; requiere SQL Server 2016 SP1+).
   Seguridad  : Sin SQL dinamico con entrada externa. El nombre de la base de
                distribucion sale de monitor.Config/sys.databases y se cita con
                QUOTENAME. El unico parametro externo (@Publication) se valida
                contra lo que devuelve el propio sistema de replicacion.
   Contrato   : INSERT ... EXEC exige coincidir columnas y orden con el resultado
                documentado por Microsoft (ver scripts/preflight-resultsets.sql).
   ============================================================================= */
USE [ReplMonitor];
GO

/* ---- Registro de eventos con depuracion basica (scrubbing) ----------------- */
CREATE OR ALTER PROCEDURE monitor.usp_log_event
    @Component    sysname,
    @Status       varchar(10),
    @DurationMs   int            = NULL,
    @Parameters   nvarchar(400)  = NULL,
    @ErrorNumber  int            = NULL,
    @ErrorMessage nvarchar(4000) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @msg    nvarchar(4000) = @ErrorMessage;
    DECLARE @login  nvarchar(256)  = SUSER_SNAME();
    DECLARE @server nvarchar(256)  = CAST(@@SERVERNAME AS nvarchar(256));

    IF @msg IS NOT NULL
    BEGIN
        -- Depuracion minima: enmascara el login y el nombre del servidor.
        -- No cubre rutas ni IPs: no se persiste texto libre de otras fuentes.
        IF @login  IS NOT NULL AND LEN(@login)  > 0 SET @msg = REPLACE(@msg, @login,  N'<login>');
        IF @server IS NOT NULL AND LEN(@server) > 0 SET @msg = REPLACE(@msg, @server, N'<servidor>');
        SET @msg = LEFT(@msg, 400);
    END

    INSERT monitor.Events (Component, Status, DurationMs, Parameters, ErrorNumber, ErrorMessage)
    VALUES (@Component, @Status, @DurationMs, LEFT(@Parameters, 400), @ErrorNumber, @msg);
END
GO

/* ---- Recoleccion principal ------------------------------------------------- */
CREATE OR ALTER PROCEDURE monitor.usp_collect_subscriptions
    @Publication sysname = NULL      -- filtro opcional; se valida contra el resultado real
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @t0     datetime2(3) = SYSUTCDATETIME();
    DECLARE @now    datetime2(0) = SYSUTCDATETIME();
    DECLARE @dist   sysname;
    DECLARE @procPub  nvarchar(300), @procSub nvarchar(300), @procPend nvarchar(300);
    DECLARE @params nvarchar(400) = CONCAT(N'@Publication=', ISNULL(@Publication, N'<todas>'));
    DECLARE @pub sysname, @pdb sysname, @pubn sysname, @sub sysname, @sdb sysname, @st int;
    DECLARE @pendFail int = 0, @lastErrNum int = NULL, @lastErrMsg nvarchar(4000) = NULL;
    DECLARE @nSubs int = 0, @nPend int = 0;

    BEGIN TRY
        /* 1) Resolver la base de distribucion (sin entrada externa) */
        SELECT @dist = ConfigValue FROM monitor.Config WHERE ConfigKey = N'DistributionDb';

        IF @dist IS NULL AND (SELECT COUNT(*) FROM sys.databases WHERE is_distributor = 1) = 1
            SELECT @dist = name FROM sys.databases WHERE is_distributor = 1;

        IF @dist IS NULL OR NOT EXISTS (SELECT 1 FROM sys.databases WHERE name = @dist AND is_distributor = 1)
            THROW 50001, N'Base de distribucion no encontrada o invalida. Revise monitor.Config (DistributionDb).', 1;

        SET @procPub  = QUOTENAME(@dist) + N'..sp_replmonitorhelppublisher';
        SET @procSub  = QUOTENAME(@dist) + N'..sp_replmonitorhelpsubscription';
        SET @procPend = QUOTENAME(@dist) + N'..sp_replmonitorsubscriptionpendingcmds';

        /* 2) Tablas temporales con el contrato documentado de cada resultado */
        CREATE TABLE #pubs
        (
            publisher sysname NULL, distribution_db sysname NULL,
            status int NULL, warning int NULL, publicationcount int NULL
        );

        CREATE TABLE #subs
        (
            status int NULL, warning int NULL, subscriber sysname NULL, subscriber_db sysname NULL,
            publisher_db sysname NULL, publication sysname NULL, publication_type int NULL, subtype int NULL,
            latency int NULL, latencythreshold int NULL, agentnotrunning int NULL, agentnotrunningthreshold int NULL,
            timetoexpiration int NULL, expirationthreshold int NULL, last_distsync datetime NULL,
            distribution_agentname sysname NULL, mergeagentname sysname NULL, mergesubscriptionfriendlyname sysname NULL,
            mergeagentlocation sysname NULL, mergeconnectiontype int NULL, mergePerformance int NULL,
            mergerunspeed float NULL, mergerunduration int NULL, monitorranking int NULL,
            distributionagentjobid binary(16) NULL, mergeagentjobid binary(16) NULL,
            distributionagentid int NULL, distributionagentprofileid int NULL,
            mergeagentid int NULL, mergeagentprofileid int NULL,
            logreaderagentname sysname NULL, publisher_ret sysname NULL,   -- columnas 31-32: las devuelve SQL Server 2016 SP2; la documentacion lista solo 30
            PubName sysname NULL          -- columna propia, se completa despues del INSERT ... EXEC
        );

        CREATE TABLE #pend (pendingcmdcount int NULL, estimatedprocesstime int NULL);

        /* 3) Publishers que usan este Distribuidor. Si el resultado no coincide con el contrato
              documentado, se continua sin lista y se llama a helpsubscription sin @publisher. */
        BEGIN TRY
            INSERT INTO #pubs (publisher, distribution_db, status, warning, publicationcount)
            EXEC @procPub;
        END TRY
        BEGIN CATCH
            IF ERROR_NUMBER() <> 213 THROW;   -- 213 = numero de columnas distinto al esperado
        END CATCH
        IF NOT EXISTS (SELECT 1 FROM #pubs) INSERT INTO #pubs (publisher) VALUES (NULL);

        /* 4) Suscripciones transaccionales por Publisher */
        DECLARE cPub CURSOR LOCAL FAST_FORWARD FOR
            SELECT publisher FROM #pubs;
        OPEN cPub;
        FETCH NEXT FROM cPub INTO @pub;
        WHILE @@FETCH_STATUS = 0
        BEGIN
            BEGIN TRY
                INSERT INTO #subs
                (
                    status, warning, subscriber, subscriber_db, publisher_db, publication, publication_type, subtype,
                    latency, latencythreshold, agentnotrunning, agentnotrunningthreshold,
                    timetoexpiration, expirationthreshold, last_distsync, distribution_agentname,
                    mergeagentname, mergesubscriptionfriendlyname, mergeagentlocation, mergeconnectiontype,
                    mergePerformance, mergerunspeed, mergerunduration, monitorranking,
                    distributionagentjobid, mergeagentjobid, distributionagentid, distributionagentprofileid,
                    mergeagentid, mergeagentprofileid,
                    logreaderagentname, publisher_ret
                )
                EXEC @procSub @publisher = @pub, @publication_type = 0;   -- 0 = transaccional (variante de 32 columnas)
            END TRY
            BEGIN CATCH
                IF ERROR_NUMBER() <> 213 THROW;   -- 213 = numero de columnas distinto: probar la variante documentada
                INSERT INTO #subs
                (
                    status, warning, subscriber, subscriber_db, publisher_db, publication, publication_type, subtype,
                    latency, latencythreshold, agentnotrunning, agentnotrunningthreshold,
                    timetoexpiration, expirationthreshold, last_distsync, distribution_agentname,
                    mergeagentname, mergesubscriptionfriendlyname, mergeagentlocation, mergeconnectiontype,
                    mergePerformance, mergerunspeed, mergerunduration, monitorranking,
                    distributionagentjobid, mergeagentjobid, distributionagentid, distributionagentprofileid,
                    mergeagentid, mergeagentprofileid
                )
                EXEC @procSub @publisher = @pub, @publication_type = 0;   -- variante de 30 columnas
            END CATCH

            UPDATE #subs SET PubName = COALESCE(publisher_ret, @pub) WHERE PubName IS NULL;
            FETCH NEXT FROM cPub INTO @pub;
        END
        CLOSE cPub; DEALLOCATE cPub;

        IF EXISTS (SELECT 1 FROM #subs WHERE PubName IS NULL)
            THROW 50003, N'No se pudo determinar el Publisher de alguna suscripcion.', 1;

        /* 5) Validar el filtro opcional contra el catalogo real y aplicarlo */
        IF @Publication IS NOT NULL
        BEGIN
            IF NOT EXISTS (SELECT 1 FROM #subs WHERE publication = @Publication)
                THROW 50002, N'La publicacion indicada no existe en el Distribuidor.', 1;
            DELETE FROM #subs WHERE publication <> @Publication;
        END

        SELECT @nSubs = COUNT(*) FROM #subs;

        /* 6) Salud del agente y latencia reportada (una transaccion corta) */
        BEGIN TRANSACTION;

        INSERT monitor.AgentHealth
            (CollectedAtUtc, AgentType, AgentName, Publisher, PublisherDb, Publication, Subscriber, SubscriberDb,
             Status, StatusName, Warning, MonitorRanking, LastDistSync,
             AgentNotRunningHours, AgentNotRunningThresholdHours, TimeToExpirationHours, ExpirationThresholdHours)
        SELECT @now, 'Distribution', distribution_agentname, PubName, publisher_db, publication, subscriber, subscriber_db,
               status,
               CASE status WHEN 1 THEN 'Started' WHEN 2 THEN 'Stopped/Succeeded' WHEN 3 THEN 'In progress'
                           WHEN 4 THEN 'Idle' WHEN 5 THEN 'Retrying' WHEN 6 THEN 'Failed' END,
               warning, monitorranking, last_distsync,
               agentnotrunning, agentnotrunningthreshold, timetoexpiration, expirationthreshold
        FROM #subs
        WHERE PubName IS NOT NULL;

        INSERT monitor.ReplicationLatency
            (CollectedAtUtc, Publisher, PublisherDb, Publication, Subscriber, SubscriberDb, Source,
             OverallLatencySec, LatencyThresholdSec)
        SELECT @now, PubName, publisher_db, publication, subscriber, subscriber_db, 'monitor',
               latency, latencythreshold
        FROM #subs
        WHERE PubName IS NOT NULL;

        COMMIT TRANSACTION;

        /* 7) Comandos pendientes: una llamada por suscripcion push/pull.
              Un fallo en una suscripcion no detiene el resto (se registra WARN). */
        DECLARE cSub CURSOR LOCAL FAST_FORWARD FOR
            SELECT PubName, publisher_db, publication, subscriber, subscriber_db, subtype
            FROM #subs
            WHERE publication_type = 0 AND subtype IN (0, 1) AND PubName IS NOT NULL;
        OPEN cSub;
        FETCH NEXT FROM cSub INTO @pub, @pdb, @pubn, @sub, @sdb, @st;
        WHILE @@FETCH_STATUS = 0
        BEGIN
            BEGIN TRY
                DELETE FROM #pend;
                INSERT INTO #pend (pendingcmdcount, estimatedprocesstime)
                EXEC @procPend @publisher = @pub, @publisher_db = @pdb, @publication = @pubn,
                               @subscriber = @sub, @subscriber_db = @sdb, @subscription_type = @st;

                INSERT monitor.PendingCommands
                    (CollectedAtUtc, Publisher, PublisherDb, Publication, Subscriber, SubscriberDb,
                     SubscriptionType, PendingCmdCount, EstimatedProcessTimeSec)
                SELECT @now, @pub, @pdb, @pubn, @sub, @sdb, @st, pendingcmdcount, estimatedprocesstime
                FROM #pend;

                SET @nPend += 1;
            END TRY
            BEGIN CATCH
                SET @pendFail += 1;
                SET @lastErrNum = ERROR_NUMBER();
                SET @lastErrMsg = ERROR_MESSAGE();
            END CATCH
            FETCH NEXT FROM cSub INTO @pub, @pdb, @pubn, @sub, @sdb, @st;
        END
        CLOSE cSub; DEALLOCATE cSub;

        /* 8) Resultado */
        DECLARE @ms int = DATEDIFF(MILLISECOND, @t0, SYSUTCDATETIME());
        DECLARE @detail nvarchar(400) =
            CONCAT(@params, N'; suscripciones=', @nSubs, N'; pendientes_ok=', @nPend, N'; pendientes_fallidos=', @pendFail);

        IF @pendFail > 0
            EXEC monitor.usp_log_event N'collect_subscriptions', 'WARN', @ms, @detail, @lastErrNum, @lastErrMsg;
        ELSE
            EXEC monitor.usp_log_event N'collect_subscriptions', 'OK', @ms, @detail;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;

        DECLARE @en int = ERROR_NUMBER(), @em nvarchar(4000) = ERROR_MESSAGE();
        DECLARE @ms2 int = DATEDIFF(MILLISECOND, @t0, SYSUTCDATETIME());
        EXEC monitor.usp_log_event N'collect_subscriptions', 'ERROR', @ms2, @params, @en, @em;
        THROW;   -- el Job debe fallar de forma limpia y reintentar en el siguiente ciclo
    END CATCH
END
GO

/* ---- Punto de entrada para el Job (modulos futuros se agregan aqui) -------- */
CREATE OR ALTER PROCEDURE monitor.usp_collect_all
AS
BEGIN
    SET NOCOUNT ON;
    EXEC monitor.usp_collect_subscriptions;
    -- F3: modulo opcional de tracer tokens y otros agentes.
END
GO

PRINT N'02-procedures.sql: OK';
GO
