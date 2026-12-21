# Copie como install.config.psd1 (no se versiona) y ajuste los valores.
@{
    Distributor             = 'SERVIDOR\INSTANCIA'
    DistributionDb          = 'distribution'
    # Cuenta de dominio dedicada (no personal) que ejecuta el colector
    CollectorWindowsAccount = 'DOMINIO\svc_replmonitor'
    # Proxy CmdExec de SQL Server Agent, ya creado con esa cuenta
    JobProxy                = 'ReplMonitorCmdExec'
    IntervalMinutes         = 5
    # $true solo si el certificado de SQL Server es autofirmado (laboratorio)
    TrustServerCertificate  = $false
    Publications            = @(
        @{ Publisher = 'SERVIDOR\INSTANCIA'; Database = 'MiBase'; Publication = 'MiPublicacion' }
    )
}
