/* =============================================================================
   maintenance.sql  -  Retencion y purga de historial
   Fase: F2   |   Estado: ESCRITO, NO EJECUTADO (pendiente de prueba local)
   Proposito  : Eliminar filas fuera de retencion. Valores en monitor.Config:
                RetentionDaysShort (30): PendingCommands, ReplicationLatency
                RetentionDaysLong  (90): AgentHealth, Events
   Permisos   : EXECUTE via esquema [monitor]; la purga usa db_datawriter.
   Impacto    : Borrado por lotes de 5000 filas para no bloquear tablas.
   Idempotente: Si. El job diario que la invoca se crea en F3.
   ============================================================================= */
USE [ReplMonitor];
GO

CREATE OR ALTER PROCEDURE monitor.usp_purge_history
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @t0 datetime2(3) = SYSUTCDATETIME();
    DECLARE @short int = ISNULL(TRY_CAST((SELECT ConfigValue FROM monitor.Config WHERE ConfigKey = N'RetentionDaysShort') AS int), 30);
    DECLARE @long  int = ISNULL(TRY_CAST((SELECT ConfigValue FROM monitor.Config WHERE ConfigKey = N'RetentionDaysLong')  AS int), 90);
    DECLARE @cutShort datetime2(0), @cutLong datetime2(0), @total int = 0, @n int;

    IF @short < 1 SET @short = 1;   -- nunca purgar todo por una configuracion invalida
    IF @long  < 1 SET @long  = 1;
    SET @cutShort = DATEADD(DAY, -@short, SYSUTCDATETIME());
    SET @cutLong  = DATEADD(DAY, -@long,  SYSUTCDATETIME());

    BEGIN TRY
        WHILE 1 = 1
        BEGIN
            DELETE TOP (5000) FROM monitor.PendingCommands WHERE CollectedAtUtc < @cutShort;
            SET @n = @@ROWCOUNT; SET @total += @n;
            IF @n = 0 BREAK;
        END
        WHILE 1 = 1
        BEGIN
            DELETE TOP (5000) FROM monitor.ReplicationLatency WHERE CollectedAtUtc < @cutShort;
            SET @n = @@ROWCOUNT; SET @total += @n;
            IF @n = 0 BREAK;
        END
        WHILE 1 = 1
        BEGIN
            DELETE TOP (5000) FROM monitor.AgentHealth WHERE CollectedAtUtc < @cutLong;
            SET @n = @@ROWCOUNT; SET @total += @n;
            IF @n = 0 BREAK;
        END
        WHILE 1 = 1
        BEGIN
            DELETE TOP (5000) FROM monitor.Events WHERE EventTimeUtc < @cutLong;
            SET @n = @@ROWCOUNT; SET @total += @n;
            IF @n = 0 BREAK;
        END

        DECLARE @ms int = DATEDIFF(MILLISECOND, @t0, SYSUTCDATETIME());
        DECLARE @p nvarchar(400) = CONCAT(N'corta=', @short, N'd; larga=', @long, N'd; filas_eliminadas=', @total);
        EXEC monitor.usp_log_event N'purge_history', 'OK', @ms, @p;
    END TRY
    BEGIN CATCH
        DECLARE @en int = ERROR_NUMBER(), @em nvarchar(4000) = ERROR_MESSAGE();
        DECLARE @ms2 int = DATEDIFF(MILLISECOND, @t0, SYSUTCDATETIME());
        EXEC monitor.usp_log_event N'purge_history', 'ERROR', @ms2, NULL, @en, @em;
        THROW;
    END CATCH
END
GO

PRINT N'maintenance.sql: OK';
GO
