# Release checklist

Checklist for publishing the Supermicro X11 and X12 ATEN IPMI SNMP templates.

## Completed repository checks

- [x] Production-specific SNMP community removed.
- [x] Both exports use Zabbix's canonical UUID for `Templates/Server hardware`.
- [x] X12/H12 support claim narrowed to the verified X12 scope.
- [x] `CiberStorm` vendor and `7.4-0` template version metadata added.
- [x] Templates stored in separate `7.4` version directories.
- [x] Root and per-template documentation added.
- [x] MIT license added.
- [x] Automated GitHub Actions validation added.
- [x] Disposable Zabbix 7.4 semantic-import workflow added.
- [x] YAML syntax, UUIDs, keys, trigger references and value-map references validated.
- [x] Sensitive-value scan completed with no matches.

## Required manual release gates

- [ ] Confirm the `Test import on Zabbix 7.4` GitHub Actions job passes.
- [ ] Confirm that CI creates one shared `Templates/Server hardware` group without warnings.
- [ ] Link X11 to representative X11 hardware and confirm the expected enabled items and discovery rules are supported.
- [ ] Confirm that X11 physical-drive and logical-volume discovery remain disabled by default.
- [ ] Link X12 to representative X12 hardware and confirm the enabled storage discoveries return the expected rows.
- [ ] Record the exact X12 motherboard/server model and BMC firmware in its README.
- [ ] Review the final Git diff against the repository's `main` branch.
- [ ] Commit, push and confirm the GitHub Actions validation succeeds.
- [ ] Create release `7.4-0` only after all checks above pass.

Do not mark an unverified platform generation as supported. Add newly tested hardware and firmware to the relevant version README as evidence is collected.
