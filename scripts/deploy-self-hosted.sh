#!/usr/bin/env bash
# 在服务器执行；现有数据库、密钥、Compose 覆盖配置均保留在部署目录。
set -Eeuo pipefail
umask 077

release=${1:?缺少提交哈希}
[[ "$release" =~ ^[0-9a-f]{40}$ ]] || { echo "提交哈希无效"; exit 1; }
root=/opt/agents-anywhere
repo="$root/Agents-Anywhere-main"
incoming="$root/incoming/$release"
image="agents-anywhere-deploy:$release"
exec 9>"$root/deploy.lock"
flock -n 9 || { echo "已有部署正在执行"; exit 1; }

test -f "$incoming/image.tar.gz"
test -f "$incoming/image.tar.gz.sha256"
test -f "$root/deploy/oauth.py"
test -f "$root/deploy/oauth-source.sha256"
cd "$incoming"
sha256sum -c image.tar.gz.sha256
python3 "$incoming/verify-installers.py" "$incoming/installers"
mkdir -p "$root/downloads/releases"
if [[ ! -d "$root/downloads/releases/$release" ]]; then
    mv "$incoming/installers" "$root/downloads/releases/$release"
fi
python3 "$incoming/verify-installers.py" "$root/downloads/releases/$release"
gzip -dc image.tar.gz | docker load

# 只有源文件与首次核对的版本一致，才允许应用已保留的线上登录补丁。
expected=$(cat "$root/deploy/oauth-source.sha256")
actual=$(docker run --rm --entrypoint sha256sum "$image" /app/server/agent_server/services/oauth.py)
overlay=$(sha256sum "$root/deploy/oauth.py")
if [[ "${actual%% *}" == "${overlay%% *}" ]]; then
    echo "源码已包含核对过的线上登录补丁，无需覆盖"
else
    [[ "${actual%% *}" == "$expected" ]] || {
        echo "OAuth 源码已变化，需人工合并线上 PKCE 补丁，停止部署"
        exit 1
    }
    printf 'FROM %s\nCOPY oauth.py /app/server/agent_server/services/oauth.py\n' "$image" > "$root/deploy/Dockerfile"
    docker build -t "$image" "$root/deploy"
fi
cat > "$root/deploy/image.yml.tmp" <<EOF
services:
  migrate-next:
    image: $image
  server-next:
    image: $image
    environment:
      AGENT_SERVER_DOWNLOAD_RELEASE_REPO: \${AGENT_SERVER_DOWNLOAD_RELEASE_REPO:-Valiant-Cat/Agents-Anywhere}
      AGENT_SERVER_DOWNLOAD_DIR: /downloads
    volumes:
      - $root/downloads:/downloads:ro
EOF
compose=(docker compose -p agents-anywhere --env-file "$root/.env"
    -f "$repo/docker/docker-compose.postgres.yml"
    -f "$repo/docker/docker-compose.local.yml")
mkdir -p "$root/backups"
backup="$root/backups/before-$release-$(date +%Y%m%d%H%M%S).sql.gz"
docker exec agents-anywhere-postgres-next-1 pg_dump -U agents_anywhere agents_anywhere | gzip > "$backup"
test -s "$backup"
old=$(docker inspect agents-anywhere-server-next-1 --format '{{.Image}}')
docker tag "$old" "agents-anywhere-rollback:$release"
cp "$root/deploy/image.yml.tmp" "$root/deploy/rollback.yml"
sed -i "s|$image|agents-anywhere-rollback:$release|g" "$root/deploy/rollback.yml"
previous_download=$(readlink "$root/downloads/latest" || true)
if [[ -e "$root/downloads/latest" && ! -L "$root/downloads/latest" ]]; then
    echo "下载入口不是符号链接，需人工检查，停止部署"
    exit 1
fi

rollback() {
    echo "部署未完成；恢复旧应用镜像，数据库不自动降级。备份：$backup"
    if [[ -n "$previous_download" ]]; then
        ln -sfn "$previous_download" "$root/downloads/rollback-$release"
        mv -Tf "$root/downloads/rollback-$release" "$root/downloads/latest"
    else
        rm -f "$root/downloads/latest"
    fi
    "${compose[@]}" -f "$root/deploy/rollback.yml" up -d --no-build --no-deps server-next || true
    cp "$root/deploy/rollback.yml" "$root/deploy/image.yml"
}
trap rollback ERR
# 构建与备份成功后才进入短暂维护窗口，避免迁移期间旧服务仍访问数据库。
"${compose[@]}" stop server-next
"${compose[@]}" -f "$root/deploy/image.yml.tmp" run --rm --no-deps migrate-next
# 保留旧版本目录供在途下载和回滚使用，校验完成后原子切换入口。
ln -sfn "releases/$release" "$root/downloads/latest-$release"
mv -Tf "$root/downloads/latest-$release" "$root/downloads/latest"
"${compose[@]}" -f "$root/deploy/image.yml.tmp" up -d --no-build --no-deps server-next
healthy=false
for attempt in $(seq 1 60); do
    if curl --fail --silent --max-time 5 http://127.0.0.1:8080/api/v2/health/ready >/dev/null; then
        healthy=true
        break
    fi
    sleep 2
done
[[ "$healthy" == true ]]
curl --fail --silent --show-error --max-time 15 https://aa.xmfind.cn/api/v2/health/ready
# 真实范围请求确认服务端直接供包，不再跳转 GitHub。
for platform in mac windows android; do
    code=$(curl --fail --silent --show-error --output /dev/null --write-out '%{http_code}' --range 0-15 --max-time 15 "https://aa.xmfind.cn/download/$platform/latest")
    [[ "$code" == 206 ]]
done
mv "$root/deploy/image.yml.tmp" "$root/deploy/image.yml"
printf '%s\n' "$release" > "$root/deploy/current-release"
trap - ERR
rm -f "$incoming/image.tar.gz"
echo "部署成功：$release；数据库备份：$backup"
