#!/usr/bin/env bash
# Monta replicacion de prueba, despliega el observador y genera una cola visible en Grafana.
set -euo pipefail
cd "$(dirname "$0")"

if [ ! -f .env ]; then
  new() { echo "Aa1-$(openssl rand -hex 12)"; }
  url="http://localhost:3000"
  [ -n "${CODESPACE_NAME:-}" ] && url="https://${CODESPACE_NAME}-3000.${GITHUB_CODESPACES_PORT_FORWARDING_DOMAIN}"
  printf 'SA_PASSWORD=%s\nCollectorPassword=%s\nGrafanaPassword=%s\nGF_PASSWORD=%s\nGF_ROOT_URL=%s\n' \
    "$(new)" "$(new)" "$(new)" "$(new)" "$url" > .env
fi
set -a; . ./.env; set +a

q() { # q <carpeta> <args de sqlcmd...>
  local dir=$1; shift
  docker compose exec -T -w "/repo/$dir" \
    -e SQLCMDPASSWORD="$SA_PASSWORD" -e SA_PASSWORD -e CollectorPassword -e GrafanaPassword \
    -e DistributionDb=distribution sql /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -b "$@"
}
collect() {
  pwsh -NoProfile -Command '$p = ConvertTo-SecureString $env:CollectorPassword -AsPlainText -Force
    ../collector/collect.ps1 -Server "localhost,1433" -TrustServerCertificate -Credential ([pscredential]::new("SQL_RepCollector", $p))'
}

docker compose up -d
echo "Esperando a SQL Server..."
for i in $(seq 1 60); do q codespaces -Q "SELECT 1" >/dev/null 2>&1 && break; sleep 3; done
docker compose exec -T sql mkdir -p /var/opt/mssql/data/ReplData

echo "== Replicacion";  q codespaces -i replicacion.sql; sleep 60
echo "== Observador";   q database -i deploy-all.sql
q lab -i 11-grant-collector-pal.sql
echo "== Permisos"
q scripts -i test-permissions.sql -v CollectorLogin=SQL_RepCollector Publisher=sqlrepl \
  PublisherDb=ReplTestPub Publication=ReplTestPub_Pub Subscriber=sqlrepl SubscriberDb=ReplTestSub
echo "== Purga"; q database -i 07-purge-job.sql -v CollectorWindowsAccount=SQL_RepCollector
q database -Q "EXEC msdb.dbo.sp_start_job @job_name=N'ReplMonitor - purge history'"
echo "== Muestra inicial"; collect
echo "== Cola de 5000 filas"; q lab -i 05-backlog-start.sql -v Rows=5000; sleep 30; collect
sleep 30; q lab -i 06-backlog-drain.sql; sleep 60; collect
echo "== Resultado"
q codespaces -Q "SELECT CollectedAtUtc, PendingCmdCount FROM ReplMonitor.monitor.PendingCommands ORDER BY 1;
SELECT j.name, h.run_status, LEFT(h.message,200) FROM msdb.dbo.sysjobhistory h JOIN msdb.dbo.sysjobs j ON j.job_id=h.job_id WHERE j.name LIKE N'ReplMonitor%'"
echo "Grafana: $GF_ROOT_URL (usuario admin; contrasena GF_PASSWORD en codespaces/.env)"
