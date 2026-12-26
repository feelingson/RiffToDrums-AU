"""Insert the AU adapter into the existing v1.16 closure without network access."""
from pathlib import Path
import sys
web = Path(__file__).resolve().parents[1] / 'Web'
page = (web/'Studio.html').read_text(encoding='utf-8')
for name in ['KeyMap','Bridge']:
    token = '/*%'+name+'%*/'
    assert page.count(token)==1
    page = page.replace(token, (web/(name+'.js')).read_text(encoding='utf-8'))
assert page.count('<script>') == page.count('</script>') == 1
out = Path(sys.argv[1])
out.parent.mkdir(parents=True, exist_ok=True)
out.write_text(page,encoding='utf-8')
