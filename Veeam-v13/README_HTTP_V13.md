# Veeam Backup and Replication 13.0/13.1 by HTTP

Fork comunitario del template oficial de Zabbix 7.4-0 para Veeam Backup & Replication, compatible con las revisiones REST `1.3-rev0`, `1.3-rev1` y `1.3-rev2`. No es una plantilla oficial de Zabbix ni de Veeam.

## Ficheros

- `templates/template_veeam_backup_replication_http_v13.yaml`: variante con sesiones habilitadas.
- `templates/template_veeam_backup_replication_http_v13_sessions_disabled.yaml`: variante recomendada, sin discovery ni descarga de sesiones.
- `upstream/template_veeam_backup_replication_http_zabbix_7.4.yaml`: plantilla oficial sin modificar usada como base.
- `tools/probe-veeam-v13.ps1`: prueba directa de la API v13 desde PowerShell.

Las dos variantes comparten el mismo nombre y los mismos UUID. Debes importar solo una; importar la otra después actualiza/sobrescribe la plantilla existente.

## Cambios principales

- Nombre y UUIDs nuevos para poder importar la plantilla en paralelo.
- Negociación automática de `x-api-version` mediante `{$VEEAM.API.VERSION}`, por defecto `auto`.
- Selección de la revisión más reciente aceptada por el servidor mediante `/api/v1/serverTime`, en orden `1.3-rev2`, `1.3-rev1` y `1.3-rev0`.
- Posibilidad de forzar una revisión concreta para diagnóstico o despliegues controlados.
- Consultas v13 explícitas a:
  - `/api/v1/serverInfo`
  - `/api/v1/license`
  - `/api/v1/backups`
  - `/api/v1/restorePoints`
  - `/api/v1/jobs`
  - `/api/v1/jobs/states`
  - `/api/v1/sessions`
  - `/api/v1/backupInfrastructure/repositories/states`
  - `/api/v1/backupInfrastructure/proxies`
  - `/api/v1/backupInfrastructure/managedServers`
- Paginación con `skip` y `limit` en endpoints con `data[]`.
- Normalización de `{#PLATFORM}` desde el tipo de job para distinguir `VMware`, `HyperV`, `VMware Cloud Director` u `Other`.
- Compatibilidad con los tipos de trabajo incorporados en 13.1: `ProxmoxBackupJob`, `NutanixAHVBackupJob` e `IrisBackup`.
- Diagnóstico por endpoint: si un endpoint falla, el master item devuelve `api_errors` y mantiene estructuras vacías para los discoveries restantes.
- `Sessions discovery` y la llamada a `/api/v1/sessions` quedan deshabilitados en la variante recomendada mediante `{$VEEAM.SESSIONS.COLLECT}=0`. Para usar sesiones, importa la variante completa o habilita el discovery y cambia la macro a `1`.
- Discovery de cadenas de restore points por VM/backup para alertar si el ultimo full supera `{$VEEAM.FULL.MAX.AGE.DAYS}`, por defecto 15 dias.
- Monitorización de licencia:
  - Warning cuando quedan menos de `{$VEEAM.LICENSE.WARNING.DAYS}` dias, por defecto 60.
  - Critical cuando quedan menos de `{$VEEAM.LICENSE.CRITICAL.DAYS}` dias, por defecto 30.
- Historico explicito de 15 dias en los items visibles, con una muestra diaria para valores sin cambios. Los items `*.raw` y `veeam.get.metrics` siguen con `history: '0'` para no guardar JSON intermedio.

## Prueba directa por API

La herramienta usa negociación automática por defecto:

Ejemplo:

```powershell
pwsh .\tools\probe-veeam-v13.ps1 `
  -ApiUrl "https://TU-VEEAM:9419" `
  -User "usuario" `
  -OutFile ".\veeam-v13-probe.json"
```

El script solicita la contraseña de forma segura si se omite `-Password`, evitando que quede en el historial de la consola o en la lista de procesos.

Si usas Windows PowerShell en vez de PowerShell 7:

```powershell
powershell -ExecutionPolicy Bypass -File .\tools\probe-veeam-v13.ps1 -ApiUrl "https://TU-VEEAM:9419" -User "usuario" -OutFile ".\veeam-v13-probe.json"
```

Para forzar una revisión concreta:

```powershell
powershell -ExecutionPolicy Bypass -File .\tools\probe-veeam-v13.ps1 -ApiUrl "https://TU-VEEAM:9419" -User "usuario" -ApiVersion "1.3-rev1" -OutFile ".\veeam-v13-probe.json"
```

Para probar otro umbral de full:

```powershell
powershell -ExecutionPolicy Bypass -File .\tools\probe-veeam-v13.ps1 -ApiUrl "https://TU-VEEAM:9419" -User "usuario" -FullMaxAgeDays 15 -OutFile ".\veeam-v13-probe.json"
```

La verificación TLS está activa por defecto. Solo para una prueba controlada con el certificado autofirmado predeterminado, puedes añadir `-SkipCertificateCheck`; no lo uses de forma permanente.

Lo importante del JSON resultante:

- `api_version_requested`: valor solicitado, normalmente `auto`.
- `api_version_effective`: revisión realmente aceptada por el servidor.
- `api_version_fallback`: indica si la negociación automática tuvo que bajar de `1.3-rev2`.
- `server`: nombre, plataforma y build del servidor Veeam.
- `endpoints.*.ok`: indica que endpoint responde.
- `job_type_counts`: confirma si aparecen `VSphereBackup`, `HyperVBackup`, `VSphereReplica`, `BackupCopy`, etc.
- `job_status_counts`: confirma valores reales como `Stopped`, `Running`, `Enabled` o `Disabled`.
- `restore_point_type_counts`: confirma si la API devuelve `Full` e `Increment`.
- `full_restore_point_audit`: muestra el numero de cadenas con full antiguo y los primeros candidatos.
- `license`: confirma `status`, `type`, `edition`, `expirationDate` y `daysRemaining`.
- `errors`: errores exactos por endpoint.

El fichero de salida puede contener nombres de servidores, trabajos y objetos protegidos. No lo publiques sin anonimizarlo; los patrones habituales de salida están excluidos mediante `.gitignore`.

## Prueba en Zabbix

1. Importa `templates/template_veeam_backup_replication_http_v13_sessions_disabled.yaml`.
2. Vincula la plantilla `Veeam Backup and Replication v13 by HTTP` a un host de prueba.
3. Define macros:
   - `{$VEEAM.API.URL}`: `https://host-veeam:9419`
   - `{$VEEAM.USER}`
   - `{$VEEAM.PASSWORD}`
   - `{$VEEAM.API.VERSION}`: `auto`
   - `{$VEEAM.SESSIONS.COLLECT}`: `0` en la variante recomendada; `1` para recoger sesiones
   - `{$VEEAM.FULL.MAX.AGE.DAYS}`: `15`
   - `{$VEEAM.LICENSE.WARNING.DAYS}`: `60`
   - `{$VEEAM.LICENSE.CRITICAL.DAYS}`: `30`
4. Revisa el item `Get metrics`.
5. En latest data, confirma:
   - `veeam.get.errors` vacio o con errores concretos por endpoint.
   - `veeam.api.version.effective` con `1.3-rev2` en Veeam 13.1, `1.3-rev1` en 13.0.1+ o `1.3-rev0` en 13.0.0.
   - `veeam.server.build` con la build real del servidor.
   - Discovery de jobs con tipos VMware y/o Hyper-V.
   - Estados de job con enum v13, incluido `Stopped`.
   - Discovery `Restore point chains discovery` con items `veeam.restorepoint.full.age[{#ID}]` y `veeam.restorepoint.full.time[{#ID}]`.
   - `veeam.license.days_remaining` con los dias reales de licencia.

Si falla, comparte el contenido anonimizado de `veeam.get.errors` y solo el resumen necesario de `veeam-v13-probe.json`.

## Matriz de compatibilidad

| Veeam Backup & Replication | Revisión REST esperada | URL recomendada |
| --- | --- | --- |
| 13.0.0 | `1.3-rev0` | `https://servidor:9419` |
| 13.0.1 o posterior dentro de 13.0 | `1.3-rev1` | `https://servidor:9419` |
| 13.1 | `1.3-rev2` | `https://servidor:9419` o `https://servidor` para usar 443 |

Se mantiene `https://localhost:9419` como valor predeterminado porque funciona tanto en 13.0 como en 13.1. El puerto 443 es una opción específica de 13.1; debe configurarse cambiando `{$VEEAM.API.URL}`.

La correspondencia de revisiones y builds está documentada en la [referencia REST oficial de Veeam](https://helpcenter.veeam.com/references/vbr/13/rest/1.3-rev2/tag/SectionOverview/index.html). Esta rama conserva como base exacta la plantilla Zabbix 7.4-0; Zabbix 7.4-1 añadió después más métricas oficiales que no se han fusionado aquí para evitar una rebase funcional sin pruebas de regresión.

## Limitaciones conocidas

- La validación incluida comprueba estructura y coherencia, pero la importación debe confirmarse en una instancia limpia de Zabbix 7.4 antes de etiquetar una release estable.
- Cada endpoint de Veeam aplica sus propios permisos. Una cuenta con privilegios insuficientes genera un error específico en `veeam.get.errors` y el resto de discoveries continúa con estructuras vacías.
- La monitorización de fulls depende de los campos `backupId`, `name`, `platformName`, `type` y `creationTime` devueltos por Veeam.
