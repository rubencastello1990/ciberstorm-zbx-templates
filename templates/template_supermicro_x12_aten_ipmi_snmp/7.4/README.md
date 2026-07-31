# Supermicro X12 ATEN IPMI SNMP

Zabbix 7.4 SNMP template for Supermicro X12 BMCs exposing `ATEN-IPMI-MIB` under enterprise OID `1.3.6.1.4.1.21317`.

Maintainer: [CiberStorm](https://www.ciberstorm.com).

## Verified environment

- Platform generation: Supermicro X12
- Storage: SAS 3908 controller
- Zabbix export format: 7.4

The exact motherboard/server model and BMC firmware were not retained with the original SNMP walk. They should be recorded during the next hardware verification. H12 systems are not currently part of the verified support scope.

## Requirements and setup

1. Enable SNMP on the BMC and restrict access to the Zabbix server or proxy.
2. Import `template_supermicro_x12_aten_ipmi_snmp.yaml` in Zabbix 7.4.
3. Configure an SNMP interface on the target host.
4. Override `{$SNMP_COMMUNITY}` with the deployment value and use the macro in the host SNMP interface.
5. Link **Supermicro X12 ATEN IPMI SNMP** to the host.
6. Verify that the expected discovery rules and items are supported.

The exported macro value `public` is a placeholder, not a production credential.

## Collected data

The template includes 16 static items and seven low-level discovery rules covering:

- BMC and BIOS versions and build dates;
- BMC hostname, FRU, motherboard and chassis inventory;
- power state and System Event Log count;
- BMC sensors and critical thresholds;
- DIMMs;
- SAS storage controller, physical drives and logical volumes;
- power supplies;
- NVMe health and SMART state.

It includes value maps and trigger logic for availability, sensor thresholds, controller battery state, physical-drive errors and temperature, volume state, PSU state, NVMe health and monitoring-data loss.

## Discovery defaults and limitations

Physical-drive and logical-volume discovery are enabled because these tables were available on the captured X12 system. BMC firmware and controller combinations may expose different or empty tables.

The default sensor filter intentionally excludes internal voltage, VRM, empty PMEM and empty M.2 sensors. Override `{$SUPERMICRO.SENSOR.MATCHES}` if the target exposes useful sensors under different names.

## Macros

| Macro | Default | Purpose |
| --- | --- | --- |
| `{$SNMP_COMMUNITY}` | `public` | Placeholder SNMP v1/v2c community; override before production use. |
| `{$SUPERMICRO.HDD.TEMP.WARN}` | `50` | HDD warning temperature in °C. |
| `{$SUPERMICRO.HDD.TEMP.HIGH}` | `60` | HDD high temperature in °C. |
| `{$SUPERMICRO.SENSOR.UPDATE}` | `5m` | Sensor discovery and item interval. |
| `{$SUPERMICRO.SENSOR.MATCHES}` | See template | Sensor-name discovery filter. |
| `{$SUPERMICRO.STORAGE.UPDATE}` | `5m` | Storage discovery and item interval. |
| `{$SUPERMICRO.NODATA}` | `15m` | Time without BMC SNMP data before warning. |

## Validation status

The repository validator checks syntax and internal references. A release additionally requires a successful import into a clean Zabbix 7.4 installation and confirmation that expected items become supported on representative hardware.
