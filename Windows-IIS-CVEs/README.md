# Windows IIS CVE Detection

Standalone community template for Zabbix 7.4 — December 2026.

Developed by [CiberStorm](https://www.ciberstorm.com) to help administrators prioritize Windows Server patching across their monitored infrastructure.

**[Download the YAML template](templates/Zabbix_IIS_CVEs_2026-12_Standalone_v2.yaml)** · [Repository home](../README.md)

## English

### Scope

| Check | Purpose |
| --- | --- |
| IIS / W3SVC | Identify Windows hosts with the IIS web service installed. |
| CVE-2026-142748 (NemesIIS) | Compare selected ASP.NET / .NET Framework System.Web.dll file versions against the template's patch thresholds. |
| CVE-2026-145705 (IIS2Bleed) | Compare the local Windows build and update build revision (UBR) against the template's patch thresholds. |

The template contains four items, two HIGH triggers and two value maps. Registry, WMI and service checks run through the Windows Zabbix agent; JavaScript preprocessing runs in Zabbix. No custom agent scripts, external API, separate Windows BUILD template or credentials are required.

### Installation

1. Download the YAML file above. In Zabbix 7.4, open **Data collection → Templates → Import** and import the file.
2. Link **Windows IIS CVE Detection - December 2026 Standalone** to one non-critical Windows Server host with compatible passive Zabbix agent checks.
3. In **Monitoring → Latest data**, review all four items, their timestamps and the value maps. Check that the values match the server's actual patch state.
4. Test recovery on a known patched system and verify that a system without IIS does not generate an IIS-scoped vulnerability alert.
5. Roll out to other Windows Server hosts only after validation. If an item key already exists on a host, resolve the duplicate before linking. Do not link the original internal IIS CVE template at the same time.

### Read the results

| CVE status | Meaning |
| --- | --- |
| 0 — PATCHED | Selected on-disk versions or build meet the configured threshold. |
| 1 — VULNERABLE | A checked version is below the configured threshold. |
| 2 — NO FIX AVAILABLE | Legacy platform with no fix listed in the template; review manually. |
| 3 — UNKNOWN | Unrecognized, incomplete or invalid data; review manually. |

IIS Detection: 0 = running, 6 = stopped, 255 = service not installed; other values are service states, including 7 = unknown. The two CVE triggers are limited to IIS service states 0–6. Recovery requires a patched result or confirmation that W3SVC does not exist. Missing or stale data is not evidence of patching.

### Important limitations

- This is a defensive patch-level monitoring aid, not an exploit test, full vulnerability scanner, compromise assessment or compliance certification.
- The export targets Zabbix 7.4 and has been statically checked; this public standalone export has not been import-tested against a live Zabbix server. Test locally before production deployment.
- DLL queries assume a 64-bit Windows Server installation in C:\Windows. They inspect selected files on disk, not all .NET copies, loaded modules or reboot state. Confirm the installed OS/.NET branch and applicable Microsoft updates independently.
- HTTP.sys can be used without IIS. This IIS-scoped template does not cover that wider exposure.
- Only the two named CVEs are covered; it does not assess CVE-2026-105519 or other later updates. Apply all applicable security updates even when a monitored status reads PATCHED.

### References

- [Microsoft Security Update Guide — CVE-2026-142748](https://msrc.microsoft.com/update-guide/vulnerability/CVE-2026-142748)
- [Microsoft Security Update Guide — CVE-2026-145705](https://msrc.microsoft.com/update-guide/vulnerability/CVE-2026-145705)
- [CERT-EU advisory 2026-024](https://cert.europa.eu/publications/security-advisories/2026-024/)
- [Zabbix 7.4 Windows agent keys](https://www.zabbix.com/documentation/7.4/en/manual/config/items/itemtypes/zabbix_agent/win_keys)

## Español

Plantilla independiente para identificar servidores IIS y comprobar los niveles de parcheado de NemesIIS e IIS2Bleed. No requiere nuestra plantilla Windows BUILD, credenciales ni conexiones a APIs externas.

Descarga el YAML, impórtalo desde **Data collection → Templates → Import** y vincúlalo primero a un servidor de pruebas. Revisa **Monitoring → Latest data**: los estados de las CVE son 0 (umbral de parche cumplido), 1 (por debajo del umbral), 2 (sin corrección contemplada) y 3 (desconocido). Comprueba las alertas y su recuperación antes del despliegue general.

Esta versión verifica niveles de parche, no posibles intrusiones ni todas las vulnerabilidades de IIS. Una lectura desconocida o sin datos requiere revisión. Consulta las limitaciones y referencias anteriores.

## Contributions / Colaboraciones

Feedback and pull requests are welcome. Remove all real hostnames, addresses, credentials and client information before sharing diagnostic output. See [CONTRIBUTING.md](../CONTRIBUTING.md) and [SECURITY.md](../SECURITY.md). Licensed under the repository's [GNU AGPL v3](../LICENSE).
