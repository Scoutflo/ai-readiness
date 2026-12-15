#!/bin/sh
# AWS cost-read preflight: classification by exit status + AWS error code only,
# explicit --profile/--region on every call, CSV for the workbook, and the
# opt-in doctor wiring (rows never fail doctor; off by default). Synthetic stub
# `aws` only; nothing reaches AWS.
set -eu
ROOT="${1:-$(CDPATH= cd -- "$(dirname "$0")/../../.." && pwd)}"
python3 - "$ROOT" <<'PY'
import csv, json, os, pathlib, shutil, subprocess, sys, tempfile
root = pathlib.Path(sys.argv[1])
pre = root / 'report-standard/cost-preflight.sh'
doctor = root / 'skills/doctor/scripts/doctor.sh'
with tempfile.TemporaryDirectory(prefix='cost-preflight-') as td:
    work = pathlib.Path(td); bins = work / 'bin'; bins.mkdir()
    for name in ('awk','basename','cat','cut','date','dirname','grep','head','jq','ls','mkdir','mktemp','mv','printenv','rm','sed','sh','sort','tail','tr','wc'):
        path = shutil.which(name); assert path, name; (bins / name).symlink_to(path)
    stub = '#!' + sys.executable + r'''
import json, os, pathlib, sys
name = pathlib.Path(sys.argv[0]).name; a = sys.argv[1:]; mode = os.environ['CASE']
if name == 'yq': sys.exit(1)
if name == 'claude': print('2.1.140 fixture'); sys.exit(0)
if name == 'curl' and '--version' in a: print('curl 8.4.0 fixture'); sys.exit(0)
if name != 'aws': raise SystemExit('unexpected CLI ' + name)
with open(os.environ['CALLS'], 'a') as f: f.write(json.dumps(a) + '\n')
assert os.environ.get('AWS_CLI_ERROR_FORMAT', 'legacy') == 'legacy'
words = [x for i, x in enumerate(a) if not x.startswith('-') and (i == 0 or not a[i-1].startswith('--'))]
svc, op = words[0], words[1]
def err(code, rc=254):
    print('\nAn error occurred (%s) when calling the %s operation: fixture message mentioning AccessDenied' % (code, op), file=sys.stderr); sys.exit(rc)
if op == 'get-caller-identity':
    n_id = sum('get-caller-identity' in l for l in open(os.environ['CALLS']))
    if mode == 'id-fail' or (mode == 'id-second-fail' and n_id >= 2): err('ExpiredToken')
    print(json.dumps({'Account': 'SENTINEL-ACCOUNT', 'Arn': 'arn:fixture'})); sys.exit(0)
if op == 'describe-alarms': print('{}'); sys.exit(0)
# the real CLI rejects --max-results below 5 here before calling AWS: exit 252, no error code
if op == 'describe-report-definitions' and '--max-results' in a and int(a[a.index('--max-results') + 1]) < 5:
    print('usage: aws [options] <command> <subcommand>\nInvalid value for parameter maxResults', file=sys.stderr); sys.exit(252)
if mode == 'denied' and op not in ('get-bucket-location',):
    err('UnauthorizedOperation' if svc == 'ec2' else 'AccessDeniedException')
if mode == 'mixed':
    if svc == 'ce' and op == 'get-cost-and-usage': err('AccessDeniedException')
    if svc == 'support': err('SubscriptionRequiredException')
    if svc == 'organizations': err('AWSOrganizationsNotInUseException')
    if op == 'get-ec2-instance-recommendations': err('OptInRequiredException')
    if svc == 'pricing': err('ThrottlingException')
    if svc == 'logs':  # no error code at all: a timeout or network failure
        print('Read timeout on endpoint URL', file=sys.stderr); sys.exit(255)
    if svc == 'eks':   # prose says denied but the code is not a permission code
        err('ResourceNotFoundException')
    if op == 'list-recommendations':  # AWS answers a non-enrolled account this way
        err('AccessDeniedException')
if op == 'get-enrollment-status': print(json.dumps({'status': 'Inactive' if mode == 'mixed' else 'Active'})); sys.exit(0)
if op == 'list-enrollment-statuses': print(json.dumps({'items': [{'status': 'Inactive' if mode == 'mixed' else 'Active'}]})); sys.exit(0)
if op == 'list-buckets': print(json.dumps({'Buckets': [] if mode == 'mixed' else [{'Name': 'fixture-bucket'}]})); sys.exit(0)
if op == 'get-bucket-location': print(json.dumps({'LocationConstraint': 'fixture-loc-region'})); sys.exit(0)
print('{}'); sys.exit(0)
'''
    for name in ('aws','claude','yq','curl','kubectl','gcloud','bq','doctl','az','terraform','gh'):
        f = bins / name; f.write_text(stub); f.chmod(0o700)
    base = {'PATH': str(bins), 'CLAUDE_PLUGIN_ROOT': str(root)}

    def run(mode, args, cfg=None):
        d = work / (mode + '-' + str(len(list(work.iterdir())))); d.mkdir()
        calls = d / 'calls'; calls.write_text('')
        env = base | {'HOME': str(d), 'CASE': mode, 'CALLS': str(calls), 'SCOUTFLO_ENV_FILE': str(d / 'no-env')}
        if cfg is not None:
            (d / 'config').write_text(cfg); env['SCOUTFLO_CONFIG'] = str(d / 'config')
        r = subprocess.run([str(bins / 'sh')] + [str(x) for x in args(d)], env=env, cwd=d, text=True, capture_output=True, timeout=90)
        return d, r, [json.loads(x) for x in calls.read_text().splitlines()]

    CFG = 'aws:\n  account_id: SENTINEL-ACCOUNT\n  profile: fixture-profile\n  region: fixture-region\n'

    def check_flags(ops):
        for o in ops:
            assert '--profile' in o and o[o.index('--profile') + 1] == 'fixture-profile', o
            assert '--region' in o and o[o.index('--region') + 1], o
            assert not any(w in o for w in ('enroll', 'update-enrollment-status', 'create-export', 'start-query', 'get-object')), o
        globals_ = {'ce', 'savingsplans', 'cost-optimization-hub', 'support', 'organizations', 'budgets', 'pricing', 'bcm-data-exports', 'cur'}
        for o in ops:
            svc = [x for i, x in enumerate(o) if not x.startswith('-') and (i == 0 or not o[i-1].startswith('--'))][0]
            if svc in globals_: assert o[o.index('--region') + 1] == 'us-east-1', o

    def rows_of(r):
        return {l.split('\t')[0]: l.split('\t') for l in r.stdout.splitlines() if l.strip()}

    # 1. all reads succeed -> every row PASS, CSV written with one row per check
    d, r, ops = run('pass', lambda d: [pre, '--tsv', '--out', d / 'run'], CFG)
    assert r.returncode == 0, (r.returncode, r.stderr)
    rows = rows_of(r); check_flags(ops)
    assert len(rows) >= 20 and all(v[1] == 'PASS' for v in rows.values()), rows
    assert 'COST-AWS-052' in rows['cloudwatch-metric-data'][5], rows['cloudwatch-metric-data']
    assert any('get-metric-data' in o for o in ops), 'GetMetricData not probed'
    for o in ops:  # default timeouts
        assert o[o.index('--cli-connect-timeout') + 1] == '5' and o[o.index('--cli-read-timeout') + 1] == '20', o
    sheet = d / 'run/sheets/read-preflight.csv'; assert sheet.is_file()
    table = list(csv.reader(sheet.open()))
    assert table[0] == ['Target', 'Check', 'IAM actions', 'Region', 'Result', 'AWS error code', 'Blocks', 'What to do'], table[0]
    assert len(table) - 1 == len(rows) and all(t[0] == 'aws' for t in table[1:])
    assert 'fixture-bucket' not in sheet.read_text() and 'fixture-bucket' not in r.stderr
    # the bucket-level reads go to the bucket's own region
    ver = [o for o in ops if 'list-object-versions' in o][0]; assert ver[ver.index('--region') + 1] == 'fixture-loc-region', ver
    # a second target into the same run folder keeps the first target's rows
    _, r2, _ = run('pass', lambda _d: [pre, '--profile', 'fixture-profile', '--region', 'fixture-region', '--label', 'second', '--out', d / 'run'], None)
    assert r2.returncode == 0, r2.stderr
    t2 = list(csv.reader(sheet.open())); assert {x[0] for x in t2[1:]} == {'aws', 'second'} and len(t2) - 1 == 2 * len(rows)

    # 2. every read denied -> DENIED (by code), never PASS
    _, r, ops = run('denied', lambda d: [pre, '--tsv'], CFG)
    assert r.returncode == 0, r.stderr; rows = rows_of(r); check_flags(ops)
    assert rows['ec2-instances'][1] == 'DENIED' and rows['ec2-instances'][2] == 'UnauthorizedOperation', rows['ec2-instances']
    assert rows['s3-versions'][1] == 'SKIPPED', rows['s3-versions']   # list-buckets denied: no bucket to test
    assert all(v[1] in ('DENIED', 'SKIPPED') for v in rows.values()), rows

    # 3. mixed: each code maps to its own result; prose never decides
    _, r, ops = run('mixed', lambda d: [pre, '--tsv'], CFG)
    assert r.returncode == 0, r.stderr; rows = rows_of(r); check_flags(ops)
    want = {'ce-cost-and-usage': 'DENIED', 'trusted-advisor': 'NEEDS-SUPPORT-PLAN', 'organizations': 'NOT-IN-ORG',
            'compute-optimizer-recs': 'NOT-ENROLLED', 'compute-optimizer-enrollment': 'NOT-ENROLLED',
            'cost-optimization-hub-enrollment': 'NOT-ENROLLED', 'price-list': 'ERROR', 'log-groups': 'ERROR',
            'eks-clusters': 'ERROR', 's3-versions': 'SKIPPED', 'ce-commitments': 'PASS'}
    for k, v in want.items(): assert rows[k][1] == v, (k, rows[k])
    assert rows['log-groups'][2] == 'exit-255' and rows['eks-clusters'][2] == 'ResourceNotFoundException'
    assert 'COST-AWS-014' in rows['trusted-advisor'][5]
    # enrollment Inactive + AccessDeniedException on recommendations -> NOT-ENROLLED, not DENIED
    assert rows['cost-optimization-hub-recs'][1] == 'NOT-ENROLLED', rows['cost-optimization-hub-recs']
    assert rows['cost-optimization-hub-recs'][6].startswith('enroll in Cost Optimization Hub first'), rows['cost-optimization-hub-recs']
    # self-service voice in every hint
    assert not any('the customer' in v[6] for v in rows.values()), rows

    # 4. identity failure -> exit 3, no cost read made, CSV says NOT-RUN
    d, r, ops = run('id-fail', lambda d: [pre, '--out', d / 'run'], CFG)
    assert r.returncode == 3, (r.returncode, r.stderr)
    assert all('get-caller-identity' in o for o in ops), ops
    t = list(csv.reader((d / 'run/sheets/read-preflight.csv').open())); assert all(x[4] == 'NOT-RUN' for x in t[1:])

    # 4b. a pinned account that does not match -> exit 3, only the identity call
    _, r, ops = run('pass', lambda d: [pre, '--tsv', '--account', 'OTHER-ACCOUNT'], CFG)
    assert r.returncode == 3, (r.returncode, r.stderr)
    assert ops and all('get-caller-identity' in o for o in ops), ops
    assert all(v[1] == 'NOT-RUN' and 'does not match' in v[6] for v in rows_of(r).values())

    # 4c. timeouts come from AWS_CONNECT_TIMEOUT / AWS_READ_TIMEOUT
    base['AWS_CONNECT_TIMEOUT'] = '7'; base['AWS_READ_TIMEOUT'] = '33'
    _, r, ops = run('pass', lambda d: [pre, '--tsv'], CFG)
    base.pop('AWS_CONNECT_TIMEOUT'); base.pop('AWS_READ_TIMEOUT')
    assert r.returncode == 0 and ops, r.stderr
    for o in ops: assert o[o.index('--cli-connect-timeout') + 1] == '7' and o[o.index('--cli-read-timeout') + 1] == '33', o

    # 4d. two aws targets: SCOUTFLO_TARGET selects one; none selected -> exit 1, no call
    TWO = ('aws:\n  - label: first\n    profile: profile-one\n    region: region-one\n'
           '  - label: second\n    profile: profile-two\n    region: region-two\n')
    _, r, ops = run('pass', lambda d: [pre, '--tsv'], TWO)
    assert r.returncode == 1 and ops == [] and 'SCOUTFLO_TARGET' in r.stderr, (r.returncode, ops, r.stderr)
    base['SCOUTFLO_TARGET'] = 'second'
    _, r, ops = run('pass', lambda d: [pre, '--tsv', '--out', d / 'run'], TWO)
    base.pop('SCOUTFLO_TARGET')
    assert r.returncode == 0, r.stderr
    assert all(o[o.index('--profile') + 1] == 'profile-two' for o in ops), ops
    assert any(o[o.index('--region') + 1] == 'region-two' for o in ops), ops

    # 5. no region -> refuse (exit 1), no AWS call
    _, r, ops = run('pass', lambda d: [pre], 'aws:\n  profile: fixture-profile\n')
    assert r.returncode == 1 and ops == [], (r.returncode, ops)

    # 6. doctor: off by default; with --cost-preflight, rows are pass/skipped and exit stays 0
    _, r, ops = run('mixed', lambda d: [doctor, '--out', d / 'out'], CFG)
    assert r.returncode == 0 and not any('cost-read' in x for x in r.stdout.splitlines()), r.stdout
    assert not any('get-cost-and-usage' in o for o in ops), ops
    _, r, ops = run('mixed', lambda d: [doctor, '--out', d / 'out', '--cost-preflight'], CFG)
    assert r.returncode == 0, (r.returncode, r.stderr)
    drows = [json.loads(x) for x in r.stdout.splitlines()]
    cr = [x for x in drows if x['check'].startswith('cost-read:')]
    assert len(cr) >= 20 and {x['result'] for x in cr} == {'pass', 'skipped'}, cr
    assert any(x['check'] == 'cost-read:trusted-advisor' and x['hint'].startswith('NEEDS-SUPPORT-PLAN') for x in cr)
    check_flags(ops)
    # no profile configured: doctor passes --profile "" and the default chain is used
    _, r, ops = run('pass', lambda d: [doctor, '--out', d / 'out', '--cost-preflight'],
                    'aws:\n  account_id: SENTINEL-ACCOUNT\n  region: fixture-region\n')
    assert r.returncode == 0, (r.returncode, r.stderr)
    assert any('get-cost-and-usage' in o for o in ops), ops
    assert not any('--profile' in o for o in ops), [o for o in ops if '--profile' in o]
    assert all(json.loads(x)['result'] == 'pass' for x in r.stdout.splitlines() if json.loads(x)['check'].startswith('cost-read:'))
    # cost-preflight exits non-zero inside doctor: the row says why, and how to rerun
    _, r, ops = run('id-second-fail', lambda d: [doctor, '--out', d / 'out', '--cost-preflight'], CFG)
    assert r.returncode == 0, (r.returncode, r.stderr)
    pre_row = [json.loads(x) for x in r.stdout.splitlines() if json.loads(x)['check'] == 'cost-read-preflight']
    assert len(pre_row) == 1 and pre_row[0]['result'] == 'skipped', pre_row
    h = pre_row[0]['hint']
    assert 'exit 3' in h and 'identity check failed' in h and 'ExpiredToken' in h, h
    assert '${CLAUDE_PLUGIN_ROOT}/report-standard/cost-preflight.sh' in h, h
    assert not any('get-cost-and-usage' in o for o in ops), ops
    # cost_checks false -> no preflight even with the flag
    _, r, ops = run('mixed', lambda d: [doctor, '--out', d / 'out', '--cost-preflight'], CFG + '  cost_checks: false\n')
    assert r.returncode == 0 and not any(json.loads(x)['check'].startswith('cost-read') for x in r.stdout.splitlines())
    assert not any('get-cost-and-usage' in o for o in ops), ops
print('test-cost-read-preflight: all assertions passed')
PY
