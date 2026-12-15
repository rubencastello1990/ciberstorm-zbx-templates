# CiberStorm Zabbix Templates

Plantillas y herramientas de monitorización desarrolladas a partir de necesidades reales y compartidas con la comunidad de Zabbix.

> Community Zabbix templates for Windows security, Veeam backup monitoring and Supermicro hardware. Each project includes its own installation guide, requirements and limitations.

## Catálogo de plantillas

| Área | Plantilla | Documentación |
| --- | --- | --- |
| Seguridad Windows | IIS — NemesIIS e IIS2Bleed | [Guía / EN & ES](Windows-IIS-CVEs/README.md) · [YAML](Windows-IIS-CVEs/templates/Zabbix_IIS_CVEs_2026-12_Standalone_v2.yaml) |
| Backup | Veeam Backup & Replication 13 — HTTP y PowerShell | [Guía y descargas](Veeam-v13/README.md) |
| Hardware | Supermicro X11 — ATEN/IPMI SNMP | [Guía](supermicro/x11/README.md) · [YAML](supermicro/x11/template_supermicro_x11_aten_ipmi_snmp.yaml) |
| Hardware | Supermicro X12 — ATEN/IPMI SNMP | [Guía](supermicro/x12/README.md) · [YAML](supermicro/x12/template_supermicro_x12_aten_ipmi_snmp.yaml) |

## Seguridad Windows — IIS CVEs

**Nueva plantilla:** respuesta a las vulnerabilidades de diciembre de 2026 CVE-2026-142748 (NemesIIS) y CVE-2026-145705 (IIS2Bleed). Detecta la presencia de IIS, comprueba los niveles de parche de Windows y de las DLL de ASP.NET, y genera alertas en Zabbix. Es independiente de otras plantillas personalizadas y no necesita APIs externas.

[Descargar YAML](Windows-IIS-CVEs/templates/Zabbix_IIS_CVEs_2026-12_Standalone_v2.yaml) · [Instalación, estados y limitaciones](Windows-IIS-CVEs/README.md)

Se trata de una ayuda de monitorización del parcheado, no de un escáner completo ni de una garantía de ausencia de compromiso. Solo cubre las dos CVE indicadas. Prueba la importación y la recuperación de alertas en tu entorno antes de desplegarla.

## Backup — Veeam Backup & Replication 13

Dos implementaciones independientes: la variante HTTP para Veeam 13.0 y 13.1 (con negociación de revisión REST) y la variante PowerShell legacy para instalaciones sin API REST disponible.

| Variante | Descarga | Guía |
| --- | --- | --- |
| HTTP v13, sin sesiones (recomendada) | [YAML](Veeam-v13/templates/template_veeam_backup_replication_http_v13_sessions_disabled.yaml) | [Guía HTTP](Veeam-v13/README_HTTP_V13.md) |
| HTTP v13, con sesiones | [YAML](Veeam-v13/templates/template_veeam_backup_replication_http_v13.yaml) | [Guía HTTP](Veeam-v13/README_HTTP_V13.md) |
| PowerShell legacy | [YAML](Veeam-v13/templates/template_veeam_backup_replication_powershell.yaml) | [Guía PowerShell](Veeam-v13/README_POWERSHELL.md) |

Las dos variantes HTTP comparten nombre y UUID: elige una sola, ya que importar la otra sobrescribe la configuración. La variante sin sesiones evita la consulta a /api/v1/sessions. Todo el material de Veeam, incluidos scripts y procedencia, está en [Veeam-v13/](Veeam-v13/).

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

La validación estática no sustituye una prueba de importación en Zabbix ni las pruebas contra los productos monitorizados.

Puedes abrir una incidencia o enviar un pull request. Elimina antes cualquier nombre de cliente, dirección, credencial, ruta identificativa o dato de tu infraestructura. Consulta [CONTRIBUTING.md](CONTRIBUTING.md) y [SECURITY.md](SECURITY.md).

## Sobre CiberStorm y licencia

Somos [CiberStorm](https://www.ciberstorm.com), un MSP especializado en IT, monitorización y ciberseguridad. Publicamos herramientas desarrolladas o adaptadas para facilitar una monitorización práctica y reutilizable.

El repositorio se distribuye bajo [GNU AGPL v3](LICENSE). La plantilla HTTP de Veeam deriva de Zabbix 7.4-0; su procedencia y copia original están en [Veeam-v13/upstream/](Veeam-v13/upstream/).
