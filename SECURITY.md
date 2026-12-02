# SECURITY.md — Política de seguridad y protección de datos

> Documento contractual del proyecto (ver `PROJECT_CHARTER.md`, sección 3).
> Cualquier PR que lo incumpla se rechaza. Estado: **F1 (diseño)**. Los scripts
> que implementan lo descrito aquí se entregan en F2 (`database/04-security-logins.sql`).

## 1. Qué datos se recolectan, para qué y cómo se eliminan

| Dato | Origen | Finalidad | Retención |
| :--- | :--- | :--- | :--- |
| Nombres de Publisher, base publicada, publicación, Subscriber, base suscriptora | Procedimientos `sp_replmonitor*` en el Distribuidor | Identificar el segmento observado | 30 días (latencia/pendientes), 90 días (agentes/eventos) |
| Conteo de comandos pendientes y tiempo estimado de entrega | `sp_replmonitorsubscriptionpendingcmds` | Medir backlog | 30 días |
| Latencia Publisher→Distribuidor→Subscriber | Tracer tokens (`sp_helptracertokenhistory`) | Medir latencia por segmento | 30 días |
| Estado, última ejecución y errores de agentes | `sp_replmonitorhelpsubscription` y vistas de monitoreo | Salud de agentes | 90 días |
| Eventos del colector (éxito/fallo/duración, `SUSER_SNAME()`, parámetros) | El propio colector | Auditoría y trazabilidad | 90 días |

**No se recolecta:** contenido de comandos replicados (payload de `MSrepl_commands`),
datos de negocio de las tablas publicadas, contraseñas, cadenas de conexión ni PII.
Solo se cuentan filas y se guardan metadatos.

**Nota sobre datos personales (GDPR / Ley 1581 de Colombia):** `SUSER_SNAME()` en
`Events` puede identificar a una persona si se usan logins nominales. Recomendación:
ejecutar el colector con un login de servicio y no nominal. Los mensajes de error se
depuran (scrubbing de rutas, usuarios e IPs) antes de persistir.

**Eliminación:** job diario de purga (`scripts/maintenance.sql`) según la tabla anterior.

## 2. Credenciales y secretos

### 2.1 Prohibido hardcodear
Nunca en `*.sql`, `*.json`, `*.yaml`, Dockerfiles, scripts ni comentarios: cadenas de
conexión, usuarios, contraseñas ni tokens. La configuración vive en `.env` (ignorado por
Git y por Docker) y `.env.example` solo contiene placeholders `CHANGE_ME`.

### 2.2 Gestores de secretos en producción
Se recomienda Docker Secrets, Azure Key Vault o HashiCorp Vault. Grafana permite leer
variables desde archivo con el sufijo `__FILE` (por ejemplo
`GF_SECURITY_ADMIN_PASSWORD__FILE=/run/secrets/grafana_admin_password`). El patrón
exacto se documentará y probará en F4/F6.

### 2.3 Contraseña del login del colector
Se pasa como variable `sqlcmd` al ejecutar `04-security-logins.sql` y no se guarda en
disco. Los logins se crean con `CHECK_POLICY = ON`; nunca con la política desactivada.

### 2.4 Logging
Ni los SPs, ni el colector, ni Grafana registran credenciales, cadenas de conexión o PII.

## 3. Mínimo privilegio en SQL Server

### 3.1 Login del colector (`SQL_RepCollector`)
**No** es `sysadmin` ni `db_owner` en ninguna base.

| Dónde | Permiso | Para qué |
| :--- | :--- | :--- |
| Distribuidor, base `distribution` | Miembro del rol fijo **`replmonitor`** | Ejecutar `sp_replmonitorhelppublisher/publication/subscription` y `sp_helptracertokens/history` |
| Distribuidor, base `ReplMonitor` | `db_datareader` y `db_datawriter` | Persistir y leer historial |
| Distribuidor, base `ReplMonitor` | `EXECUTE` sobre el esquema `monitor` | Ejecutar los SPs de recolección |
| Distribuidor, servidor | `VIEW SERVER STATE`, **solo si** se usan `sys.dm_os_performance_counters` o DMVs de servidor (se confirma en F3) | Contadores de rendimiento |
| Distribuidor, `msdb` | Pertenencia a `SQLAgentUserRole`, y propiedad del job | Ejecutar el job de recolección con el contexto del colector y no con una cuenta sysadmin |

Fuentes oficiales: los procedimientos `sp_replmonitorhelppublication` y
`sp_replmonitorhelpsubscription` los pueden ejecutar los miembros de `db_owner` o de
`replmonitor` en la base de distribución, y `sp_helptracertokenhistory` admite
`replmonitor` en el Distribuidor. El rol `replmonitor` permite monitorear sin cambiar
propiedades de replicación.

#### Riesgo abierto R-1 — backlog sin `db_owner`
La documentación de `sp_replmonitorsubscriptionpendingcmds` indica que lo ejecutan
sysadmin o `db_owner` de `distribution`, o miembros de la lista de acceso a la
publicación (PAL). **`replmonitor` no aparece en esa lista.** Antes de F2 hay que probar
en la instancia local si `replmonitor` basta; si no, las opciones aceptables son:

1. Agregar el login del colector a la PAL de cada publicación.
2. Calcular el backlog desde vistas de monitoreo de `distribution` con solo lectura
   (viabilidad pendiente de verificar).

Queda **prohibido** resolverlo con `db_owner` o con `EXECUTE AS` hacia un propietario
privilegiado sin dejarlo documentado y aprobado como excepción.

### 3.2 Login de Grafana (`Grafana_ReadOnly`)
Login dedicado, solo `db_datareader` sobre `ReplMonitor`. Sin escritura ni permisos
sobre `distribution`, `msdb` ni `master`.

### 3.3 Módulo opcional de tracer tokens
Publicar tracer tokens se hace en el Publisher, sobre la base publicada. Los permisos
requeridos para `sp_posttracertoken` **no están verificados** aquí. Por diseño es un
módulo desactivable, con su propio login y su propia sección de riesgo, que se cierra
en F3 contra la documentación de Microsoft.

## 4. Superficie expuesta (Grafana y contenedores)

- Grafana escucha en `127.0.0.1` por defecto. Para exponerlo: reverse proxy con TLS válido.
- La contraseña `admin/admin` se reemplaza al primer arranque con variables de `.env`.
- `GF_USERS_ALLOW_SIGN_UP=false`.
- Imágenes con versión fija (idealmente por digest), nunca `latest`; contenedores sin root.
- Datasource con `encrypt=true` y verificación del certificado; `trustServerCertificate=true`
  solo en laboratorio y documentado.

## 5. Inyección SQL

- Cero concatenación para construir SQL. El SQL dinámico usa `sp_executesql` con parámetros tipados.
- Todo nombre de publicación, suscriptor o base recibido como parámetro se valida contra
  el catálogo del Distribuidor antes de usarse; si no existe, el SP termina con error controlado.
- Prohibido `EXEC(@sql)` con entrada externa.

## 6. Auditoría y trazabilidad

- Cada ejecución del colector escribe en `monitor.Events`: quién (`SUSER_SNAME()`), cuándo,
  parámetros, duración y resultado.
- Recomendado (no impuesto): auditoría de logins fallidos en la instancia.
- Los cambios a SPs y dashboards pasan por PR con revisión.

## 7. Cadena de suministro

Versiones de imagen fijas, escaneo con Trivy o Grype en CI, Dependabot/Renovate,
gitleaks para secretos. Firmar commits y tags de release es opcional y recomendado.

## 8. Checklist de PR (charter 3.6)

Marcar cada punto antes de aprobar. Estado actual al cierre de F1:

| # | Control | Estado F1 |
| :-: | :--- | :--- |
| 1 | Sin secretos en el repo (gitleaks en CI) | Diseño listo; CI pendiente (F6) |
| 2 | Sin sysadmin ni db_owner para el colector | Diseño cumple; **R-1 abierto** |
| 3 | Sin `EXEC` con entrada externa sin parametrizar | F2: sin SQL dinámico; `EXEC @proc` usa un nombre de `monitor.Config`/`sys.databases` citado con `QUOTENAME`. Falta verificar con la prueba local |
| 4 | Sin Grafana en 0.0.0.0 con admin/admin | Diseño cumple (bind 127.0.0.1) |
| 5 | Sin imágenes `latest` ni contenedores root | F4: el compose exige `GRAFANA_IMAGE_TAG` fijo, usuario 472, `cap_drop: ALL`, `no-new-privileges`. Falta escaneo Trivy (F6) |
| 6 | Sin logs con credenciales ni PII | Diseño cumple; verificación en F3 |
| 7 | Sin consultas a `MSrepl_*` sin índice/filtro | F2 cumple: no se consulta `MSrepl_*`; solo `sp_replmonitor*` |
| 8 | Sin `trustServerCertificate=true` en producción | F4: `SQL_ENCRYPT=true` por defecto y sin opción para omitir la verificación del certificado |
| 9 | Sin `SELECT *` en dashboards sobre tablas grandes | F4: columnas explícitas y filtro `$__timeFilter` en cada consulta; revisar con datos reales |
| 10 | Sin `.env`, `.bak` ni dumps commiteados | `.gitignore` y `.dockerignore` creados |

> Este checklist no está "firmado": los puntos pendientes se cierran en sus fases.
