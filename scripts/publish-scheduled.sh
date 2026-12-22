#!/usr/bin/env bash
# Publish scheduled 316 Garage Door blog pages whose date has arrived.
# Reads scheduled/manifest.tsv: <YYYY-MM-DD>\t<slug>
set -euo pipefail
SITE_DIR="$(cd "$(dirname "$0")/.." && pwd)"; cd "$SITE_DIR"
MANIFEST="scheduled/manifest.tsv"; LOG="scheduled/publish.log"; TODAY="${TODAY:-$(date +%F)}"
log(){ echo "[$(date '+%F %T')] $*" | tee -a "$LOG"; }
[ -f "$MANIFEST" ] || { echo "no manifest"; exit 0; }
DUE=()
while IFS=$'\t' read -r pubdate slug; do
  [ -z "${pubdate:-}" ] && continue; [[ "$pubdate" == \#* ]] && continue
  [[ "$pubdate" > "$TODAY" ]] && { log "skip $slug (due $pubdate)"; continue; }
  [ -d "scheduled/${pubdate}-${slug}" ] || { log "warn: $slug due $pubdate but staged page missing"; continue; }
  DUE+=("$pubdate|$slug")
done < "$MANIFEST"
[ ${#DUE[@]} -eq 0 ] && { log "nothing due on $TODAY"; exit 0; }
set -a; . /work/.env; set +a
for item in "${DUE[@]}"; do
  pubdate="${item%%|*}"; slug="${item#*|}"
  if [ -d "blog/$slug" ]; then log "already published: $slug"; mv "scheduled/${pubdate}-${slug}" "scheduled/published-${pubdate}-${slug}"; continue; fi
  log "publishing $slug ($pubdate)"; mv "scheduled/${pubdate}-${slug}" "blog/$slug"
done
python3 - "${DUE[@]}" <<'PY'
import sys,re
due=[x.split('|',1) for x in sys.argv[1:]]
cards=[]; locs=[]
for date,slug in due:
    s=open(f'blog/{slug}/index.html').read()
    h1=re.search(r'<h1>(.*?)</h1>',s).group(1); desc=re.search(r'<meta name="description" content="(.*?)">',s).group(1)
    cat=re.search(r'<div class="ey">(.*?)</div>',s).group(1); read=re.search(r'<span>(\d+ min read)</span>',s).group(1)
    alt=re.search(r'<div class="wrap hero-media">.*?<img src="[^"]+" alt="(.*?)"',s,re.S).group(1)
    cards.append(f'<a class="postcard reveal" href="/blog/{slug}/"><span class="pcimg"><img src="/img/{slug}.webp" alt="{alt}" width="1600" height="900" loading="lazy" decoding="async"></span><span class="pcbody"><span class="pccat">{cat}</span><h3>{h1}</h3><p>{desc}</p><span class="pcm">{read} &middot; {date}</span></span></a>')
    locs.append(f'  <url>\n    <loc>https://www.316garagedoorservices.com/blog/{slug}/</loc>\n    <lastmod>{date}</lastmod>\n  </url>\n')
p='blog/index.html'; s=open(p).read(); i=s.index('<a class="postcard'); open(p,'w').write(s[:i]+'\n'.join(cards)+'\n'+s[i:])
p='sitemap.xml'; s=open(p).read(); open(p,'w').write(s.replace('</urlset>',''.join(locs)+'</urlset>'))
print('cards and sitemap entries added')
PY
git add -A; git commit -m "chore: publish scheduled posts for $TODAY [agent]" || log "nothing to commit"
git push "https://x-access-token:${GITHUB_TOKEN}@github.com/team229/316garagedoorservices.git" main
( cd /work && bash scripts/bunny/deploy.sh 316garagedoorservices.com --purge )
for item in "${DUE[@]}"; do slug="${item#*|}"; log "live check $slug: $(curl -s -o /dev/null -w '%{http_code}' "https://www.316garagedoorservices.com/blog/${slug}/")"; done
grep -v -F -f <(for i in "${DUE[@]}"; do printf '%s\t%s\n' "${i%%|*}" "${i#*|}"; done) "$MANIFEST" > "${MANIFEST}.tmp" || true; mv "${MANIFEST}.tmp" "$MANIFEST"
log "done: ${#DUE[@]} post(s) published on $TODAY"
