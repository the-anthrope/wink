"""Takes agy's print-mode JSON and writes the verdict it holds."""
import json
import sys

raw = json.load(open(sys.argv[1], encoding='utf-8'))
d = raw.get('structured_output') or raw.get('response')
if isinstance(d, str):
    d = json.loads(d[d.index('{'):d.rindex('}') + 1])
d['item'] = sys.argv[3]
json.dump(d, open(sys.argv[2], 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
print('%-12s %-4s %2d  agy    %s' % (d['item'], d['verdict'], d['score'], d['summary'][:90]))
