# Veeam Backup & Replication por PowerShell · 0.4.2

Para **VBR 13.2 en Windows y Zabbix 7.4**. El mismo script atiende dos claves pasivas fijas. `veeam.ps.metrics` consulta trabajos, servicios, licencia y repositorios cada cinco minutos. `veeam.ps.inventory` ejecuta la comprobación de VM cada seis horas en un proceso independiente. No requiere una tarea programada.

## Instalación o actualización a 0.4.2

La versión 0.4.2 obtiene automáticamente la huella del certificado local para las dos consultas de Zabbix. Ejecuta `Install-VeeamZabbix.ps1` desde una cuenta que pueda abrir Veeam en ese equipo. Mantiene los identificadores, las claves, las tres alertas de VM y las dos páginas del panel. El instalador solo actúa en el servidor Windows donde lo ejecutas. La importación del YAML se realiza en Zabbix.

### 1. Comprobar el paquete

Descarga el ZIP 0.4.2 indicado en el [repositorio](https://github.com/rubencastello1990/ciberstorm-zbx-templates/tree/main/Veeam-v13). Compara su SHA-256 con el publicado en el README del repositorio. Revisa el instalador antes de ejecutarlo. Si Windows marca la descarga como procedente de Internet, desbloquea únicamente el ZIP verificado antes de extraerlo. Si ya lo extrajiste, puedes desbloquear únicamente el instalador verificado con `Unblock-File -LiteralPath .\Install-VeeamZabbix.ps1`. El instalador comprueba el SHA-256 del colector antes de desbloquear la copia de destino. Los scripts del paquete no tienen firma Authenticode. Si la organización exige firma, sigue el procedimiento de firma y aprobación interno, incluida la actualización del hash al firmar el colector. No relajes las directivas de ejecución.

```powershell
Get-FileHash -Algorithm SHA256 .\CiberStorm-Veeam-13.2-PowerShell-Zabbix-7.4-v0.4.2.zip
```

### 2. Revisar las rutas sin instalar

Extrae todo el paquete en una carpeta local protegida fuera de las rutas activas del agente. Desde esa carpeta ejecuta en PowerShell x64, preferentemente como administrador para poder leer los servicios y permisos.

```powershell
.\Install-VeeamZabbix.ps1 -CheckOnly
```

`-CheckOnly` lee los servicios, las rutas, los ficheros, los permisos básicos y los requisitos locales. Muestra los destinos, el efecto sobre `Timeout` y si prevé reiniciar. No instala MSI, no modifica archivos, no desbloquea scripts, no registra certificados, no reinicia ni lanza consultas a Veeam o Zabbix. La prueba de conexión se hace después de instalar. Un error de requisitos o una selección ambigua detiene la operación.

- Reconoce `zabbix_agentd.exe` y `zabbix_agent2.exe` por la ruta del servicio, aunque cambie su nombre. Admite `-c`, `--config` y la configuración predeterminada junto al ejecutable. Con varias instancias repite el comando con `-ServiceName` y el nombre exacto mostrado.
- Recorre los `Include` absolutos y relativos a la carpeta del fichero principal, incluidos ficheros, directorios y patrones como `*.conf`. Conserva la ubicación de las claves ya definidas y reutiliza la ruta absoluta de `veeam-ps-metrics.ps1` si la reconoce. En instalaciones nuevas usa `scripts` junto al ejecutable y crea `veeam-powershell.conf` en la inclusión compatible. Si ninguna admite ese nombre, añade las claves al fichero principal.
- Si varias carpetas pueden recibir la configuración, especifica `-IncludeDirectory` con una ruta absoluta incluida. Ante claves duplicadas, ficheros ausentes, rutas contradictorias o inclusiones circulares corrige la configuración antes de instalar. Utiliza archivos UTF-8 y rutas locales protegidas. Se rechazan rutas de red, enlaces, variables en `Include` y carpetas con escritura general detectada. Revisa también los permisos de grupos propios del dominio.
- Requiere el servicio de VBR 13.2 y el agente en ejecución, la consola de Veeam y PowerShell 7.6.3+ x64 para el colector. El instalador también arranca desde Windows PowerShell 5.1 x64. Busca `pwsh.exe` en Program Files y en el registro. `-PowerShellPath` permite indicar un ejecutable personalizado.
- Si falta PowerShell 7 o es antiguo, descarga el [MSI oficial de Microsoft](https://learn.microsoft.com/es-es/powershell/scripting/install/install-powershell-on-windows?view=powershell-7.6) y pasa `-PowerShellMsi` con su ruta absoluta. El instalador comprueba nombre, firma de Microsoft y producto, e inicia el MSI sin reinicio automático solo si falta una versión apta. Para actualizar el propio PowerShell usa Windows PowerShell 5.1 y cierra las sesiones de 7. Si el MSI requiere reiniciar, programa el reinicio y repite. No se descargan dependencias automáticamente.

Ejemplos de selección para servidores con más de una instalación o rutas personalizadas.

```powershell
.\Install-VeeamZabbix.ps1 -CheckOnly -ServiceName 'Zabbix Agent 2'
.\Install-VeeamZabbix.ps1 -CheckOnly -ServiceName 'Zabbix Agent 2' -IncludeDirectory 'D:\Monitorizacion\conf.d'
.\Install-VeeamZabbix.ps1 -CheckOnly -PowerShellPath 'D:\Aplicaciones\PowerShell\7\pwsh.exe'
```

### 3. Instalar en una ventana de mantenimiento

Exporta primero la plantilla y revisa los requisitos de permisos de esta guía. Abre PowerShell x64 como administrador. Repite los parámetros de selección necesarios. La instalación normal activa la detección automática de la huella.

```powershell
.\Install-VeeamZabbix.ps1
```

El instalador actualiza desde 0.1.0, 0.2.0, 0.3.0, 0.4.0 o 0.4.1. Sustituye las dos definiciones gestionadas por las del paquete, incluidos sus argumentos, y añade las que falten. Revisa antes las opciones personalizadas. Establece `Timeout=30` una sola vez. Este valor puede afectar a otras comprobaciones del agente. Guarda los ficheros que vaya a modificar en `%ProgramFiles%\CiberStorm\VeeamZabbix\Backups` con un directorio por operación y un `manifest.json`. Protege las copias porque pueden incluir configuración sensible. Valida con `-T` y reinicia únicamente el agente seleccionado si cambió su configuración. Repetir con los mismos archivos no provoca otro reinicio.

### 4. Confianza automática para Veeam 13.2

**Desde la 0.4.1 vuelve a ejecutar el instalador completo.** La copia del certificado en el almacén de Windows podía quedar registrada aunque Veeam siguiera pidiendo confirmación a `LocalSystem`. En la 0.4.2 se actualizan el colector y las dos claves. No hace falta abrir una consola como SYSTEM, crear tareas, copiar certificados al registro ni cambiar la cuenta del servicio. El instalador conserva los certificados que ya existían.

**Durante la instalación**

1. El instalador consulta `Get-VBRSecurityOptions` con la identidad que lo ejecuta, en una sesión local de PowerShell 7 con la validación normal de Veeam. Lee `Certificate.ThumbprintSha256`. Usa una cuenta autorizada que ya conecte con el VBR de ese servidor.
2. En una instalación nueva, si esa consulta no obtiene una referencia, busca el certificado predeterminado de Veeam con asunto `CN=Veeam Backup Server Certificate`, vigente y con clave privada local, en los almacenes `My` y `Veeam Backup and Replication` del equipo. Solo se permite una huella distinta. No se exportan claves. Si no hay una referencia inequívoca, avisa y conserva la validación nativa, sin aceptación automática.
3. En una actualización conserva la huella ya configurada. Si Veeam informa de otra, detiene el cambio hasta verificar la renovación. El parámetro opcional `-TrustSha256` permite seleccionar una huella verificada. Si hay huellas contradictorias en las dos claves, revisa antes la configuración.
4. Comprueba por TLS la huella SHA-256 y la vigencia en `127.0.0.1:443` antes de reiniciar. Si la comprobación falla, intenta revertir los archivos. Con una referencia válida guarda el argumento fijo `-TrustSha256` en ambas claves del agente. La huella es propia del servidor. No copies el fichero generado a otros clientes.

**Durante cada consulta**

El colector comprueba el certificado local cuando hay huella configurada. Intenta la conexión normal. Solo ante un error TLS y tras comprobar otra vez el certificado permite un único reintento local con `Connect-VBRServer -ForceAcceptTlsCertificate`. Luego comprueba que la propia sesión VBR informe de la misma huella antes de consultar trabajos, repositorios o inventario. Si la comprobación falla, descarta esa lectura y avisa. Los rechazos de acceso y los tiempos de espera no activan por sí mismos la aceptación.

El parámetro de Veeam acepta el certificado presentado y no permite pasarle una huella. La comprobación previa y la conexión de Veeam son operaciones separadas. Un cambio entre ambas podría llegar a aceptarse antes de la comprobación posterior. Limita la instalación al propio servidor VBR, protege el puerto local y los archivos del agente. No se cambia la validación TLS global de Windows. La 0.4.2 no depende de que Veeam recuerde la aceptación entre consultas.

**Renovación y excepciones**

Si el certificado cambia, confirma la nueva huella por un canal de confianza. Desde una consola Veeam autorizada del servidor correcto puedes consultar los datos con el siguiente comando.

```powershell
(Get-VBRSecurityOptions).Certificate | Format-List SubjectName,NotBefore,NotAfter,ThumbprintSha256
```

Solo si necesitas renovar la referencia o no hay detección automática, indica los 64 dígitos hexadecimales de la huella verificada. Repite los parámetros de selección del agente si hacen falta.

```powershell
$huella = Read-Host 'SHA-256 del certificado verificado de este servidor'
.\Install-VeeamZabbix.ps1 -TrustSha256 $huella
```

El modo `-CheckOnly` sigue siendo estático. No abre conexiones TLS ni consulta las opciones de seguridad de Veeam. Por ello, la configuración final y el reinicio pueden depender de la detección en la instalación real.

### 5. Comprobar el resultado

Si `Server` permite explícitamente `127.0.0.1` o `localhost` sin cifrado, el instalador intenta solicitar ambas claves al puerto local de la instancia seleccionada, comprobando el proceso que escucha. La consulta de inventario puede tardar. No cambia la lista de acceso ni las opciones TLS de Zabbix. Si el agente solo acepta al proxy o exige TLS, utiliza ese origen autorizado para la prueba.

| Resultado | Acción |
|---|---|
| 0 | Con `-CheckOnly` terminó la revisión estática. Al instalar, el agente respondió a ambas claves sin errores del colector |
| 1 | Revisa la excepción. Si falló la escritura, validación o reinicio, comprueba el resultado de la recuperación y el estado del servicio |
| 2 | Archivos instalados y verificados con `-T`. Falta validar uno o ambos sondeos reales. No se deshacen los archivos por un fallo de conectividad |

Los códigos corresponden a ejecutar el instalador en un proceso con `-File`. En Zabbix abre **Data collection → Hosts → Items**, pulsa el nombre azul **Get metrics** y después **Test → Get value**. Comprueba `script_version`, `veeam.powershell.connected` y `error`. Repite para `veeam.ps.inventory`. Sigue la prueba de aceptación después de importar el YAML. No publiques los JSON completos.

**Reversión local.** Ante un fallo durante los cambios, el instalador intenta restaurar los archivos y recuperar el servicio si intentó reiniciarlo. Para una reversión posterior usa `manifest.json`, restaura cada `Backup` en su `Path` y retira únicamente los archivos nuevos con `Backup` nulo tras revisar el contenido. Valida y reinicia el mismo servicio. La reversión de los ficheros no desinstala el MSI ni modifica el almacén de certificados de Windows.

## Protección de máquinas virtuales

En **Monitorización → Equipos** abre el panel del host **Veeam · Copias y servicios** y selecciona la segunda página. Muestra las VM encendidas en seguimiento, los recuentos por motivo, el estado de la consulta y hasta 100 máquinas afectadas con su última fecha en UTC. El listado refleja la condición real aunque se haya cerrado la incidencia. Debajo se muestran los avisos pendientes.

| Aviso de Información | Condición | Recuperación |
|---|---|---|
| Sin copia disponible | No se encuentra ningún punto válido de backup para esa VM, incluso si nunca se añadió a un trabajo | Se detecta un punto válido |
| Última copia antigua | El último punto válido supera estrictamente el límite configurado. A los 90 días exactos todavía no avisa | La antigüedad vuelve a estar dentro del límite |
| Última copia con Warning | La tarea individual que generó el último punto se identifica y devuelve Warning | La siguiente lectura confirma otro resultado o la VM ya no tiene copia disponible |

Una VM puede tener una copia antigua y con Warning a la vez. No sumes las tres columnas para contar máquinas distintas. Los trabajos conservan sus alertas anteriores. Las VM apagadas, suspendidas y las plantillas quedan fuera. Cuando un inventario completo deja de incluir una VM en seguimiento, sus indicadores vuelven a cero mientras existan sus ítems.

### Configuración por host

- `{$VEEAM.VM.BACKUP.MAX.DAYS}` vale `90` por defecto. Usa un entero positivo. La antigüedad se calcula al tomar la muestra, con días de 24 horas.
- `{$VEEAM.VM.EXCLUDE}` queda vacía por defecto. Admite nombres exactos sin distinguir mayúsculas, por ejemplo `LAB-01;VM-PRUEBAS`. Para homónimos o nombres con comillas, barras invertidas o punto y coma, indica el identificador de 64 caracteres de la clave descubierta `veeam.ps.vm.detail[...]`. Solo los administradores de confianza deben editar macros utilizadas en JavaScript.
- Tras cambiar las macros, ejecuta de nuevo el inventario. Revisa las acciones de Zabbix si deseas enviar notificaciones de severidad Información.

### Reconocer, cerrar y volver a alertar

En **Problemas → Actualizar**, reconocer deja constancia de la revisión. Para resolver el evento manualmente marca también **Cerrar problema** con una cuenta autorizada. Cada motivo usa un indicador independiente que descarta valores idénticos. En operación normal un cierre manual se mantiene hasta que cambie el estado. Si se reinicia el servidor o proxy de Zabbix o se cambia el preprocesamiento, Zabbix puede olvidar el valor previo y reabrir el aviso en el siguiente sondeo. Para una excepción permanente usa la macro de exclusión.

### Qué se comprueba y qué puede faltar

- El colector consulta el inventario de VMware e Hyper-V y los puntos visibles de backup. Descarta réplicas, snapshots y puntos marcados como incompletos, corruptos o inconsistentes. La fecha es la del punto disponible más reciente, no una prueba de restauración.
- El ID de descubrimiento se deriva de la plataforma y el identificador de infraestructura. Se intenta asociar cada punto por identificador o referencia de origen. Cuando esos datos faltan, se acepta un nombre único compatible con la plataforma. Una VM renombrada o un nombre reutilizado puede requerir una comprobación manual. Las coincidencias ambiguas quedan sin verificar.
- El estado Warning se consulta mediante la sesión que produjo el punto y la tarea de esa VM. Si se purgó la sesión, la tarea no se identifica o no se puede consultar, la fecha sigue disponible y se conserva el último indicador de Warning. Una ejecución sin punto nuevo se sigue controlando mediante las alertas del trabajo.
- Consulta `veeam.ps.inventory.status` y la hora del último sondeo. Una lectura parcial indica máquinas o tareas sin verificar. Los recuentos reflejan casos confirmados en esa lectura. Un fallo general descarta el descubrimiento y los nuevos valores, conservando el histórico. Una cuenta sin visibilidad completa puede causar resultados incorrectos aunque Veeam no devuelva errores. Verifica los permisos y contrasta el piloto con la consola.
- La consulta recorre los puntos y agrupa las tareas por sesión. Mide el tiempo real de ejecución en instalaciones grandes. Si se agotan los 30 segundos, la clave puede quedar sin actualizar. El sondeo de trabajos continúa por separado.

## Funciones de la versión anterior

- **Servicios críticos.** El primer sondeo que detecta `VeeamBackupSvc` ausente o fuera del estado Running genera una alerta alta. Si está detenido, pausado o ausente, el colector moderno omite la conexión y conserva las últimas lecturas de Veeam. Si falla la consulta de Windows, se informa del error y se descarta la muestra de servicios.
- **Servicios auxiliares.** Se descubren los servicios locales Broker, Transport, Mount y HvIntegration instalados con inicio automático. La alerta requiere dos lecturas seguidas fuera de servicio. Ajusta la expresión `{$VEEAM.SERVICE.MATCHES}` por host para limitarla a los roles en uso. El servicio principal se vigila por separado.
- **Backup Copy.** En 13.2 el inventario combina `Get-VBRJob` y `Get-VBRBackupCopyJob` por identificador. Las copias inmediatas y periódicas comparten descubrimiento y alertas con los trabajos normales. Si utilizas filtros personalizados de tipo, incluye `BackupCopy`. Cuando falla la consulta de copias se mantienen los resultados individuales disponibles y se omiten los totales y el descubrimiento parcial. Se informa en `veeam.ps.errors`.
- **Plataforma y capacidad.** Se usan los datos de plataforma de Veeam antes de inferirla del tipo. Una plataforma indeterminada queda como `Other`. Si el repositorio sigue presente pero no informa de capacidad válida, se conserva el último porcentaje y hay un aviso tras dos lecturas inválidas consecutivas. Un 0 % real sigue generando la alerta de espacio bajo.

### Primera página del panel

Abre **Monitorización → Equipos** y selecciona el panel **Veeam · Copias y servicios** del host. La primera fila muestra la conexión (1 si se estableció) y los totales con su hora de lectura. Debajo se muestran hasta 10 problemas activos de Veeam, 100 resultados por nombre, 20 servicios y los 20 repositorios con menor porcentaje libre conocido. Los totales incluyen todos los trabajos antes de aplicar los filtros de descubrimiento. Si hay errores de recogida, contrasta la hora del último dato antes de interpretar el panel.

## Antes de cambiar el primer cliente

- Exporta la plantilla activa y guarda una copia del script y la configuración del agente fuera de la carpeta de inclusiones. La exportación YAML contiene la configuración. Mantén también la copia de seguridad de la base de datos de Zabbix.
- Comprueba que el nombre sea `Veeam Backup and Replication by PowerShell` y el UUID sea `7cea4b1930f14e70b1fe8cc2af7998a5`. Si la plantilla tiene personalizaciones, compara la vista previa. La actualización afecta a todos los hosts vinculados.
- Elige un piloto con trabajos y repositorios conocidos. Anota sus últimos resultados y el espacio disponible. Para aislar la prueba del resto de clientes usa una instancia de pruebas o valida el script y la clave en el piloto antes de la importación general.
- En el servidor Windows de Veeam deben estar instalados la consola de la misma versión y PowerShell 7 x64. La guía para la build 13.2.0.193 especifica **7.6.3**. El colector comprueba esa versión como mínimo en la vía moderna.
- Veeam documenta el rol **Backup Administrator** para ejecutar sus cmdlets en Windows. Es un permiso amplio. Verifica la identidad efectiva del servicio con el responsable de Veeam antes del piloto. Evita elevar los permisos del agente de forma indiscriminada. Si su identidad no está autorizada, detén la implantación en ese host. El instalador configura la huella automáticamente cuando dispone de una referencia fiable.

Desde PowerShell, comprueba los requisitos y la cuenta de ejecución sin mostrar contraseñas.

```powershell
$pwsh = 'C:\Program Files\PowerShell\7\pwsh.exe'
& $pwsh -NoLogo -NoProfile -NonInteractive -Command '$PSVersionTable.PSVersion.ToString(); [Environment]::Is64BitProcess; Get-Module -ListAvailable Veeam.Backup.PowerShell | Select-Object Name,Version,Path'
Get-CimInstance Win32_Service | Where-Object Name -Like 'Zabbix Agent*' | Select-Object Name,StartName,State
```

## Importar el YAML y alternativa de instalación manual

Tras utilizar el instalador realiza el paso 1 y pasa a la prueba de aceptación. Los pasos 2 a 5 permiten instalar manualmente con validación nativa de Veeam. Para mantener la confianza automática usa el instalador y conserva las dos líneas generadas.

1. En Zabbix, importa [la plantilla](templates/template_veeam_backup_replication_powershell.yaml) en **Recopilación de datos → Plantillas**. Activa **Actualizar existentes** y **Crear nuevos**. Deja **Eliminar ausentes** desmarcado. Conserva los vínculos. La vista previa debe mantener los identificadores existentes y añadir los nuevos ítems, el descubrimiento de VM y la página del dashboard. Incluye los dashboards en las opciones de importación. Cancela si propone duplicar la plantilla o borrar entidades.
2. En cada servidor 13.2, copia [el script](scripts/veeam-ps-metrics.ps1) a `C:\Program Files\Zabbix Agent 2\scripts\veeam-ps-metrics.ps1`. Verifica el hash del script y desbloquea solo el archivo verificado si Windows lo ha marcado como descarga. Restringe la escritura a administradores. Respeta la política de firma de scripts de la organización.
3. Actualiza las dos claves siguiendo el ejemplo de [veeam-powershell.conf](zabbix_agentd.d/veeam-powershell.conf). Usa el directorio que ya tenga configurado el agente mediante `Include`, por ejemplo `C:\Program Files\Zabbix Agent 2\zabbix_agent2.d\`. Si estaba en el fichero principal, actualiza las definiciones allí. Evita duplicar las claves o la directiva `Timeout`. Ajusta las rutas si usas Agent clásico o una instalación personalizada. Mantén los paréntesis exteriores para las rutas con espacios.

```ini
UserParameter=veeam.ps.metrics,("C:\Program Files\PowerShell\7\pwsh.exe" -NoLogo -NoProfile -NonInteractive -File "C:\Program Files\Zabbix Agent 2\scripts\veeam-ps-metrics.ps1" -Vbr13)
UserParameter=veeam.ps.inventory,("C:\Program Files\PowerShell\7\pwsh.exe" -NoLogo -NoProfile -NonInteractive -File "C:\Program Files\Zabbix Agent 2\scripts\veeam-ps-metrics.ps1" -Vbr13 -Inventory)
```

4. Comprueba `Timeout=30` en la configuración del agente y un tiempo de espera de 30 s para el ítem maestro. Reinicia el servicio correspondiente tras revisar los cambios. Ninguna de las dos claves necesita comandos remotos, parámetros dinámicos ni `UnsafeUserParameters`.
5. En instalaciones antiguas que aún dependan de snap-ins, conserva el comando de Windows PowerShell 5.1 x64 sin `-Vbr13`. La vía moderna se selecciona con el indicador, con PowerShell 7 o al detectar VBR 13.x en el registro. Las plantillas HTTP son independientes.

## Prueba de aceptación

La prueba interactiva usa tu propia cuenta. Este resumen evita imprimir nombres de trabajos, equipos y rutas.

```powershell
$scriptVeeam = 'C:\Program Files\Zabbix Agent 2\scripts\veeam-ps-metrics.ps1'
$r = & 'C:\Program Files\PowerShell\7\pwsh.exe' -NoLogo -NoProfile -NonInteractive -File $scriptVeeam -Vbr13 | ConvertFrom-Json
$r.script_version
$r.powershell
$r.veeam.powershell
$r.summary
$r.error
```

Para probar **el servicio real**, ejecuta el ítem maestro desde Zabbix y revisa sus dependientes en **Últimos datos**. También puedes consultar desde un servidor o proxy autorizado, usando los parámetros TLS habituales del host si corresponde.

```bash
zabbix_get -s <IP_DEL_SERVIDOR_VEEAM> -k veeam.ps.metrics -t 30
zabbix_get -s <IP_DEL_SERVIDOR_VEEAM> -k veeam.ps.inventory -t 30
```

El JSON completo incluye datos de infraestructura. Evita publicarlo. Confirma dos sondeos válidos, con intervalo normal de cinco minutos, antes de extender el cambio.

| Clave o comprobación | Resultado esperado |
|---|---|
| `veeam.ps.collector.version` y `veeam.ps.runtime.version` | 0.4.2 y PowerShell 7.6.3 o posterior en el piloto |
| `veeam.ps.get_vbr_job.available` y `veeam.ps.connection` | Ambas a 1. La segunda mide si se abrió la sesión en ese sondeo |
| `veeam.ps.errors` | Vacío |
| Trabajos y repositorios | Totales, último resultado y espacio libre contrastados con la consola. Comprueba también un ítem con histórico previo |
| Licencia y soporte | Fechas y días coherentes con la licencia real. 99999 indica fecha no disponible o cmdlet antiguo sin soporte |

Ejecuta `veeam.ps.inventory` con **Ejecutar ahora**. Espera al descubrimiento de las VM y repite la operación para alimentar los ítems nuevos. Comprueba el estado de la consulta y contrasta una VM con copia reciente, otra sin copia y una con Warning si existen. Verifica que una VM apagada no genere un problema. Hay que comprobar la importación y la cobertura real en un piloto. Se han probado certificados temporales en la interfaz local de Windows y respuestas simuladas de Veeam. Queda pendiente la validación integral con un servidor VBR real y el agente del cliente.

En el piloto comprueba que cada Backup Copy aparece una sola vez con su ID y su estado real, que los servicios coinciden con Windows y que el panel muestra los resultados. Para probar alertas utiliza datos simulados o un laboratorio. Evita detener servicios en un cliente.

## Diagnóstico

- **Unknown metric**. Comprueba la ruta de `Include`, la clave única y el reinicio del servicio correcto.
- **Sin JSON**. Revisa las dos rutas, la política de ejecución y el tiempo de respuesta. Una ruta a `pwsh.exe` inexistente impide iniciar el colector. El ítem maestro tiene histórico desactivado.
- **runtime / module**. Comprueba PowerShell x64, la consola, su módulo y el entorno del servicio tras la actualización.
- **connect**. Revisa `veeam.powershell.tls_mode` en `veeam.ps.metrics`. `native` utiliza la validación normal de Veeam, `pinned` comprueba la huella y `pinned-retry` indica que se intentó aceptar el certificado tras verificarlo. Confirma también `connected` y `error`. Si usas `LocalSystem`, el registro puede estar en `C:\ProgramData\Veeam\Backup\PowerShell\VeeamPowerShell_System.log`. Verifica el puerto 443 local, la vigencia y huella, la autenticación y el rol.
- **jobs / backup_copy / repositories / license / job_session**. Contrasta la consulta indicada con la consola. En 0.4.2 una lectura fallida omite los campos afectados. Zabbix descarta las muestras ausentes y conserva el último valor válido. Revisa su fecha y los errores antes de interpretarlo. Un inventario vacío obtenido correctamente sí devuelve cero.
- **Timeout**. Comprueba el tiempo desde el proxy. El histórico de sesiones sigue desactivado por defecto. El indicador opcional `-CollectSessions` puede encarecer la consulta. Con pruebas lentas, déjalo desactivado.

La cobertura corresponde a `Get-VBRJob`, `Get-VBRBackupCopyJob` y a repositorios independientes de `Get-VBRBackupRepository`. No presupongas cobertura de políticas Agent, cinta o repositorios Scale-Out. Para trabajos sin resultado directo ni sesión local disponible se intenta `Get-VBRSession -Job … -Last` en los tipos compatibles. La disponibilidad de las capacidades en caché depende del repositorio.

**Reversión.** Restaura los ficheros anteriores del agente y reinicia el servicio. Si fuera necesario, reimporta la exportación guardada tras revisar los cambios compartidos. Volver a 5.1 no restablece la monitorización de VBR 13.2. No desvincules ni limpies el host.

## Referencias

- [Agente de Windows](https://www.zabbix.com/documentation/7.4/en/manual/appendix/install/windows_agent) y [configuración de Agent 2](https://www.zabbix.com/documentation/7.4/en/manual/appendix/config/zabbix_agent2)
- [Certificado de VBR](https://helpcenter.veeam.com/docs/vbr/userguide/backup_server_certificate.html), [opciones de seguridad](https://helpcenter.veeam.com/docs/vbr/powershell/get-vbrsecurityoptions.html) y [almacenes de certificados de Windows](https://learn.microsoft.com/en-us/windows/win32/seccrypto/system-store-locations)

- [Veeam 13.2, comprobaciones de actualización](https://helpcenter.veeam.com/docs/vbr/userguide/upgrade_vbr_byb.html)
- [Ejecución de PowerShell en Windows](https://helpcenter.veeam.com/docs/vbr/powershell/running_ps_sessions_windows.html) y [Connect-VBRServer](https://helpcenter.veeam.com/docs/vbr/powershell/connect-vbrserver.html)
- [Get-VBRJob](https://helpcenter.veeam.com/docs/vbr/powershell/get-vbrjob.html), [VBRJob](https://helpcenter.veeam.com/docs/vbr/powershell/vbrjob.html) y [Get-VBRSession](https://helpcenter.veeam.com/docs/vbr/powershell/get-vbrsession.html)
- [Get-VBRBackupRepository](https://helpcenter.veeam.com/docs/vbr/powershell/get-vbrbackuprepository.html) y [VBRInstalledLicense](https://helpcenter.veeam.com/docs/vbr/powershell/vbrinstalledlicense.html)
- [Zabbix 7.4, parámetros de usuario](https://www.zabbix.com/documentation/7.4/en/manual/config/items/userparameters)

- [Backup Copy](https://helpcenter.veeam.com/docs/vbr/powershell/get-vbrbackupcopyjob.html) y [servicios de Veeam](https://helpcenter.veeam.com/docs/vbr/userguide/services_and_components.html)
- [Paneles de plantilla en Zabbix 7.4](https://www.zabbix.com/documentation/7.4/en/manual/api/reference/templatedashboard/object)
- [Inventario VMware](https://helpcenter.veeam.com/docs/vbr/powershell/find-vbrvientity.html) e [inventario Hyper-V](https://helpcenter.veeam.com/docs/vbr/powershell/find-vbrhventity.html)
- [Puntos de restauración](https://helpcenter.veeam.com/docs/vbr/powershell/get-vbrrestorepoint.html) y [tareas de las máquinas](https://helpcenter.veeam.com/docs/vbr/powershell/get-vbrtasksession.html)
- [Cierre manual en Zabbix](https://www.zabbix.com/documentation/7.4/en/manual/config/events/manual_close) y [descarte de valores sin cambios](https://www.zabbix.com/documentation/7.4/en/manual/config/items/preprocessing)
