# SQL Replication Observer

Observabilidad de la replicación transaccional de SQL Server. El colector
PowerShell consulta los procedimientos oficiales de replicación y guarda el
backlog, la latencia y la salud de los agentes en `ReplMonitor`. Grafana lee
esas muestras con un usuario de solo lectura.

**Estado: pre-1.0, validado en un laboratorio local.** La recolección manual y
los dashboards funcionan con datos reales del laboratorio. La ejecución
programada de SQL Server Agent todavía está pendiente de validar.

## Empezar

1. Siga [el laboratorio](lab/README.md) para preparar la replicación y validar
   que una fila llega al suscriptor.
2. Despliegue el esquema y los usuarios con `database/deploy-all.sql`, desde
   el directorio `database`. La etapa `Observer` de `lab/run-lab.ps1` hace
   el mismo despliegue y ejecuta la recolección manual.
3. Para probar el permiso de backlog como colector, instale primero el acceso
   a la publicación de prueba según la guía del laboratorio y ejecute
   `scripts/test-permissions.sql`.
4. Tome una muestra y revise el último evento del colector y las tablas de historial.
5. Configure el origen MSSQL de Grafana con UID `replmonitor`, usando el usuario
   de solo lectura. Siga la guía del laboratorio para Docker o Grafana en Windows.

### Recolección manual

Desde la raíz del repositorio, en PowerShell:

```powershell
.\collector\collect.ps1 -Server '<instancia-distribuidora>'
```

En un laboratorio local con certificado autofirmado se puede indicar
`-TrustServerCertificate`. Para usar autenticación SQL, pase una credencial
introducida con `Get-Credential` al parámetro `-Credential`.

### Carga concurrente

La carga de laboratorio actualiza filas sintéticas de `Pedidos` y, con
`-MultiArticle`, también de `PagosLab` y `FacturasLab`. Sigue siendo la misma
publicación y suscripción. El dashboard de concurrencia compara el origen y
el destino por artículo y muestra el detalle de cada UPDATE de prueba.

```powershell
.\lab\test-concurrent-updates.ps1 -Server '<instancia-laboratorio>' -MultiArticle -Transactions 1200 -Workers 24 -ReplicationDelaySeconds 30 -TimeoutSeconds 180
```

Esta corrida se comprobó con 1.200 actualizaciones observadas, 400 por
artículo y cero pendientes. La latencia máxima observada fue de 44,0 s con
30 s de retención simulada. Esta medición corresponde al laboratorio.

## Estructura

| Ruta | Contenido |
| --- | --- |
| `collector/` | Colector PowerShell |
| `database/` | Esquema, procedimientos de historial y despliegue de usuarios |
| `lab/` | Replicación local, diagnóstico y carga reproducible |
| `scripts/` | Permisos, mantenimiento e instalador del job |
| `dashboards/` | Dashboards de flujo, agentes y concurrencia; provisioning |
| `docker-compose.yml`, `.env.example` | Grafana en contenedor y plantilla de configuración |

Consulte [la arquitectura](ARCHITECTURE.md), [los permisos](SECURITY.md) y
[el historial de cambios](CHANGELOG.md).
