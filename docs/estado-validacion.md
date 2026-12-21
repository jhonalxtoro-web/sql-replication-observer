# Estado de validación

| Componente | Estado |
| --- | --- |
| Réplica de laboratorio, recolección manual y conexión de Grafana | Validado en laboratorio |
| Carga de 1.200 UPDATE (latencia máxima 44,0 s con 30 s de retención simulada) | Validado en laboratorio |
| `install.ps1`, `uninstall.ps1` y scripts `05`, `06`, `07` y `uninstall.sql` | Sin ejecutar contra SQL Server |
| `02-procedures.sql` y `test-permissions.sql` tras la limpieza | Sin ejecutar contra SQL Server |
| Job programado y job de purga | Sin validar |
| Distribuidor remoto | Sin validar |
