# CiberStorm Zabbix Templates

Plantillas y herramientas de monitorización desarrolladas a partir de necesidades reales y compartidas con la comunidad de Zabbix.

> Community Zabbix templates for Windows security, Veeam backup monitoring and Supermicro hardware. Each project includes its own installation guide, requirements and limitations.

## Catálogo de plantillas

| Área | Plantilla | Documentación |
| --- | --- | --- |
| Seguridad Windows | IIS — NemesIIS e IIS2Bleed | [Guía / EN & ES](Windows-IIS-CVEs/README.md) · [YAML](Windows-IIS-CVEs/templates/Zabbix_IIS_CVEs_2026-12_Standalone_v2.yaml) |
| Backup | Veeam Backup & Replication 13 — HTTP y PowerShell 0.4.2 | [Guía y descargas](Veeam-v13/README.md) |
| Hardware | Supermicro X11 — ATEN/IPMI SNMP | [Guía](supermicro/x11/README.md) · [YAML](supermicro/x11/template_supermicro_x11_aten_ipmi_snmp.yaml) |
| Hardware | Supermicro X12 — ATEN/IPMI SNMP | [Guía](supermicro/x12/README.md) · [YAML](supermicro/x12/template_supermicro_x12_aten_ipmi_snmp.yaml) |

## Seguridad Windows — IIS CVEs

**Nueva plantilla:** respuesta a las vulnerabilidades de diciembre de 2026 CVE-2026-142748 (NemesIIS) y CVE-2026-145705 (IIS2Bleed). Detecta la presencia de IIS, comprueba los niveles de parche de Windows y de las DLL de ASP.NET, y genera alertas en Zabbix. Es independiente de otras plantillas personalizadas y no necesita APIs externas.

[Descargar YAML](Windows-IIS-CVEs/templates/Zabbix_IIS_CVEs_2026-12_Standalone_v2.yaml) · [Instalación, estados y limitaciones](Windows-IIS-CVEs/README.md)

Se trata de una ayuda de monitorización del parcheado, no de un escáner completo ni de una garantía de ausencia de compromiso. Solo cubre las dos CVE indicadas. Prueba la importación y la recuperación de alertas en tu entorno antes de desplegarla.

## Backup — Veeam Backup & Replication 13

La variante HTTP negocia la revisión REST para Veeam 13.0 y 13.1. La variante PowerShell 0.4.2 usa el agente local de Zabbix para consultar Veeam 13.2 en Windows.

| Variante | Descarga | Guía |
| --- | --- | --- |
| HTTP v13, sin sesiones (recomendada) | [YAML](Veeam-v13/templates/template_veeam_backup_replication_http_v13_sessions_disabled.yaml) | [Guía HTTP](Veeam-v13/README_HTTP_V13.md) |
| HTTP v13, con sesiones | [YAML](Veeam-v13/templates/template_veeam_backup_replication_http_v13.yaml) | [Guía HTTP](Veeam-v13/README_HTTP_V13.md) |
| PowerShell 0.4.2 para VBR 13.2 | [ZIP completo](https://github.com/rubencastello1990/ciberstorm-zbx-templates/raw/refs/heads/main/Veeam-v13/downloads/CiberStorm-Veeam-13.2-PowerShell-Zabbix-7.4-v0.4.2.zip) · [YAML](Veeam-v13/templates/template_veeam_backup_replication_powershell.yaml) | [Guía PowerShell](Veeam-v13/README_POWERSHELL.md) |

Las dos variantes HTTP comparten nombre y UUID: elige una sola, ya que importar la otra sobrescribe la configuración. La variante sin sesiones evita la consulta a /api/v1/sessions. Todo el material de Veeam, incluidos scripts y procedencia, está en [Veeam-v13/](Veeam-v13/).

### Veeam PowerShell 0.4.2 para Zabbix 7.4

[Descargar ZIP 0.4.2](https://github.com/rubencastello1990/ciberstorm-zbx-templates/raw/refs/heads/main/Veeam-v13/downloads/CiberStorm-Veeam-13.2-PowerShell-Zabbix-7.4-v0.4.2.zip) · [Guía de instalación, exclusiones y diagnóstico](Veeam-v13/README_POWERSHELL.md)

El [instalador de Windows](Veeam-v13/Install-VeeamZabbix.ps1) detecta Agent y Agent 2, sus rutas personalizadas y las directivas `Include`. Incluye diagnóstico sin cambios, copia de seguridad, validación y recuperación ante fallos. Si hay varias instancias, selecciona una con `-ServiceName`. Consulta la [guía de instalación y confianza TLS](Veeam-v13/README_POWERSHELL.md). La instalación manual sigue disponible.

**Novedad de la 0.4.2**. Al instalar con una cuenta que ya puede conectar con Veeam, el instalador obtiene la huella SHA-256 del servidor y la comprueba en `127.0.0.1:443`. Configura automáticamente las dos claves. Si Veeam pide confirmar el certificado al agente, el colector comprueba la huella, reintenta una sola vez y contrasta el certificado con la sesión antes de leer datos. Sin una referencia segura utiliza la validación nativa. Consulta la guía para los límites de esta comprobación y la renovación.

SHA-256 del ZIP 0.4.2 `f33a94de1debcf3db7507d46244c034ae68e065537b10ad904a3a83dedfb2aec`

El panel **Veeam · Copias y servicios** incluye la página **Protección de máquinas virtuales**. Cada seis horas el agente consulta el inventario de VMware e Hyper-V y los puntos de restauración visibles en Veeam 13.2. Incluye las máquinas encendidas que nunca se han añadido a un trabajo. Los trabajos, Backup Copy, repositorios y servicios mantienen su sondeo de cinco minutos.

| Aviso por VM | Cuándo se genera |
| --- | --- |
| Información · Sin copia | La VM no tiene un punto de backup válido disponible. |
| Información · Copia antigua | La última copia disponible supera los 90 días. Ajusta `{$VEEAM.VM.BACKUP.MAX.DAYS}` por host. |
| Información · Warning | La tarea de esa VM en la sesión que produjo la última copia terminó con `Warning`. Un aviso general del trabajo no se traslada a todas sus VM. |

Los tres avisos admiten reconocimiento y cierre manual. El panel mantiene visibles las máquinas afectadas aunque cierres el aviso. Usa `{$VEEAM.VM.EXCLUDE}` para excluir nombres exactos o identificadores separados por punto y coma. Revisa la hora y el estado del inventario antes de interpretar los totales.

#### Actualizar desde la plantilla PowerShell anterior

1. **Prepara un piloto.** Exporta la plantilla y guarda el script y la configuración actuales. Verifica los [requisitos de consola, PowerShell 7 x64 y permisos](Veeam-v13/README_POWERSHELL.md). Comprueba que la cuenta del servicio ve el inventario y los backups que quieres controlar.
2. **Actualiza cada servidor Veeam 13.2.** Descarga el ZIP, comprueba su SHA-256 y extrae el contenido. Revisa las rutas con `.\Install-VeeamZabbix.ps1 -CheckOnly` y ejecuta `.\Install-VeeamZabbix.ps1` como administrador. Desde 0.1.0 hasta 0.4.1 utiliza el instalador completo con una cuenta autorizada en VBR. No se requieren tareas programadas, cambios de cuenta ni introducir la huella a mano en la instalación normal.
3. **Actualiza Zabbix.** Importa el [YAML](Veeam-v13/templates/template_veeam_backup_replication_powershell.yaml) en **Recopilación de datos → Plantillas**. Activa **Actualizar existentes** y **Crear nuevos**, incluidos los dashboards. Mantén **Eliminar ausentes** desmarcado. Revisa la vista previa y conserva los vínculos. La actualización afecta a todos los hosts vinculados.
4. **Valida la migración.** En **Últimos datos** comprueba la versión `0.4.2`, la conexión a 1 y `veeam.ps.errors` vacío. Ejecuta `veeam.ps.inventory` y repite el sondeo tras el descubrimiento. Revisa `veeam.ps.inventory.status`, las dos páginas del panel y el histórico de un ítem existente. Si necesitas notificaciones, comprueba que las acciones incluyen la severidad Información.

La [guía de PowerShell](Veeam-v13/README_POWERSHELL.md) explica los límites de la identificación, las lecturas parciales y la reversión. Se han probado el intercambio TLS local con certificados temporales, el instalador y el colector con servicios simulados y la estructura de la plantilla. Queda pendiente el piloto con Veeam 13.2 y Zabbix 7.4.

## Hardware — Supermicro

Plantillas SNMP para BMC ATEN/IPMI de servidores [X11](supermicro/x11/README.md) y [X12](supermicro/x12/README.md). Cada guía recoge requisitos, configuración del host y diagnóstico de sensores y almacenamiento.

## Cómo empezar

1. Elige la plantilla del catálogo y lee su guía.
2. Descarga el archivo YAML e impórtalo desde **Data collection → Templates → Import**.
3. Comprueba los requisitos de versión, macros, permisos y claves de ítems.
4. Vincula primero un host no crítico y verifica métricas, alertas y recuperación antes del despliegue general.

## Validación y contribuciones

El repositorio incluye validación estática de las plantillas Veeam e IIS, además de comprobaciones específicas de variantes Veeam y sintaxis PowerShell en CI. Para ejecutar la validación local:

```sh
python -m pip install -r requirements-dev.txt
python tools/validate_templates.py
```

Para probar el colector, las alertas y el panel con datos ficticios, utiliza PowerShell 7 x64 (7.6.3 o posterior), Python con PyYAML y Node.js.

```powershell
pwsh -NoProfile -NonInteractive -File tools/test-veeam-collector.ps1
# Solo en Windows, con servicios simulados
pwsh -NoProfile -NonInteractive -File tools/test-veeam-installer.ps1
# Intercambio TLS local con certificados de prueba
pwsh -NoProfile -NonInteractive -File tools/test-veeam-tls.ps1
python tools/test-veeam-inventory.py
```

La validación estática no sustituye una prueba de importación en Zabbix ni las pruebas contra los productos monitorizados.

Puedes abrir una incidencia o enviar un pull request. Elimina antes cualquier nombre de cliente, dirección, credencial, ruta identificativa o dato de tu infraestructura. Consulta [CONTRIBUTING.md](CONTRIBUTING.md) y [SECURITY.md](SECURITY.md).

## Sobre CiberStorm y licencia

Somos [CiberStorm](https://www.ciberstorm.com), un MSP especializado en IT, monitorización y ciberseguridad. Publicamos herramientas desarrolladas o adaptadas para facilitar una monitorización práctica y reutilizable.

El repositorio se distribuye bajo [GNU AGPL v3](LICENSE). La plantilla HTTP de Veeam deriva de Zabbix 7.4-0; su procedencia y copia original están en [Veeam-v13/upstream/](Veeam-v13/upstream/).
