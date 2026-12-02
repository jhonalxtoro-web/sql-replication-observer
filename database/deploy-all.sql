/* =============================================================================
   deploy-all.sql  -  Despliegue completo e idempotente de ReplMonitor
   Ejecutar DESDE la carpeta database/ con sqlcmd (modo SQLCMD):

     sqlcmd -S <distribuidor> -E -b -i deploy-all.sql ^
            -v CollectorPassword="..." GrafanaPassword="..." DistributionDb="distribution"

   -b hace que sqlcmd termine con error si algún script falla.
   Orden: esquema -> procedimientos -> mantenimiento -> logins.
   (03-jobs.sql se agrega en F3; el job necesitará que los logins existan.)
   ============================================================================= */
:on error exit
:r 01-schema.sql
:r 02-procedures.sql
:r ..\scripts\maintenance.sql
:r 04-security-logins.sql
-- :r 03-jobs.sql        -- F3
