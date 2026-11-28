import sys, json
sys.path.insert(0, "tools")
import build_feed as bf
F = [("safa","https://safa.ps/rss"),("felesteen","https://felesteen.news/rss"),("shehab","https://shehabnews.net/rss"),
     ("qudsn","https://qudsn.co/rss"),("alresalah","https://alresalah.news/rss"),("amad","https://www.amad.ps/ar/rss"),
     ("ultrapal","https://ultrapal.ultrasawt.com/rss.xml"),("palinfo","https://palinfo.com/feed/")]
for sid,u in F:
    try:
        body = bf.get(u)
        items = bf.parse_feed(sid, sid, body)
        img = sum(1 for a in items if a.get("imageUrl"))
        print(f"OK {sid} n={len(items)} img={img}")
        for a in items[:3]: print("   ", a["published"], "|", a["title"][:70], "|", (a.get("imageUrl") or "")[:70], "|", a["link"][:60])
    except Exception as e:
        print("FAIL", sid, e)
open("/tmp/x","w").write(open(sys.argv[0]).read())
