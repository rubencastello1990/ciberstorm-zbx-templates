# CiberStorm Zabbix Templates

Plantillas y herramientas de monitorización desarrolladas a partir de necesidades reales y compartidas con la comunidad de Zabbix.

> Community Zabbix templates for Windows security, Veeam backup monitoring and Supermicro hardware. Each project includes its own installation guide, requirements and limitations.

## Catálogo de plantillas

| Área | Plantilla | Documentación |
| --- | --- | --- |
| Seguridad Windows | IIS — NemesIIS e IIS2Bleed | [Guía / EN & ES](Windows-IIS-CVEs/README.md) · [YAML](Windows-IIS-CVEs/templates/Zabbix_IIS_CVEs_2026-12_Standalone_v2.yaml) |
| Backup | Veeam Backup & Replication 13 — HTTP y PowerShell 0.3.0 | [Guía y descargas](Veeam-v13/README.md) |
| Hardware | Supermicro X11 — ATEN/IPMI SNMP | [Guía](supermicro/x11/README.md) · [YAML](supermicro/x11/template_supermicro_x11_aten_ipmi_snmp.yaml) |
| Hardware | Supermicro X12 — ATEN/IPMI SNMP | [Guía](supermicro/x12/README.md) · [YAML](supermicro/x12/template_supermicro_x12_aten_ipmi_snmp.yaml) |

## Seguridad Windows — IIS CVEs

**Nueva plantilla:** respuesta a las vulnerabilidades de diciembre de 2026 CVE-2026-142748 (NemesIIS) y CVE-2026-145705 (IIS2Bleed). Detecta la presencia de IIS, comprueba los niveles de parche de Windows y de las DLL de ASP.NET, y genera alertas en Zabbix. Es independiente de otras plantillas personalizadas y no necesita APIs externas.

[Descargar YAML](Windows-IIS-CVEs/templates/Zabbix_IIS_CVEs_2026-12_Standalone_v2.yaml) · [Instalación, estados y limitaciones](Windows-IIS-CVEs/README.md)

Se trata de una ayuda de monitorización del parcheado, no de un escáner completo ni de una garantía de ausencia de compromiso. Solo cubre las dos CVE indicadas. Prueba la importación y la recuperación de alertas en tu entorno antes de desplegarla.

## Backup — Veeam Backup & Replication 13

La variante HTTP negocia la revisión REST para Veeam 13.0 y 13.1. La variante PowerShell 0.3.0 usa el agente local de Zabbix para consultar Veeam 13.2 en Windows.

| Variante | Descarga | Guía |
| --- | --- | --- |
| HTTP v13, sin sesiones (recomendada) | [YAML](Veeam-v13/templates/template_veeam_backup_replication_http_v13_sessions_disabled.yaml) | [Guía HTTP](Veeam-v13/README_HTTP_V13.md) |
| HTTP v13, con sesiones | [YAML](Veeam-v13/templates/template_veeam_backup_replication_http_v13.yaml) | [Guía HTTP](Veeam-v13/README_HTTP_V13.md) |
| PowerShell 0.3.0 para VBR 13.2 | [ZIP completo](https://github.com/rubencastello1990/ciberstorm-zbx-templates/raw/refs/heads/main/Veeam-v13/downloads/CiberStorm-Veeam-13.2-PowerShell-Zabbix-7.4-v0.3.0.zip) · [YAML](Veeam-v13/templates/template_veeam_backup_replication_powershell.yaml) | [Guía PowerShell](Veeam-v13/README_POWERSHELL.md) |

Las dos variantes HTTP comparten nombre y UUID: elige una sola, ya que importar la otra sobrescribe la configuración. La variante sin sesiones evita la consulta a /api/v1/sessions. Todo el material de Veeam, incluidos scripts y procedencia, está en [Veeam-v13/](Veeam-v13/).

### Veeam PowerShell 0.3.0 para Zabbix 7.4

[Descargar ZIP de la versión 0.3.0](https://github.com/rubencastello1990/ciberstorm-zbx-templates/raw/refs/heads/main/Veeam-v13/downloads/CiberStorm-Veeam-13.2-PowerShell-Zabbix-7.4-v0.3.0.zip) · [Guía de instalación y diagnóstico](Veeam-v13/README_POWERSHELL.md)

El paquete incluye la plantilla, el script y la configuración del agente para **Veeam Backup & Replication 13.2 en Windows**. El panel **Veeam · Copias y servicios** reúne las incidencias, el resultado de los trabajos, los servicios críticos y el espacio libre por repositorio.

- **Backup Copy** comparte descubrimiento y alertas con los demás trabajos. Las copias se identifican por ID para evitar duplicados. Si filtras por tipo de trabajo, incluye `BackupCopy`.
- La supervisión de **servicios críticos** genera una alerta alta cuando `VeeamBackupSvc` está ausente o fuera de servicio. Los auxiliares seleccionados con inicio automático generan aviso tras dos sondeos consecutivos fuera de servicio.
- **Plataforma y almacenamiento.** El colector identifica mejor los trabajos de VMware e Hyper-V. Si un repositorio deja de informar de su capacidad, se mantiene el último porcentaje válido y se avisa tras dos lecturas inválidas.

#### Actualizar desde la plantilla PowerShell anterior

Puedes pasar directamente a la 0.3.0. **Importar solo el YAML deja el script anterior en los servidores.** Las plantillas HTTP siguen su propio proceso de actualización.

| Versión instalada | Cambios en cada servidor Veeam 13.2 |
| --- | --- |
| 0.1.0 con Windows PowerShell 5.1 | Sustituye el script y la definición de `veeam.ps.metrics` por la del paquete. Comprueba las rutas a `pwsh.exe` y al script. Reinicia el servicio del agente. |
| 0.2.0 con PowerShell 7 y `-Vbr13` | Sustituye el script en su ruta actual. Si la configuración sigue igual, el agente lo cargará en el siguiente sondeo sin reiniciar. |

1. **Prepara un piloto.** Exporta la plantilla activa y guarda el script y la configuración anteriores fuera del directorio de inclusiones. Verifica la consola Veeam 13.2, PowerShell 7 x64 (mínimo 7.6.3 para este colector) y la conexión con la identidad del servicio. Consulta los [requisitos de permisos y TLS](Veeam-v13/README_POWERSHELL.md) antes de continuar.
2. **Actualiza Zabbix.** En **Recopilación de datos → Plantillas → Importar**, selecciona el [YAML](Veeam-v13/templates/template_veeam_backup_replication_powershell.yaml). Activa **Actualizar existentes** y **Crear nuevos**, incluidos los dashboards. Deja **Eliminar ausentes** desmarcado. Confirma que la vista previa actualiza `Veeam Backup and Replication by PowerShell` y conserva los vínculos. La actualización afecta a todos los hosts vinculados.
3. **Actualiza el agente** según la tabla con el [script](Veeam-v13/scripts/veeam-ps-metrics.ps1) y, cuando corresponda, el [UserParameter](Veeam-v13/zabbix_agentd.d/veeam-powershell.conf). Mantén una única definición de la clave y comprueba el tiempo de espera de 30 segundos.
4. **Valida dos sondeos en el piloto.** En **Últimos datos**, comprueba que `veeam.ps.collector.version` indica `0.3.0`, `veeam.ps.connection` vale `1` y `veeam.ps.errors` está vacío. Contrasta los trabajos, servicios y repositorios con Veeam. Abre el panel del host y comprueba que un ítem existente conserva su histórico antes de extender el cambio.

La [guía de PowerShell](Veeam-v13/README_POWERSHELL.md) incluye las pruebas, el diagnóstico y la reversión. La versión se ha comprobado con validación estática y datos simulados. Falta confirmar la importación y la recogida en un entorno real con Veeam 13.2.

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

Para probar el colector de Veeam con datos ficticios, ejecuta en PowerShell 7 x64 (7.6.3 o posterior) el siguiente comando.

```powershell
pwsh -NoProfile -NonInteractive -File tools/test-veeam-collector.ps1
```

La validación estática no sustituye una prueba de importación en Zabbix ni las pruebas contra los productos monitorizados.

Puedes abrir una incidencia o enviar un pull request. Elimina antes cualquier nombre de cliente, dirección, credencial, ruta identificativa o dato de tu infraestructura. Consulta [CONTRIBUTING.md](CONTRIBUTING.md) y [SECURITY.md](SECURITY.md).

## Sobre CiberStorm y licencia

Somos [CiberStorm](https://www.ciberstorm.com), un MSP especializado en IT, monitorización y ciberseguridad. Publicamos herramientas desarrolladas o adaptadas para facilitar una monitorización práctica y reutilizable.

El repositorio se distribuye bajo [GNU AGPL v3](LICENSE). La plantilla HTTP de Veeam deriva de Zabbix 7.4-0; su procedencia y copia original están en [Veeam-v13/upstream/](Veeam-v13/upstream/).
