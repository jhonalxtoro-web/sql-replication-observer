# Arquitectura

El job de SQL Agent ejecuta `collector/collect.ps1` en el Distribuidor. El colector consulta
`sp_replmonitorhelppublisher`, `sp_replmonitorhelpsubscription` y
`sp_replmonitorsubscriptionpendingcmds`, y guarda las muestras en el esquema `monitor` de la base
`ReplMonitor`. Grafana lee esas tablas con un login de solo lectura.

No se consultan `MSrepl_commands` ni `MSrepl_transactions`.

- Las fechas se guardan en UTC (`CollectedAtUtc`).
- Si falla el backlog de una suscripción, se registra `WARN` y se continúa con las demás.
- Si `monitor.Config` no define la base de distribución, se autodetecta cuando hay una sola.
- Los umbrales de los paneles (backlog 1.000 / 10.000 y latencia 60 s / 300 s) son valores iniciales editables.
