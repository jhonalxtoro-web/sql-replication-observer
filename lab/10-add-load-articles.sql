/* Adds two independent articles to the existing local lab publication. */
USE ReplTestPub;
SET NOCOUNT ON;

DECLARE @publication sysname = N'ReplTestPub_Pub';
DECLARE @publisher sysname = CONVERT(sysname,SERVERPROPERTY('ServerName'));
DECLARE @pubid int, @immediateSync bit;
SELECT @pubid = pubid, @immediateSync = immediate_sync
FROM dbo.syspublications WHERE name = @publication;

IF @pubid IS NULL OR ISNULL(@immediateSync,1) <> 0
    THROW 50110, 'Se requiere ReplTestPub_Pub con immediate_sync deshabilitado.', 1;
IF DB_ID(N'ReplTestSub') IS NULL OR NOT EXISTS (
    SELECT 1 FROM dbo.sysarticles AS a JOIN dbo.syssubscriptions AS s ON s.artid=a.artid
    WHERE a.pubid=@pubid AND a.name=N'Pedidos' AND s.dest_db=N'ReplTestSub'
)
    THROW 50111, 'No existe la suscripcion de laboratorio de Pedidos.', 1;

IF OBJECT_ID(N'dbo.PagosLab',N'U') IS NULL
    CREATE TABLE dbo.PagosLab (Id int NOT NULL PRIMARY KEY, Monto decimal(10,2) NOT NULL);
IF OBJECT_ID(N'dbo.FacturasLab',N'U') IS NULL
    CREATE TABLE dbo.FacturasLab (Id int NOT NULL PRIMARY KEY, Monto decimal(10,2) NOT NULL);

DECLARE @article sysname;
DECLARE @snapshotNeeded bit = 0;
DECLARE articles CURSOR LOCAL FAST_FORWARD FOR
    SELECT article FROM (VALUES (N'PagosLab'),(N'FacturasLab')) AS names(article);
OPEN articles;
FETCH NEXT FROM articles INTO @article;
WHILE @@FETCH_STATUS=0
BEGIN
    IF NOT EXISTS (SELECT 1 FROM dbo.sysarticles WHERE pubid=@pubid AND name=@article)
    BEGIN
        EXEC sys.sp_addarticle @publication=@publication, @article=@article,
            @source_owner=N'dbo', @source_object=@article, @destination_owner=N'dbo',
            @destination_table=@article, @type=N'logbased', @pre_creation_cmd=N'none',
            @force_invalidate_snapshot=1;
        SET @snapshotNeeded=1;
    END

    FETCH NEXT FROM articles INTO @article;
END
CLOSE articles;
DEALLOCATE articles;

-- Concurrent snapshots require @article=N'all', including for an existing subscriber.
DECLARE @subscriberArticles int;
SELECT @subscriberArticles=COUNT(DISTINCT a.name)
FROM dbo.sysarticles AS a
JOIN dbo.syssubscriptions AS s ON s.artid=a.artid
WHERE a.pubid=@pubid AND a.name IN (N'PagosLab',N'FacturasLab') AND s.dest_db=N'ReplTestSub';

IF @subscriberArticles<>2
BEGIN
    EXEC sys.sp_addsubscription @publication=@publication, @article=N'all',
        @subscriber=@publisher, @destination_db=N'ReplTestSub',
        @subscription_type=N'push', @sync_type=N'automatic', @update_mode=N'read only';

    SELECT @subscriberArticles=COUNT(DISTINCT a.name)
    FROM dbo.sysarticles AS a
    JOIN dbo.syssubscriptions AS s ON s.artid=a.artid
    WHERE a.pubid=@pubid AND a.name IN (N'PagosLab',N'FacturasLab') AND s.dest_db=N'ReplTestSub';

    IF @subscriberArticles<>2
        THROW 50112, 'La suscripcion existente no incorporo los dos articulos nuevos.', 1;

    SET @snapshotNeeded=1;
END

IF @snapshotNeeded=1 OR OBJECT_ID(N'ReplTestSub.dbo.PagosLab',N'U') IS NULL
    OR OBJECT_ID(N'ReplTestSub.dbo.FacturasLab',N'U') IS NULL
    EXEC sys.sp_startpublication_snapshot @publication=@publication;
