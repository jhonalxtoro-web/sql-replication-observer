# Problemas comunes

| Síntoma | Qué revisar |
| --- | --- |
| Eventos `WARN` y sin comandos pendientes | La cuenta no está en la lista de acceso de la publicación |
| El job falla al iniciar | Proxy habilitado para CmdExec y acceso de la cuenta al proxy |
| El job falla al ejecutar el script | Permiso de lectura de la carpeta y directiva de ejecución de PowerShell |
| Error de certificado | Instale un certificado válido; en laboratorio use `TrustServerCertificate` |
| Grafana sin datos | Valores de `.env`, TCP/IP habilitado en SQL Server y rango de tiempo del panel |
