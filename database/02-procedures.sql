/* 02-procedures.sql - Registro de eventos del colector. Idempotente.
   Elimina los procedimientos de recoleccion T-SQL de versiones anteriores:
   la recoleccion la hace collector/collect.ps1. */
USE [ReplMonitor];
GO
DROP PROCEDURE IF EXISTS monitor.usp_collect_all;
DROP PROCEDURE IF EXISTS monitor.usp_collect_subscriptions;
GO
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
