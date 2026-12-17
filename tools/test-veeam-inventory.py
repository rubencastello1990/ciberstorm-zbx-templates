"""Run the 0.4 VM preprocessing code with simulated Veeam samples, without a Zabbix server."""
from pathlib import Path
import json
import subprocess

import yaml


root = Path(__file__).resolve().parents[1] / "Veeam-v13"
template = yaml.safe_load(
    (root / "templates/template_veeam_backup_replication_powershell.yaml").read_text(encoding="utf-8")
)["zabbix_export"]["templates"][0]
items = {i["key"]: i for i in template["items"]}
master = items["veeam.ps.inventory"]
assert master["delay"] == "6h" and items["veeam.ps.metrics"]["delay"] == "5m"
rule = next(i for i in template["discovery_rules"] if i["key"] == "veeam.ps.vm.discovery")
blocks = {"inventory": master["preprocessing"][0]["parameters"][0]}
alerts = []
for item in rule["item_prototypes"]:
    key = item["key"].split(".")[3].split("[")[0]
    blocks[key] = item["preprocessing"][0]["parameters"][0]
    for trigger in item.get("trigger_prototypes", []):
        assert trigger["manual_close"] == "YES" and trigger["priority"] == "INFO"
        assert trigger["expression"] == f'last(/{template["template"]}/{item["key"]})=1'
        assert item["preprocessing"][-1]["type"] == "DISCARD_UNCHANGED"
        alerts.append(key)
assert sorted(alerts) == ["missing", "stale", "warning"]
assert len(template["dashboards"][0]["pages"]) == 2
for page in template["dashboards"][0]["pages"]:
    used = set()
    for widget in page["widgets"]:
        x, y, w, h = (int(widget.get(k, 0)) for k in ("x", "y", "width", "height"))
        assert w > 0 and h > 0 and 0 <= x < x+w <= 72 and y >= 0
        area = {(i, j) for i in range(x, x+w) for j in range(y, y+h)}
        assert area.isdisjoint(used)
        used.update(area)
        for f in widget["fields"]:
            if f["type"] == "ITEM":
                assert f["value"]["host"] == template["template"] and f["value"]["key"] in items

test = r"""
const assert = require('node:assert/strict');
const now = 1800000000, id = 'a'.repeat(64), cutoff = now - 90*86400;
const vm = {id, name:'VM-01', platform:'VMware', last:cutoff, known:true, warning:false};
function poll(rows, exclude='', age=90) {
  const script=blocks.inventory.replace('{$VEEAM.VM.EXCLUDE}',exclude)
    .replace('{$VEEAM.VM.BACKUP.MAX.DAYS}',String(age));
  const run = new Function('value',script);
  return JSON.parse(run(JSON.stringify({inventory: rows ? {sampled:now,data:rows} : null})));
}
const read = (key,result) => new Function('value',blocks[key].replace('{#VMID}',id))(JSON.stringify(result));
const good=poll([vm]), stale=poll([{...vm,last:cutoff-1,warning:true}]);
const absent=poll([{...vm,last:null,warning:null}]);
const unknown=poll([{...vm,known:false}]);
const skipped=poll([{...vm,powerUnknown:true}]);
const partial=poll([{...vm,warning:null}]);
assert.equal(read('stale',good),0);
assert.equal(read('stale',stale),1);
assert.equal(read('stale',poll([vm],'',30)),1);
assert.equal(read('warning',stale),1);
assert.equal(read('warning',partial),null);
assert.equal(read('stale',partial),0);
assert.equal(read('missing',absent),1);
assert.equal(read('warning',absent),0);
assert.equal(read('stale',absent),0);
assert.equal(stale.warning,1);
assert.equal(stale.stale,1);
assert.match(stale.affected,/Warning.*UTC/);
assert.match(absent.affected,/Sin copia/);
assert.match(unknown.status,/Parcial/);
assert.equal(skipped.total,0);
for (const key of ['missing','stale','warning']) {
  for (const result of [unknown,skipped,poll(null),poll([vm,vm]),poll([vm],'',0)]) {
    assert.equal(read(key,result),null);
  }
  for(const result of [poll([]),poll([vm],id),poll([vm],'VM-02;vm-01')]) {
    assert.equal(result.total,0);
    assert.equal(read(key,result),0);
  }
}
// An ACK/close is external to preprocessing. Emulate the unchanged-value step.
let last;
const changes=[];
for(const sample of [absent,absent,unknown,poll(null),absent,good,absent]) {
  const state=read('missing',sample);
  if(state!==null && state!==last){ changes.push(state); last=state; }
}
assert.deepEqual(changes,[1,0,1]);
console.log('OK: VM coverage, three INFO triggers, transitions, exclusions and dashboard references');
"""
subprocess.run(["node", "-"], input="const blocks=" + json.dumps(blocks) + ";\n" + test,
               text=True, encoding="utf-8", check=True)
