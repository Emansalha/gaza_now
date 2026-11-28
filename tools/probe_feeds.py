import urllib.request, re, sys, concurrent.futures as cf
from email.utils import parsedate_to_datetime
C = """qudsn.co/feed
www.palinfo.com/feed
safa.ps/rss
safa.ps/feed
shehabnews.com/feed
shehab.ps/rss
www.alaraby.co.uk/rss
www.alaraby.co.uk/rss.xml
felesteen.news/feed
felesteen.news/rss
palsawa.com/rss
palsawa.com/feed
www.maannews.net/rss
www.maannews.net/rss.xml
www.alwatanvoice.com/arabic/rss/news.xml
www.alwatanvoice.com/rss
paltoday.ps/ar/rss
paltoday.ps/rss
alresalah.ps/rss
www.alresalah.ps/rss
samanews.ps/ar/rss
samanews.ps/rss
www.wafa.ps/Rss
www.wafa.ps/rss.aspx
www.raya.ps/feed
ultrapal.ultrasawt.com/rss.xml
www.alquds.com/feed
www.alquds.com/ar/rss
pal24.net/rss
www.amad.ps/ar/rss
www.alestiklal.net/ar/rss
www.alayyam.ps/ar/rss
www.alhaya.ps/ar/rss
www.aljazeera.net/rss
www.middleeasteye.net/ar/rss.xml
arabic.rt.com/rss/
www.unrwa.org/ar/rss.xml""".split()
UA = {"User-Agent": "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/124 Mobile Safari/537.36"}
def get(u):
    try:
        r = urllib.request.urlopen(urllib.request.Request("https://" + u, headers=UA), timeout=20)
        b = r.read().decode("utf-8", "replace")
        items = len(re.findall(r"<item[\s>]|<entry[\s>]", b))
        dates = re.findall(r"<pubDate>([^<]+)</pubDate>", b)
        newest = ""
        try: newest = max(parsedate_to_datetime(d.strip()) for d in dates).isoformat()
        except Exception: pass
        title = re.search(r"<item[\s\S]*?<title>(?:<!\[CDATA\[)?([^<\]]+)", b)
        imgs = len(re.findall(r"<media:content|<enclosure|<media:thumbnail|<img", b))
        gaza = b.count("غزة")
        return f"OK {u} items={items} newest={newest} imgs={imgs} gaza={gaza} final={r.geturl()} first={title.group(1)[:60] if title else ''}"
    except Exception as e:
        return f"FAIL {u} {type(e).__name__} {str(e)[:80]}"
with cf.ThreadPoolExecutor(16) as ex:
    for line in ex.map(get, C): print(line, flush=True)
