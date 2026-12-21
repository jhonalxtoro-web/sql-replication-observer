# Permisos y seguridad

| Identidad | Dónde | Permiso |
| --- | --- | --- |
| Cuenta Windows del colector (job) | `ReplMonitor` | `db_datareader`, `db_datawriter`, `EXECUTE` en `monitor` |
| | `distribution` | rol `replmonitor` |
| | cada publicación | usuario en la base y lista de acceso (PAL), necesaria para leer el backlog |
| | `msdb` | `SQLAgentUserRole` y acceso al proxy |
| `SQL_RepCollector` (recolección manual) | `ReplMonitor`, `distribution` | igual que arriba; la PAL se otorga aparte |
| `Grafana_ReadOnly` | `ReplMonitor` | `db_datareader` |

Ninguna de estas identidades es `sysadmin`. La instalación sí requiere un sysadmin.

## Datos que se guardan

Nombres de servidores, bases y publicaciones; comandos pendientes; latencia; estado de agentes
y eventos del colector. No se guarda el contenido de los comandos ni datos de negocio.
Retención: 30 días (pendientes y latencia) y 90 días (agentes y eventos), configurable en `monitor.Config`.

## Secretos

Las contraseñas no se escriben en el repositorio. `.env` e `install.config.psd1` están en `.gitignore`.
En producción, considere Docker Secrets o un gestor de secretos.

## Exposición de Grafana

Escucha en `127.0.0.1`. Para publicarlo, use un proxy inverso con TLS. Use `SQL_ENCRYPT=false`
o `TrustServerCertificate` solo en laboratorio.

## Reportar una vulnerabilidad

No abra un issue público. Use el reporte privado de seguridad de GitHub en la pestaña *Security*.
