/* =============================================================================
   02-create-test-publication.sql  -  Base ReplTestPub y publicación transaccional
   Estado: ESCRITO, NO EJECUTADO.   Idempotente: sí.
   Variables sqlcmd OBLIGATORIAS (se piden en tiempo de ejecución, no se guardan):
       AgentLogin    cuenta de Windows para los agentes, p. ej. MIEQUIPO\miusuario
       AgentPassword su contraseña
   La documentación de Microsoft exige credenciales de Windows al crear el Snapshot
   Agent y el Log Reader Agent, y recomienda pasarlas en tiempo de ejecución.
   SOLO LABORATORIO: use una cuenta con permiso de escritura en la carpeta ReplData.
   Uso: sqlcmd -S <instancia> -E -b -i 02-create-test-publication.sql ^
              -v AgentLogin="MIEQUIPO\miusuario" AgentPassword="..."
   ============================================================================= */
:on error exit
SET NOCOUNT ON;
USE [master];
GO

IF DB_ID(N'ReplTestPub') IS NULL
BEGIN
    CREATE DATABASE [ReplTestPub];
    PRINT N'Base ReplTestPub creada.';
END
GO

USE [ReplTestPub];
GO

IF OBJECT_ID(N'dbo.Pedidos', N'U') IS NULL
    CREATE TABLE dbo.Pedidos
    (
        Id       int IDENTITY(1,1) NOT NULL CONSTRAINT PK_Pedidos PRIMARY KEY,   -- PK obligatoria para replicar
        Cliente  nvarchar(50)  NOT NULL,
        Monto    decimal(10,2) NOT NULL,
        Creado   datetime2(0)  NOT NULL CONSTRAINT DF_Pedidos_Creado DEFAULT (SYSUTCDATETIME())
    );
GO

IF NOT EXISTS (SELECT 1 FROM dbo.Pedidos)
    INSERT dbo.Pedidos (Cliente, Monto)
    SELECT TOP (100) CONCAT(N'Cliente ', ROW_NUMBER() OVER (ORDER BY (SELECT NULL))),
           CONVERT(decimal(10,2), (ABS(CHECKSUM(NEWID())) % 100000) / 100.0)
    FROM sys.all_objects a CROSS JOIN sys.all_objects b;
GO

-- Habilitar la base para publicación transaccional
IF NOT EXISTS (SELECT 1 FROM sys.databases WHERE name = N'ReplTestPub' AND is_published = 1)
    EXEC sp_replicationdboption @dbname = N'ReplTestPub', @optname = N'publish', @value = N'true';
GO

-- Log Reader Agent (uno por base publicada)
IF NOT EXISTS (SELECT 1 FROM msdb.dbo.sysjobs j JOIN msdb.dbo.syscategories c ON c.category_id = j.category_id
               WHERE c.name = N'REPL-LogReader' AND j.name LIKE N'%ReplTestPub%')
    EXEC sp_addlogreader_agent @job_login = N'$(AgentLogin)', @job_password = N'$(AgentPassword)',
                               @publisher_security_mode = 1;
GO

-- Publicación transaccional continua
IF NOT EXISTS (SELECT 1 FROM dbo.syspublications WHERE name = N'ReplTestPub_Pub')
    EXEC sp_addpublication @publication = N'ReplTestPub_Pub',
         @description = N'Publicación de laboratorio para SQL Replication Observer',
         @sync_method = N'concurrent', @repl_freq = N'continuous',
         @status = N'active', @allow_push = N'true', @allow_pull = N'true', @independent_agent = N'true';
GO

-- Snapshot Agent
IF NOT EXISTS (SELECT 1 FROM msdb.dbo.sysjobs j JOIN msdb.dbo.syscategories c ON c.category_id = j.category_id
               WHERE c.name = N'REPL-Snapshot' AND j.name LIKE N'%ReplTestPub_Pub%')
    EXEC sp_addpublication_snapshot @publication = N'ReplTestPub_Pub',
         @job_login = N'$(AgentLogin)', @job_password = N'$(AgentPassword)',
         @publisher_security_mode = 1;
GO

-- Artículo: tabla Pedidos
IF NOT EXISTS (SELECT 1 FROM dbo.sysarticles WHERE name = N'Pedidos')
    EXEC sp_addarticle @publication = N'ReplTestPub_Pub', @article = N'Pedidos',
         @source_owner = N'dbo', @source_object = N'Pedidos', @type = N'logbased',
         @destination_table = N'Pedidos', @destination_owner = N'dbo',
         @pre_creation_cmd = N'drop', @vertical_partition = N'false';
GO

-- Generar el snapshot inicial
EXEC sp_startpublication_snapshot @publication = N'ReplTestPub_Pub';
PRINT N'02: OK. El snapshot se genera en segundo plano. Siga con 03-create-test-subscription.sql';
GO
