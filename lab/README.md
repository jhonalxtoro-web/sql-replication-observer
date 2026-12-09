# Laboratorio mínimo de replicación transaccional

Una sola instancia de SQL Server que actúa como **Publisher, Distributor y Subscriber** (bases distintas):
suficiente para probar el colector y los dashboards. Difiere de la topología objetivo (Distribuidor remoto),
pero los procedimientos `sp_replmonitor*` se usan igual.

> Estado: **escrito, sin ejecutar**. Cada script termina con un mensaje de OK; si algo falla, anote el
> número y el texto del error y se corrige.

## 1. Instalar la instancia (una sola vez)

1. Descargue **SQL Server Developer** desde la página oficial de descargas de Microsoft (gratuita para desarrollo).
   Express y Web **no** sirven: no pueden publicar ni distribuir.
2. En el instalador elija la instalación **Personalizada** y marque **Database Engine Services → SQL Server
   Replication**. Si su instalador muestra opciones distintas, consulte la guía oficial de instalación.
3. Autenticación **mixta** (se usan logins SQL) y agregue su usuario de Windows como **sysadmin**.
4. Instale **SSMS** (incluye `sqlcmd`, o instale las utilidades de línea de comandos por separado).
5. Compruebe que el servicio **SQL Server Agent** está en ejecución y en inicio **Automático**.

## Ruta rápida: script único (PowerShell)

`run-lab.ps1` ejecuta la secuencia con parada ante el primer error, pide las contraseñas sin mostrarlas y las
pasa a sqlcmd como variables de entorno del proceso (se eliminan al terminar). Escrito, sin ejecutar.

```
powershell -ExecutionPolicy Bypass -File .\run-lab.ps1 -Server ".\MIINSTANCIA" -AgentLogin "EQUIPO\usuario" -Stage Lab
powershell -ExecutionPolicy Bypass -File .\run-lab.ps1 -Server ".\MIINSTANCIA" -AgentLogin "EQUIPO\usuario" -Stage Observer
powershell -ExecutionPolicy Bypass -File .\run-lab.ps1 -Server ".\MIINSTANCIA" -AgentLogin "EQUIPO\usuario" -Stage Backlog -Rows 5000
powershell -ExecutionPolicy Bypass -File .\run-lab.ps1 -Server ".\MIINSTANCIA" -AgentLogin "EQUIPO\usuario" -Stage Drain
```

Etapas: `Lab` (00-04), `Observer` (preflight, deploy-all, test-permissions, primera recolección), `All` (ambas),
`Backlog` (05) y `Drain` (06). Si prefiere ir a mano, siga la sección 2.

## 2. Montar la replicación (desde esta carpeta, con sqlcmd)

Cuentas y contraseñas: los scripts 02 y 03 piden `AgentLogin` y `AgentPassword` en tiempo de ejecución. Use su
propia cuenta de Windows (`EQUIPO\usuario`); necesita escritura en la carpeta ReplData de la instancia.
Solo laboratorio. Evite dejar la contraseña en el historial: puede definirla antes como variable de entorno de
la sesión en lugar de pasarla con `-v`.

| Orden | Script | Qué hace |
| :-: | :--- | :--- |
| 1 | `00-prereq-check.sql` | Valida versión, edición, modo mixto, nombre del servidor, Agent y permisos. **Pare si hay FAIL.** |
| 2 | `01-configure-distribution.sql` | Configura Distribuidor local y registra el Publisher |
| 3 | `02-create-test-publication.sql` | Crea `ReplTestPub` con la tabla `Pedidos`, la publicación `ReplTestPub_Pub` y el snapshot |
| 4 | `03-create-test-subscription.sql` | Crea `ReplTestSub` y la suscripción push (Distribution Agent continuo) |
| 5 | `04-validate-replication.sql` | Comprueba jobs, estado, pendientes y que una fila nueva llegue al suscriptor |

Ejemplo (Windows, `cmd`):

```
sqlcmd -S .\MIINSTANCIA -E -i 00-prereq-check.sql
sqlcmd -S .\MIINSTANCIA -E -b -i 01-configure-distribution.sql
sqlcmd -S .\MIINSTANCIA -E -b -i 02-create-test-publication.sql -v AgentLogin="EQUIPO\usuario" AgentPassword="..."
sqlcmd -S .\MIINSTANCIA -E -b -i 03-create-test-subscription.sql -v AgentLogin="EQUIPO\usuario" AgentPassword="..."
sqlcmd -S .\MIINSTANCIA -E -i 04-validate-replication.sql
```

Después de 03 espere 1-2 minutos a que el snapshot se aplique antes de validar.

## 3. Desplegar el observador sobre el laboratorio

Desde la raíz del repositorio, en este orden: `scripts/preflight-resultsets.sql`, `database/deploy-all.sql`,
`scripts/test-permissions.sql` y `EXEC monitor.usp_collect_all;`. Valores para `test-permissions.sql`:

| Variable | Valor en el laboratorio |
| :--- | :--- |
| `DistributionDb` | `distribution` |
| `Publisher` y `Subscriber` | el nombre de su instancia (`SELECT SERVERPROPERTY('ServerName')`) |
| `PublisherDb` | `ReplTestPub` |
| `Publication` | `ReplTestPub_Pub` |
| `SubscriberDb` | `ReplTestSub` |

## 4. Probar backlog

`05-backlog-start.sql -v Rows=5000` detiene el Distribution Agent e inserta filas: la cola de comandos
pendientes crece. Ejecute `monitor.usp_collect_all` y mire el dashboard. `06-backlog-drain.sql` reanuda el
agente y la cola vuelve a 0.

## 5. Grafana contra el laboratorio (notas)

- Si Grafana corre en Docker Desktop en la misma máquina, el host de SQL Server suele ser
  `host.docker.internal` (REPL_SQL_HOST). Requiere TCP/IP habilitado en la instancia y el puerto accesible.
- La instancia nueva usa un certificado autofirmado, así que `SQL_ENCRYPT=true` probablemente falle la
  verificación. **Solo en laboratorio** use `SQL_ENCRYPT=false` y no lo lleve a producción.

## 6. Empezar de cero

`99-teardown.sql -v ConfirmLab=SI_LAB DropDistributor=NO` elimina las bases y la publicación de prueba
(`DropDistributor=SI` también elimina el Distribuidor). **Destructivo; nunca en una instancia con replicación real.**
