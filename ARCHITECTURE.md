# ARCHITECTURE.md — Topología de SQL Replication Observer

> Versión 0.1 · Fase F1 (diseño) · Base: SQL Server 2019, replicación transaccional.

## 1. Visión general

Un colector PowerShell se conecta al **Distribuidor**, lee las
interfaces oficiales de monitoreo de replicación y guarda el historial en la base
`ReplMonitor`. Grafana, en contenedor, lee `ReplMonitor` con un login de solo lectura y
muestra flujo, backlog, latencia y salud de agentes **en el tiempo**, algo que el
Replication Monitor de SSMS no ofrece.

No requiere una instancia nueva: `ReplMonitor` vive en el Distribuidor.

## 2. Diagrama

```mermaid
flowchart LR
    PUB[("Publisher<br/>base publicada")]
    SUB["Subscribers"]

    subgraph DIST_SRV["Distribuidor - SQL Server 2019 (Windows)"]
        DIST[("distribution")]
        JOB["SQL Agent Job (F3)<br/>cada 1-5 min"]
        SPS["Colector PowerShell"]
        MON[("ReplMonitor")]
    end

    subgraph DOCKER["Contenedor"]
        GRAF["Grafana<br/>127.0.0.1"]
    end

    PUB --> DIST
    DIST --> SUB
    JOB --> SPS
    SPS -- "lectura (rol replmonitor)" --> DIST
    SPS -- "escritura" --> MON
    GRAF -- "solo lectura, TLS" --> MON
```

## 3. Flujo de datos

1. El colector PowerShell se ejecuta manualmente. El Job de SQL Agent queda previsto para F3.
2. El colector lee los resultados de los procedimientos oficiales con una conexión SQL. Para la ejecución programada, la identidad prevista es `SQL_RepCollector`.
3. Cada recolección escribe en las tablas de historial y deja un registro en `Events`.
4. Una purga diaria elimina filas fuera de la retención.
5. Grafana consulta `ReplMonitor` con consultas acotadas por rango de tiempo.

## 4. Fuentes de datos

| Necesidad | Objeto | Dónde se ejecuta | Permiso (según documentación) | Estado |
| :--- | :--- | :--- | :--- | :--- |
| Publishers, publicaciones, suscripciones y su estado | `sp_replmonitorhelppublisher`, `sp_replmonitorhelppublication`, `sp_replmonitorhelpsubscription` | Distribuidor, base `distribution` | `replmonitor` o `db_owner` | Verificado |
| Comandos pendientes y tiempo estimado | `sp_replmonitorsubscriptionpendingcmds` | Distribuidor, base `distribution` | sysadmin, `db_owner` o PAL | Validado en laboratorio con PAL |
| Latencia por segmento | `sp_helptracertokens`, `sp_helptracertokenhistory` | Distribuidor (o Publisher) | `replmonitor` en el Distribuidor | Verificado |
| Publicar un tracer token | `sp_posttracertoken` | Publisher, base publicada | Sin verificar | Módulo opcional |
| Contadores `SQLServer:Replication Agents` | `sys.dm_os_performance_counters` | Distribuidor | `VIEW SERVER STATE` | Verificar en F3 |
| DMVs `sys.dm_repl_*` | `sys.dm_repl_traninfo`, `sys.dm_repl_articles`, `sys.dm_repl_schemas` | Según DMV | Sin verificar | Se evalúa en F3; no se usan en F2 |

**Decisión:** no se consulta `MSrepl_commands` ni `MSrepl_transactions` directamente. El
charter ya marca ese acceso como riesgo de DoS para el Distribuidor y de lectura de
payload; los `sp_replmonitor*` están diseñados para este fin.

## 5. Modelo de datos (lógico; el DDL va en F2)

Esquema `monitor` en la base `ReplMonitor`. Todas las tablas llevan `CollectedAtUtc`,
índice por tiempo y **ninguna guarda contenido de comandos**.

| Tabla | Contenido principal | Retención |
| :--- | :--- | :-: |
| `PendingCommands` | Publisher, base, publicación, Subscriber, base, comandos pendientes, segundos estimados | 30 d |
| `ReplicationLatency` | Segmento, latencia P→D, D→S y total, origen de la medición | 30 d |
| `AgentHealth` | Tipo y nombre de agente, estado, última acción, última ejecución | 90 d |
| `Events` | Fecha, componente, resultado, duración, `SUSER_SNAME()`, parámetros, error depurado | 90 d |
| `NetworkCorrelation` | RTT de red (opcional, requiere exporter) | 30 d |

`NetworkCorrelation` queda fuera del núcleo de v1 hasta que F1-F4 funcionen.

## 6. Componentes

| Componente | Ruta | Fase |
| :--- | :--- | :-: |
| Esquema y tablas | `database/01-schema.sql` | F2 |
| Procedimientos de recolección | `database/02-procedures.sql` | F2 |
| Jobs de SQL Agent | `scripts/install-collector-job.ps1` | Instalador listo; horario pendiente de validar |
| Logins de mínimo privilegio | `database/04-security-logins.sql` | F2 |
| Despliegue idempotente | `database/deploy-all.sql` | F2 |
| Retención y purga | `scripts/maintenance.sql` | F3 |
| Pruebas de recolección y de permisos | `scripts/test-collection.sql` | F3 |
| Dashboards (JSON) y provisioning (datasource y proveedor) | `dashboards/grafana/`, `dashboards/provisioning/{datasources,dashboards}/` | F4 |
| Orquestación | `docker-compose.yml` | F4 |

## 7. Requisitos no funcionales

- **Rendimiento:** menos de 5 % de CPU adicional en el Distribuidor; intervalo configurable
  de 1 a 15 minutos. Se mide y documenta en F3.
- **Resiliencia:** si el Distribuidor no responde, el job falla limpio, registra el error en
  `Events`, no deja transacciones abiertas y reintenta en el siguiente ciclo.
- **Idempotencia:** `deploy-all.sql` se puede ejecutar varias veces.
- **Compatibilidad:** SQL Server 2016 en adelante como meta; la versión base de prueba es 2019.
- **Portabilidad:** el colector corre donde corra SQL Server; Grafana en contenedor Linux.

## 8. Decisiones abiertas (a cerrar con pruebas en tu instancia local)

| ID | Pregunta | Cómo se cierra |
| :-: | :--- | :--- |
| DA-1 | ¿`replmonitor` alcanza para `sp_replmonitorsubscriptionpendingcmds`? | Prueba con un login de laboratorio en `replmonitor` (script `scripts/test-permissions.sql`, F2) |
| DA-2 | ¿El job se ejecuta correctamente como propietario no sysadmin? | Prueba en F3 |
| DA-3 | ¿Qué permisos exige publicar tracer tokens y cómo se hace desde un Distribuidor remoto? | Documentación oficial más prueba en F3 |
| DA-4 | ¿Se necesita `VIEW SERVER STATE`? | Se decide al definir las métricas de contadores en F3 |

## 9. Notas de implementación F2

- **Sin `MSrepl_*`:** el colector usa `sp_replmonitorhelppublisher`, `sp_replmonitorhelpsubscription`
  y `sp_replmonitorsubscriptionpendingcmds` mediante `INSERT ... EXEC` hacia tablas temporales.
- **Contrato de columnas:** `INSERT ... EXEC` exige el mismo número y orden de columnas que devuelve la
  versión instalada. Las tablas temporales siguen la documentación de Microsoft; `scripts/preflight-resultsets.sql`
  permite comprobarlo antes de la primera ejecución.
- **Columnas reales vs documentacion:** en SQL Server 2016 SP2, `sp_replmonitorhelpsubscription` devuelve 32 columnas (agrega
  `logreaderagentname` y `publisher`), no las 30 de la documentacion. El colector prueba primero 32 y, si SQL Server responde
  con el error 213 (numero de columnas), usa la variante documentada de 30. Si `sp_replmonitorhelppublisher` no coincide, se llama
  a `helpsubscription` sin `@publisher`.
- **Latencia en F2:** `ReplicationLatency` se llena con la columna `latency` de `sp_replmonitorhelpsubscription`
  (`Source = 'monitor'`). La latencia por segmento con tracer tokens (`Source = 'tracer'`) llega en F3.
- **Resiliencia:** si falla `pendingcmds` en una suscripción, se registra `WARN` en `Events` y se continúa
  con las demás; si falla la recolección completa se registra `ERROR` y el job falla limpio.
- **Base de distribución:** se toma de `monitor.Config` o se autodetecta con `sys.databases.is_distributor`.
- **Orden de despliegue:** 01 → 02 → maintenance → 04 (→ 03 en F3).

## 10. Notas de implementación F4

- **Provisioning:** Grafana espera carpetas separadas para datasources y dashboards, por eso no hay un único
  `provisioning.yaml`. El datasource lee sus valores de variables de entorno del contenedor (`$VARIABLE`);
  los JSON de dashboards no admiten variables de entorno, por eso referencian el datasource por `uid: replmonitor`.
- **Zona horaria:** las tablas guardan `CollectedAtUtc` en UTC y las macros de tiempo de Grafana para SQL Server
  también expanden a UTC.
- **Umbrales:** los de backlog (1.000 / 10.000) y latencia (60 s / 300 s) son valores iniciales editables, sin
  referencia oficial; se justifican en la descripción de cada panel.
- **No incluido todavía:** throughput y latencia por segmento (tracer tokens) llegan en F3; las alertas, en F5.

## 11. Fuera de alcance (v1)

Always On, replicación merge/snapshot/peer-to-peer, interfaz web propia y recolección
sub-segundo (mínimo recomendado: 1 minuto).
