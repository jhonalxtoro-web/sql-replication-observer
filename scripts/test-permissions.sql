/* =============================================================================
   test-permissions.sql  -  Cierra la decisión abierta DA-1 / riesgo R-1
   Estado: ESCRITO, NO EJECUTADO. Ejecutar como sysadmin en el Distribuidor
   DESPUÉS de 04-security-logins.sql, en modo SQLCMD:

     sqlcmd -S <distribuidor> -E -i test-permissions.sql ^
        -v DistributionDb="distribution" Publisher="PUB01" PublisherDb="MiBase" ^
           Publication="MiPublicacion" Subscriber="SUB01" SubscriberDb="MiBaseSub"

   Qué hace: suplanta a SQL_RepCollector (EXECUTE AS LOGIN) y prueba cada
   procedimiento. Imprime OK o FALLO con el número de error. No modifica datos.
   Si la prueba 3 falla por permisos, el riesgo R-1 sigue abierto (ver SECURITY.md 3.1).
   ============================================================================= */
SET NOCOUNT ON;
USE [$(DistributionDb)];
GO

EXECUTE AS LOGIN = N'SQL_RepCollector';
PRINT CONCAT(N'Contexto: ', SUSER_SNAME());

BEGIN TRY
    CREATE TABLE #p (publisher sysname NULL, distribution_db sysname NULL, status int NULL, warning int NULL, publicationcount int NULL);
    INSERT INTO #p EXEC sp_replmonitorhelppublisher;
    PRINT N'Prueba 1 sp_replmonitorhelppublisher: OK';
END TRY
BEGIN CATCH
    PRINT CONCAT(N'Prueba 1 sp_replmonitorhelppublisher: FALLO ', ERROR_NUMBER(), N' - ', ERROR_MESSAGE());
END CATCH
GO

EXECUTE AS LOGIN = N'SQL_RepCollector';
BEGIN TRY
    EXEC sp_replmonitorhelpsubscription @publisher = N'$(Publisher)', @publication_type = 0;
    PRINT N'Prueba 2 sp_replmonitorhelpsubscription: OK';
END TRY
BEGIN CATCH
    PRINT CONCAT(N'Prueba 2 sp_replmonitorhelpsubscription: FALLO ', ERROR_NUMBER(), N' - ', ERROR_MESSAGE());
END CATCH
GO

EXECUTE AS LOGIN = N'SQL_RepCollector';
BEGIN TRY
    EXEC sp_replmonitorsubscriptionpendingcmds
         @publisher = N'$(Publisher)', @publisher_db = N'$(PublisherDb)', @publication = N'$(Publication)',
         @subscriber = N'$(Subscriber)', @subscriber_db = N'$(SubscriberDb)', @subscription_type = 0;
    PRINT N'Prueba 3 sp_replmonitorsubscriptionpendingcmds (R-1): OK -> replmonitor basta';
END TRY
BEGIN CATCH
    PRINT CONCAT(N'Prueba 3 sp_replmonitorsubscriptionpendingcmds (R-1): FALLO ', ERROR_NUMBER(), N' - ', ERROR_MESSAGE());
END CATCH
GO

-- Si la prueba 3 se ejecutó con una suscripción pull, cambie @subscription_type a 1.
-- Asegura volver al contexto original aunque hubiera errores.
WHILE ORIGINAL_LOGIN() <> SUSER_SNAME() REVERT;
PRINT N'Contexto restaurado.';
GO
