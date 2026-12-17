# Veeam Backup & Replication 13 para Zabbix

Plantillas comunitarias de CiberStorm para monitorizar Veeam Backup & Replication 13 desde Zabbix 7.4 o posterior.

## Qué plantilla elegir

- **Recomendada:** [HTTP v13 sin sesiones](templates/template_veeam_backup_replication_http_v13_sessions_disabled.yaml). Reduce carga y ruido evitando la consulta a `/api/v1/sessions`.
- **HTTP con sesiones:** [HTTP v13 completa](templates/template_veeam_backup_replication_http_v13.yaml). Úsala si necesitas descubrir y monitorizar sesiones recientes.
- **PowerShell 0.4.2 para VBR 13.2 en Windows.** [Descarga el ZIP](https://github.com/rubencastello1990/ciberstorm-zbx-templates/raw/refs/heads/main/Veeam-v13/downloads/CiberStorm-Veeam-13.2-PowerShell-Zabbix-7.4-v0.4.2.zip) con la [plantilla](templates/template_veeam_backup_replication_powershell.yaml), el [script](scripts/veeam-ps-metrics.ps1) y las [dos claves del agente](zabbix_agentd.d/veeam-powershell.conf).

Las dos variantes HTTP comparten nombre y UUID. Importa solamente una; importar la segunda actualiza y sustituye la configuración de la primera.

## Migración a PowerShell 0.4.2

El [instalador de Windows](Install-VeeamZabbix.ps1) detecta Agent y Agent 2, sus rutas personalizadas y las directivas `Include`. Incluye diagnóstico sin cambios, copia de seguridad, validación y recuperación ante fallos. Si hay varias instancias, selecciona una con `-ServiceName`. Consulta la [guía de instalación y confianza TLS](README_POWERSHELL.md). La instalación manual sigue disponible.

**Novedad de la 0.4.2**. Al instalar con una cuenta que ya puede conectar con Veeam, el instalador obtiene la huella SHA-256 del servidor y la comprueba en `127.0.0.1:443`. Configura automáticamente las dos claves. Si Veeam pide confirmar el certificado al agente, el colector comprueba la huella, reintenta una sola vez y contrasta el certificado con la sesión antes de leer datos. Sin una referencia segura utiliza la validación nativa. Consulta la guía para los límites de esta comprobación y la renovación.

SHA-256 del ZIP 0.4.2 `f33a94de1debcf3db7507d46244c034ae68e065537b10ad904a3a83dedfb2aec`

La página **Protección de máquinas virtuales** cubre VMware e Hyper-V. Cada seis horas busca VM encendidas sin copia, con una copia de más de 90 días o con un Warning en su última copia. Los tres avisos son informativos, admiten cierre manual y se pueden excluir máquinas concretas. El panel original y el sondeo de cinco minutos se mantienen.

1. Exporta la plantilla y guarda los ficheros del agente. Verifica con un piloto los [requisitos y las exclusiones](README_POWERSHELL.md).
2. **Actualiza cada servidor Veeam 13.2.** Descarga el ZIP, comprueba su SHA-256 y extrae el contenido. Revisa las rutas con `.\Install-VeeamZabbix.ps1 -CheckOnly` y ejecuta `.\Install-VeeamZabbix.ps1` como administrador. Desde 0.1.0 hasta 0.4.1 utiliza el instalador completo con una cuenta autorizada en VBR. No se requieren tareas programadas, cambios de cuenta ni introducir la huella a mano en la instalación normal.
3. Importa el YAML de PowerShell con **Actualizar existentes** y **Crear nuevos**, incluidos los dashboards. Deja **Eliminar ausentes** desmarcado y conserva los vínculos. Comprueba los cambios antes de confirmar porque afectan a todos los hosts vinculados.
4. Ejecuta el inventario dos veces, la segunda tras el descubrimiento. Comprueba `veeam.ps.inventory.status` y las dos páginas de **Veeam · Copias y servicios**. Sigue la [prueba de aceptación](README_POWERSHELL.md#prueba-de-aceptación).

## Documentación

- [Instalación y funcionamiento de HTTP v13](README_HTTP_V13.md)
- [Instalación y funcionamiento de PowerShell](README_POWERSHELL.md)
- [Procedencia de la plantilla de referencia](upstream/README.md)

## Contenido

- [`templates/`](templates/): plantillas YAML listas para importar.
- [`tools/`](tools/): comprobación directa de los endpoints REST de Veeam.
- [`scripts/`](scripts/): colector local de la variante PowerShell.
- [`zabbix_agentd.d/`](zabbix_agentd.d/): ejemplo de `UserParameter` para Zabbix Agent y Agent2.
- [`upstream/`](upstream/): copia verificable de la plantilla oficial usada como punto de partida.

## Antes de producción

Prueba la importación en una instancia Zabbix 7.4 y vincula primero la plantilla a un host no crítico. Revisa las macros, permisos de la cuenta Veeam, certificados TLS y umbrales antes de activar alertas en producción.

Desarrollado y mantenido por [CiberStorm](https://www.ciberstorm.com) para compartir monitorización práctica y reutilizable con la comunidad.
