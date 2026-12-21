# Instalación

## Requisitos

- SQL Server 2016 SP1 o superior, con la replicación transaccional ya configurada.
- En el Distribuidor: SQL Server Agent en ejecución, `sqlcmd`, Windows PowerShell 5.1 y autenticación mixta.
- Una cuenta de dominio dedicada para el colector (no personal y sin sysadmin).
- Docker (o Grafana instalado en Windows).

## 1. Crear la credencial y el proxy (una vez)

Un sysadmin ejecuta esto en el Distribuidor. La contraseña se escribe solo en esta sesión:

```sql
USE [master];
CREATE CREDENTIAL [ReplMonitorCredential]
    WITH IDENTITY = N'DOMINIO\svc_replmonitor', SECRET = N'<contraseña>';
EXEC msdb.dbo.sp_add_proxy @proxy_name = N'ReplMonitorCmdExec',
    @credential_name = N'ReplMonitorCredential', @enabled = 1;
EXEC msdb.dbo.sp_grant_proxy_to_subsystem @proxy_name = N'ReplMonitorCmdExec',
    @subsystem_name = N'CmdExec';
```

## 2. Copiar el proyecto al Distribuidor

El job ejecuta `collector/collect.ps1` desde esa carpeta: no la mueva después de instalar
y dé permiso de lectura a la cuenta del colector. La directiva de ejecución de PowerShell
debe permitir el script.

## 3. Configurar y validar

Copie `config.example.psd1` como `install.config.psd1`, ajuste los valores y ejecute
`.\install.ps1 -Check`. No modifica nada.

Con Distribuidor remoto, el usuario que instala debe ser sysadmin también en cada Publisher.

## 4. Instalar

`.\install.ps1` crea la base `ReplMonitor`, los logins, los accesos a cada publicación y
los jobs de recolección y de purga. Pide las contraseñas sin mostrarlas.

## 5. Grafana

Copie `.env.example` como `.env`, complete todos los valores `CHANGE_ME` y ejecute
`docker compose up -d`. Abra `http://127.0.0.1:3000`.

## 6. Verificar

```sql
SELECT TOP (10) * FROM ReplMonitor.monitor.Events ORDER BY EventTimeUtc DESC;
```

Deben aparecer eventos `OK` nuevos en cada intervalo.

## Desinstalar

`.\uninstall.ps1 -Server 'SERVIDOR\INSTANCIA'` quita los jobs. Agregue `-DropData` para borrar el historial.
Los logins y los accesos a publicaciones se revocan manualmente.
