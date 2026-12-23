#!/usr/bin/env python3
"""Offline structural checks; requires PyYAML. Not a substitute for a cluster test."""
from pathlib import Path
import os
import shutil
import subprocess
import yaml

root = Path(__file__).resolve().parent.parent

def docs(path):
    with (root / path).open() as stream:
        return list(yaml.safe_load_all(stream))

def find(path, kind, name):
    return next(x for x in docs(path) if x and x.get('kind') == kind and x['metadata']['name'] == name)

for p in root.glob('platform/**/*.yaml'):
    if p.name.endswith('.enc.yaml'):
        continue
    with p.open() as stream:
        list(yaml.safe_load_all(stream))
for p in root.glob('manifests/*/*.yaml'):
    with p.open() as stream:
        list(yaml.safe_load_all(stream))
subprocess.run(['bash', '-n', str(root / 'scripts/platform-bootstrap.sh'), str(root / 'scripts/platform-secrets.sh')], check=True)
# bash -n only parses its first script when a second is passed as an argument.
subprocess.run(['bash', '-n', str(root / 'scripts/platform-secrets.sh')], check=True)
apps = [a for a in docs('platform/apps/applications.yaml') if a['kind'] == 'Application']
assert {a['metadata']['name'] for a in apps} == {'argocd', 'longhorn', 'kured', 'cloudflared', 'headlamp', 'traefik-ha', 'longhorn-storage', 'cloudflared-secret', 'longhorn-backup-secret', 'longhorn-crypto-secret', 'workloads'}
assert {s['chart']: s['targetRevision'] for a in apps for s in a['spec'].get('sources', []) if 'chart' in s} == {'argo-cd': '10.20.13', 'longhorn': '1.13.1', 'kured': '6.1.0'}
for a in apps:
    if a['metadata']['name'] in ('argocd', 'longhorn'):
        assert not a['spec']['syncPolicy'].get('automated')
workloads = next(a for a in apps if a['metadata']['name'] == 'workloads')['spec']
assert workloads['source']['path'] == 'apps' and not workloads['syncPolicy']['automated'].get('prune', False)
for a in apps:
    if a['metadata']['name'].endswith('-secret'):
        assert a['spec']['project'] == 'platform-secrets'
        assert a['spec']['source']['plugin']['name'] == 'sops-age'
        assert not a['spec']['syncPolicy']['automated'].get('prune', False)
values = docs('platform/values/argocd.yaml')[0]
plugin = values['repoServer']['extraContainers'][0]
assert plugin['command'] == ['/var/run/argocd/argocd-cmp-server']
assert '@sha256:' in plugin['image'] and plugin['args'] == ['--loglevel', 'info']
assert values['configs']['cmp']['plugins']['sops-age']['generate']['command'] == ['/usr/local/bin/sops']
cloud = find('manifests/cloudflared/cloudflared.yaml', 'DaemonSet', 'cloudflared')['spec']
assert cloud['updateStrategy']['rollingUpdate']['maxUnavailable'] == 1
assert cloud['template']['spec']['nodeSelector'] == {'kubernetes.io/os': 'linux'}
assert cloud['template']['spec']['tolerations'] == [{'operator': 'Exists'}]
assert '2026.12.2@sha256:' in cloud['template']['spec']['containers'][0]['image']
assert cloud['template']['spec']['containers'][0]['env'][0]['valueFrom']['secretKeyRef']['name'] == 'cloudflared-token'
assert not any(x['kind'] == 'PodDisruptionBudget' and x['metadata']['name'] == 'cloudflared' for x in docs('manifests/cloudflared/cloudflared.yaml'))
traefik_config = find('manifests/traefik/helm-chart-config.yaml', 'HelmChartConfig', 'traefik')
traefik_values = yaml.safe_load(traefik_config['spec']['valuesContent'])
assert traefik_values['deployment']['replicas'] == 3
assert traefik_values['podDisruptionBudget'] == {'enabled': True, 'minAvailable': 2}
assert traefik_values['service']['spec']['type'] == 'ClusterIP'
spread = traefik_values['topologySpreadConstraints'][0]
assert spread['topologyKey'] == 'kubernetes.io/hostname'
assert spread['whenUnsatisfiable'] == 'DoNotSchedule'
assert spread['labelSelector']['matchLabels'] == {'app.kubernetes.io/name': 'traefik'}
head = docs('manifests/dashboard/headlamp.yaml')
assert not any(x['kind'] in ('Ingress', 'ClusterRoleBinding', 'Secret') for x in head)
assert 'v0.47.0@sha256:' in find('manifests/dashboard/headlamp.yaml', 'Deployment', 'headlamp')['spec']['template']['spec']['containers'][0]['image']
assert find('manifests/dashboard/headlamp.yaml', 'NetworkPolicy', 'deny-pod-ingress')['spec']['policyTypes'] == ['Ingress']
storage = find('platform/storage/storage.yaml', 'StorageClass', 'longhorn-encrypted')['parameters']
assert storage['encrypted'] == 'true' and storage['numberOfReplicas'] == '3'
assert 'daily-backup' in storage['recurringJobSelector']
for operation in ('provisioner', 'node-publish', 'node-stage', 'node-expand'):
    assert storage['csi.storage.k8s.io/' + operation + '-secret-name'] == 'longhorn-crypto'
recurring_job = find('platform/storage/storage.yaml', 'RecurringJob', 'daily-backup')
assert recurring_job['apiVersion'] == 'longhorn.io/v1beta2'
assert recurring_job['spec']['task'] == 'backup'
upgrade = docs('platform/upgrade/controller.yaml')
upgrade_cm = next(x for x in upgrade if x['kind'] == 'ConfigMap' and x['metadata']['name'] == 'default-controller-env')
assert 'v1.36.7@sha256:' in upgrade_cm['data']['SYSTEM_UPGRADE_JOB_KUBECTL_IMAGE']
controller = next(x for x in upgrade if x['kind'] == 'Deployment')['spec']['template']['spec']['containers'][0]
assert 'v0.21.1@sha256:' in controller['image']
with (root / 'platform/upgrade/server-plan.yaml.example').open() as stream:
    plan = yaml.safe_load(stream)
assert plan['spec']['version'] == 'v1.36.7+k3s1' and plan['spec']['concurrency'] == 1
assert 'channel' not in plan['spec'] and 'REPLACE_WITH_EXACT_NODE_HOSTNAME' in str(plan['spec']['nodeSelector'])
assert '@sha256:' in plan['spec']['upgrade']['image']
crd = docs('platform/upgrade/crd.yaml')[0]
plan_props = crd['spec']['versions'][0]['schema']['openAPIV3Schema']['properties']['spec']['properties']
assert not set(plan['spec']) - set(plan_props)
assert not set(plan['spec']['drain']) - set(plan_props['drain']['properties'])
assert not set(plan['spec']['upgrade']) - set(plan_props['upgrade']['properties'])
if shutil.which('sops') and shutil.which('kubectl'):
    recipient = 'age1lzd99uklcjnc0e7d860axevet2cz99ce9pq6tzuzd05l5nr28ams36nvun'
    identity = 'AGE-SECRET-KEY-1G0Q5K9TV4REQ3ZSQRMTMG8NSWQGYT0T7TZ33RAZEE0GZYVZN0APSU24RK7'
    env = dict(os.environ, SOPS_AGE_KEY=identity)
    env.pop('SOPS_AGE_KEY_FILE', None)
    raw = subprocess.check_output(['kubectl', 'create', 'secret', 'generic', 'fixture',
                                   '--from-literal=value=not-a-real-secret',
                                   '--dry-run=client', '-o', 'yaml'], text=True, env=env)
    encrypted = subprocess.run(['sops', 'encrypt', '--input-type', 'yaml', '--output-type',
                                'yaml', '--encrypted-regex', '^(data|stringData)$',
                                '--age', recipient, '/dev/stdin'], input=raw,
                               capture_output=True, text=True, check=True, env=env).stdout
    assert 'not-a-real-secret' not in encrypted and 'ENC[' in encrypted
    result = subprocess.run(['sops', 'decrypt', '--input-type', 'yaml', '--output-type',
                             'yaml', '/dev/stdin'], input=encrypted,
                            capture_output=True, text=True, check=True, env=env)
    assert yaml.safe_load(result.stdout)['data'] == yaml.safe_load(raw)['data']
    env['SOPS_AGE_KEY'] = 'AGE-SECRET-KEY-1432K5YRNSC44GC4986NXMX6GVZ52WTMT9C79CLUVWYY4DKDHD5JSNDP4MC'
    bad = subprocess.run(['sops', 'decrypt', '--input-type', 'yaml', '--output-type',
                          'yaml', '/dev/stdin'], input=encrypted,
                         capture_output=True, text=True, env=env)
    assert bad.returncode != 0 and not bad.stdout
    print('SOPS/age positive and wrong-key tests passed')
else:
    print('SOPS/age runtime checks skipped (sops or kubectl unavailable)')
print('Platform YAML and structural checks passed')
