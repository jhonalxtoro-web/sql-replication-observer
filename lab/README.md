# Laboratorio mínimo de replicación transaccional

Una sola instancia de SQL Server que actúa como **Publisher, Distributor y Subscriber** (bases distintas):
suficiente para probar el colector y los dashboards. Difiere de la topología objetivo (Distribuidor remoto),
pero los procedimientos `sp_replmonitor*` se usan igual.

> Validado en una instancia local. Los scripts operan sobre las bases y la publicación de prueba.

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
pasa a sqlcmd como variables de entorno del proceso (se eliminan al terminar).

```
powershell -ExecutionPolicy Bypass -File .\run-lab.ps1 -Server ".\MIINSTANCIA" -Stage Lab
powershell -ExecutionPolicy Bypass -File .\run-lab.ps1 -Server ".\MIINSTANCIA" -Stage Observer
powershell -ExecutionPolicy Bypass -File .\run-lab.ps1 -Server ".\MIINSTANCIA" -Stage Backlog -Rows 5000
powershell -ExecutionPolicy Bypass -File .\run-lab.ps1 -Server ".\MIINSTANCIA" -Stage Drain
```

Etapas: `Lab` (00-04), `Observer` (despliegue, acceso a la publicación, prueba de permisos y primera recolección), `All` (ambas),
`Backlog` (05), `Drain` (06), `Diagnose` (07) y `Stop` (08). Si prefiere ir a mano, siga la sección 2.

## 2. Montar la replicación (desde esta carpeta, con sqlcmd)

Cuentas: los agentes del laboratorio corren con la **cuenta del servicio SQL Server Agent**: no se pide ni se
guarda ninguna contraseña. **No use su cuenta de dominio personal** para los agentes: si la clave falla, los
agentes reintentan sin parar y el dominio **bloquea la cuenta**. Si la replicación falla,
`07-diagnose.sql` muestra el motivo; `08-stop-agents.sql` detiene los agentes.

| Orden | Script | Qué hace |
| :-: | :--- | :--- |
| 1 | `00-prereq-check.sql` | Valida versión, edición, modo mixto, nombre del servidor, Agent y permisos. **Pare si hay FAIL.** |
| 2 | `01-configure-distribution.sql` | Configura Distribuidor local y registra el Publisher |
| 3 | `02-create-test-publication.sql` | Crea `ReplTestPub` con la tabla `Pedidos`, la publicación `ReplTestPub_Pub` y el snapshot |
| 4 | `03-create-test-subscription.sql` | Crea `ReplTestSub` y la suscripción push (Distribution Agent continuo) |
| 4b | `09-fix-job-owner.sql` | Cambia el propietario de los jobs a `sa` (evita fallos si el dominio no es alcanzable) y arranca los agentes |
| 5 | `04-validate-replication.sql` | Comprueba jobs, estado, pendientes y que una fila nueva llegue al suscriptor |

Ejemplo (Windows, `cmd`):

```
sqlcmd -S .\MIINSTANCIA -E -i 00-prereq-check.sql
sqlcmd -S .\MIINSTANCIA -E -b -i 01-configure-distribution.sql
sqlcmd -S .\MIINSTANCIA -E -b -i 02-create-test-publication.sql
sqlcmd -S .\MIINSTANCIA -E -b -i 03-create-test-subscription.sql
sqlcmd -S .\MIINSTANCIA -E -i 04-validate-replication.sql
```

Después de 03 espere 1-2 minutos a que el snapshot se aplique antes de validar.

## 3. Desplegar el observador sobre el laboratorio

Ejecute `deploy-all.sql` desde `database`. Después ejecute `lab/11-grant-collector-pal.sql` en la
instancia del laboratorio y pruebe los permisos con `scripts/test-permissions.sql`. La etapa `Observer`
automatiza esos pasos y ejecuta `collector/collect.ps1`. Valores para `test-permissions.sql`:

| Variable | Valor en el laboratorio |
| :--- | :--- |
| `DistributionDb` | `distribution` |
| `Publisher` y `Subscriber` | el nombre de su instancia (`SELECT SERVERPROPERTY('ServerName')`) |
| `PublisherDb` | `ReplTestPub` |
| `Publication` | `ReplTestPub_Pub` |
| `SubscriberDb` | `ReplTestSub` |

## 4. Probar backlog

`05-backlog-start.sql -v Rows=5000` detiene el Distribution Agent e inserta filas: la cola de comandos
pendientes crece. Ejecute `collector/collect.ps1` y mire el dashboard. `06-backlog-drain.sql` reanuda el
agente y la cola vuelve a 0.

## 5. Grafana contra el laboratorio (notas)

- Si Grafana corre en Docker Desktop en la misma máquina, el host de SQL Server suele ser
  `host.docker.internal` (REPL_SQL_HOST). Requiere TCP/IP habilitado en la instancia y el puerto accesible.
- La instancia nueva usa un certificado autofirmado, así que `SQL_ENCRYPT=true` probablemente falle la
  verificación. **Solo en laboratorio** use `SQL_ENCRYPT=false` y no lo lleve a producción.

## 6. Empezar de cero

`99-teardown.sql -v ConfirmLab=SI_LAB DropDistributor=NO` elimina las bases y la publicación de prueba
(`DropDistributor=SI` también elimina el Distribuidor). **Destructivo; nunca en una instancia con replicación real.**

## 7. Programar el colector

En SQL Server Agent, configure un proxy habilitado para CmdExec con una credencial de Windows
dedicada. La cuenta del proxy necesita leer el script en disco y conectarse a SQL Server con
autenticación integrada. Dé a ese login los permisos de recolección en `ReplMonitor`, el rol
`replmonitor` en la base de distribución y acceso a la publicación para consultar el backlog.
El propietario del job debe tener `SQLAgentUserRole` en `msdb` y acceso al proxy. El instalador
se ejecuta desde una sesión con permisos para administrar SQL Agent.

```powershell
.\scripts\install-collector-job.ps1 -Server '<instancia-laboratorio>' -Proxy 'ReplMonitorCmdExec' -Owner 'SQL_RepCollector' -TrustServerCertificate -StartNow
```

El intervalo predeterminado es 5 minutos. Verifique el historial del job y compruebe que aparezcan
dos eventos nuevos con estado `OK`, uno después del arranque manual y otro después del horario.
Use `-TrustServerCertificate` para el certificado autofirmado de este laboratorio.

Para Grafana con Docker Desktop, copie `.env.example` a `.env`. Configure
`REPL_SQL_HOST=host.docker.internal`, `REPL_SQL_PORT=1433` y una versión fija de la imagen oficial
como `GRAFANA_IMAGE_TAG=13.4.0-ubuntu`. El datasource requiere modo mixto y la contraseña que
se asignó a `Grafana_ReadOnly`. Defina también una contraseña propia para
`GF_SECURITY_ADMIN_PASSWORD`. En este laboratorio, con el certificado SQL autofirmado, use
`SQL_ENCRYPT=false`.

```powershell
docker compose config --quiet
docker compose up -d
docker compose ps
Invoke-RestMethod 'http://127.0.0.1:3000/api/health'
```

Abra Grafana en `http://127.0.0.1:3000` y confirme que los dos dashboards muestran muestras del
intervalo seleccionado. La respuesta de `/api/health` solo valida el servicio de Grafana.
## 8. Prueba concurrente de UPDATE

```powershell
.\lab\test-concurrent-updates.ps1 -Transactions 12 -TrustServerCertificate
```

La corrida inserta pedidos sintéticos, espera que se repliquen y ejecuta un UPDATE por conexión.
Cada transacción cambia el monto de un pedido distinto de 10 a 11. Las filas se conservan para
comparar los resultados. En **Concurrencia de UPDATE — laboratorio**, el gráfico muestra una
barra por pedido y la tabla muestra la operación, la tabla de origen, el estado y la diferencia
de monto entre el valor esperado y el observado en el suscriptor.

La latencia es el tiempo observado entre el retorno de COMMIT y la primera lectura del nuevo
monto en el suscriptor. La resolución del sondeo es de aproximadamente 250 ms. La prueba mide
solo las transacciones sintéticas de esta corrida.
### Variante multitabla

Desde la raíz del repositorio y con el agente de distribución del laboratorio en ejecución:

```powershell
.\lab\test-concurrent-updates.ps1 -Server '<instancia-laboratorio>' -MultiArticle -Transactions 1200 -Workers 24 -ReplicationDelaySeconds 30 -TimeoutSeconds 180
```

El script agrega los artículos de laboratorio si hacen falta y espera el snapshot incremental.
La corrida validada mostró 400 UPDATE observados por artículo y cero pendientes. En Grafana,
el detalle identifica la base, el artículo de origen, el destino y la transacción sintética.
El dashboard de concurrencia comienza a recibir datos después de la primera corrida.
`-ReplicationDelaySeconds` retiene la entrega en la suscripción de prueba y reanuda el agente.