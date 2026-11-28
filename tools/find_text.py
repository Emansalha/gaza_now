import re, sys, xml.etree.ElementTree as ET
want = sys.argv[2]
for n in ET.parse(sys.argv[1]).iter('node'):
    label = (n.get('text') or '') + ' ' + (n.get('content-desc') or '')
    if want in label:
        x1, y1, x2, y2 = map(int, re.findall(r'\d+', n.get('bounds')))
        if y2 > y1:
            print((x1 + x2) // 2, (y1 + y2) // 2); break
