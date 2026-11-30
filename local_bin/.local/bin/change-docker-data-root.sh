#!/usr/bin/env bash
# rootless docker 의 data-root 변경
set -euo pipefail

if [ $# -ne 1 ]; then
    echo "사용법: $0 <신규_데이터_경로>"
    echo "예시: $0 /mnt/data/docker"
    exit 1
fi

NEW_DIR="$(realpath -m "$1")"
OLD_DIR="$HOME/.local/share/docker"
CONFIG_DIR="$HOME/.config/docker"
DAEMON_JSON="$CONFIG_DIR/daemon.json"

# 1. root 실행 방지
if [ "$(id -u)" -eq 0 ]; then
    echo "오류: 이 스크립트는 root가 아닌 일반 사용자 권한으로 실행해야 합니다."
    exit 1
fi

# 2. jq 설치 확인 (안전한 JSON 수정을 위해 권장)
if ! command -v jq &> /dev/null; then
    echo "오류: 'jq' 패키지가 설치되어 있지 않습니다. 먼저 설치해 주세요."
    exit 1
fi

echo "[1/5] Rootless Docker 서비스 중지 중..."
systemctl --user stop docker.service docker.socket 2>/dev/null || systemctl --user stop docker

echo "[2/5] 신규 디렉터리 생성: $NEW_DIR"
mkdir -p "$NEW_DIR"

# 3. 기존 데이터 이전 (rsync 사용)
if [ -d "$OLD_DIR" ] && [ "$(ls -A "$OLD_DIR")" ]; then
    echo "[3/5] 기존 데이터 복사 중 ($OLD_DIR -> $NEW_DIR)..."
    # rootlesskit 을 사용하지 않으면 파일 권한 오류 발생함.
    rootlesskit rsync -aP "$OLD_DIR/" "$NEW_DIR/"

    # 원본 데이터 백업 (안전을 위해 바로 삭제하지 않고 이름 변경)
    BACKUP_DIR="${OLD_DIR}_bak_$(date +%Y%m%d_%H%M%S)"
    mv "$OLD_DIR" "$BACKUP_DIR"
    echo "      기존 데이터는 안전을 위해 $BACKUP_DIR 로 백업되었습니다."
else
    echo "[3/5] 이전할 기존 데이터가 없습니다."
fi

# 4. daemon.json 설정 업데이트
echo "[4/5] $DAEMON_JSON 설정 업데이트 중..."
mkdir -p "$CONFIG_DIR"
if [ ! -f "$DAEMON_JSON" ]; then
    echo "{}" > "$DAEMON_JSON"
fi

TMP_JSON=$(mktemp)
jq --arg new_dir "$NEW_DIR" '. + {"data-root": $new_dir}' "$DAEMON_JSON" > "$TMP_JSON"
mv "$TMP_JSON" "$DAEMON_JSON"

# 5. 서비스 재시작 및 검증
echo "[5/5] Rootless Docker 서비스 시작 중..."
systemctl --user start docker

CURRENT_ROOT=$(docker info -f '{{.DockerRootDir}}')
echo "완료! 현재 설정된 Docker Root Dir: $CURRENT_ROOT"
echo "정상 작동을 확인하면 $BACKUP_DIR 을 삭제해도 됩니다."
