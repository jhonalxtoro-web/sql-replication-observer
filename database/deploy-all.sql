/* =============================================================================
   deploy-all.sql  -  Despliegue completo e idempotente de ReplMonitor
   Ejecutar DESDE la carpeta database/ con sqlcmd (modo SQLCMD):

     sqlcmd -S <distribuidor> -E -b -i deploy-all.sql ^
            -v CollectorPassword="..." GrafanaPassword="..." DistributionDb="distribution"

   -b hace que sqlcmd termine con error si algun script falla.
   Orden: esquema -> procedimientos -> mantenimiento -> logins.
   ============================================================================= */
:on error exit
:r 01-schema.sql
:r 02-procedures.sql
:r ..\scripts\maintenance.sql
:r 04-security-logins.sql
