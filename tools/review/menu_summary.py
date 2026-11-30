"""Both reviewers' verdicts for a round as one summary."""
import json
import os
import sys

out = sys.argv[3]
rows = []
for who, d in (('codex', sys.argv[1]), ('agy', sys.argv[2])):
    if os.path.isdir(d):
        for f in sorted(os.listdir(d)):
            if f.endswith('.json'):
                r = json.load(open(os.path.join(d, f), encoding='utf-8'))
                r['who'] = who
                rows.append(r)
rows.sort(key=lambda r: (r['item'], r['who']))
lines = ['# Menu review summary', '', '| Screen | Reviewer | Verdict | Score | Summary |', '|---|---|---|---|---|']
for r in rows:
    lines.append('| %s | %s | %s | %d | %s |' % (r['item'], r['who'], r['verdict'], r['score'], r['summary'].replace('|', '/')))
for r in rows:
    if r['issues']:
        lines += ['', '## %s, %s (%s, %d)' % (r['item'], r['who'], r['verdict'], r['score'])]
        for i in r['issues']:
            lines.append('- **%s**: %s Fix: %s Where: %s' % (i['severity'], i['problem'], i['fix'], i['where']))
open(out, 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
print('Wrote', out, '-', sum(1 for r in rows if r['verdict'] == 'pass'), 'of', len(rows), 'pass')
