# Pruebas en GitHub Codespaces

Entorno desechable: SQL Server 2022 para Linux y Grafana. Use solo datos inventados.

1. Abra un Codespace en esta rama (si ya estaba abierto, ejecute *Codespaces: Rebuild Container*).
2. Ejecute `bash codespaces/probar.sh`.
3. Abra el puerto 3000 desde la pestaña *Ports*. Déjelo privado.
4. Al terminar: `docker compose -f codespaces/docker-compose.yml --env-file codespaces/.env down -v` y detenga o borre el Codespace.

No prueba `install.ps1`, el acceso con cuenta Windows ni el job del colector (SQL Agent en Linux no ejecuta CmdExec).
