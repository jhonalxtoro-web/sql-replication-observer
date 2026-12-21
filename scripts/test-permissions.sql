/* test-permissions.sql - Verifica los permisos de recoleccion de un login.
   Ejecutar como sysadmin en el Distribuidor, despues de instalar:
     sqlcmd -S <distribuidor> -E -i test-permissions.sql -v CollectorLogin="DOMINIO\cuenta" ^
       DistributionDb="distribution" Publisher="PUB01" PublisherDb="MiBase" ^
       Publication="MiPublicacion" Subscriber="SUB01" SubscriberDb="MiBaseSub"
   Suplanta al login y prueba cada procedimiento. No modifica datos. */
SET NOCOUNT ON;
USE [$(DistributionDb)];
GO

EXECUTE AS LOGIN = N'$(CollectorLogin)';
PRINT CONCAT(N'Contexto: ', SUSER_SNAME());

BEGIN TRY
    EXEC sp_replmonitorhelppublisher;
    PRINT N'Prueba 1 sp_replmonitorhelppublisher: OK';
END TRY
BEGIN CATCH
    PRINT CONCAT(N'Prueba 1 sp_replmonitorhelppublisher: FALLO ', ERROR_NUMBER(), N' - ', ERROR_MESSAGE());
END CATCH
BEGIN TRY
    EXEC sp_replmonitorhelpsubscription @publisher = N'$(Publisher)', @publication_type = 0;
    PRINT N'Prueba 2 sp_replmonitorhelpsubscription: OK';
END TRY
BEGIN CATCH
    PRINT CONCAT(N'Prueba 2 sp_replmonitorhelpsubscription: FALLO ', ERROR_NUMBER(), N' - ', ERROR_MESSAGE());
END CATCH
BEGIN TRY
    EXEC sp_replmonitorsubscriptionpendingcmds
         @publisher = N'$(Publisher)', @publisher_db = N'$(PublisherDb)', @publication = N'$(Publication)',
         @subscriber = N'$(Subscriber)', @subscriber_db = N'$(SubscriberDb)', @subscription_type = 0;
    PRINT N'Prueba 3 sp_replmonitorsubscriptionpendingcmds: OK -> acceso a backlog verificado';
END TRY
BEGIN CATCH
    PRINT CONCAT(N'Prueba 3 sp_replmonitorsubscriptionpendingcmds: FALLO ', ERROR_NUMBER(), N' - ', ERROR_MESSAGE());
END CATCH
GO

-- Si la prueba 3 se ejecuto con una suscripcion pull, cambie @subscription_type a 1.
-- Asegura volver al contexto original aunque hubiera errores.
REVERT;
PRINT N'Contexto restaurado.';
GO
