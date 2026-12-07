# SQL Replication Observer

Observabilidad gráfica de la **replicación transaccional de SQL Server** (Publisher → Distributor → Subscriber):
backlog en el tiempo, latencia, salud de los agentes y trazabilidad del propio colector, con dashboards de
Grafana versionados como código.

> **Estado: en desarrollo (pre-1.0).** Las fases F1 (diseño), F2 (SQL) y F4 (Grafana) están escritas pero
> **ninguna se ha ejecutado todavía contra un SQL Server ni un Grafana reales**. Ver "Estado y siguiente paso".

El contrato del proyecto (alcance, reglas de seguridad no negociables, fases y criterios de aceptación) es
`PROJECT_CHARTER.md`. **Pendiente: copiar ese archivo a la raíz del repositorio.**

## Cómo funciona

Un colector en T-SQL puro corre en el Distribuidor mediante un job de SQL Agent, lee los procedimientos oficiales
`sp_replmonitor*` y guarda el historial en la base `ReplMonitor`. Grafana (contenedor) la consulta con un login de
solo lectura. Detalle y diagrama: [ARCHITECTURE.md](ARCHITECTURE.md). Seguridad: [SECURITY.md](SECURITY.md).

## Estructura

| Ruta | Contenido |
| :--- | :--- |
| `database/` | `01-schema.sql`, `02-procedures.sql`, `04-security-logins.sql`, `deploy-all.sql` (el job `03-jobs.sql` llega en F3) |
| `lab/` | Laboratorio mínimo: instancia con replicación transaccional de prueba (publisher, distributor y subscriber en la misma instancia) |
| `scripts/` | `maintenance.sql`, `test-permissions.sql`, `preflight-resultsets.sql` |
| `dashboards/` | JSON de dashboards (`grafana/`) y provisioning (`provisioning/`) |
| `docker-compose.yml`, `.env.example` | Grafana en contenedor y su configuración |

## Estado y siguiente paso

| Fase | Contenido | Estado |
| :-: | :--- | :--- |
| F1 | Diseño: ARCHITECTURE.md y SECURITY.md | Escrito |
| F2 | Esquema, procedimientos, logins | Escrito, **sin ejecutar** |
| F3 | Job de recolección, tracer tokens (opcional), medición de impacto | Pendiente |
| F4 | Grafana: compose, provisioning, dashboards | Escrito, **sin probar** |
| F5 | Alertas | Pendiente |
| F6 | Hardening y escaneo Trivy | Pendiente |
| F7 | README final, SETUP.md, CONTRIBUTING.md, release v1.0.0 | Pendiente |

**Si aún no tiene una instancia con replicación, empiece por `lab/README.md`** (instalación limpia y scripts del laboratorio) y luego siga este checklist.

**Checklist para la primera sesión en la máquina con SQL Server** (en este orden):

1. Desde `database/`, ejecutar `scripts/preflight-resultsets.sql` y comparar las columnas con las esperadas
   (el `INSERT ... EXEC` exige coincidencia exacta). Si difieren, ajustar las tablas temporales de `02-procedures.sql`.
2. Desplegar con `deploy-all.sql` (instrucciones de `sqlcmd` en el encabezado del archivo).
3. Ejecutar `scripts/test-permissions.sql` para cerrar el **riesgo R-1** (¿basta el rol `replmonitor` para
   `sp_replmonitorsubscriptionpendingcmds`?). Documentado en SECURITY.md 3.1.
4. Ejecutar `EXEC monitor.usp_collect_all;` a mano y revisar `monitor.Events` y las tablas de historial.
5. Con datos reales: `cp .env.example .env`, completar valores (versión fija de Grafana incluida) y
   `docker compose up -d`; verificar que los dos dashboards cargan y que las consultas devuelven datos.
6. Anotar los resultados (errores, columnas distintas, permisos) para continuar con F3 y F5.

## Decisiones abiertas

DA-1 (permiso de backlog), DA-2 (job con propietario no sysadmin), DA-3 (tracer tokens desde un Distribuidor remoto),
DA-4 (`VIEW SERVER STATE`). Ver ARCHITECTURE.md, sección 8.
